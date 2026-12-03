#!/usr/bin/env bash
# Tests restore-to-staging.sh with throwaway containers only, never a real database or key:
#   - which addresses count as staging's (the guard that keeps every other database out);
#   - a restore into a database shaped like staging (its own accounts, a newer table, a pg-boss queue) ends with
#     exactly the dump's rows, keeps Auth's migration history, and removes staging's leftovers;
#   - a restore that fails partway changes nothing.
#
#   ops/backup/test-restore-to-staging.sh          (needs docker; CI runs it in the api-integration job)
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=restore-to-staging.sh
source "$here/restore-to-staging.sh"
run_id="nudge-restore-test-$$"
pg="$run_id-pg"
net="$run_id"
password="pw-$RANDOM$RANDOM"
work=$(mktemp -d)
failures=0
cleanup() {
  docker rm -f "$pg" >/dev/null 2>&1 || true
  docker network rm "$net" >/dev/null 2>&1 || true
  rm -rf "$work"
}
trap cleanup EXIT

check() { # check <name> <command...>: passes when the command succeeds
  local name=$1
  shift
  if "$@"; then echo "ok   $name"; else echo "FAIL $name"; failures=$((failures + 1)); fi
}
refused() { ! is_staging_url "$1"; }
# Over TCP, as test-backup.sh does: during first start the image runs a temporary socket-only server, then restarts.
sql() { docker exec -i -e PGPASSWORD="$password" "$pg" psql -h 127.0.0.1 -U postgres -d "$1" -X -qtA -v ON_ERROR_STOP=1; }

echo "# which databases count as staging's"
ref=ashfqjsvlgqandaqdvxq
check "staging's session pooler is accepted" is_staging_url "postgresql://postgres.$ref:p%40ss@aws-1-us-west-1.pooler.supabase.com:5432/postgres"
check "staging's direct address is accepted" is_staging_url "postgresql://postgres:pass@db.$ref.supabase.co:5432/postgres"
check "another project's pooler is refused" refused "postgresql://postgres.abcdefghijklmnopqrst:pass@aws-1-us-west-1.pooler.supabase.com:5432/postgres"
check "another project's direct address is refused" refused "postgresql://postgres:pass@db.abcdefghijklmnopqrst.supabase.co:5432/postgres"
check "a pooler login without staging's ref is refused" refused "postgresql://postgres:pass@aws-1-us-west-1.pooler.supabase.com:5432/postgres"
check "another database on staging is refused" refused "postgresql://postgres.$ref:pass@aws-1-us-west-1.pooler.supabase.com:5432/other"
check "options after the address are refused" refused "postgresql://postgres.$ref:pass@aws-1-us-west-1.pooler.supabase.com:5432/postgres?dbname=other"
check "a local database is refused" refused "postgresql://postgres:pass@localhost:5432/postgres"
check "something that isn't an address is refused" refused "staging"

echo "# a restore into a database shaped like staging"
docker network create "$net" >/dev/null
docker run -d --name "$pg" --network "$net" -e POSTGRES_PASSWORD="$password" "$PG_IMAGE" >/dev/null
for _ in $(seq 1 60); do docker exec "$pg" pg_isready -h 127.0.0.1 -U postgres >/dev/null 2>&1 && break; sleep 1; done
docker exec "$pg" pg_isready -h 127.0.0.1 -U postgres >/dev/null || { echo "Postgres didn't start within 60 s"; exit 1; }
sql postgres <<<'CREATE DATABASE production; CREATE DATABASE staging; CREATE DATABASE broken;'
auth_tables='CREATE SCHEMA auth;
CREATE TABLE auth.users (id uuid PRIMARY KEY, email text UNIQUE NOT NULL);
CREATE TABLE auth.identities (id uuid PRIMARY KEY, user_id uuid NOT NULL REFERENCES auth.users, provider text NOT NULL);
CREATE TABLE auth.schema_migrations (version text PRIMARY KEY);'
sql production <<SQL
$auth_tables
INSERT INTO auth.users VALUES ('11111111-1111-4111-8111-111111111111', 'tim@example.test'),
                              ('22222222-2222-4222-8222-222222222222', 'ben@example.test');
