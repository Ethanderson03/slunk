#!/bin/bash
#
# Slunk Job Epilog Script
# Executed on compute nodes after each job completes
#
# Environment variables available:
#   SLURM_JOB_ID, SLURM_JOB_USER, SLURM_JOB_UID, SLURM_JOB_GID
#   SLURM_JOB_EXIT_CODE, SLURM_JOB_STATE
#

set -e

LOG_FILE="/var/log/slurm/epilog.log"

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [epilog] [job:${SLURM_JOB_ID}] $*" >> "$LOG_FILE"
}

warn() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [epilog] [job:${SLURM_JOB_ID}] WARN: $*" >> "$LOG_FILE"
}

log "Starting epilog for job ${SLURM_JOB_ID} (exit code: ${SLURM_JOB_EXIT_CODE:-unknown})"

#
# GPU CLEANUP
#
cleanup_gpus() {
    if ! command -v nvidia-smi &> /dev/null; then
        return
    fi

    log "Cleaning up GPUs..."

    # Check for stuck processes
    GPU_PROCS=$(nvidia-smi --query-compute-apps=pid --format=csv,noheader 2>/dev/null || echo "")
    if [ -n "$GPU_PROCS" ]; then
        warn "Found GPU processes still running: $GPU_PROCS"

        # Try to kill orphaned processes
        for pid in $GPU_PROCS; do
            if [ -n "$pid" ]; then
                log "Attempting to kill GPU process $pid"
                kill -9 "$pid" 2>/dev/null || true
            fi
        done

        # Wait a bit for cleanup
        sleep 2

        # Check again
        GPU_PROCS=$(nvidia-smi --query-compute-apps=pid --format=csv,noheader 2>/dev/null || echo "")
        if [ -n "$GPU_PROCS" ]; then
            warn "GPU processes still running after cleanup attempt: $GPU_PROCS"
        fi
    fi

    # Reset GPU application clocks
    nvidia-smi -rac 2>/dev/null || true

    # Clear ECC errors
    nvidia-smi --gpu-reset 2>/dev/null || true

    # Log final GPU state
    log "GPU state after cleanup:"
    nvidia-smi --query-gpu=index,temperature.gpu,memory.used,ecc.errors.corrected.volatile.total \
        --format=csv,noheader >> "$LOG_FILE" 2>&1 || true

    # Check for GPU errors
    GPU_ERRORS=$(nvidia-smi --query-gpu=ecc.errors.uncorrected.volatile.total --format=csv,noheader 2>/dev/null || echo "0")
    for err in $GPU_ERRORS; do
        if [ "$err" != "0" ] && [ "$err" != "N/A" ] && [ -n "$err" ]; then
            warn "Uncorrected ECC errors detected on GPU"
        fi
    done
}

#
# CLEANUP JOB DIRECTORIES
#
cleanup_directories() {
    # Cleanup job scratch directory
    JOB_SCRATCH="/scratch/jobs/${SLURM_JOB_ID}"
    if [ -d "$JOB_SCRATCH" ]; then
        log "Cleaning up job scratch directory: ${JOB_SCRATCH}"
        rm -rf "$JOB_SCRATCH" 2>/dev/null || warn "Failed to remove ${JOB_SCRATCH}"
    fi

    # Cleanup job tmp directory
    JOB_TMP="/tmp/slurm-${SLURM_JOB_ID}"
    if [ -d "$JOB_TMP" ]; then
        log "Cleaning up job tmp directory: ${JOB_TMP}"
        rm -rf "$JOB_TMP" 2>/dev/null || warn "Failed to remove ${JOB_TMP}"
    fi

    # Cleanup any other job artifacts in /tmp
    find /tmp -maxdepth 1 -name "*${SLURM_JOB_ID}*" -type f -delete 2>/dev/null || true
    find /tmp -maxdepth 1 -name "*${SLURM_JOB_ID}*" -type d -exec rm -rf {} + 2>/dev/null || true
}

#
# CLEANUP SHARED MEMORY
#
cleanup_shm() {
    # Remove job's shared memory segments
    if [ -d /dev/shm ]; then
        find /dev/shm -user "${SLURM_JOB_UID}" -delete 2>/dev/null || true
    fi

    # Remove IPC resources owned by job user
    # This includes semaphores, message queues, shared memory
    if command -v ipcs &> /dev/null && command -v ipcrm &> /dev/null; then
        # Shared memory
        ipcs -m 2>/dev/null | awk -v uid="${SLURM_JOB_UID}" '$3 == uid {print $2}' | while read shmid; do
            ipcrm -m "$shmid" 2>/dev/null || true
        done

        # Semaphores
        ipcs -s 2>/dev/null | awk -v uid="${SLURM_JOB_UID}" '$3 == uid {print $2}' | while read semid; do
            ipcrm -s "$semid" 2>/dev/null || true
        done
    fi
}

#
# CLEANUP PROCESSES
#
cleanup_processes() {
    # Kill any remaining processes owned by job user (should be done by Slurm, but just in case)
    # Only do this if ProctrackType is not cgroup (cgroup handles this automatically)
    if [ "${SLUNK_CLEANUP_PROCESSES:-false}" = "true" ]; then
        log "Checking for orphaned processes..."
        ORPHANS=$(ps -u "${SLURM_JOB_UID}" -o pid= 2>/dev/null || echo "")
        if [ -n "$ORPHANS" ]; then
            warn "Found orphaned processes: $ORPHANS"
            for pid in $ORPHANS; do
                kill -9 "$pid" 2>/dev/null || true
            done
        fi
    fi
}

#
# CLEANUP NETWORK
#
cleanup_network() {
    # Drop any cached connections
    if command -v conntrack &> /dev/null; then
        conntrack -D -u "${SLURM_JOB_UID}" 2>/dev/null || true
    fi
}

#
# RESET INFINIBAND
#
cleanup_infiniband() {
    if [ ! -d /sys/class/infiniband ]; then
        return
    fi

    # Log IB state
    log "InfiniBand state after job:"
    for dev in /sys/class/infiniband/*; do
        if [ -d "$dev" ]; then
            devname=$(basename "$dev")
            state=$(cat "${dev}/ports/1/state" 2>/dev/null || echo "unknown")
            log "IB device ${devname}: ${state}"
        fi
    done
}

#
# NODE HEALTH CHECK
#
check_node_health() {
    if [ -x /etc/slurm/health-check.sh ]; then
        if ! /etc/slurm/health-check.sh quick; then
            warn "Node health check failed after job - marking node for investigation"
            # Could trigger node drain here if needed
            # scontrol update nodename=$(hostname) state=drain reason="Health check failed after job ${SLURM_JOB_ID}"
        fi
    fi
}

#
# LOG JOB SUMMARY
#
log_summary() {
    log "Job summary:"
    log "  Job ID: ${SLURM_JOB_ID}"
    log "  User: ${SLURM_JOB_USER} (${SLURM_JOB_UID})"
    log "  Exit Code: ${SLURM_JOB_EXIT_CODE:-unknown}"
    log "  State: ${SLURM_JOB_STATE:-unknown}"
}

#
# MAIN
#
main() {
    cleanup_gpus
    cleanup_directories
    cleanup_shm
    cleanup_processes
    cleanup_network
    cleanup_infiniband
    check_node_health
    log_summary

    log "Epilog completed successfully"
}

main "$@"
