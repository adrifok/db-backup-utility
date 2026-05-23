#!/usr/bin/env bash
# Exit codes: 0=success 1=invalid args/missing deps 2=download failed 3=restore failed
set -euo pipefail

WORK_DIR=$(mktemp -d)
trap 'rm -rf "$WORK_DIR"' EXIT

log() {
  local level=$1; shift
  printf '{"timestamp":"%s","level":"%s","message":"%s"}\n' \
    "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$level" "$*"
}

usage() {
  printf 'Usage: %s -t mongo|postgres -b s3://BUCKET/KEY -h HOST -p PORT -d DATABASE -u USER [--dry-run]\n' "$0" >&2
  exit 1
}

DB_TYPE="" S3_PATH="" HOST="" PORT="" DATABASE="" DB_USER="" DRY_RUN=false

while [[ $# -gt 0 ]]; do
  case $1 in
    -t) DB_TYPE=$2; shift 2 ;;
    -b) S3_PATH=$2; shift 2 ;;
    -h) HOST=$2; shift 2 ;;
    -p) PORT=$2; shift 2 ;;
    -d) DATABASE=$2; shift 2 ;;
    -u) DB_USER=$2; shift 2 ;;
    --dry-run) DRY_RUN=true; shift ;;
    *) usage ;;
  esac
done

[[ -z "$DB_TYPE" || -z "$S3_PATH" || -z "$HOST" || -z "$PORT" || -z "$DATABASE" || -z "$DB_USER" ]] && usage

: "${AWS_ACCESS_KEY_ID:?not set}"
: "${AWS_SECRET_ACCESS_KEY:?not set}"
: "${AWS_REGION:=us-east-1}"
: "${DB_PASSWORD:?not set}"

ARCHIVE="$WORK_DIR/restore_file"

log INFO "downloading $S3_PATH"
aws s3 cp "$S3_PATH" "$ARCHIVE" --region "$AWS_REGION" \
  || { log ERROR "s3 download failed"; exit 2; }

if [[ "$DRY_RUN" == true ]]; then
  log INFO "dry-run mode: download OK, skipping restore. file=$ARCHIVE type=$DB_TYPE"
  exit 0
fi

case "$DB_TYPE" in
  mongo)
    command -v mongorestore >/dev/null 2>&1 || { log ERROR "mongorestore not found"; exit 1; }
    RESTORE_DIR="$WORK_DIR/dump"
    mkdir -p "$RESTORE_DIR"
    tar -xzf "$ARCHIVE" -C "$RESTORE_DIR"
    log INFO "starting mongorestore host=$HOST port=$PORT db=$DATABASE"
    mongorestore \
      --host "$HOST" --port "$PORT" \
      --db "$DATABASE" \
      --username "$DB_USER" --password "$DB_PASSWORD" \
      --drop \
      "$RESTORE_DIR" 2>&1 \
      || { log ERROR "mongorestore failed"; exit 3; }
    ;;
  postgres)
    command -v psql >/dev/null 2>&1 || { log ERROR "psql not found"; exit 1; }
    log INFO "starting psql restore host=$HOST port=$PORT db=$DATABASE"
    PGPASSWORD="$DB_PASSWORD" gunzip -c "$ARCHIVE" \
      | psql -h "$HOST" -p "$PORT" -U "$DB_USER" -d "$DATABASE" \
      || { log ERROR "psql restore failed"; exit 3; }
    ;;
  *)
    log ERROR "unsupported db type: $DB_TYPE"
    exit 1
    ;;
esac

log INFO "restore complete s3_path=$S3_PATH db=$DATABASE type=$DB_TYPE"
