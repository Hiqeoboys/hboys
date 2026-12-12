#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# Hiqeo Migration: Supabase PostgreSQL -> AWS EC2 PostgreSQL 16 (Docker)
# - Memigrasikan auth.users & auth.identities -> public.profiles & auth_identities
# - Memigrasikan seluruh tabel public (mengecualikan tabel grup mesh legacy)
# - Memverifikasi jumlah baris setiap tabel sumber vs target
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

SOURCE_URL="${SOURCE_SUPABASE_DB_URL:-}"
if [[ -z "${SOURCE_URL}" ]]; then
  echo "ERROR: Set SOURCE_SUPABASE_DB_URL di ${BACKEND_DIR}/.env atau environment." >&2
  exit 1
fi

for cmd in pg_dump psql docker; do
  if ! command -v "${cmd}" >/dev/null 2>&1; then
    echo "ERROR: Command '${cmd}' tidak ditemukan. Install postgresql-client dan docker terlebih dahulu." >&2
    exit 1
  fi
done

TARGET_DB="${POSTGRES_DB:-hiqeo}"
TARGET_USER="${POSTGRES_USER:-hiqeo_app}"

TMP_DIR="$(mktemp -d)"
chmod 700 "${TMP_DIR}"
cleanup() {
  rm -rf "${TMP_DIR}"
}
trap cleanup EXIT

echo "[1/6] Memastikan container postgres target sehat..."
docker compose -f "${COMPOSE_FILE}" up -d postgres
for _ in $(seq 1 30); do
  if docker compose -f "${COMPOSE_FILE}" exec -T postgres pg_isready -U "${TARGET_USER}" -d "${TARGET_DB}" >/dev/null 2>&1; then
    break
  fi
  sleep 2
done

if ! docker compose -f "${COMPOSE_FILE}" exec -T postgres pg_isready -U "${TARGET_USER}" -d "${TARGET_DB}" >/dev/null 2>&1; then
  echo "ERROR: Target postgres container tidak siap." >&2
  exit 1
fi

# Urutan topologi tabel agar aman terhadap foreign key saat import data-only
TABLES=(
  profiles
  blocked_terms
  mountain_trail_guides
  tourism_spots
  communities
  community_members
  community_messages
  community_room_visits
  chat_notification_mutes
  friendships
  hike_sessions
  cloud_session_backups
  subscription_history
  student_verifications
  academic_email_otps
  emergency_contacts
  user_device_locations
  sos_events
  sos_dispatch_log
  user_fcm_tokens
  user_notifications
  moderation_reports
  user_reports
  admin_audit_logs
  r2_upload_events
  jejak_posts
  jejak_post_media
  jejak_post_likes
  jejak_post_comments
  jejak_post_reports
)

echo "[2/6] Mengecek tabel yang tersedia pada database Supabase sumber..."
EXISTING_SOURCE_TABLES=()
for tbl in "${TABLES[@]}"; do
  exists_flag="$(psql "${SOURCE_URL}" -Atqc "SELECT to_regclass('public.${tbl}') IS NOT NULL;" 2>/dev/null || echo "f")"
  if [[ "${exists_flag}" == "t" ]]; then
    EXISTING_SOURCE_TABLES+=("${tbl}")
  fi
done

echo "    Tabel ditemukan di sumber: ${#EXISTING_SOURCE_TABLES[@]} tabel."

echo "[3/6] Mengekspor auth.users & auth.identities + data public dari Supabase..."
psql "${SOURCE_URL}" -Atqc "
  SELECT json_build_object(
    'id', u.id,
    'email', u.email,
    'full_name', coalesce(u.raw_user_meta_data->>'full_name', u.raw_user_meta_data->>'name'),
    'avatar_url', coalesce(u.raw_user_meta_data->>'avatar_url', u.raw_user_meta_data->>'picture'),
    'created_at', u.created_at
  )
  FROM auth.users u
  ORDER BY u.created_at ASC;
" > "${TMP_DIR}/auth_users.jsonl"

psql "${SOURCE_URL}" -Atqc "
  SELECT json_build_object(
    'user_id', i.user_id,
    'provider', i.provider,
    'provider_subject', coalesce(nullif(i.provider_id, ''), i.identity_data->>'sub', i.id::text),
    'email', coalesce(i.identity_data->>'email', i.email),
    'created_at', i.created_at
  )
  FROM auth.identities i
  WHERE i.provider IN ('google', 'apple')
  ORDER BY i.created_at ASC;
