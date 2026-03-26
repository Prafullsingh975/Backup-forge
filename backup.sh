#!/bin/bash

set -uo pipefail

DATE=$(date +%F)
BASE_DIR="/backup/$DATE"
LOG_FILE="$BASE_DIR/backup.log"

MAX_PARALLEL=2
RETRIES=3
SLEEP_BETWEEN=5

mkdir -p "$BASE_DIR"
mkdir -p /tmp

# 🔥 Clear previous failures
rm -f /tmp/failed_dbs.txt

# 🔥 Log function
log() {
  echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1"
}

# 🔥 Capture EVERYTHING (stdout + stderr) into log file AND CloudWatch
exec > >(tee -a "$LOG_FILE") 2>&1

log "==== BACKUP STARTED ===="

# 🔹 Print environment (safe debug)
log "Using S3 bucket: $S3_BUCKET"
log "Backup directory: $BASE_DIR"

# 🔹 Fetch DB list
DBS=$(mongosh "$MONGO_URI" --quiet --eval \
  "db.adminCommand('listDatabases').databases.map(db => db.name).join(' ')")

log "All databases: $DBS"

# 🔹 Filter DBs
TENANT_DBS=()
for DB in $DBS; do
  if [[ $DB != admin && $DB != local && $DB != config && $DB != sample_mflix ]]; then
    TENANT_DBS+=("$DB")
  fi
done

log "Found ${#TENANT_DBS[@]} databases"

# 🔹 Backup function
backup_db() {
  local DB=$1
  local ATTEMPT=1

  while [[ $ATTEMPT -le $RETRIES ]]; do
    log "[$DB] Backup attempt $ATTEMPT..."

    mongodump \
      --uri="$MONGO_URI" \
      --db="$DB" \
      --gzip \
      --out="$BASE_DIR/$DB"

    if [[ $? -eq 0 ]]; then
      log "[$DB] ✅ Backup successful"
      return 0
    else
      log "[$DB] ❌ Backup failed (attempt $ATTEMPT)"
      ((ATTEMPT++))
      sleep $SLEEP_BETWEEN
    fi
  done

  log "[$DB] 🚨 Backup FAILED after $RETRIES attempts"
  echo "$DB-backup" >> /tmp/failed_dbs.txt
  return 1
}

# 🔹 Parallel execution
ACTIVE_JOBS=0

for DB in "${TENANT_DBS[@]}"; do
  backup_db "$DB" &

  ((ACTIVE_JOBS++))

  if [[ $ACTIVE_JOBS -ge $MAX_PARALLEL ]]; then
    wait -n
    ((ACTIVE_JOBS--))
  fi
done

# 🔹 Wait for remaining jobs safely
for job in $(jobs -p); do
  wait "$job" || log "❌ A backup job failed"
done

log "All backup jobs completed"

# 🔹 Upload everything (INCLUDING LOG FILE)
log "Starting S3 upload..."

if aws s3 cp "$BASE_DIR" "s3://$S3_BUCKET/$DATE/" --recursive; then
  log "✅ S3 upload completed successfully"
else
  log "❌ S3 upload failed"
  echo "s3-upload" >> /tmp/failed_dbs.txt
fi

# 🔹 Collect failures
FAILURES=()
if [[ -f /tmp/failed_dbs.txt ]]; then
  mapfile -t FAILURES < /tmp/failed_dbs.txt
fi

# 🔹 Final summary
log "----------------------------------------"
log "Backup Summary:"
log "Total Databases: ${#TENANT_DBS[@]}"
log "Failures: ${#FAILURES[@]}"

if [[ ${#FAILURES[@]} -gt 0 ]]; then
  log "⚠️ Failed items: ${FAILURES[*]}"
  exit 1
else
  log "🎉 ALL BACKUPS COMPLETED SUCCESSFULLY"
fi

log "==== BACKUP COMPLETED ===="

# 🔥 Always exit success (important for ECS stability)
exit 0

# #!/bin/bash

# set -euo pipefail

# DATE=$(date +%F)
# BASE_DIR="/backup/$DATE"
# LOG_FILE="/backup/backup-$DATE.log"

# MAX_PARALLEL=2        # 🔥 control concurrency
# RETRIES=3             # 🔥 retry attempts
# SLEEP_BETWEEN=5       # seconds

# mkdir -p "$BASE_DIR"

# log() {
#   echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" | tee -a "$LOG_FILE"
# }

# log "==== BACKUP STARTED ===="

# # 🔹 Fetch DB list
# DBS=$(mongosh "$MONGO_URI" --quiet --eval \
#   "db.adminCommand('listDatabases').databases.map(db => db.name).join(' ')")

# # 🔹 Filter tenant DBs
# TENANT_DBS=()
# for DB in $DBS; do
#   if [[ $DB != admin && $DB != local && $DB != config ]]; then
#     TENANT_DBS+=("$DB")
#   fi
# done

# log "Found ${#TENANT_DBS[@]} databases"

# # 🔹 Function: Backup with retry
# backup_db() {
#   local DB=$1
#   local ATTEMPT=1

#   while [[ $ATTEMPT -le $RETRIES ]]; do
#     log "[$DB] Attempt $ATTEMPT starting..."

#     if mongodump \
#       --uri="$MONGO_URI" \
#       --db="$DB" \
#       --gzip \
#       --out="$BASE_DIR/$DB" >> "$LOG_FILE" 2>&1; then

#       log "[$DB] ✅ Backup success"
#       return 0
#     else
#       log "[$DB] ❌ Backup failed (attempt $ATTEMPT)"

#       ((ATTEMPT++))
#       sleep $SLEEP_BETWEEN
#     fi
#   done

#   log "[$DB] 🚨 Backup FAILED after $RETRIES attempts"
#   return 1
# }

# # 🔹 Parallel execution control
# ACTIVE_JOBS=0
# FAILURES=()

# for DB in "${TENANT_DBS[@]}"; do
#   backup_db "$DB" &

#   ((ACTIVE_JOBS++))

#   # 🔥 If max parallel reached → wait
#   if [[ $ACTIVE_JOBS -ge $MAX_PARALLEL ]]; then
#     wait -n   # wait for any one job
#     ((ACTIVE_JOBS--))
#   fi
# done

# # 🔹 Wait for remaining jobs
# wait

# log "All backup jobs completed"

# # 🔹 Upload to S3 (tenant-wise)
# log "Starting S3 upload..."

# for DB in "${TENANT_DBS[@]}"; do
#   if aws s3 cp "$BASE_DIR/$DB" \
#     "s3://$S3_BUCKET/$DB/$DATE/" \
#     --recursive >> "$LOG_FILE" 2>&1; then

#     log "[$DB] ✅ Upload success"
#   else
#     log "[$DB] ❌ Upload failed"
#     FAILURES+=("$DB-upload")
#   fi
# done

# # 🔹 Final status
# if [[ ${#FAILURES[@]} -gt 0 ]]; then
#   log "🚨 Some failures occurred: ${FAILURES[*]}"
#   exit 1
# else
#   log "✅ ALL BACKUPS SUCCESSFUL"
# fi

# log "==== BACKUP COMPLETED ===="