INSERT INTO auth.identities VALUES ('33333333-3333-4333-8333-333333333333', '11111111-1111-4111-8111-111111111111', 'apple');
INSERT INTO auth.schema_migrations VALUES ('20240101000000');
CREATE TABLE public._prisma_migrations (id text PRIMARY KEY, migration_name text NOT NULL);
INSERT INTO public._prisma_migrations VALUES ('m1', '0001_baseline');
CREATE TYPE public."Kind" AS ENUM ('call', 'text');
CREATE TABLE public."Friend" (id text PRIMARY KEY, name text NOT NULL, kind public."Kind");
INSERT INTO public."Friend" VALUES ('f1', 'Zelda', 'call'), ('f2', 'Cleo', NULL);
CREATE SCHEMA pgboss;
CREATE TABLE pgboss.job (id text PRIMARY KEY, name text NOT NULL);
INSERT INTO pgboss.job VALUES ('j1', 'daily-nudges');
SQL
docker exec -e PGPASSWORD="$password" "$pg" pg_dump -h 127.0.0.1 -U postgres -d production --format=custom --no-owner --no-privileges \
  --schema=public --schema=pgboss --schema=auth --exclude-table-data=auth.schema_migrations >"$work/nudge.dump"
# Staging: the same Apple account under another id (a clash on email), a test user, a table and an enum from a newer
# migration, a waiting job, and Auth's own (newer) migration history, which must stay.
staging_rows="$auth_tables
INSERT INTO auth.users VALUES ('44444444-4444-4444-8444-444444444444', 'tim@example.test'),
                              ('55555555-5555-4555-8555-555555555555', 'test-user@example.test');
INSERT INTO auth.identities VALUES ('66666666-6666-4666-8666-666666666666', '44444444-4444-4444-8444-444444444444', 'apple');
INSERT INTO auth.schema_migrations VALUES ('20240101000000'), ('20250101000000');
CREATE TABLE public._prisma_migrations (id text PRIMARY KEY, migration_name text NOT NULL);
INSERT INTO public._prisma_migrations VALUES ('m1', '0001_baseline'), ('m2', '0002_newer');
CREATE TYPE public.\"Kind\" AS ENUM ('call', 'text', 'meet');
CREATE TABLE public.\"Friend\" (id text PRIMARY KEY, name text NOT NULL, kind public.\"Kind\");
CREATE TABLE public.\"Newer\" (id text PRIMARY KEY);
INSERT INTO public.\"Newer\" VALUES ('n1');
CREATE SCHEMA pgboss;
CREATE TABLE pgboss.job (id text PRIMARY KEY, name text NOT NULL);
INSERT INTO pgboss.job VALUES ('j9', 'staging-only');"
sql staging <<<"$staging_rows"
url="postgresql://postgres:$password@$pg:5432/staging"
is() { test "$(sql "$1" <<<"$2")" = "$3"; } # is <database> <query> <expected answer>
check "the restore succeeds" restore_dump "$work" "$url" --network "$net"
check "staging has exactly the dump's accounts" \
  is staging "SELECT string_agg(email, ',' ORDER BY email) FROM auth.users" "ben@example.test,tim@example.test"
check "and the dump's identities" \
  is staging "SELECT string_agg(user_id::text, ',') FROM auth.identities" "11111111-1111-4111-8111-111111111111"
check "Auth's own migration history stays" is staging "SELECT count(*) FROM auth.schema_migrations" 2
check "the dump's app rows and enum are back" \
  is staging "SELECT string_agg(name || ':' || coalesce(kind::text, '-'), ',' ORDER BY id) FROM public.\"Friend\"" "Zelda:call,Cleo:-"
check "the migration history is the dump's" \
  is staging "SELECT string_agg(migration_name, ',') FROM public._prisma_migrations" "0001_baseline"
check "staging's newer table is gone" is staging "SELECT count(*) FROM pg_tables WHERE tablename = 'Newer'" 0
check "the job queue is the dump's" is staging "SELECT string_agg(id, ',') FROM pgboss.job" "j1"

echo "# a restore that fails partway changes nothing"
sql broken <<<"$staging_rows"
# A column the dump doesn't fill and that can't be null, so loading auth.users' rows fails partway through.
sql broken <<<"ALTER TABLE auth.users ADD COLUMN extra text NOT NULL DEFAULT 'x'; ALTER TABLE auth.users ALTER COLUMN extra DROP DEFAULT;"
fails() { ! "$@"; }
check "the restore reports the failure" \
  fails restore_dump "$work" "postgresql://postgres:$password@$pg:5432/broken" --network "$net"
check "staging's accounts are untouched" is broken "SELECT count(*) FROM auth.users" 2
check "staging's newer table is still there" is broken "SELECT count(*) FROM public.\"Newer\"" 1
check "staging's job queue is untouched" is broken "SELECT string_agg(id, ',') FROM pgboss.job" "j9"

[ "$failures" -eq 0 ] && echo "All restore checks passed." || { echo "$failures check(s) failed."; exit 1; }
