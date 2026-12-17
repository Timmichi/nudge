#!/usr/bin/env bash
# Proves ops/staging/agent-role.sql does what plan.md says, in a throwaway Postgres 17 set up like Supabase:
# the admin role "postgres" can create roles but isn't a superuser, the database has an auth schema with
# accounts, and anon/authenticated roles exist. Nothing here touches staging or production.
#
# Expected answers come from plan.md ("The agent's database user"): nudge_agent reads and writes the app's tables,
# today's and future ones; runs no DDL; can't see auth; can't write Prisma's migration history.
# Needs Docker. Usage: ops/staging/test-agent-role.sh
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
container="nudge-agent-role-test-$$"
failures=0

docker run --rm -d --name "$container" -e POSTGRES_PASSWORD=throwaway-superuser public.ecr.aws/docker/library/postgres:17-alpine >/dev/null
trap 'docker rm -f "$container" >/dev/null 2>&1 || true' EXIT
# Over TCP: while the image initialises, a temporary server listens on the socket only, then restarts.
for attempt in $(seq 1 120); do
  docker exec "$container" pg_isready -h 127.0.0.1 -U postgres -q 2>/dev/null && break
  if [ "$attempt" -eq 120 ]; then echo "Postgres didn't start within 60 s:"; docker logs "$container"; exit 1; fi
  sleep 0.5
done

# psql as a role, in the app database. Prints only the result; errors go to stderr.
sql() { local role=$1; shift; docker exec -i -e PGPASSWORD=pw "$container" psql -h 127.0.0.1 -U "$role" -d app -v ON_ERROR_STOP=1 -qAt "$@"; }
superuser() { docker exec -i "$container" psql -U postgres -d "${1:-app}" -v ON_ERROR_STOP=1 -qAt; }

# Supabase's shape: "postgres" there is an admin, not a superuser. Here a non-superuser "admin" plays it.
docker exec -i "$container" psql -U postgres -v ON_ERROR_STOP=1 -q <<'SQL'
create role admin login createrole password 'pw';
create role anon nologin;
create role authenticated nologin;
create database app owner admin;
SQL
superuser app <<'SQL'
create schema auth;
create table auth.users (id uuid primary key, email text);
grant usage on schema auth to authenticated;
SQL
# Before the script: an app table and Prisma's history, made by the role that runs migrations.
sql admin <<'SQL'
create table friends (id serial primary key, name text not null);
insert into friends (name) values ('Noah');
create table _prisma_migrations (id text primary key, migration_name text);
SQL

# Run the script twice: it must be safe to run again.
sql admin -f - < "$here/agent-role.sql" >/dev/null
check_row=$(sql admin -F ' ' -f - < "$here/agent-role.sql" | tail -n 1)

# A table the migrations add after the script ran.
sql admin -c "create table promises (id serial primary key, what text);"
# The founder's dashboard step: login on, with a password.
superuser app <<< "alter role nudge_agent login password 'pw';"

# A refusal only counts if Postgres refused for lack of privilege ("permission denied" / "must be owner"), not
# because of a typo or a lost connection; the error is printed either way.
expect() {   # expect <allowed|refused> <description> <sql>
  local want=$1 what=$2 statement=$3 got error
  if error=$(sql nudge_agent -c "$statement" 2>&1 >/dev/null); then got=allowed
  elif grep -q -E "permission denied|must be owner" <<<"$error"; then got=refused
  else got="failed for another reason"; fi
  if [ "$got" = "$want" ]; then echo "ok    $what: $got"
  else echo "FAIL  $what: $got, expected $want${error:+ ($(head -n 1 <<<"$error"))}"; failures=$((failures + 1)); fi
}

expect allowed "read an app table"                 "select * from friends"
expect allowed "add a row"                         "insert into friends (name) values ('Ava')"
expect allowed "change a row"                      "update friends set name = 'Ava B' where name = 'Ava'"
expect allowed "delete a row"                      "delete from friends where name = 'Ava B'"
expect allowed "write a table made after the script" "insert into promises (what) values ('call')"
expect allowed "read Prisma's migration history"   "select * from _prisma_migrations"
expect refused "create a table"                    "create table spare (id int)"
expect refused "empty a table"                     "truncate friends"
expect refused "empty a table made after the script" "truncate promises"
expect refused "create a schema"                   "create schema spare"
expect refused "read accounts (auth.users)"        "select * from auth.users"
expect refused "write Prisma's migration history"  "insert into _prisma_migrations values ('x', 'y')"
expect refused "act as another role"               "set role authenticated"

# The script's own check, after the second run and before login was turned on (README, step 3). Here the
# migrations' role is "admin"; on staging it's "postgres".
want="admin t t f f f t f f f f f"
if [ "$check_row" = "$want" ]; then echo "ok    the script's check: $check_row"
else echo "FAIL  the script's check: '$check_row', expected '$want'"; failures=$((failures + 1)); fi

[ "$failures" -eq 0 ] && echo "All agent role checks passed." || { echo "$failures agent role check(s) failed."; exit 1; }
