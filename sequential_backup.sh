# ------------------For Tenant DBs Only with retry and logging------------------
#!/bin/bash
set -e

DATE=$(date +%F)
BASE_DIR="/backup/$DATE"
LOG_FILE="$BASE_DIR/backup.log"
FAILED_DBS=()

# ✅ Ensure base directory exists
mkdir -p "$BASE_DIR"

# ✅ Start logging
exec > >(tee -a "$LOG_FILE") 2>&1

echo "===== Backup Started at $(date) ====="

echo "Fetching tenant databases..."

DBS=$(mongosh "$MONGO_URI" --quiet --eval "db.adminCommand('listDatabases').databases.map(db => db.name).join(' ')")

# 🔁 Retry function
retry_mongodump() {
  local DB_NAME=$1
  local RETRIES=3
  local COUNT=0

  until [ $COUNT -ge $RETRIES ]
  do
    echo "Attempt $(($COUNT+1)) for $DB_NAME..."

    mongodump \
      --uri="$MONGO_URI/$DB_NAME" \
      --gzip \
      --out="$BASE_DIR/$DB_NAME" && break

    COUNT=$(($COUNT+1))
    echo "Retrying $DB_NAME..."
    sleep 2
  done

  if [ $COUNT -eq $RETRIES ]; then
    echo "❌ Failed to backup $DB_NAME after $RETRIES attempts"
    FAILED_DBS+=("$DB_NAME")
  else
    echo "✅ Backup successful for $DB_NAME"
  fi
}

for DB in $DBS; do
  if [[ $DB == tenant_* ]]; then
    echo "-----------------------------"
    echo "Backing up $DB..."

    # ✅ Ensure DB folder exists
    mkdir -p "$BASE_DIR/$DB"

    retry_mongodump "$DB"
  fi
done

echo "-----------------------------"
echo "Uploading to S3..."

aws s3 cp "$BASE_DIR" "s3://$S3_BUCKET/$DATE/" --recursive

echo "Upload completed"

# ⚠️ Report failures
if [ ${#FAILED_DBS[@]} -ne 0 ]; then
  echo "⚠️ Some backups failed:"
  for DB in "${FAILED_DBS[@]}"; do
    echo "- $DB"
  done
else
  echo "🎉 All backups completed successfully"
fi

echo "===== Backup Finished at $(date) ====="

# ------------------For all DBs------------------
# #!/bin/bash

# set -e

# DATE=$(date +%F)
# BACKUP_DIR="/backup/$DATE"

# echo "Starting backup for $DATE"

# mkdir -p $BACKUP_DIR

# # 🔥 Dump with compression
# mongodump --uri="$MONGO_URI" --out=$BACKUP_DIR --gzip

# echo "Uploading to S3..."

# aws s3 cp $BACKUP_DIR s3://$S3_BUCKET/$DATE/ --recursive

# echo "Backup completed successfully"

# ------------------For tenant DBs only------------------
# #!/bin/bash
# set -e

# DATE=$(date +%F)
# BASE_DIR="/backup/$DATE"

# mkdir -p "$BASE_DIR"

# echo "Fetching tenant databases..."

# # Get list of DBs (filter tenant DBs only)
# DBS=$(mongosh "$MONGO_URI" --quiet --eval "db.adminCommand('listDatabases').databases.map(db => db.name).join(' ')")

# for DB in $DBS; do
#   if [[ $DB == tenant_* ]]; then
#     echo "Backing up $DB..."

#     mongodump \
#       --uri="$MONGO_URI/$DB" \
#       --gzip \
#       --out="$BASE_DIR/$DB"
#   fi
# done

# echo "Uploading to S3..."

# aws s3 cp $BASE_DIR s3://$S3_BUCKET/$DATE/ --recursive

# echo "Backup completed"