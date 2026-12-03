#!/usr/bin/env bash
# Tests restore-to-staging.sh with throwaway containers only, never a real database or key:
#   - which addresses count as staging's (the guard that keeps every other database out);
#   - a restore into a database shaped like staging (Supabase's roles; its own accounts, newer objects, a pg-boss
#     queue, the agent's user) ends with exactly the dump's rows, keeps Auth's migration history and the agent's
#     limits, and removes staging's leftovers;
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
owner_password="owner-$RANDOM$RANDOM"
work=$(mktemp -d)
failures=0
cleanup() {
  docker rm -fv "$pg" >/dev/null 2>&1 || true # -v: and its data volume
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
fails() { ! "$@"; }
# Over TCP, as test-backup.sh does: during first start the image runs a temporary socket-only server, then restarts.
sql() { docker exec -i -e PGPASSWORD="$password" "$pg" psql -h 127.0.0.1 -U postgres -d "$1" -X -qtA -v ON_ERROR_STOP=1; }
owner_sql() { docker exec -i -e PGPASSWORD="$owner_password" "$pg" psql -h 127.0.0.1 -U app_owner -d "$1" -X -qtA -v ON_ERROR_STOP=1; }
is() { test "$(sql "$1" <<<"$2")" = "$3"; } # is <database> <query> <expected answer>

echo "# which databases count as staging's"
ref=ashfqjsvlgqandaqdvxq
pooler=aws-1-us-west-1.pooler.supabase.com:5432
check "staging's session pooler is accepted" is_staging_url "postgresql://postgres.$ref:p%40ss@$pooler/postgres"
check "another project's pooler is refused" refused "postgresql://postgres.abcdefghijklmnopqrst:pass@$pooler/postgres"
check "a pooler login without staging's ref is refused" refused "postgresql://postgres:pass@$pooler/postgres"
check "staging's direct address is refused (Docker can't reach it)" refused "postgresql://postgres:pass@db.$ref.supabase.co:5432/postgres"
check "another database on staging is refused" refused "postgresql://postgres.$ref:pass@$pooler/other"
check "options after the address are refused" refused "postgresql://postgres.$ref:pass@$pooler/postgres?dbname=other"
check "an encoded password is accepted" is_staging_url "postgresql://postgres.$ref:a%25b@$pooler/postgres"
check "the transaction pooler (6543) is refused" refused "postgresql://postgres.$ref:pass@aws-1-us-west-1.pooler.supabase.com:6543/postgres"
check "a password with a bare % is refused (libpq would print it)" refused "postgresql://postgres.$ref:50%off@$pooler/postgres"
check "a password with %00 is refused (libpq would print it)" refused "postgresql://postgres.$ref:a%00b@$pooler/postgres"
check "a list of hosts is refused" refused "postgresql://postgres.$ref:pass@evil.example,$pooler/postgres"
check "an encoded host is refused" refused "postgresql://postgres.$ref:pass@evil.example%2Caws-1-us-west-1.pooler.supabase.com:5432/postgres"
check "a local database is refused" refused "postgresql://postgres:pass@localhost:5432/postgres"
check "something that isn't an address is refused" refused "staging"

echo "# a restore into a database shaped like staging"
docker network create "$net" >/dev/null
docker run -d --name "$pg" --network "$net" -e POSTGRES_PASSWORD="$password" "$PG_IMAGE" >/dev/null
for _ in $(seq 1 60); do docker exec "$pg" pg_isready -h 127.0.0.1 -U postgres >/dev/null 2>&1 && break; sleep 1; done
docker exec "$pg" pg_isready -h 127.0.0.1 -U postgres >/dev/null || { echo "Postgres didn't start within 60 s"; exit 1; }
# Supabase's postgres role isn't a superuser (app_owner stands in for it) and auth belongs to supabase_auth_admin.
# The grants below are what the restore needs from Supabase; that Supabase gives them is proved by the rehearsal.
sql postgres <<SQL
CREATE ROLE app_owner LOGIN PASSWORD '$owner_password';
CREATE ROLE supabase_auth_admin NOLOGIN;
CREATE ROLE nudge_agent NOLOGIN;
GRANT SET ON PARAMETER session_replication_role TO app_owner;
CREATE DATABASE production;
CREATE DATABASE staging OWNER app_owner;
CREATE DATABASE broken OWNER app_owner;
SQL
auth_tables='CREATE SCHEMA auth;
CREATE TABLE auth.users (id uuid PRIMARY KEY, email text UNIQUE NOT NULL);
CREATE TABLE auth.identities (id uuid PRIMARY KEY, user_id uuid NOT NULL REFERENCES auth.users, provider text NOT NULL);
CREATE TABLE auth.schema_migrations (version text PRIMARY KEY);
CREATE TABLE auth.refresh_tokens (id bigserial PRIMARY KEY, token text NOT NULL);'
app_objects='CREATE TABLE public._prisma_migrations (id text PRIMARY KEY, migration_name text NOT NULL);
CREATE TABLE public."Friend" (id text PRIMARY KEY, name text NOT NULL, kind public."Kind");
CREATE VIEW public.friend_names AS SELECT name FROM public."Friend";
CREATE SEQUENCE public.counter;
CREATE FUNCTION public.touch() RETURNS int LANGUAGE sql RETURN 1;
CREATE SCHEMA pgboss;
CREATE TABLE pgboss.job (id text PRIMARY KEY, name text NOT NULL);'
sql production <<SQL
$auth_tables
INSERT INTO auth.users VALUES ('11111111-1111-4111-8111-111111111111', 'tim@example.test'),
                              ('22222222-2222-4222-8222-222222222222', 'ben@example.test');
INSERT INTO auth.identities VALUES ('33333333-3333-4333-8333-333333333333', '11111111-1111-4111-8111-111111111111', 'apple');
INSERT INTO auth.schema_migrations VALUES ('20240101000000');
INSERT INTO auth.refresh_tokens (token) VALUES ('a');
CREATE TYPE public."Kind" AS ENUM ('call', 'text');
$app_objects
INSERT INTO public._prisma_migrations VALUES ('m1', '0001_baseline');
INSERT INTO public."Friend" VALUES ('f1', 'Zelda', 'call'), ('f2', 'Cleo', NULL);
INSERT INTO pgboss.job VALUES ('j1', 'daily-nudges');
SQL
docker exec -e PGPASSWORD="$password" "$pg" pg_dump -h 127.0.0.1 -U postgres -d production --format=custom --no-owner \
  --no-privileges --schema=public --schema=pgboss --schema=auth --exclude-table-data=auth.schema_migrations >"$work/nudge.dump"

# make_staging <database> [auth.refresh_tokens' sequence value; never used if left out]: the same Apple account under another id (an email
# clash), a test user, newer Auth migrations (which must stay), the same objects plus a newer table and enum value, a
# waiting job, and the agent's user set up as ops/staging/agent-role.sql does.
make_staging() {
  sql "$1" <<SQL
$auth_tables
ALTER SCHEMA auth OWNER TO supabase_auth_admin;
ALTER TABLE auth.users OWNER TO supabase_auth_admin;
ALTER TABLE auth.identities OWNER TO supabase_auth_admin;
ALTER TABLE auth.schema_migrations OWNER TO supabase_auth_admin;
ALTER TABLE auth.refresh_tokens OWNER TO supabase_auth_admin;
GRANT USAGE ON SCHEMA auth TO app_owner;
GRANT SELECT, INSERT, DELETE ON ALL TABLES IN SCHEMA auth TO app_owner;
GRANT SELECT, UPDATE ON ALL SEQUENCES IN SCHEMA auth TO app_owner;
INSERT INTO auth.users VALUES ('44444444-4444-4444-8444-444444444444', 'tim@example.test'),
                              ('55555555-5555-4555-8555-555555555555', 'test-user@example.test');
INSERT INTO auth.identities VALUES ('66666666-6666-4666-8666-666666666666', '44444444-4444-4444-8444-444444444444', 'apple');
INSERT INTO auth.schema_migrations VALUES ('20240101000000'), ('20250101000000');
ALTER SCHEMA public OWNER TO app_owner;
SQL
  owner_sql "$1" <<SQL
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO nudge_agent;
CREATE TYPE public."Kind" AS ENUM ('call', 'text', 'meet');
$app_objects
CREATE TABLE public."Newer" (id text PRIMARY KEY);
INSERT INTO public._prisma_migrations VALUES ('m1', '0001_baseline'), ('m2', '0002_newer');
INSERT INTO public."Newer" VALUES ('n1');
INSERT INTO pgboss.job VALUES ('j9', 'staging-only');
REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON public._prisma_migrations FROM nudge_agent;
SQL
  # An ordinary trigger, like Supabase's own on auth: if triggers weren't off during the load, it would stop it.
  sql "$1" <<'SQL'
CREATE FUNCTION auth.no_inserts() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN RAISE EXCEPTION ''trigger ran''; END';
CREATE TRIGGER no_inserts BEFORE INSERT ON auth.users FOR EACH ROW EXECUTE FUNCTION auth.no_inserts();
SQL
  if [ -n "${2:-}" ]; then sql "$1" <<<"SELECT FROM setval('auth.refresh_tokens_id_seq', $2)" >/dev/null; fi
}
make_staging staging
check "the restore succeeds" restore_dump "$work" "postgresql://app_owner:$owner_password@$pg:5432/staging" --network "$net"
check "staging has exactly the dump's accounts" \
  is staging "SELECT string_agg(email, ',' ORDER BY email) FROM auth.users" "ben@example.test,tim@example.test"
check "and the dump's identities" \
  is staging "SELECT string_agg(user_id::text, ',') FROM auth.identities" "11111111-1111-4111-8111-111111111111"
check "Auth's own migration history stays" is staging "SELECT count(*) FROM auth.schema_migrations" 2
check "the dump's app rows and enum are back" \
  is staging "SELECT string_agg(name || ':' || coalesce(kind::text, '-'), ',' ORDER BY id) FROM public.\"Friend\"" "Zelda:call,Cleo:-"
check "and its view, sequence and function" \
  is staging "SELECT (SELECT count(*) FROM public.friend_names) || ',' || nextval('public.counter') || ',' || public.touch()" "2,1,1"
check "the migration history is the dump's" \
  is staging "SELECT string_agg(migration_name, ',') FROM public._prisma_migrations" "0001_baseline"
check "staging's newer table is gone" is staging "SELECT count(*) FROM pg_tables WHERE tablename = 'Newer'" 0
check "the job queue is the dump's" is staging "SELECT string_agg(id, ',') FROM pgboss.job" "j1"
check "the agent's user still can't write the migration history" \
  is staging "SELECT has_table_privilege('nudge_agent', 'public._prisma_migrations', 'INSERT')" f
check "but can write app tables" is staging "SELECT has_table_privilege('nudge_agent', 'public.\"Friend\"', 'INSERT')" t
check "auth's never-used sequence moved past the restored row" \
  is staging "INSERT INTO auth.refresh_tokens (token) VALUES ('new') RETURNING id" 2

echo "# a restore that fails partway changes nothing"
make_staging broken 1000
# A trigger that still runs during the load (ENABLE ALWAYS) adds a row for each account, so the load completes and
# only the last check, the row counts, fails: after the point where the dump would have set auth's sequences.
sql broken <<'SQL'
CREATE FUNCTION auth.extra_identity() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN
  INSERT INTO auth.identities VALUES (gen_random_uuid(), NEW.id, ''extra''); RETURN NEW; END';
CREATE TRIGGER extra_identity AFTER INSERT ON auth.users FOR EACH ROW EXECUTE FUNCTION auth.extra_identity();
ALTER TABLE auth.users ENABLE ALWAYS TRIGGER extra_identity;
SQL
fails_on_counts() { # the restore fails, and because of the row-count check
  ! restore_dump "$work" "postgresql://app_owner:$owner_password@$pg:5432/broken" --network "$net" >"$work/out" 2>&1 &&
    grep -q "auth.identities has 3 rows, the dump has 1" "$work/out"
}
check "the restore fails, at the row-count check" fails_on_counts
check "staging's accounts are untouched" is broken "SELECT count(*) FROM auth.users" 2
check "staging's newer table is still there" is broken "SELECT count(*) FROM public.\"Newer\"" 1
check "staging's job queue is untouched" is broken "SELECT string_agg(id, ',') FROM pgboss.job" "j9"
check "auth's sequence didn't move back" is broken "SELECT last_value FROM auth.refresh_tokens_id_seq" 1000

[ "$failures" -eq 0 ] && echo "All restore checks passed." || { echo "$failures check(s) failed."; exit 1; }
