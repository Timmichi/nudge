#!/usr/bin/env bash
# Proves the dump job end to end with throwaway containers, never a real database, bucket or key:
#   - Postgres 17 shaped like Supabase: our schemas owned by a role that isn't a superuser, and an auth schema
#     owned by another role, which grants that role read access (as Supabase's postgres role has);
#   - rclone's S3 server standing in for Cloudflare R2;
#   - an age key pair made at runtime and deleted at the end.
# Then: a good run uploads an object that decrypts and restores into a fresh database with the same rows; each
# failure prints the right BACKUP_FAILED line; every run prints exactly one line; no run prints a password or key.
#
#   ops/backup/test-backup.sh          (needs docker; CI runs it in the api-integration job)
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
run_id="nudge-backup-test-$$"
net="$run_id"
pg="$run_id-pg"
s3="$run_id-s3"
image="nudge-backup:test-$$"
old_image="nudge-backup:test-old-$$"
# Pinned by digest: Postgres 17.12 (Alpine), rclone 1.76.0.
postgres_image="postgres:17-alpine@sha256:f9cf3e1f0066f0eb0c48707d864f0ac5941e9ff454a072077d97a4d278d07d73"
rclone_image="rclone/rclone:1.76.0@sha256:7cbeec24a44f206067597c0368be4de90ae19a64d5113c7d1938bd737a81e466"
db_password="db-pass-$RANDOM$RANDOM"
# Regex characters and a "[" (percent-encoded in the URL): the error-scrubbing must treat secrets as plain text.
odd_suffix="$RANDOM$RANDOM"
odd_password="p.a*s+s[x$odd_suffix"
odd_password_url="$odd_password"   # a raw "[" in the URL, which libpq accepts in the password
s3_key_id="test-key-id"
s3_secret="s3-secret-$RANDOM$RANDOM"
bucket="nudge-backups"
work=$(mktemp -d)
mkdir -p "$work/s3/$bucket" "$work/fake"

cleanup() {
  docker rm -f "$pg" "$s3" >/dev/null 2>&1 || true
  docker network rm "$net" >/dev/null 2>&1 || true
  docker image rm -f "$image" "$old_image" >/dev/null 2>&1 || true
  rm -rf "$work"
}
trap cleanup EXIT

ok() { echo "ok - $1"; }
die() {
  echo "not ok - $1" >&2
  exit 1
}
psql_as() { docker exec -i -e PGPASSWORD="$db_password" "$pg" psql -h 127.0.0.1 -U "$1" -d "$2" -v ON_ERROR_STOP=1 -qtAX; }

echo "# images and containers"
docker build -q -t "$image" "$here" >/dev/null
docker network create "$net" >/dev/null
docker run -d --name "$pg" --network "$net" -e POSTGRES_PASSWORD="$db_password" "$postgres_image" >/dev/null
# rclone serves the folder as S3; the bucket is a subfolder. It runs as this user so the test can read the files.
docker run -d --name "$s3" --network "$net" --user "$(id -u):$(id -g)" -v "$work/s3:/data" "$rclone_image" \
  serve s3 --addr :8080 --auth-key "$s3_key_id,$s3_secret" /data >/dev/null
for _ in $(seq 1 60); do
  docker exec "$pg" pg_isready -h 127.0.0.1 -U postgres >/dev/null 2>&1 && break
  sleep 1
done
docker exec "$pg" pg_isready -h 127.0.0.1 -U postgres >/dev/null || die "Postgres didn't start within 60 s"
s3_ready() {
  docker run --rm --network "$net" -e AWS_ACCESS_KEY_ID="$s3_key_id" -e AWS_SECRET_ACCESS_KEY="$s3_secret" \
    -e AWS_DEFAULT_REGION=auto --entrypoint aws "$image" s3 ls --endpoint-url "http://$s3:8080" >/dev/null 2>&1
}
for _ in $(seq 1 30); do s3_ready && break; sleep 1; done
s3_ready || die "the S3 stand-in didn't start within 30 s"
ok "Postgres $(psql_as postgres postgres <<<'SHOW server_version'), $(docker run --rm --entrypoint pg_dump "$image" --version), S3 stand-in up"

