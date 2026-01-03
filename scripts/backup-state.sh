#!/bin/bash
#
# Slunk State Backup Script
# Backs up Slurm state for disaster recovery
#
# Usage: backup-state.sh [--output DIR] [--s3 BUCKET]
#

set -e

OUTPUT_DIR="/var/backup/slurm"
S3_BUCKET=""
BACKUP_NAME="slunk-backup-$(date +%Y%m%d-%H%M%S)"
RETENTION_DAYS=30

while [[ $# -gt 0 ]]; do
    case $1 in
        --output)
            OUTPUT_DIR="$2"
            shift 2
            ;;
        --s3)
            S3_BUCKET="$2"
            shift 2
            ;;
        --name)
            BACKUP_NAME="$2"
            shift 2
            ;;
        --retention)
            RETENTION_DAYS="$2"
            shift 2
            ;;
        *)
            echo "Unknown option: $1" >&2
            exit 1
            ;;
    esac
done

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [backup] $*"
}

error() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [backup] ERROR: $*" >&2
    exit 1
}

#
# BACKUP SLURMCTLD STATE
#

backup_slurmctld() {
    log "Backing up slurmctld state..."

    SLURMCTLD_STATE="/var/spool/slurmctld/state"
    if [ ! -d "$SLURMCTLD_STATE" ]; then
        log "WARNING: slurmctld state directory not found"
        return
    fi

    # Create backup directory
    mkdir -p "${BACKUP_DIR}/slurmctld"

    # Backup state files
    cp -a "$SLURMCTLD_STATE"/* "${BACKUP_DIR}/slurmctld/" 2>/dev/null || true

    # Backup slurm.conf
    if [ -f /etc/slurm/slurm.conf ]; then
        cp /etc/slurm/slurm.conf "${BACKUP_DIR}/slurmctld/"
    fi

    # Backup gres.conf
    if [ -f /etc/slurm/gres.conf ]; then
        cp /etc/slurm/gres.conf "${BACKUP_DIR}/slurmctld/"
    fi

    # Backup topology.conf
    if [ -f /etc/slurm/topology.conf ]; then
        cp /etc/slurm/topology.conf "${BACKUP_DIR}/slurmctld/"
    fi

    log "slurmctld state backed up"
}

#
# BACKUP SLURMDBD STATE
#

backup_slurmdbd() {
    log "Backing up slurmdbd state..."

    # Backup slurmdbd.conf
    mkdir -p "${BACKUP_DIR}/slurmdbd"

    if [ -f /etc/slurm/slurmdbd.conf ]; then
        cp /etc/slurm/slurmdbd.conf "${BACKUP_DIR}/slurmdbd/"
    fi

    # Dump accounting database if accessible
    if command -v sacctmgr &> /dev/null; then
        log "Dumping accounting data..."

        # Export associations
        sacctmgr dump cluster > "${BACKUP_DIR}/slurmdbd/associations.txt" 2>/dev/null || true

        # Export users
        sacctmgr show user -P > "${BACKUP_DIR}/slurmdbd/users.txt" 2>/dev/null || true

        # Export accounts
        sacctmgr show account -P > "${BACKUP_DIR}/slurmdbd/accounts.txt" 2>/dev/null || true

        # Export QOS
        sacctmgr show qos -P > "${BACKUP_DIR}/slurmdbd/qos.txt" 2>/dev/null || true

        # Export reservations
        scontrol show reservation -a > "${BACKUP_DIR}/slurmdbd/reservations.txt" 2>/dev/null || true
    fi

    log "slurmdbd state backed up"
}

#
# BACKUP DATABASE
#

backup_database() {
    log "Backing up database..."

    mkdir -p "${BACKUP_DIR}/database"

    DB_HOST="${DB_HOST:-mariadb}"
    DB_PORT="${DB_PORT:-3306}"
    DB_USER="${DB_USER:-slurm}"
    DB_NAME="${DB_NAME:-slurm_acct_db}"

    if [ -z "$DB_PASSWORD" ]; then
        log "WARNING: DB_PASSWORD not set, skipping database backup"
        return
    fi

    if ! command -v mysqldump &> /dev/null; then
        log "WARNING: mysqldump not found, skipping database backup"
        return
    fi

    # Full database dump
    mysqldump -h "$DB_HOST" -P "$DB_PORT" -u "$DB_USER" -p"$DB_PASSWORD" \
        --single-transaction --routines --triggers \
        "$DB_NAME" > "${BACKUP_DIR}/database/${DB_NAME}.sql" 2>/dev/null

    if [ $? -eq 0 ]; then
        gzip "${BACKUP_DIR}/database/${DB_NAME}.sql"
        log "Database backed up and compressed"
    else
        log "WARNING: Database backup failed"
    fi
}

#
# BACKUP MUNGE KEYS
#

backup_munge() {
    log "Backing up munge keys..."

    mkdir -p "${BACKUP_DIR}/munge"

    if [ -f /etc/munge/munge.key ]; then
        cp /etc/munge/munge.key "${BACKUP_DIR}/munge/"
        chmod 600 "${BACKUP_DIR}/munge/munge.key"
        log "Munge key backed up"
    else
        log "WARNING: Munge key not found"
    fi
}

#
# BACKUP JWT KEYS
#

backup_jwt() {
    log "Backing up JWT keys..."

    mkdir -p "${BACKUP_DIR}/jwt"

    if [ -f /var/spool/slurmctld/jwt_hs256.key ]; then
        cp /var/spool/slurmctld/jwt_hs256.key "${BACKUP_DIR}/jwt/"
        chmod 600 "${BACKUP_DIR}/jwt/jwt_hs256.key"
        log "JWT key backed up"
    fi
}

#
# CREATE ARCHIVE
#

create_archive() {
    log "Creating backup archive..."

    cd "$OUTPUT_DIR"

    tar -czf "${BACKUP_NAME}.tar.gz" "${BACKUP_NAME}/"

    # Calculate checksum
    sha256sum "${BACKUP_NAME}.tar.gz" > "${BACKUP_NAME}.tar.gz.sha256"

    log "Backup archive created: ${OUTPUT_DIR}/${BACKUP_NAME}.tar.gz"
    log "Archive size: $(du -h "${BACKUP_NAME}.tar.gz" | cut -f1)"
}

#
# UPLOAD TO S3
#

upload_to_s3() {
    if [ -z "$S3_BUCKET" ]; then
        return
    fi

    log "Uploading to S3: ${S3_BUCKET}..."

    if ! command -v aws &> /dev/null; then
        log "WARNING: aws CLI not found, skipping S3 upload"
        return
    fi

    aws s3 cp "${OUTPUT_DIR}/${BACKUP_NAME}.tar.gz" "s3://${S3_BUCKET}/backups/${BACKUP_NAME}.tar.gz"
    aws s3 cp "${OUTPUT_DIR}/${BACKUP_NAME}.tar.gz.sha256" "s3://${S3_BUCKET}/backups/${BACKUP_NAME}.tar.gz.sha256"

    log "Backup uploaded to S3"
}

#
# CLEANUP OLD BACKUPS
#

cleanup_old_backups() {
    log "Cleaning up backups older than ${RETENTION_DAYS} days..."

    # Local cleanup
    find "$OUTPUT_DIR" -name "slunk-backup-*.tar.gz" -mtime "+${RETENTION_DAYS}" -delete 2>/dev/null || true
    find "$OUTPUT_DIR" -name "slunk-backup-*.tar.gz.sha256" -mtime "+${RETENTION_DAYS}" -delete 2>/dev/null || true

    # Clean up uncompressed backup directories
    find "$OUTPUT_DIR" -maxdepth 1 -type d -name "slunk-backup-*" -mtime "+1" -exec rm -rf {} \; 2>/dev/null || true

    # S3 cleanup (if configured)
    if [ -n "$S3_BUCKET" ] && command -v aws &> /dev/null; then
        CUTOFF_DATE=$(date -d "${RETENTION_DAYS} days ago" +%Y-%m-%d)
        aws s3 ls "s3://${S3_BUCKET}/backups/" 2>/dev/null | while read -r line; do
            FILE_DATE=$(echo "$line" | awk '{print $1}')
            FILE_NAME=$(echo "$line" | awk '{print $4}')
            if [[ "$FILE_DATE" < "$CUTOFF_DATE" ]]; then
                aws s3 rm "s3://${S3_BUCKET}/backups/${FILE_NAME}" 2>/dev/null || true
            fi
        done
    fi

    log "Cleanup complete"
}

#
# MAIN
#

main() {
    log "Starting Slunk backup: ${BACKUP_NAME}"

    # Create backup directory
    BACKUP_DIR="${OUTPUT_DIR}/${BACKUP_NAME}"
    mkdir -p "$BACKUP_DIR"

    # Run backups
    backup_slurmctld
    backup_slurmdbd
    backup_database
    backup_munge
    backup_jwt

    # Create metadata
    cat > "${BACKUP_DIR}/metadata.json" << EOF
{
    "name": "${BACKUP_NAME}",
    "timestamp": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
    "hostname": "$(hostname)",
    "slurm_version": "$(slurmctld -V 2>/dev/null | head -1 || echo 'unknown')",
    "cluster_name": "${CLUSTER_NAME:-unknown}"
}
EOF

    # Archive and optionally upload
    create_archive
    upload_to_s3

    # Cleanup
    rm -rf "$BACKUP_DIR"
    cleanup_old_backups

    log "Backup complete: ${BACKUP_NAME}"
}

main "$@"
