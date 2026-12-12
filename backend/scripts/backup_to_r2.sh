#!/usr/bin/env bash
set -euo pipefail
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:${PATH:-}"

# ==============================================================================
# Hiqeo Daily PostgreSQL Backup -> Private Cloudflare R2 Bucket (14-day retention)
# Cron schedule (02:00 setiap hari):
#   0 2 * * * /opt/hiqeo/backend/scripts/backup_to_r2.sh >> /opt/hiqeo/backend/logs/backup.log 2>&1
# ==============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BACKEND_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
COMPOSE_FILE="${BACKEND_DIR}/docker-compose.yml"

if [[ -f "${BACKEND_DIR}/.env" ]]; then
  set -a
  # shellcheck disable=SC1091
  source "${BACKEND_DIR}/.env"
  set +a
fi

POSTGRES_DB="${POSTGRES_DB:-hiqeo}"
POSTGRES_USER="${POSTGRES_USER:-hiqeo_app}"
R2_BACKUP_BUCKET="${R2_BACKUP_BUCKET:-}"
R2_BACKUP_ENDPOINT="${R2_BACKUP_ENDPOINT:-}"
RETENTION_DAYS="${R2_BACKUP_RETENTION_DAYS:-14}"

if [[ -z "${R2_BACKUP_BUCKET}" || -z "${R2_BACKUP_ENDPOINT}" || -z "${R2_ACCESS_KEY_ID:-}" || -z "${R2_SECRET_ACCESS_KEY:-}" ]]; then
  echo "ERROR: Variabel R2_BACKUP_BUCKET, R2_BACKUP_ENDPOINT, R2_ACCESS_KEY_ID, dan R2_SECRET_ACCESS_KEY wajib di-set." >&2
  exit 1
fi

if ! command -v aws >/dev/null 2>&1; then
  echo "ERROR: AWS CLI ('aws') tidak ditemukan. Jalankan setup_ec2_ubuntu_arm.sh terlebih dahulu." >&2
  exit 1
fi

BACKUP_DIR="${BACKEND_DIR}/backups"
mkdir -p "${BACKUP_DIR}"
chmod 700 "${BACKUP_DIR}"

STAMP="$(date -u +%Y-%m-%d_%H%M%SZ)"
DUMP_FILE="${BACKUP_DIR}/hiqeo_${POSTGRES_DB}_${STAMP}.sql.gz"
S3_PREFIX="s3://${R2_BACKUP_BUCKET}/daily"
S3_TARGET="${S3_PREFIX}/hiqeo_${POSTGRES_DB}_${STAMP}.sql.gz"

cleanup() {
  rm -f "${DUMP_FILE}"
}
trap cleanup EXIT

echo "[$(date -u +%FT%TZ)] Memulai pg_dump terkompresi (${POSTGRES_DB})..."
docker compose -f "${COMPOSE_FILE}" exec -T postgres \
  pg_dump -U "${POSTGRES_USER}" -d "${POSTGRES_DB}" --format=plain --no-owner --no-acl \
  | gzip -9 > "${DUMP_FILE}"

if [[ ! -s "${DUMP_FILE}" ]]; then
  echo "ERROR: File backup kosong: ${DUMP_FILE}" >&2
  exit 1
fi

gzip -t "${DUMP_FILE}"

export AWS_ACCESS_KEY_ID="${R2_ACCESS_KEY_ID}"
export AWS_SECRET_ACCESS_KEY="${R2_SECRET_ACCESS_KEY}"
export AWS_DEFAULT_REGION="auto"
export AWS_REQUEST_CHECKSUM_CALCULATION="when_required"
export AWS_RESPONSE_CHECKSUM_VALIDATION="when_required"

echo "[$(date -u +%FT%TZ)] Mengunggah ke Cloudflare R2 (${S3_TARGET})..."
aws s3 cp "${DUMP_FILE}" "${S3_TARGET}" \
  --endpoint-url "${R2_BACKUP_ENDPOINT}" \
  --only-show-errors

echo "[$(date -u +%FT%TZ)] Membersihkan backup R2 lebih lama dari ${RETENTION_DAYS} hari..."
CUTOFF_EPOCH="$(date -u -d "${RETENTION_DAYS} days ago" +%s)"

aws s3 ls "${S3_PREFIX}/" --endpoint-url "${R2_BACKUP_ENDPOINT}" | while read -r fdate ftime _fsize fname; do
  [[ -z "${fname:-}" ]] && continue
  [[ "${fname}" != *.sql.gz ]] && continue
  file_epoch="$(date -u -d "${fdate} ${ftime}" +%s 2>/dev/null || echo 0)"
  if [[ "${file_epoch}" -gt 0 && "${file_epoch}" -lt "${CUTOFF_EPOCH}" ]]; then
    echo "    Hapus backup kadaluwarsa: ${fname} (${fdate})"
    aws s3 rm "${S3_PREFIX}/${fname}" --endpoint-url "${R2_BACKUP_ENDPOINT}" --only-show-errors
  fi
done

echo "[$(date -u +%FT%TZ)] Backup selesai dan aman di Cloudflare R2."
