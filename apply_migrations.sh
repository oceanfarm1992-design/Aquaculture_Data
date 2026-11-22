#!/usr/bin/env bash
# Apply the SQL files in supabase/migrations/ that this database hasn't had yet, oldest first.
#
#   SUPABASE_DB_URL="postgresql://postgres.<ref>:<password>@<pooler-host>:5432/postgres" \
#     ./apply_migrations.sh
#
# Each file runs in one transaction and is recorded in public.bot_migrations, so it is
# applied once. Every migration in this repo is safe to re-run, so files that were already
# pasted into the Supabase SQL Editor by hand do no harm when this runs them again.
set -euo pipefail

: "${SUPABASE_DB_URL:?Set SUPABASE_DB_URL to the database connection string (see README)}"
dir="${1:-supabase/migrations}"

# Each call is one session. The SET keeps the log readable: "already exists, skipping"
# notices are expected on re-runs. (A plain SET, not PGOPTIONS: connection poolers such as
# Supabase's may refuse startup options.)
run() { psql "$SUPABASE_DB_URL" -X -q -v ON_ERROR_STOP=1 -c "set client_min_messages = warning" "$@"; }

run -c "create table if not exists public.bot_migrations (
          filename text primary key,
          applied_at timestamptz not null default now());
        alter table public.bot_migrations enable row level security;"

applied=0
for file in "$dir"/*.sql; do
  name=$(basename "$file")
  if [[ ! "$name" =~ ^[0-9]{14}_[a-z0-9_]+\.sql$ ]]; then
    echo "Skipping $name: migration files are named <14-digit timestamp>_<name>.sql" >&2
    continue
  fi
  if [ -n "$(run -tA -c "select 1 from public.bot_migrations where filename = '$name'")" ]; then
    continue
  fi
  echo "Applying $name"
  run --single-transaction -f "$file" \
      -c "insert into public.bot_migrations (filename) values ('$name')"
  applied=$((applied + 1))
done
echo "Migrations applied this run: $applied"
