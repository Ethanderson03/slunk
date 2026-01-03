#!/bin/bash
set -e

# Slunk munge entrypoint script

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [munge] $*"
}

error() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [munge] ERROR: $*" >&2
}

# Setup munge key
setup_munge_key() {
    log "Setting up munge key..."

    if [ -f /etc/munge/munge.key ]; then
        log "Munge key already exists"
    elif [ -n "$MUNGE_KEY" ]; then
        log "Creating munge key from MUNGE_KEY environment variable"
        echo "$MUNGE_KEY" | base64 -d > /etc/munge/munge.key
    elif [ -f /secrets/munge.key ]; then
        log "Copying munge key from /secrets/munge.key"
        cp /secrets/munge.key /etc/munge/munge.key
    elif [ "$GENERATE_KEY" = "true" ]; then
        log "Generating new munge key..."
        dd if=/dev/urandom bs=1 count=1024 > /etc/munge/munge.key 2>/dev/null
        log "WARNING: Generated ephemeral munge key - this should only be used for testing!"
    else
        error "No munge key found!"
        error "Set MUNGE_KEY env, mount /secrets/munge.key, or set GENERATE_KEY=true"
        exit 1
    fi

    chown munge:munge /etc/munge/munge.key
    chmod 0400 /etc/munge/munge.key
}

# Validate munge key
validate_key() {
    log "Validating munge key..."

    local key_size=$(stat -c%s /etc/munge/munge.key)
    if [ "$key_size" -lt 32 ]; then
        error "Munge key is too small (${key_size} bytes). Minimum 32 bytes required."
        exit 1
    fi

    log "Munge key validation passed (${key_size} bytes)"
}

# Graceful shutdown
shutdown() {
    log "Received shutdown signal..."
    if [ -n "$MUNGE_PID" ]; then
        kill -TERM "$MUNGE_PID" 2>/dev/null
        wait "$MUNGE_PID" 2>/dev/null
    fi
    log "Shutdown complete"
    exit 0
}

trap shutdown SIGTERM SIGINT SIGQUIT

# Main
main() {
    log "Starting Slunk munge daemon..."
    log "Munge version: $(munged --version 2>&1 | head -1)"

    setup_munge_key
    validate_key

    # Ensure correct ownership of directories
    chown -R munge:munge /run/munge /var/log/munge /var/lib/munge

    log "Starting munged with arguments: $*"

    # Start munged
    exec "$@" &
    MUNGE_PID=$!

    log "munged started (PID: $MUNGE_PID)"

    wait $MUNGE_PID
}

main "$@"