" > "${TMP_DIR}/auth_identities.jsonl"

DUMP_FLAGS=(--data-only --no-owner --no-privileges --column-inserts --rows-per-insert=200)
for tbl in "${EXISTING_SOURCE_TABLES[@]}"; do
  DUMP_FLAGS+=(--table="public.${tbl}")
done

pg_dump "${SOURCE_URL}" "${DUMP_FLAGS[@]}" > "${TMP_DIR}/public_data.sql"

echo "[4/6] Memuat data ke PostgreSQL AWS secara transaksional..."
{
  echo "BEGIN;"
  echo "SET CONSTRAINTS ALL DEFERRED;"
  echo "SET session_replication_role = replica;"
  for tbl in "${EXISTING_SOURCE_TABLES[@]}"; do
    echo "TRUNCATE TABLE public.${tbl} CASCADE;"
  done
  echo "ALTER TABLE public.profiles ALTER COLUMN plus_plan_id DROP NOT NULL;"
  echo "ALTER TABLE public.communities ADD COLUMN IF NOT EXISTS created_by uuid;"
  echo "ALTER TABLE public.hike_sessions ALTER COLUMN route_points DROP NOT NULL;"
  echo "ALTER TABLE public.user_notifications DROP CONSTRAINT IF EXISTS user_notifications_type_check;"
  sed -e '/^SET transaction_timeout/d' -e '/^\\restrict /d' -e '/^\\unrestrict /d' "${TMP_DIR}/public_data.sql"
  echo "UPDATE public.profiles SET plus_plan_id = 'free' WHERE plus_plan_id IS NULL OR btrim(plus_plan_id) = '';"
  echo "ALTER TABLE public.profiles ALTER COLUMN plus_plan_id SET NOT NULL;"
  echo "ALTER TABLE public.communities DROP COLUMN IF EXISTS created_by;"
  echo "UPDATE public.hike_sessions SET route_points = '[]'::jsonb WHERE route_points IS NULL;"
  echo "ALTER TABLE public.hike_sessions ALTER COLUMN route_points SET NOT NULL;"
  echo "DELETE FROM public.user_notifications WHERE type NOT IN ('friend_request', 'emergency_contact_request', 'sos', 'sos_nearby');"
  echo "ALTER TABLE public.user_notifications ADD CONSTRAINT user_notifications_type_check CHECK (type IN ('friend_request', 'emergency_contact_request', 'sos', 'sos_nearby'));"
  echo "SET session_replication_role = origin;"
  echo "COMMIT;"
} > "${TMP_DIR}/import_bundle.sql"

docker compose -f "${COMPOSE_FILE}" exec -T postgres \
  psql -v ON_ERROR_STOP=1 -U "${TARGET_USER}" -d "${TARGET_DB}" < "${TMP_DIR}/import_bundle.sql"

echo "[5/6] Menyelaraskan profil auth.users, auth_identities, geometri PostGIS, & sequence..."
docker compose -f "${COMPOSE_FILE}" exec -T postgres \
  psql -v ON_ERROR_STOP=1 -U "${TARGET_USER}" -d "${TARGET_DB}" <<EOF
CREATE TEMP TABLE _mig_auth_users (raw jsonb);
CREATE TEMP TABLE _mig_auth_identities (raw jsonb);
EOF

if [[ -s "${TMP_DIR}/auth_users.jsonl" ]]; then
  {
    echo "TRUNCATE TABLE public.auth_identities;"
    while IFS= read -r line; do
      escaped="${line//\'/\'\'}"
      echo "INSERT INTO public.profiles (id, email, full_name, avatar_url, created_at, updated_at)
            SELECT (d->>'id')::uuid, d->>'email', d->>'full_name', d->>'avatar_url',
                   coalesce((d->>'created_at')::timestamptz, now()), now()
            FROM (SELECT '${escaped}'::jsonb AS d) s
            ON CONFLICT (id) DO UPDATE
              SET email = coalesce(public.profiles.email, excluded.email),
                  full_name = coalesce(public.profiles.full_name, excluded.full_name),
                  avatar_url = coalesce(public.profiles.avatar_url, excluded.avatar_url);"
    done < "${TMP_DIR}/auth_users.jsonl"
    while IFS= read -r line; do
      escaped="${line//\'/\'\'}"
      echo "INSERT INTO public.auth_identities (user_id, provider, provider_subject, email, created_at)
            SELECT (d->>'user_id')::uuid, d->>'provider', d->>'provider_subject', d->>'email',
                   coalesce((d->>'created_at')::timestamptz, now())
            FROM (SELECT '${escaped}'::jsonb AS d) s
            ON CONFLICT (provider, provider_subject) DO NOTHING;"
    done < "${TMP_DIR}/auth_identities.jsonl"
  } | docker compose -f "${COMPOSE_FILE}" exec -T postgres \
        psql -v ON_ERROR_STOP=1 -U "${TARGET_USER}" -d "${TARGET_DB}"
