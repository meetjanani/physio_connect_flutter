#!/usr/bin/env bash
# Back up the PhysioConnect Supabase database (project cjnxrkzrmeetzragwrlm)
# before running the doctor onboarding flow. Read-only: pg_dump never writes
# to the database.
#
#   SUPABASE_DB_URL='postgresql://...' scripts/backup_supabase.sh
#
# Get SUPABASE_DB_URL from Supabase Dashboard > Connect > Session pooler
# (port 5432) and put your database password in it. Keep it out of git and
# out of chat.
#
# Needs pg_dump 17 or newer (the project runs Postgres 17):
#   macOS:  brew install postgresql@17
#   Ubuntu: sudo apt install postgresql-client-17
#
# Writes to backups/supabase-<date-time>/ (ignored by git):
#   with_schema.sql  public schema: tables, views, functions, RLS policies,
#                    indexes, sequences AND all rows. Restore into an empty
#                    database with: psql "$TARGET_DB_URL" -f with_schema.sql
#   data_only.sql    the same tables' rows only, as INSERTs, no CREATE
#                    statements. Restore into a database that already has
#                    the schema.
#   full.dump        with_schema in pg_dump custom format, for pg_restore.
#
# Not included: Supabase-managed schemas (auth, storage, realtime,
# extensions), Edge Functions and their secrets, and Storage files. The app
# signs users in with Firebase, so `auth` holds no app users; doctor photos
# live in Firebase Storage, not Supabase Storage.
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ -z "${SUPABASE_DB_URL:-}" ]]; then
  echo "Set SUPABASE_DB_URL first (Dashboard > Connect > Session pooler)." >&2
  exit 1
fi
if ! command -v pg_dump >/dev/null 2>&1; then
  echo "pg_dump not found. Install the PostgreSQL 17 client." >&2
  exit 1
fi

major="$(pg_dump --version | sed -E 's/[^0-9]*([0-9]+).*/\1/')"
if (( major < 17 )); then
  echo "pg_dump $major is older than the server (17). Install pg_dump 17+." >&2
  exit 1
fi

out="backups/supabase-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$out"
chmod 700 "$out"

common=(--no-owner --no-privileges --schema=public)

echo "Dumping schema + data -> $out/with_schema.sql"
pg_dump "$SUPABASE_DB_URL" "${common[@]}" --file="$out/with_schema.sql"

echo "Dumping data only -> $out/data_only.sql"
pg_dump "$SUPABASE_DB_URL" "${common[@]}" --data-only --column-inserts \
  --file="$out/data_only.sql"

echo "Dumping custom format -> $out/full.dump"
pg_dump "$SUPABASE_DB_URL" "${common[@]}" --format=custom \
  --file="$out/full.dump"

echo
echo "Row counts in this backup (public tables):"
psql "$SUPABASE_DB_URL" -At -c "
  select relname || ': ' || n_live_tup
  from pg_stat_user_tables where schemaname = 'public' order by relname;" \
  2>/dev/null || echo "(psql not found; skipped row counts)"

ls -lh "$out"
echo "Done. These files hold patient and doctor data: keep them private."
