#!/usr/bin/env bash
set -euo pipefail

# ============ Arguments ============
if [[ $# -lt 1 ]]; then
  echo "Usage: $0 <backup_dir>"
  exit 1
fi

BACKUP_DIR="$1"
BACKUP_NAME="nextcloud_aio"

NEXTCLOUD_CONTAINER="nextcloud-aio-nextcloud"
DB_CONTAINER="nextcloud-aio-database"

BACKUP_SCRIPT="./backup.sh"

VOL_MASTER="/var/lib/docker/volumes/nextcloud_aio_mastercontainer"
VOL_NEXTCLOUD="/var/lib/docker/volumes/nextcloud_aio_nextcloud"
VOL_DBDUMP="/var/lib/docker/volumes/nextcloud_aio_database_dump"

# Optional: user data volume
# VOL_USERDATA="/var/lib/docker/volumes/nextcloud_aio_nextcloud_data/_data"

log() { echo "[$(date +'%F %T')] $*"; }

# ============ Pre-flight checks ============
[[ -d "$BACKUP_DIR" ]] || { echo "ERROR: backup dir does not exist: $BACKUP_DIR"; exit 1; }
[[ -x "$BACKUP_SCRIPT" ]] || { echo "ERROR: backup helper not executable: $BACKUP_SCRIPT"; exit 1; }

for p in "$VOL_MASTER" "$VOL_NEXTCLOUD" "$VOL_DBDUMP"; do
  [[ -d "$p" ]] || { echo "ERROR: missing volume path: $p"; exit 1; }
done

# ============ 1. Enable maintenance mode ============
log "Enabling maintenance mode..."
docker exec -u www-data "$NEXTCLOUD_CONTAINER" php occ maintenance:mode --on

# ============ 2. Stop database (triggers dump) ============
log "Stopping database container (this triggers the DB dump)..."
docker stop -t 60 "$DB_CONTAINER"

# ============ 3. Delegate backup to helper ============
log "Backing up mastercontainer volume..."
"$BACKUP_SCRIPT" "$VOL_MASTER"    "$BACKUP_DIR" "${BACKUP_NAME}_mastercontainer"

log "Backing up nextcloud volume..."
"$BACKUP_SCRIPT" "$VOL_NEXTCLOUD" "$BACKUP_DIR" "${BACKUP_NAME}_nextcloud"

log "Backing up database dump volume..."
"$BACKUP_SCRIPT" "$VOL_DBDUMP"    "$BACKUP_DIR" "${BACKUP_NAME}_database_dump"

# Optional: user data volume
# log "Backing up user data volume..."
# "$BACKUP_SCRIPT" "$VOL_USERDATA" "$BACKUP_DIR" "${BACKUP_NAME}-userdata"

# ============ 4. Restart database & disable maintenance ============
log "Starting database container..."
docker start "$DB_CONTAINER"

log "Waiting for database to be ready..."
sleep 15

log "Disabling maintenance mode..."
docker exec -u www-data "$NEXTCLOUD_CONTAINER" php occ maintenance:mode --off

log "Done. Backups written to: ${BACKUP_DIR}"
