#!/bin/sh
# The encrypted database dump (spec 001 S3, plan.md "Backups and rollback" and P2, task 28), adapted from the old
# app's nightly job. A Railway cron service in the production project runs it on the service's cron schedule:
# daily while production is on Supabase's free plan (no automatic backups), weekly once it's on Pro. The schedule
# is that one setting; nothing here depends on it. Each run:
#   1. pg_dump our schemas (public: Prisma's tables; pgboss: the job queue) with their data, and the auth
#      schema's data only (accounts survive a total loss; a new Supabase project already has auth's tables);
#   2. checks pg_restore can read both dumps;
#   3. packs them into one tar and encrypts it with age to the founder's public key (only the public key is
#      here: nothing in this job can read a backup);
#   4. uploads it to the private R2 bucket as dumps/<UTC date>.tar.age and reads back its size.
#
# It prints exactly one line: "BACKUP_OK key=… bytes=…" on stdout, or "BACKUP_FAILED step=… reason=…" on stderr
# with a non-zero exit, so the Railway run shows as failed. Neither line ever holds a password, a key, or the
# database URL.
#
# Env: DATABASE_URL (Supabase's session pooler), BACKUP_AGE_RECIPIENT (age1…), R2_ACCOUNT_ID, R2_BUCKET,
# R2_ACCESS_KEY_ID, R2_SECRET_ACCESS_KEY. R2_ENDPOINT overrides https://<account>.r2.cloudflarestorage.com
# (the local test points it at a stand-in).
set -eu

step="start"
reported=""
work=""
fail() {
  reported=1
  echo "BACKUP_FAILED step=${step} reason=$1" >&2
  exit 1
}
# Anything that stops the script without fail() still gets its one line.
finish() {
  status=$?
  [ -n "$work" ] && rm -rf "$work"
  if [ "$status" -ne 0 ] && [ -z "$reported" ]; then
    echo "BACKUP_FAILED step=${step} reason=unexpected error (exit ${status})" >&2
  fi
}
trap finish EXIT

# A tool's error, on one line and short. libpq and the AWS CLI never print passwords or secret keys; the URL and
# the secret are removed anyway, in case one ever does.
detail() {
  tr '\n' ' ' <"$1" | sed -e "s#${DATABASE_URL}#<database url>#g" -e "s#${R2_SECRET_ACCESS_KEY:-<none>}#<secret>#g" | cut -c1-200
}

step="config"
for v in DATABASE_URL BACKUP_AGE_RECIPIENT R2_ACCOUNT_ID R2_BUCKET R2_ACCESS_KEY_ID R2_SECRET_ACCESS_KEY; do
  eval "val=\${$v:-}"
  [ -n "$val" ] || fail "$v is not set"
done
case "$BACKUP_AGE_RECIPIENT" in age1*) ;; *) fail "BACKUP_AGE_RECIPIENT is not an age public key" ;; esac
endpoint=${R2_ENDPOINT:-"https://${R2_ACCOUNT_ID}.r2.cloudflarestorage.com"}
work=$(mktemp -d)

step="connect"
# -X: no ~/.psqlrc. stderr is dropped: a connection error can quote the host and user.
server_num=$(psql -XAtq --dbname="$DATABASE_URL" -c "SHOW server_version_num" 2>/dev/null) || fail "can't reach the database"

step="version"
# pg_dump refuses a server newer than itself. Say so plainly, before dumping anything.
client_major=$(pg_dump --version | sed -n 's/^pg_dump (PostgreSQL) \([0-9][0-9]*\).*/\1/p')
case "$client_major" in '' | *[!0-9]*) fail "can't read the pg_dump version" ;; esac
case "$server_num" in '' | *[!0-9]*) fail "can't read the server version" ;; esac
server_major=$((server_num / 10000))
if [ "$client_major" -lt "$server_major" ]; then
  fail "pg_dump ${client_major} is older than the server (${server_major}); bump PG_MAJOR in the Dockerfile"
fi

step="dump"
pg_dump --format=custom --no-owner --no-privileges --schema=public --schema=pgboss \
  --dbname="$DATABASE_URL" --file="$work/app.dump" 2>"$work/err" || fail "pg_dump of our schemas failed: $(detail "$work/err")"
pg_dump --format=custom --no-owner --no-privileges --data-only --schema=auth \
  --dbname="$DATABASE_URL" --file="$work/auth-data.dump" 2>"$work/err" || fail "pg_dump of auth's data failed: $(detail "$work/err")"
# A dump pg_restore can't read is no backup.
for f in app.dump auth-data.dump; do
  pg_restore --list "$work/$f" >/dev/null 2>"$work/err" || fail "$f doesn't read back: $(detail "$work/err")"
done

step="encrypt"
tar -cf "$work/backup.tar" -C "$work" app.dump auth-data.dump || fail "tar failed"
rm -f "$work/app.dump" "$work/auth-data.dump"
age --encrypt --recipient "$BACKUP_AGE_RECIPIENT" --output "$work/backup.tar.age" "$work/backup.tar" 2>"$work/err" \
  || fail "age failed: $(detail "$work/err")"
rm -f "$work/backup.tar"
bytes=$(wc -c <"$work/backup.tar.age" | tr -d ' ')
[ "$bytes" -gt 0 ] || fail "the encrypted backup is empty"

step="upload"
key="dumps/$(date -u +%Y-%m-%d).tar.age"
export AWS_ACCESS_KEY_ID="$R2_ACCESS_KEY_ID" AWS_SECRET_ACCESS_KEY="$R2_SECRET_ACCESS_KEY" AWS_DEFAULT_REGION=auto
# R2 rejects the AWS CLI's newer default checksum headers. Against R2 the CLI keeps its default addressing, as
# the old app's job ran; only an overridden endpoint (the test's stand-in, a plain host name) uses path-style.
export AWS_REQUEST_CHECKSUM_CALCULATION=when_required AWS_RESPONSE_CHECKSUM_VALIDATION=when_required
export AWS_CONFIG_FILE="$work/aws-config"
: >"$AWS_CONFIG_FILE"
if [ -n "${R2_ENDPOINT:-}" ]; then printf '[default]\ns3 =\n    addressing_style = path\n' >"$AWS_CONFIG_FILE"; fi
aws s3 cp --only-show-errors --endpoint-url "$endpoint" "$work/backup.tar.age" "s3://${R2_BUCKET}/${key}" 2>"$work/err" \
  || fail "upload of ${key} failed: $(detail "$work/err")"
# Read it back: the object is there, at the size we sent.
got=$(aws s3api head-object --endpoint-url "$endpoint" --bucket "$R2_BUCKET" --key "$key" \
  --query ContentLength --output text 2>"$work/err") || fail "${key} isn't there after upload: $(detail "$work/err")"
[ "$got" = "$bytes" ] || fail "${key} is ${got} bytes in the bucket, sent ${bytes}"

step="done"
echo "BACKUP_OK key=${key} bytes=${bytes}"
