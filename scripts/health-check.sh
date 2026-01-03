#!/bin/bash
#
# Slunk Node Health Check Script
# Verifies node health for Slurm scheduling
#
# Exit codes:
#   0 = healthy
#   1 = unhealthy (node should be drained)
#
# Usage: health-check.sh [quick|full]
#

set -e

MODE="${1:-full}"
HOSTNAME=$(hostname)
LOG_FILE="/var/log/slurm/health-check.log"
FAILURES=0

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [health-check] [${HOSTNAME}] $*" | tee -a "$LOG_FILE"
}

error() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [health-check] [${HOSTNAME}] ERROR: $*" | tee -a "$LOG_FILE"
    ((FAILURES++))
}

warn() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [health-check] [${HOSTNAME}] WARN: $*" | tee -a "$LOG_FILE"
}

#
# GPU HEALTH CHECK
#
check_gpus() {
    log "Checking GPU health..."

    if ! command -v nvidia-smi &> /dev/null; then
        warn "nvidia-smi not found, skipping GPU checks"
        return
    fi

    # Check driver is loaded
    if ! nvidia-smi &> /dev/null; then
        error "NVIDIA driver not responding"
        return
    fi

    # Get GPU count
    EXPECTED_GPUS="${EXPECTED_GPU_COUNT:-8}"
    ACTUAL_GPUS=$(nvidia-smi -L 2>/dev/null | wc -l)

    if [ "$ACTUAL_GPUS" -lt "$EXPECTED_GPUS" ]; then
        error "Expected ${EXPECTED_GPUS} GPUs, found ${ACTUAL_GPUS}"
    fi

    # Check each GPU
    while IFS=, read -r index name temp mem_used mem_total util retired_pages; do
        # Check temperature (threshold: 85°C)
        temp_num=$(echo "$temp" | tr -dc '0-9')
        if [ -n "$temp_num" ] && [ "$temp_num" -gt 85 ]; then
            error "GPU ${index} temperature too high: ${temp}°C"
        fi

        # Check for retired pages (indicates hardware issues)
        retired_num=$(echo "$retired_pages" | tr -dc '0-9')
        if [ -n "$retired_num" ] && [ "$retired_num" -gt 0 ]; then
            warn "GPU ${index} has ${retired_pages} retired pages"
        fi

        # Check memory is accessible
        if echo "$mem_used" | grep -qi "error\|n/a"; then
            error "GPU ${index} memory not accessible"
        fi

        log "GPU ${index}: temp=${temp}, mem=${mem_used}/${mem_total}, util=${util}"
    done < <(nvidia-smi --query-gpu=index,name,temperature.gpu,memory.used,memory.total,utilization.gpu,retired_pages.pending \
        --format=csv,noheader,nounits 2>/dev/null)

    # Check for ECC errors
    ECC_ERRORS=$(nvidia-smi --query-gpu=ecc.errors.uncorrected.volatile.total --format=csv,noheader 2>/dev/null || echo "")
    for i in $ECC_ERRORS; do
        if [ "$i" != "0" ] && [ "$i" != "N/A" ] && [ -n "$i" ]; then
            error "Uncorrected ECC errors detected"
            break
        fi
    done

    # Check XID errors in dmesg (last 5 minutes)
    if dmesg -T 2>/dev/null | tail -1000 | grep -i "NVRM: Xid" | grep -q "$(date -d '5 minutes ago' '+%b %e %H')"; then
        warn "Recent GPU XID errors found in dmesg"
    fi

    # Check NVLink health (for H100/B200)
    if nvidia-smi nvlink -s &> /dev/null; then
        NVLINK_ERRORS=$(nvidia-smi nvlink -e 2>/dev/null | grep -c "Error" || echo "0")
        if [ "$NVLINK_ERRORS" -gt 0 ]; then
            warn "NVLink errors detected"
        fi
    fi
}

