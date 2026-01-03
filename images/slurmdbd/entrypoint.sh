#!/bin/bash
set -e

# Slunk slurmdbd entrypoint script
# Handles database connection, configuration, and graceful startup

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [slurmdbd] $*"
}

error() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [slurmdbd] ERROR: $*" >&2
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

# Generate slurmdbd.conf if using template
generate_config() {
    log "Checking configuration..."

    if [ -f /etc/slurm/slurmdbd.conf ]; then
        log "slurmdbd.conf already exists"
        # Ensure correct permissions
        chmod 600 /etc/slurm/slurmdbd.conf
        chown slurm:slurm /etc/slurm/slurmdbd.conf
        return
    fi

    if [ -f /etc/slurm/slurmdbd.conf.tmpl ]; then
        log "Generating slurmdbd.conf from template..."
        envsubst < /etc/slurm/slurmdbd.conf.tmpl > /etc/slurm/slurmdbd.conf
        chmod 600 /etc/slurm/slurmdbd.conf
        chown slurm:slurm /etc/slurm/slurmdbd.conf
    else
        # Generate default config
        log "Generating default slurmdbd.conf..."
        cat > /etc/slurm/slurmdbd.conf << EOF
# slurmdbd.conf - Auto-generated
AuthType=auth/munge
AuthInfo=/run/munge/munge.socket.2

DbdHost=$(hostname)
DbdPort=6819

SlurmUser=slurm

StorageType=accounting_storage/mysql
StorageHost=${DB_HOST:-localhost}
StoragePort=${DB_PORT:-3306}
StorageUser=${DB_USER:-slurm}
StoragePass=${DB_PASSWORD:-slurm}
StorageLoc=${DB_NAME:-slurm_acct_db}

LogFile=/var/log/slurmdbd/slurmdbd.log
PidFile=/var/run/slurmdbd/slurmdbd.pid

DebugLevel=${DEBUG_LEVEL:-info}

# Archive settings
ArchiveEvents=yes
ArchiveJobs=yes
ArchiveResvs=yes
ArchiveSteps=no
ArchiveSuspend=no
ArchiveTXN=no
ArchiveUsage=no

# Purge settings (days)
PurgeEventAfter=12months
PurgeJobAfter=12months
PurgeResvAfter=2months
PurgeStepAfter=2months
PurgeSuspendAfter=1month
PurgeTXNAfter=12months
PurgeUsageAfter=12months
EOF
        chmod 600 /etc/slurm/slurmdbd.conf
        chown slurm:slurm /etc/slurm/slurmdbd.conf
    fi
}

# Wait for database to be ready
wait_for_database() {
    local host=${DB_HOST:-localhost}
    local port=${DB_PORT:-3306}
    local user=${DB_USER:-slurm}
    local pass=${DB_PASSWORD:-slurm}
    local db=${DB_NAME:-slurm_acct_db}

    log "Waiting for database at ${host}:${port}..."
    wait_for_service "$host" "$port" 120

    # Try to connect to database
    local count=0
    local max_retries=30

    while ! mysql -h "$host" -P "$port" -u "$user" -p"$pass" -e "SELECT 1" &>/dev/null; do
        if [ $count -ge $max_retries ]; then
            error "Could not connect to database after $max_retries attempts"
            exit 1
        fi
        log "Waiting for database to accept connections... ($count/$max_retries)"
        sleep 5
        ((count++))
    done

    log "Database connection successful"

    # Create database if it doesn't exist
    log "Ensuring database exists..."
    mysql -h "$host" -P "$port" -u "$user" -p"$pass" -e "CREATE DATABASE IF NOT EXISTS \`${db}\`" || {
        log "Note: Could not create database (may already exist or insufficient permissions)"
    }
}

# Initialize accounting database
initialize_accounting() {
    log "Initializing accounting database..."

    # Wait for slurmdbd to start accepting connections
    sleep 5

    # Add cluster if not exists
    if [ -n "$CLUSTER_NAME" ]; then
        log "Adding cluster: $CLUSTER_NAME"
        sacctmgr -i add cluster "$CLUSTER_NAME" 2>/dev/null || \
            log "Cluster $CLUSTER_NAME may already exist"
    fi

    # Add root account if not exists
    sacctmgr -i add account root Description="Root account" Organization="root" 2>/dev/null || \
        log "Root account may already exist"
}

# Graceful shutdown
shutdown() {
    log "Received shutdown signal, stopping slurmdbd..."
    if [ -n "$SLURMDBD_PID" ]; then
        kill -TERM "$SLURMDBD_PID" 2>/dev/null
        wait "$SLURMDBD_PID" 2>/dev/null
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
    log "Starting Slunk slurmdbd..."
    log "Slurm version: $(slurmdbd -V)"
    log "Hostname: $(hostname)"

    setup_munge
    generate_config
    wait_for_database

    # Ensure directories exist
    mkdir -p /var/spool/slurmdbd /var/log/slurmdbd /var/run/slurmdbd
    chown -R slurm:slurm /var/spool/slurmdbd /var/log/slurmdbd /var/run/slurmdbd

    log "Starting slurmdbd with arguments: $*"

    # Start slurmdbd
    "$@" &
    SLURMDBD_PID=$!

    log "slurmdbd started (PID: $SLURMDBD_PID)"

    # Initialize accounting in background
    (sleep 10 && initialize_accounting) &

    # Wait for slurmdbd to exit
    wait $SLURMDBD_PID
}

main "$@"