fi

docker compose -f "${COMPOSE_FILE}" exec -T postgres \
  psql -v ON_ERROR_STOP=1 -U "${TARGET_USER}" -d "${TARGET_DB}" <<'SQL'
-- Sinkronisasi point PostGIS
UPDATE public.user_device_locations
SET location = ST_SetSRID(ST_MakePoint(lon, lat), 4326)::geography
WHERE location IS NULL AND lat IS NOT NULL AND lon IS NOT NULL;

UPDATE public.sos_events
SET location = ST_SetSRID(ST_MakePoint(lon, lat), 4326)::geography
WHERE location IS NULL AND lat IS NOT NULL AND lon IS NOT NULL;

-- Sinkronisasi sequence bigserial
SELECT setval(pg_get_serial_sequence('public.blocked_terms', 'id'), coalesce((SELECT max(id) FROM public.blocked_terms), 1), true);
SQL

echo "[6/6] Verifikasi jumlah baris per tabel (Source vs Target)..."
MISMATCH=0
printf "%-30s | %-12s | %-12s | %s\n" "TABEL" "SUPABASE" "AWS_POSTGRES" "STATUS"
printf "%-30s-+-%-12s-+-%-12s-+-%s\n" "------------------------------" "------------" "------------" "------"

EXCLUDED_LEGACY_NOTIFS=0
for tbl in "${EXISTING_SOURCE_TABLES[@]}"; do
  if [[ "${tbl}" == "user_notifications" ]]; then
    total_src_notif="$(psql "${SOURCE_URL}" -Atqc "SELECT count(*) FROM public.user_notifications;")"
    src_count="$(psql "${SOURCE_URL}" -Atqc "SELECT count(*) FROM public.user_notifications WHERE type IN ('friend_request', 'emergency_contact_request', 'sos', 'sos_nearby');")"
    EXCLUDED_LEGACY_NOTIFS="$((total_src_notif - src_count))"
  else
    src_count="$(psql "${SOURCE_URL}" -Atqc "SELECT count(*) FROM public.${tbl};")"
  fi
  dst_count="$(docker compose -f "${COMPOSE_FILE}" exec -T postgres \
    psql -Atqc "SELECT count(*) FROM public.${tbl};" -U "${TARGET_USER}" -d "${TARGET_DB}")"

  # profiles boleh bertambah jika ada user auth.users yg sebelumnya belum punya row profiles
  if [[ "${tbl}" == "profiles" ]]; then
    if [[ "${dst_count}" -ge "${src_count}" ]]; then
      status="OK"
    else
      status="MISMATCH"
      MISMATCH=1
    fi
  elif [[ "${src_count}" == "${dst_count}" ]]; then
    status="OK"
  else
    status="MISMATCH"
    MISMATCH=1
  fi

  printf "%-30s | %-12s | %-12s | %s\n" "${tbl}" "${src_count}" "${dst_count}" "${status}"
done

if [[ "${EXCLUDED_LEGACY_NOTIFS}" -gt 0 ]]; then
  echo "Catatan: ${EXCLUDED_LEGACY_NOTIFS} baris user_notifications bertipe legacy (mis. community_mention) dikecualikan sesuai aturan inbox Home AWS."
fi

if [[ "${MISMATCH}" -ne 0 ]]; then
  echo "ERROR: Ditemukan ketidakcocokan jumlah baris pada migrasi!" >&2
  exit 1
fi

echo "SUKSES: Migrasi data Supabase -> AWS PostgreSQL terverifikasi 100% cocok."