echo "# a database shaped like Supabase"
psql_as postgres postgres <<SQL
CREATE ROLE app_owner LOGIN PASSWORD '$db_password';          -- stands in for Supabase's postgres (no superuser)
CREATE ROLE supabase_auth_admin NOLOGIN;
CREATE ROLE no_auth_access LOGIN PASSWORD '$odd_password';    -- for the "can't read auth" failure
CREATE DATABASE nudge OWNER app_owner;
CREATE DATABASE restored;
SQL
psql_as postgres nudge <<'SQL'
CREATE SCHEMA auth AUTHORIZATION supabase_auth_admin;
CREATE TABLE auth.users (id uuid PRIMARY KEY, email text NOT NULL);
CREATE TABLE auth.identities (id uuid PRIMARY KEY, user_id uuid NOT NULL REFERENCES auth.users, provider text NOT NULL);
ALTER TABLE auth.users OWNER TO supabase_auth_admin;
ALTER TABLE auth.identities OWNER TO supabase_auth_admin;
GRANT USAGE ON SCHEMA auth TO app_owner;
GRANT SELECT ON ALL TABLES IN SCHEMA auth TO app_owner;
INSERT INTO auth.users VALUES ('11111111-1111-4111-8111-111111111111', 'zelda@example.test'),
                              ('22222222-2222-4222-8222-222222222222', 'ben@example.test');
INSERT INTO auth.identities VALUES ('33333333-3333-4333-8333-333333333333', '11111111-1111-4111-8111-111111111111', 'apple');
-- Supabase Auth's own migration history; a new project has the same rows, so the dump leaves them out.
CREATE TABLE auth.schema_migrations (version text PRIMARY KEY);
ALTER TABLE auth.schema_migrations OWNER TO supabase_auth_admin;
INSERT INTO auth.schema_migrations VALUES ('20240101000000');
GRANT SELECT ON auth.schema_migrations TO app_owner;
ALTER SCHEMA public OWNER TO app_owner;
GRANT CONNECT ON DATABASE nudge TO no_auth_access;
SQL
psql_as app_owner nudge <<'SQL'
CREATE TABLE public."Friend" (id text PRIMARY KEY, "userId" uuid NOT NULL, name text NOT NULL);
INSERT INTO public."Friend" VALUES ('f1', '11111111-1111-4111-8111-111111111111', 'Zelda Backuptest'),
                                   ('f2', '11111111-1111-4111-8111-111111111111', 'Cleo Park');
CREATE SCHEMA pgboss;
CREATE TABLE pgboss.job (id text PRIMARY KEY, name text NOT NULL);
INSERT INTO pgboss.job VALUES ('j1', 'daily-nudges');
GRANT USAGE ON SCHEMA public, pgboss TO no_auth_access;
GRANT SELECT ON ALL TABLES IN SCHEMA public, pgboss TO no_auth_access;
SQL
# The restore target is a fresh Supabase project: auth's tables exist, empty except Auth's own migration history.
psql_as postgres restored <<'SQL'
CREATE SCHEMA auth;
CREATE TABLE auth.users (id uuid PRIMARY KEY, email text NOT NULL);
CREATE TABLE auth.identities (id uuid PRIMARY KEY, user_id uuid NOT NULL REFERENCES auth.users, provider text NOT NULL);
CREATE TABLE auth.schema_migrations (version text PRIMARY KEY);
INSERT INTO auth.schema_migrations VALUES ('20240101000000');
SQL
ok "our schemas (public, pgboss) and auth's rows seeded"

echo "# a throwaway age key"
# Printed to stdout and saved here, so the file belongs to this user on Linux too (not to the container's root).
docker run --rm --entrypoint age-keygen "$image" 2>/dev/null >"$work/key.txt"
recipient=$(sed -n 's/^# public key: //p' "$work/key.txt")
age_secret=$(grep '^AGE-SECRET-KEY-' "$work/key.txt")
[[ $recipient == age1* && -n $age_secret ]] || die "age-keygen made no key pair"
ok "throwaway key pair made"