#
# INFINIBAND HEALTH CHECK
#
check_infiniband() {
    log "Checking InfiniBand health..."

    if [ ! -d /sys/class/infiniband ]; then
        log "No InfiniBand devices found"
        return
    fi

    for dev in /sys/class/infiniband/*; do
        if [ -d "$dev" ]; then
            devname=$(basename "$dev")

            # Check port state
            state=$(cat "${dev}/ports/1/state" 2>/dev/null || echo "unknown")
            if [ "$state" != "4: ACTIVE" ]; then
                error "IB device ${devname} port 1 not active: ${state}"
            fi

            # Check link layer
            link_layer=$(cat "${dev}/ports/1/link_layer" 2>/dev/null || echo "unknown")

            # Check rate
            rate=$(cat "${dev}/ports/1/rate" 2>/dev/null || echo "unknown")

            log "IB ${devname}: state=${state}, link=${link_layer}, rate=${rate}"

            # Run ibstat if available
            if command -v ibstat &> /dev/null; then
                PORT_STATE=$(ibstat "$devname" 1 2>/dev/null | grep "State:" | awk '{print $2}')
                if [ "$PORT_STATE" != "Active" ]; then
                    error "ibstat reports ${devname} port not active"
                fi
            fi
        fi
    done

    # Check for IB errors in counters
    if command -v perfquery &> /dev/null; then
        # Get first IB device
        IB_DEV=$(ls /sys/class/infiniband/ 2>/dev/null | head -1)
        if [ -n "$IB_DEV" ]; then
            ERRORS=$(perfquery -x 2>/dev/null | grep -E "SymbolError|LinkRecover|LinkDown|RcvErr|RcvRemPhysErr|XmtDiscard" | grep -v ": 0" || echo "")
            if [ -n "$ERRORS" ]; then
                warn "IB errors detected: ${ERRORS}"
            fi
        fi
    fi
}

#
# FILESYSTEM HEALTH CHECK
#
check_filesystems() {
    log "Checking filesystem health..."

    # Check critical mount points
    MOUNT_POINTS="${REQUIRED_MOUNTS:-/home /scratch}"

    for mp in $MOUNT_POINTS; do
        if [ ! -d "$mp" ]; then
            warn "Mount point ${mp} does not exist"
            continue
        fi

        if ! mountpoint -q "$mp" 2>/dev/null; then
            error "Filesystem ${mp} not mounted"
            continue
        fi

        # Check if writable
        TEST_FILE="${mp}/.slunk_health_check_$$"
        if ! timeout 10 touch "$TEST_FILE" 2>/dev/null; then
            error "Filesystem ${mp} not writable or slow"
        else
            rm -f "$TEST_FILE" 2>/dev/null
            log "Filesystem ${mp}: OK"
        fi
    done

    # Check for full filesystems
    df -h 2>/dev/null | awk 'NR>1 {gsub(/%/,"",$5); if($5+0 > 90) print $6": "$5"% full"}' | while read line; do
        warn "Filesystem nearly full: $line"
    done
}

#
# MEMORY HEALTH CHECK
#
check_memory() {
    log "Checking memory health..."

    # Check total memory
    EXPECTED_MEMORY="${EXPECTED_MEMORY_GB:-512}"
    ACTUAL_MEMORY=$(free -g | awk '/^Mem:/{print $2}')

    if [ "$ACTUAL_MEMORY" -lt "$((EXPECTED_MEMORY - 10))" ]; then
        error "Expected ~${EXPECTED_MEMORY}GB memory, found ${ACTUAL_MEMORY}GB"
    fi

    # Check for memory errors in dmesg
    if dmesg 2>/dev/null | grep -qi "memory error\|hardware error\|mce:"; then
        warn "Memory errors found in dmesg"
    fi

    # Check huge pages if configured
    HUGE_TOTAL=$(grep HugePages_Total /proc/meminfo 2>/dev/null | awk '{print $2}')
    HUGE_FREE=$(grep HugePages_Free /proc/meminfo 2>/dev/null | awk '{print $2}')
    if [ "${HUGE_TOTAL:-0}" -gt 0 ]; then
        log "Huge pages: ${HUGE_FREE}/${HUGE_TOTAL} free"
    fi

    log "Memory: ${ACTUAL_MEMORY}GB total"
}

#
# CPU HEALTH CHECK
#
check_cpus() {
    log "Checking CPU health..."

    EXPECTED_CPUS="${EXPECTED_CPU_COUNT:-128}"
    ACTUAL_CPUS=$(nproc)

    if [ "$ACTUAL_CPUS" -lt "$EXPECTED_CPUS" ]; then
        error "Expected ${EXPECTED_CPUS} CPUs, found ${ACTUAL_CPUS}"
    fi

    # Check for offline CPUs
    OFFLINE_CPUS=$(cat /sys/devices/system/cpu/offline 2>/dev/null)
    if [ -n "$OFFLINE_CPUS" ] && [ "$OFFLINE_CPUS" != "" ]; then
        warn "Offline CPUs detected: ${OFFLINE_CPUS}"
    fi

    # Check CPU frequency (optional)
    if [ -f /sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq ]; then
        CUR_FREQ=$(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq 2>/dev/null)
        MAX_FREQ=$(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_max_freq 2>/dev/null)
        log "CPU frequency: ${CUR_FREQ}/${MAX_FREQ} kHz"
    fi

    log "CPUs: ${ACTUAL_CPUS} online"
}

#
# NETWORK HEALTH CHECK
#
check_network() {
    log "Checking network health..."

    # Check if we can reach the controller
    if [ -n "$SLURMCTLD_HOST" ]; then
        if ! ping -c 1 -W 5 "$SLURMCTLD_HOST" &> /dev/null; then
            error "Cannot reach Slurm controller at ${SLURMCTLD_HOST}"
        fi
    fi

    # Check critical network interfaces
    for iface in ${CRITICAL_INTERFACES:-eth0}; do
        if [ -d "/sys/class/net/${iface}" ]; then
            STATE=$(cat "/sys/class/net/${iface}/operstate" 2>/dev/null || echo "unknown")
            if [ "$STATE" != "up" ]; then
                error "Network interface ${iface} not up: ${STATE}"
            fi
        fi
    done
}

#
# MUNGE HEALTH CHECK
#
check_munge() {
    log "Checking munge authentication..."

    if ! command -v munge &> /dev/null; then
        error "munge command not found"
        return
    fi

    if ! munge -n 2>/dev/null | unmunge 2>/dev/null; then
        error "Munge authentication test failed"
    else
        log "Munge: OK"
    fi
}

#
# MAIN
#
main() {
    log "Starting health check (mode: ${MODE})"

    # Always run these checks
    check_munge

    if [ "$MODE" = "full" ]; then
        check_gpus
        check_infiniband
        check_filesystems
        check_memory
        check_cpus
        check_network
    elif [ "$MODE" = "quick" ]; then
        check_gpus
        check_memory
    fi

    if [ "$FAILURES" -gt 0 ]; then
        log "Health check FAILED with ${FAILURES} error(s)"
        exit 1
    else
        log "Health check PASSED"
        exit 0
    fi
}

main "$@"
