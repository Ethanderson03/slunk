#!/bin/bash
set -e

# Slunk slurmd entrypoint script
# Handles GPU detection, configuration, and graceful startup

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [slurmd] $*"
}

error() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [slurmd] ERROR: $*" >&2
}

# Wait for a service to be available
wait_for_service() {
    local host=$1
    local port=$2
    local timeout=${3:-60}
    local elapsed=0

    log "Waiting for ${host}:${port}..."
    while ! nc -z "$host" "$port" 2>/dev/null; do
        if [ $elapsed -ge $timeout ]; then
            error "Timeout waiting for ${host}:${port}"
            return 1
        fi
        sleep 1
        ((elapsed++))
    done
    log "Service ${host}:${port} is available"
}

# Setup munge key from secret
setup_munge() {
    log "Setting up munge authentication..."

    if [ -f /etc/munge/munge.key ]; then
        log "Munge key already exists"
    elif [ -n "$MUNGE_KEY" ]; then
        log "Creating munge key from environment"
        echo "$MUNGE_KEY" | base64 -d > /etc/munge/munge.key
    elif [ -f /secrets/munge.key ]; then
        log "Copying munge key from secrets volume"
        cp /secrets/munge.key /etc/munge/munge.key
    else
        error "No munge key found!"
        exit 1
    fi

    chown munge:munge /etc/munge/munge.key
    chmod 0400 /etc/munge/munge.key

    # Start munge daemon
    log "Starting munge daemon..."
    /usr/sbin/munged --foreground &
    MUNGE_PID=$!

    # Wait for munge socket
    local count=0
    while [ ! -S /run/munge/munge.socket.2 ]; do
        if [ $count -ge 30 ]; then
            error "Munge socket not available"
            exit 1
        fi
        sleep 1
        ((count++))
    done
    log "Munge daemon started (PID: $MUNGE_PID)"
}

# Detect and configure GPUs
setup_gpus() {
    log "Detecting GPUs..."

    if ! command -v nvidia-smi &> /dev/null; then
        log "nvidia-smi not found, skipping GPU setup"
        return
    fi

    # Run GPU detection
    eval "$(/usr/local/bin/detect-gpus)"

    if [ "${GPU_COUNT:-0}" -eq 0 ]; then
        log "No GPUs detected"
        return
    fi

    log "Detected ${GPU_COUNT} GPU(s) of type ${GPU_TYPE}"

    # Generate gres.conf if it doesn't exist
    if [ ! -f /etc/slurm/gres.conf ]; then
        log "Generating gres.conf..."
        {
            echo "# Auto-generated GPU configuration"
            echo "AutoDetect=nvml"

            # If we need explicit configuration
            if [ -n "$EXPLICIT_GRES" ]; then
                echo "NodeName=$(hostname) Name=gpu Type=${GPU_TYPE} File=/dev/nvidia[0-$((GPU_COUNT-1))]"
            fi
        } > /etc/slurm/gres.conf
    fi

    # Setup NVIDIA persistence mode
    if nvidia-smi -pm 1 2>/dev/null; then
        log "Enabled NVIDIA persistence mode"
    fi

    # Disable ECC if requested (for maximum memory)
    if [ "$DISABLE_ECC" = "true" ]; then
        log "Disabling ECC (requires reboot to take effect)..."
        nvidia-smi --ecc-config=0 2>/dev/null || true
    fi

    # Log GPU topology
    log "GPU topology:"
    nvidia-smi topo -m 2>/dev/null || true

    # Log NVLink status for H100/B200
    log "NVLink status:"
    nvidia-smi nvlink -s 2>/dev/null || true
}

# Setup cgroups for resource isolation
setup_cgroups() {
    log "Setting up cgroups..."

    # Check cgroup version
    if [ -f /sys/fs/cgroup/cgroup.controllers ]; then
        log "Detected cgroups v2"
        CGROUP_VERSION=2
    else
        log "Detected cgroups v1"
        CGROUP_VERSION=1
    fi

    # Create slurm cgroup hierarchy
    if [ "$CGROUP_VERSION" = "2" ]; then
        mkdir -p /sys/fs/cgroup/system.slice/slurmstepd.scope
    else
        for controller in cpuset cpu memory devices freezer; do
            if [ -d "/sys/fs/cgroup/${controller}" ]; then
                mkdir -p "/sys/fs/cgroup/${controller}/slurm"
            fi
        done
    fi

    log "Cgroups setup complete"
}

