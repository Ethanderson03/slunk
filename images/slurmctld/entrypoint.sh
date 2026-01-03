#!/bin/bash
set -e

# Slunk slurmctld entrypoint script
# Handles configuration, munge key setup, and graceful startup

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [slurmctld] $*"
}

error() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [slurmctld] ERROR: $*" >&2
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
        error "No munge key found! Set MUNGE_KEY env or mount /secrets/munge.key"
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
            error "Munge socket not available after 30 seconds"
            exit 1
        fi
        sleep 1
        ((count++))
    done
    log "Munge daemon started (PID: $MUNGE_PID)"
}

# Generate slurm.conf if using template
generate_config() {
    log "Checking configuration..."

    if [ -f /etc/slurm/slurm.conf ]; then
        log "slurm.conf already exists"
        return
    fi

    if [ -f /etc/slurm/slurm.conf.tmpl ]; then
        log "Generating slurm.conf from template..."
        envsubst < /etc/slurm/slurm.conf.tmpl > /etc/slurm/slurm.conf
    else
        error "No slurm.conf or template found!"
        exit 1
    fi
}

# Wait for database if configured
wait_for_database() {
    if [ -n "$SLURMDBD_HOST" ]; then
        local port=${SLURMDBD_PORT:-6819}
        wait_for_service "$SLURMDBD_HOST" "$port" 120
    fi
}

# Setup JWT key for REST API
setup_jwt() {
    if [ -n "$JWT_KEY" ]; then
        log "Setting up JWT key..."
        echo "$JWT_KEY" | base64 -d > /var/spool/slurmctld/jwt_hs256.key
        chown slurm:slurm /var/spool/slurmctld/jwt_hs256.key
        chmod 0400 /var/spool/slurmctld/jwt_hs256.key
    elif [ -f /secrets/jwt.key ]; then
        log "Copying JWT key from secrets volume..."
        cp /secrets/jwt.key /var/spool/slurmctld/jwt_hs256.key
        chown slurm:slurm /var/spool/slurmctld/jwt_hs256.key
        chmod 0400 /var/spool/slurmctld/jwt_hs256.key
    fi
}

# Register with etcd for HA coordination
register_ha() {
    if [ -n "$ETCD_ENDPOINTS" ]; then
        log "Registering with etcd for HA coordination..."
        # HA coordination logic would go here
        # This would use etcdctl to register this controller
    fi
}

# Graceful shutdown
shutdown() {
    log "Received shutdown signal, stopping slurmctld..."
    if [ -n "$SLURMCTLD_PID" ]; then
        kill -TERM "$SLURMCTLD_PID" 2>/dev/null
        wait "$SLURMCTLD_PID" 2>/dev/null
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
    log "Starting Slunk slurmctld..."
    log "Slurm version: $(slurmctld -V)"
    log "Hostname: $(hostname)"
    log "IP: $(hostname -i)"

    setup_munge
    generate_config
    setup_jwt
    wait_for_database
    register_ha

    # Ensure state directory exists and has correct permissions
    mkdir -p /var/spool/slurmctld/state
    chown -R slurm:slurm /var/spool/slurmctld

    log "Starting slurmctld with arguments: $*"

    # Start slurmctld
    exec "$@" &
    SLURMCTLD_PID=$!

    log "slurmctld started (PID: $SLURMCTLD_PID)"

    # Wait for slurmctld to exit
    wait $SLURMCTLD_PID
}

main "$@"
