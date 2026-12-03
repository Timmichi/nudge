#!/bin/sh
# The encrypted database dump (spec 001 S3, plan.md "Backups and rollback" and P2, task 28), adapted from the old
# app's nightly job. A Railway cron service in the production project runs it on the service's cron schedule:
# daily while production is on Supabase's free plan (no automatic backups), weekly once it's on Pro. The schedule
# is that one setting; nothing here depends on it. Each run:
#   1. pg_dump, in one snapshot, our schemas (public: Prisma's tables; pgboss: the job queue) and the auth schema,
#      so accounts survive a total loss (auth.schema_migrations' rows are left out: a new Supabase project has its
#      own, and README.md's restore keeps only auth's data);
#   2. checks pg_restore can read the dump;
#   3. encrypts it with age to the founder's public key (only the public key is here: nothing in this job can
#      read a backup);
#   4. uploads it to the private R2 bucket as dumps/<UTC time>.dump.age and reads back its size.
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

# A tool's error, on one line and at most 200 characters. libpq and the AWS CLI never print passwords or secret
# keys; the URL and the secret are removed anyway, in case one ever does. They're matched as plain text read from
# the environment (never as a pattern), so no character in them can break the match or get printed by it.
detail() {
  awk '
    function scrub(s, t,   i) {
      while (t != "" && (i = index(s, t)) > 0) s = substr(s, 1, i - 1) "<redacted>" substr(s, i + length(t))
      return s
    }
    { all = all " " $0 }
    END { print substr(scrub(scrub(all, ENVIRON["DATABASE_URL"]), ENVIRON["R2_SECRET_ACCESS_KEY"]), 2, 200) }
  ' "$1"
}

# A command that failed timed out if timeout(1) says so (143 from BusyBox, 124 from GNU) or if it ran to the limit:
# a tool that catches timeout's SIGTERM exits with its own status (pg_dump exits 1).
timed_out() { # timed_out <status> <start, seconds since epoch> <limit>
  [ "$1" -eq 143 ] || [ "$1" -eq 124 ] || [ $(($(date +%s) - $2)) -ge "$3" ]
}

# bounded <seconds> <what> <command…>: runs the command, and fails the step if it errs or runs past its time
# limit (a stalled connection or transfer must not hold the run open). Its stderr goes to $work/err.
bounded() {
  limit=$1 what=$2
  shift 2
  status=0 start=$(date +%s)
  timeout "$limit" "$@" 2>"$work/err" || status=$?
  [ "$status" -eq 0 ] && return 0
  timed_out "$status" "$start" "$limit" && fail "${what} timed out after ${limit} s"
  fail "${what} failed: $(detail "$work/err")"
}

step="config"
for v in DATABASE_URL BACKUP_AGE_RECIPIENT R2_ACCOUNT_ID R2_BUCKET R2_ACCESS_KEY_ID R2_SECRET_ACCESS_KEY; do
  eval "val=\${$v:-}"
  [ -n "$val" ] || fail "$v is not set"
done
case "$BACKUP_AGE_RECIPIENT" in age1*) ;; *) fail "BACKUP_AGE_RECIPIENT is not an age public key" ;; esac
endpoint=${R2_ENDPOINT:-"https://${R2_ACCOUNT_ID}.r2.cloudflarestorage.com"}
export DATABASE_URL R2_SECRET_ACCESS_KEY
work=$(mktemp -d)
# Time limits in seconds. The dump's can be raised as the database grows; the test lowers it.
dump_limit=${BACKUP_DUMP_TIMEOUT:-3600}

step="connect"
# -X: no ~/.psqlrc. The error says why (wrong password, SSL, no route), with the URL removed.
status=0 start=$(date +%s)
server_num=$(PGCONNECT_TIMEOUT=30 timeout 60 psql -XAtq --dbname="$DATABASE_URL" -c "SHOW server_version_num" \
  2>"$work/err") || status=$?
if [ "$status" -ne 0 ]; then
  timed_out "$status" "$start" 60 && fail "can't reach the database: timed out after 60 s"
  fail "can't reach the database: $(detail "$work/err")"
fi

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
# One pg_dump is one snapshot, so app rows and accounts always come from the same moment.
bounded "$dump_limit" pg_dump pg_dump --format=custom --no-owner --no-privileges \
  --schema=public --schema=pgboss --schema=auth --exclude-table-data=auth.schema_migrations \
  --dbname="$DATABASE_URL" --file="$work/nudge.dump"
# A dump pg_restore can't read is no backup.
pg_restore --list "$work/nudge.dump" >/dev/null 2>"$work/err" || fail "the dump doesn't read back: $(detail "$work/err")"

step="encrypt"
age --encrypt --recipient "$BACKUP_AGE_RECIPIENT" --output "$work/nudge.dump.age" "$work/nudge.dump" 2>"$work/err" \
  || fail "age failed: $(detail "$work/err")"
rm -f "$work/nudge.dump"
bytes=$(wc -c <"$work/nudge.dump.age" | tr -d ' ')
[ "$bytes" -gt 0 ] || fail "the encrypted dump is empty"

step="upload"
# The time is in the name, so a second run on the same day (say, "Run now") never replaces an earlier backup.
key="dumps/$(date -u +%Y-%m-%dT%H%M%SZ).dump.age"
export AWS_ACCESS_KEY_ID="$R2_ACCESS_KEY_ID" AWS_SECRET_ACCESS_KEY="$R2_SECRET_ACCESS_KEY" AWS_DEFAULT_REGION=auto
# R2 rejects the AWS CLI's newer default checksum headers. Against R2 the CLI keeps its default addressing, as
# the old app's job ran; only an overridden endpoint (the test's stand-in, a plain host name) uses path-style.
export AWS_REQUEST_CHECKSUM_CALCULATION=when_required AWS_RESPONSE_CHECKSUM_VALIDATION=when_required
export AWS_CONFIG_FILE="$work/aws-config"
: >"$AWS_CONFIG_FILE"
if [ -n "${R2_ENDPOINT:-}" ]; then printf '[default]\ns3 =\n    addressing_style = path\n' >"$AWS_CONFIG_FILE"; fi
aws_limits="--cli-connect-timeout 30 --cli-read-timeout 300"
# shellcheck disable=SC2086 # aws_limits is two flags with their values.
bounded 1800 "upload of ${key}" aws s3 cp $aws_limits --only-show-errors --endpoint-url "$endpoint" \
  "$work/nudge.dump.age" "s3://${R2_BUCKET}/${key}"
# Read it back: the object is there, at the size we sent.
status=0 start=$(date +%s)
# shellcheck disable=SC2086
got=$(timeout 120 aws s3api head-object $aws_limits --endpoint-url "$endpoint" --bucket "$R2_BUCKET" --key "$key" \
  --query ContentLength --output text 2>"$work/err") || status=$?
if [ "$status" -ne 0 ]; then
  timed_out "$status" "$start" 120 && fail "reading back ${key} timed out after 120 s"
  fail "${key} isn't there after upload: $(detail "$work/err")"
fi
[ "$got" = "$bytes" ] || fail "${key} is ${got} bytes in the bucket, sent ${bytes}"

step="done"
echo "BACKUP_OK key=${key} bytes=${bytes}"
