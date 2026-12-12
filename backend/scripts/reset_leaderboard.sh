#!/usr/bin/env bash
set -euo pipefail

# Cleanly resets leaderboard rankings without deleting profiles, accounts, or Plus plans.
# Usage:
#   ./scripts/reset_leaderboard.sh
#   ./scripts/reset_leaderboard.sh --purge-hiking-sessions

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BACKEND_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ENV_FILE="${BACKEND_DIR}/.env"

if [[ -f "$ENV_FILE" ]]; then
  while IFS='=' read -r key val; do
    [[ -z "$key" || "$key" =~ ^# ]] && continue
    case "$key" in
      POSTGRES_USER|POSTGRES_DB|REDIS_PASSWORD)
        val="${val%$'\r'}"
        val="${val#\"}"
        val="${val%\"}"
        export "$key=$val"
        ;;
    esac
  done < "$ENV_FILE"
fi

PG_USER="${POSTGRES_USER:-hiqeo_com}"
PG_DB="${POSTGRES_DB:-hiqeo}"
PURGE_FLAG="${1:-}"

if [[ "$PURGE_FLAG" == "--purge-hiking-sessions" ]]; then
  echo "[reset-leaderboard] Purging hiking sessions from public.hike_sessions (accounts & subscriptions untouched)..."
  docker exec hiqeo_postgres psql -v ON_ERROR_STOP=1 -U "$PG_USER" -d "$PG_DB" -c \
    "DELETE FROM public.hike_sessions WHERE activity_type = 'hiking';"
else
  echo "[reset-leaderboard] Clearing leaderboard eligibility flags on public.hike_sessions (preserving sessions, accounts & subscriptions)..."
  docker exec hiqeo_postgres psql -v ON_ERROR_STOP=1 -U "$PG_USER" -d "$PG_DB" -c \
    "UPDATE public.hike_sessions SET reached_summit = false, leaderboard_eligible = false WHERE activity_type = 'hiking' AND (reached_summit = true OR leaderboard_eligible = true);"
fi

echo "[reset-leaderboard] Flushing Redis leaderboard:* keys..."
FLUSHED_COUNT="$(
  docker exec -e REDISCLI_AUTH="${REDIS_PASSWORD:-}" hiqeo_redis sh -c '
    count=0
    for k in $(redis-cli --no-auth-warning --scan --pattern "leaderboard:*"); do
      redis-cli --no-auth-warning DEL "$k" >/dev/null
      count=$((count + 1))
    done
    echo "$count"
  '
)"
echo "[reset-leaderboard] Flushed $FLUSHED_COUNT Redis leaderboard key(s)."

echo "[reset-leaderboard] Verification:"
docker exec hiqeo_postgres psql -v ON_ERROR_STOP=1 -U "$PG_USER" -d "$PG_DB" -c \
  "SELECT
     (SELECT count(*) FROM public.profiles) AS profiles_intact,
     (SELECT count(*) FROM public.profiles WHERE is_plus = true) AS plus_profiles_intact,
     (SELECT count(*) FROM public.leaderboard_rankings('mountains', 'all')) AS lb_mountains,
     (SELECT count(*) FROM public.leaderboard_rankings('distance', 'all')) AS lb_distance,
     (SELECT count(*) FROM public.leaderboard_rankings('elevation', 'all')) AS lb_elevation;"
