#!/bin/bash
# backup-s3 - encrypted backup to S3-compatible (MinIO, AWS S3, R2, Wasabi, B2)
# https://github.com/filip-zienowicz/backup-s3

set -euo pipefail

CONFIG="${BACKUP_S3_CONFIG:-/etc/backup-s3.conf}"
[[ -f "$CONFIG" ]] || { echo "Brak $CONFIG"; exit 1; }
# shellcheck disable=SC1090
source "$CONFIG"

export RCLONE_CONFIG="${RCLONE_CONFIG:-/etc/backup-s3/rclone.conf}"

: "${RCLONE_REMOTE:?Brak RCLONE_REMOTE w $CONFIG}"
: "${BUCKET_NAME:?Brak BUCKET_NAME w $CONFIG}"
: "${BACKUP_DIRS:?Brak BACKUP_DIRS w $CONFIG}"

TEMP_DIR="${TEMP_DIR:-/tmp/backup-s3}"
SERVER_NAME="${SERVER_NAME:-$(hostname -s | tr '[:upper:]' '[:lower:]')}"
DATE=$(date +%Y-%m-%d_%H-%M)
FINAL_FILENAME="backup-${SERVER_NAME}-${DATE}.tar.gz"
STORAGE_CLASS="${STORAGE_CLASS:-STANDARD}"

mkdir -p "$TEMP_DIR"
trap 'rm -f "${TEMP_DIR}/${FINAL_FILENAME}" "${TEMP_DIR}/${FINAL_FILENAME}.age" 2>/dev/null || true' EXIT

log() { printf "[%s] %s\n" "$(date +%H:%M:%S)" "$*"; }

log "START backup ${SERVER_NAME} -> ${RCLONE_REMOTE}:${BUCKET_NAME}"

# 1. tar
log "[1/3] tar -czf  (${BACKUP_DIRS})"
# shellcheck disable=SC2086
tar -czf "${TEMP_DIR}/${FINAL_FILENAME}" $BACKUP_DIRS 2>/dev/null

# 2. encrypt (opcjonalnie)
if [[ "${ENCRYPT_ENABLED:-false}" == "true" ]]; then
    : "${RECIPIENTS:?ENCRYPT_ENABLED=true ale brak RECIPIENTS}"
    log "[2/3] age encrypt (${#RECIPIENTS[@]} recipients)"
    AGE_ARGS=()
    for r in "${RECIPIENTS[@]}"; do AGE_ARGS+=("-r" "$r"); done
    age "${AGE_ARGS[@]}" -o "${TEMP_DIR}/${FINAL_FILENAME}.age" "${TEMP_DIR}/${FINAL_FILENAME}"
    rm -f "${TEMP_DIR}/${FINAL_FILENAME}"
    UPLOAD_FILE="${FINAL_FILENAME}.age"
else
    log "[2/3] szyfrowanie wylaczone"
    UPLOAD_FILE="${FINAL_FILENAME}"
fi

# 3. upload
DEST="${RCLONE_REMOTE}:${BUCKET_NAME}/${SERVER_NAME}/${UPLOAD_FILE}"
SIZE=$(stat -c%s "${TEMP_DIR}/${UPLOAD_FILE}")
log "[3/3] rclone copyto ${DEST} (${SIZE} bytes, class=${STORAGE_CLASS})"

rclone copyto "${TEMP_DIR}/${UPLOAD_FILE}" "$DEST" \
    --s3-storage-class "${STORAGE_CLASS}" \
    --s3-no-check-bucket \
    --transfers 1 --checkers 4 \
    --retries 3 \
    --stats=0

log "FINISH ${UPLOAD_FILE}"