# Setup InfiniBand if available
setup_infiniband() {
    if [ ! -d /sys/class/infiniband ]; then
        log "No InfiniBand devices detected"
        return
    fi

    log "InfiniBand devices detected:"
    for dev in /sys/class/infiniband/*; do
        if [ -d "$dev" ]; then
            devname=$(basename "$dev")
            log "  - $devname"
            ibstat "$devname" 2>/dev/null || true
        fi
    done

    # Setup NCCL environment for InfiniBand
    export NCCL_IB_DISABLE=0
    export NCCL_NET_GDR_LEVEL=5

    if [ -n "$NCCL_IB_HCA" ]; then
        export NCCL_IB_HCA
        log "NCCL_IB_HCA set to: $NCCL_IB_HCA"
    fi
}

# Wait for slurmctld to be available
wait_for_controller() {
    if [ -n "$SLURMCTLD_HOST" ]; then
        local port=${SLURMCTLD_PORT:-6817}
        wait_for_service "$SLURMCTLD_HOST" "$port" 300
    fi
}

# Configure node resources
configure_node() {
    log "Configuring node resources..."

    # Get actual resources
    CPUS=$(nproc)
    MEMORY_KB=$(grep MemTotal /proc/meminfo | awk '{print $2}')
    MEMORY_MB=$((MEMORY_KB / 1024))

    # Reserve some memory for system
    SLURM_MEMORY=$((MEMORY_MB - ${RESERVED_MEMORY_MB:-4096}))

    log "Node configuration:"
    log "  CPUs: $CPUS"
    log "  Memory: ${SLURM_MEMORY}MB (total: ${MEMORY_MB}MB)"
    log "  GPUs: ${GPU_COUNT:-0}"

    # Set as environment for template expansion
    export NODE_CPUS=$CPUS
    export NODE_MEMORY=$SLURM_MEMORY
    export NODE_GPUS=${GPU_COUNT:-0}
}

# Graceful shutdown
shutdown() {
    log "Received shutdown signal, draining node..."

    # Set node to drain
    scontrol update nodename=$(hostname) state=drain reason="Node shutting down" 2>/dev/null || true

    # Wait for jobs to complete (with timeout)
    local timeout=300
    local elapsed=0
    while squeue -w $(hostname) -h | grep -q .; do
        if [ $elapsed -ge $timeout ]; then
            log "Timeout waiting for jobs, forcing shutdown"
            break
        fi
        log "Waiting for jobs to complete..."
        sleep 10
        ((elapsed+=10))
    done

    log "Stopping slurmd..."
    if [ -n "$SLURMD_PID" ]; then
        kill -TERM "$SLURMD_PID" 2>/dev/null
        wait "$SLURMD_PID" 2>/dev/null
    fi
    if [ -n "$MUNGE_PID" ]; then
        kill -TERM "$MUNGE_PID" 2>/dev/null
    fi
    log "Shutdown complete"
    exit 0
}

trap shutdown SIGTERM SIGINT SIGQUIT

# Main startup sequence
main() {
    log "Starting Slunk slurmd..."
    log "Slurm version: $(slurmd -V)"
    log "Hostname: $(hostname)"
    log "IP: $(hostname -i)"

    setup_munge
    setup_gpus
    setup_cgroups
    setup_infiniband
    configure_node
    wait_for_controller

    # Ensure spool directory exists
    mkdir -p /var/spool/slurmd
    chown slurm:slurm /var/spool/slurmd

    log "Starting slurmd with arguments: $*"

    # Add hostname override if set
    if [ -n "$SLURMD_HOSTNAME" ]; then
        set -- "$@" "-N" "$SLURMD_HOSTNAME"
    fi

    # Start slurmd
    exec "$@" &
    SLURMD_PID=$!

    log "slurmd started (PID: $SLURMD_PID)"

    # Wait for slurmd to exit
    wait $SLURMD_PID
}

main "$@"