all_output="$work/all-output.txt"
: >"$all_output"
# backup [docker options...] -- [env overrides...]: runs the job, keeps its output, returns its exit code.
backup() {
  local opts=() envs=(
    -e DATABASE_URL="postgresql://app_owner:$db_password@$pg:5432/nudge"
    -e BACKUP_AGE_RECIPIENT="$recipient"
    -e R2_ACCOUNT_ID=not-used -e R2_BUCKET="$bucket" -e R2_ENDPOINT="http://$s3:8080"
    -e R2_ACCESS_KEY_ID="$s3_key_id" -e R2_SECRET_ACCESS_KEY="$s3_secret"
  )
  while [[ $# -gt 0 && $1 != -- ]]; do opts+=("$1"); shift; done
  [[ $# -gt 0 ]] && shift
  local img="$image"
  while [[ $# -gt 0 ]]; do
    if [[ $1 == image=* ]]; then img=${1#image=}; else envs+=(-e "$1"); fi
    shift
  done
  local status=0
  out=$(docker run --rm --network "$net" ${opts[@]+"${opts[@]}"} "${envs[@]}" "$img" 2>&1) || status=$?
  printf '%s\n' "$out" >>"$all_output"
  [[ $(printf '%s\n' "$out" | wc -l | tr -d ' ') == 1 ]] || die "expected exactly one line, got: $out"
  return "$status"
}
expect_failure() { # expect_failure <step> <reason fragment> <what> [backup args...]
  local step=$1 fragment=$2 what=$3
  shift 3
  if backup "$@"; then die "$what: the job didn't fail: $out"; fi
  [[ $out == "BACKUP_FAILED step=$step reason="*"$fragment"* ]] || die "$what: wrong line: $out"
  ok "$what: $out"
}

echo "# a good run"
backup || die "the backup failed: $out"
[[ $out =~ ^BACKUP_OK\ key=dumps/[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{6}Z\.dump\.age\ bytes=[0-9]+$ ]] || die "not a BACKUP_OK line: $out"
ok "$out"
object="$work/s3/$bucket/${out#BACKUP_OK key=}"
object=${object% bytes=*}
[[ -s $object ]] || die "no object in the bucket at $object"
[[ $(wc -c <"$object" | tr -d ' ') == "${out##*bytes=}" ]] || die "the object's size isn't the reported one"
ok "the object is in the bucket, at the reported size"
head -c 22 "$object" | grep -q "age-encryption.org" || die "the object isn't an age file"
if grep -a -q -e "Zelda Backuptest" -e "zelda@example.test" "$object"; then die "a name or email is readable in the object"; fi
ok "the object is encrypted: no name or email readable in it"

echo "# decrypt and restore into a fresh database (README.md's restore steps)"
cp "$object" "$work/nudge.dump.age"
mkdir -p "$work/restore"
docker run --rm --entrypoint age -v "$work:/out" "$image" \
  --decrypt --identity /out/key.txt --output /out/restore/nudge.dump /out/nudge.dump.age
restore_url="postgresql://postgres:$db_password@$pg:5432/restored"
# The new project already has the public and auth schemas and auth's tables: keep our schemas whole, and of auth
# only its data and sequence values.
docker run --rm --entrypoint pg_restore -v "$work/restore:/in" "$image" --list /in/nudge.dump \
  | awk '/ SCHEMA - (public|auth) / { next } / auth / && !/ (TABLE DATA|SEQUENCE SET) auth / { next } { print }' \
    >"$work/restore/nudge.list"
# Supabase's own restore loads data with triggers off (session_replication_role = replica).
docker run --rm --network "$net" -e PGOPTIONS="-c session_replication_role=replica" --entrypoint pg_restore \
  -v "$work/restore:/in" "$image" --no-owner --no-privileges --exit-on-error --use-list=/in/nudge.list \
  --dbname="$restore_url" /in/nudge.dump
counts() { psql_as postgres "$1" <<<"SELECT (SELECT count(*) FROM public.\"Friend\") || ' ' || (SELECT count(*) FROM pgboss.job) || ' ' || (SELECT count(*) FROM auth.users) || ' ' || (SELECT count(*) FROM auth.identities)"; }
[[ $(counts nudge) == "2 1 2 1" ]] || die "the source has unexpected counts: $(counts nudge)"
[[ $(counts restored) == "$(counts nudge)" ]] || die "row counts differ: source $(counts nudge), restored $(counts restored)"
[[ $(psql_as postgres restored <<<"SELECT name FROM public.\"Friend\" WHERE id = 'f1'") == "Zelda Backuptest" ]] || die "a restored friend reads differently"
[[ $(psql_as postgres restored <<<"SELECT email FROM auth.users WHERE id = '11111111-1111-4111-8111-111111111111'") == "zelda@example.test" ]] || die "a restored account reads differently"
ok "restored: friends, jobs, accounts and identities match (2 1 2 1), and rows read back the same"

echo "# fails loudly, one line each"
expect_failure config "R2_BUCKET is not set" "a missing setting" -- R2_BUCKET=
expect_failure config "BACKUP_AGE_RECIPIENT is not an age public key" "a bad recipient" -- BACKUP_AGE_RECIPIENT=not-a-key
expect_failure connect "can't reach the database: " "the database unreachable" \
  -- DATABASE_URL="postgresql://app_owner:$db_password@no-such-host:5432/nudge"
expect_failure connect "password authentication failed" "a wrong password" \
  -- DATABASE_URL="postgresql://app_owner:wrong-$db_password@$pg:5432/nudge"
expect_failure dump "pg_dump failed: " "a role that can't read auth (odd password characters)" \
  -- DATABASE_URL="postgresql://no_auth_access:$odd_password_url@$pg:5432/nudge"
# An unreadable dump: a stand-in pg_dump that writes garbage (the real one answers --version).
cat >"$work/fake/pg_dump" <<'SH'
#!/bin/sh
[ "$1" = "--version" ] && exec /usr/bin/pg_dump "$@"
for a in "$@"; do case "$a" in --file=*) echo "not a dump" >"${a#--file=}" ;; esac; done
SH
chmod +x "$work/fake/pg_dump"
expect_failure dump "the dump doesn't read back" "an unreadable dump" \
  -v "$work/fake:/fake:ro" -- PATH=/fake:/usr/local/bin:/usr/bin:/bin
# A stalled dump: a stand-in pg_dump that never finishes, against a 3-second limit. Like the real pg_dump, it
# catches timeout's SIGTERM and exits 1, so the job must tell a timeout by the time, not by the status.
cat >"$work/fake/pg_dump" <<'SH'
#!/bin/sh
[ "$1" = "--version" ] && exec /usr/bin/pg_dump "$@"
trap 'echo "pg_dump: terminated by user" >&2; exit 1' TERM
sleep 60 &
wait
SH
chmod +x "$work/fake/pg_dump"
expect_failure dump "pg_dump timed out after 3 s" "a stalled dump" \
  -v "$work/fake:/fake:ro" -- PATH=/fake:/usr/local/bin:/usr/bin:/bin BACKUP_DUMP_TIMEOUT=3
expect_failure upload "upload of dumps/" "the bucket refusing the upload" -- R2_SECRET_ACCESS_KEY=wrong-secret
# A size mismatch: a stand-in aws that answers the read-back with the wrong size.
rm -f "$work/fake/pg_dump"
cat >"$work/fake/aws" <<'SH'
#!/bin/sh
for a in "$@"; do [ "$a" = "head-object" ] && { echo 1; exit 0; }; done
exec /usr/bin/aws "$@"
SH
chmod +x "$work/fake/aws"
expect_failure upload "bytes in the bucket, sent " "a size mismatch after upload" \
  -v "$work/fake:/fake:ro" -- PATH=/fake:/usr/local/bin:/usr/bin:/bin
docker build -q --build-arg PG_MAJOR=16 --build-arg PG_CLIENT_VERSION=16.16-r0 -t "$old_image" "$here" >/dev/null
expect_failure version "pg_dump 16 is older than the server (17)" "pg_dump 16 against Postgres 17" -- "image=$old_image"

echo "# no secret in any output"
for secret in "$db_password" "$odd_password" "$odd_password_url" "$s3_secret" "$age_secret"; do
  if grep -q -F "$secret" "$all_output"; then die "an output holds a secret"; fi
done
ok "no run printed the database password, the bucket secret or the age private key"
echo "# all good"
