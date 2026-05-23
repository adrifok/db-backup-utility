#!/usr/bin/env bash
# Exit codes: 0=success 1=invalid args/missing deps 2=dump failed 3=upload failed
set -euo pipefail

TIMESTAMP=$(date -u +%Y%m%dT%H%M%SZ)
WORK_DIR=$(mktemp -d)
trap 'rm -rf "$WORK_DIR"' EXIT

log() {
  local level=$1; shift
  printf '{"timestamp":"%s","level":"%s","message":"%s"}\n' \
    "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$level" "$*"
}

usage() {
  printf 'Usage: %s -t mongo|postgres -h HOST -p PORT -d DATABASE -u USER\n' "$0" >&2
  exit 1
}

DB_TYPE="" HOST="" PORT="" DATABASE="" DB_USER=""

while getopts "t:h:p:d:u:" opt; do
  case $opt in
    t) DB_TYPE=$OPTARG ;;
    h) HOST=$OPTARG ;;
    p) PORT=$OPTARG ;;
    d) DATABASE=$OPTARG ;;
    u) DB_USER=$OPTARG ;;
    *) usage ;;
  esac
done

[[ -z "$DB_TYPE" || -z "$HOST" || -z "$PORT" || -z "$DATABASE" || -z "$DB_USER" ]] && usage

: "${AWS_ACCESS_KEY_ID:?not set}"
: "${AWS_SECRET_ACCESS_KEY:?not set}"
: "${AWS_REGION:=us-east-1}"
: "${S3_BUCKET:?not set}"
: "${KMS_KEY_ID:?not set}"
: "${DB_PASSWORD:?not set}"

case "$DB_TYPE" in
  mongo)
    command -v mongodump >/dev/null 2>&1 || { log ERROR "mongodump not found"; exit 1; }
    DUMP_DIR="$WORK_DIR/dump"
    ARCHIVE="$WORK_DIR/${DATABASE}_${TIMESTAMP}.tar.gz"
    log INFO "starting mongodump host=$HOST port=$PORT db=$DATABASE"
    mongodump \
      --host "$HOST" --port "$PORT" \
      --db "$DATABASE" \
      --username "$DB_USER" --password "$DB_PASSWORD" \
      --out "$DUMP_DIR" 2>&1 \
      || { log ERROR "mongodump failed"; exit 2; }
    tar -czf "$ARCHIVE" -C "$DUMP_DIR" .
    S3_KEY="mongo/${DATABASE}/${TIMESTAMP}.tar.gz"
    ;;
  postgres)
    command -v pg_dump >/dev/null 2>&1 || { log ERROR "pg_dump not found"; exit 1; }
    ARCHIVE="$WORK_DIR/${DATABASE}_${TIMESTAMP}.sql.gz"
    log INFO "starting pg_dump host=$HOST port=$PORT db=$DATABASE"
    PGPASSWORD="$DB_PASSWORD" pg_dump \
      -h "$HOST" -p "$PORT" -U "$DB_USER" -d "$DATABASE" \
      | gzip > "$ARCHIVE" \
      || { log ERROR "pg_dump failed"; exit 2; }
    S3_KEY="postgres/${DATABASE}/${TIMESTAMP}.sql.gz"
    ;;
  *)
    log ERROR "unsupported db type: $DB_TYPE"
    exit 1
    ;;
esac

log INFO "uploading to s3://${S3_BUCKET}/${S3_KEY}"
aws s3 cp "$ARCHIVE" "s3://${S3_BUCKET}/${S3_KEY}" \
  --sse aws:kms \
  --sse-kms-key-id "$KMS_KEY_ID" \
  --region "$AWS_REGION" \
  || { log ERROR "s3 upload failed"; exit 3; }

log INFO "backup complete s3_path=s3://${S3_BUCKET}/${S3_KEY} db=$DATABASE type=$DB_TYPE"
