#!/bin/bash
#
# Slunk Job Prolog Script
# Executed on compute nodes before each job starts
#
# Environment variables available:
#   SLURM_JOB_ID, SLURM_JOB_USER, SLURM_JOB_UID, SLURM_JOB_GID
#   SLURM_JOB_NAME, SLURM_JOB_PARTITION, SLURM_JOB_NODELIST
#   SLURM_GPUS, SLURM_GPUS_ON_NODE, SLURM_JOB_GPUS
#

set -e

LOG_FILE="/var/log/slurm/prolog.log"

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [prolog] [job:${SLURM_JOB_ID}] $*" >> "$LOG_FILE"
}

error() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [prolog] [job:${SLURM_JOB_ID}] ERROR: $*" >> "$LOG_FILE"
    exit 1
}

log "Starting prolog for job ${SLURM_JOB_ID} (user: ${SLURM_JOB_USER})"

#
# GPU SETUP
#
setup_gpus() {
    if [ -z "${SLURM_JOB_GPUS}" ] && [ -z "${SLURM_GPUS_ON_NODE}" ]; then
        log "No GPUs allocated for this job"
        return
    fi

    log "GPUs allocated: ${SLURM_JOB_GPUS:-${SLURM_GPUS_ON_NODE}}"

    # Ensure GPUs are in compute mode
    if command -v nvidia-smi &> /dev/null; then
        # Reset GPU application clocks to default
        nvidia-smi -rac 2>/dev/null || true

        # Clear any previous error states
        nvidia-smi -r 2>/dev/null || true

        # Log GPU state
        log "GPU state:"
        nvidia-smi --query-gpu=index,name,temperature.gpu,memory.used,memory.total,utilization.gpu \
            --format=csv,noheader >> "$LOG_FILE" 2>&1 || true
    fi
}

#
# INFINIBAND SETUP
#
setup_infiniband() {
    if [ ! -d /sys/class/infiniband ]; then
        return
    fi

    log "Configuring InfiniBand..."

    # Verify IB ports are up
    for dev in /sys/class/infiniband/*; do
        if [ -d "$dev" ]; then
            devname=$(basename "$dev")
            state=$(cat "${dev}/ports/1/state" 2>/dev/null || echo "unknown")
            log "IB device ${devname}: ${state}"

            if [ "$state" != "4: ACTIVE" ]; then
                log "WARNING: IB device ${devname} is not active"
            fi
        fi
    done
}

#
# CREATE JOB DIRECTORIES
#
setup_directories() {
    # Create per-job scratch directory
    JOB_SCRATCH="/scratch/jobs/${SLURM_JOB_ID}"
    if [ -d /scratch ]; then
        mkdir -p "$JOB_SCRATCH"
        chown "${SLURM_JOB_UID}:${SLURM_JOB_GID}" "$JOB_SCRATCH"
        chmod 700 "$JOB_SCRATCH"
        log "Created job scratch directory: ${JOB_SCRATCH}"
    fi

    # Create per-job tmp directory
    JOB_TMP="/tmp/slurm-${SLURM_JOB_ID}"
    mkdir -p "$JOB_TMP"
    chown "${SLURM_JOB_UID}:${SLURM_JOB_GID}" "$JOB_TMP"
    chmod 700 "$JOB_TMP"
    log "Created job tmp directory: ${JOB_TMP}"
}

#
# NUMA/MEMORY SETUP
#
setup_numa() {
    # Configure huge pages if needed
    if [ "${SLURM_ENABLE_HUGEPAGES:-0}" = "1" ]; then
        log "Configuring huge pages..."
        echo 1 > /proc/sys/vm/nr_hugepages 2>/dev/null || true
    fi

    # Set memory overcommit policy
    # 1 = always overcommit (needed for some ML frameworks)
    echo 1 > /proc/sys/vm/overcommit_memory 2>/dev/null || true
}

#
# NETWORK CONFIGURATION
#
setup_network() {
    # Increase network buffer sizes for NCCL
    sysctl -w net.core.rmem_max=268435456 2>/dev/null || true
    sysctl -w net.core.wmem_max=268435456 2>/dev/null || true
    sysctl -w net.core.rmem_default=67108864 2>/dev/null || true
    sysctl -w net.core.wmem_default=67108864 2>/dev/null || true
    sysctl -w net.ipv4.tcp_rmem="4096 87380 134217728" 2>/dev/null || true
    sysctl -w net.ipv4.tcp_wmem="4096 87380 134217728" 2>/dev/null || true
}

#
# NCCL ENVIRONMENT
#
setup_nccl() {
    if [ -f /etc/slurm/nccl.conf ]; then
        log "NCCL configuration will be sourced from /etc/slurm/nccl.conf"
    fi
}

#
# CONTAINER RUNTIME SETUP
#
setup_containers() {
    # Setup shared memory for containers
    if [ -d /dev/shm ]; then
        # Ensure /dev/shm has enough space for NCCL
        mount -o remount,size=64G /dev/shm 2>/dev/null || true
    fi
}

#
# HEALTH CHECK
#
check_health() {
    # Verify node is healthy before starting job
    if [ -x /etc/slurm/health-check.sh ]; then
        if ! /etc/slurm/health-check.sh quick; then
            error "Node health check failed"
        fi
    fi
}

#
# MAIN
#
main() {
    check_health
    setup_gpus
    setup_infiniband
    setup_directories
    setup_numa
    setup_network
    setup_nccl
    setup_containers

    log "Prolog completed successfully"
}

main "$@"
