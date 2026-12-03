#!/usr/bin/env bash
# Tests scripts/write-production-values.sh with made-up values: what it writes, and that a missing or malformed value
# stops it with nothing written. Usage: scripts/test-write-production-values.sh
set -uo pipefail

script="$(cd "$(dirname "$0")" && pwd)/write-production-values.sh"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
failures=0

good=(PRODUCTION_URL=https://api.example.up.railway.app SUPABASE_URL=https://abcd.supabase.co
  SUPABASE_PUBLISHABLE_KEY=sb_publishable_example SENTRY_DSN_IOS=https://0123abcd@o1.ingest.sentry.io/42)

# expect pass|fail <name> [VAR=value...]: runs the script with the good values, overridden by the ones given.
expect() {
  local want=$1 name=$2 got
  shift 2
  rm -f "$work/out.xcconfig"
  if env -i PATH="$PATH" "${good[@]}" "$@" bash "$script" "$work/out.xcconfig" >"$work/log" 2>&1; then
    got=pass
  else
    got=fail
  fi
  if [ "$got" = fail ] && [ -e "$work/out.xcconfig" ]; then got="fail, but it wrote the file"; fi
  if [ "$got" = "$want" ]; then
    echo "ok   $name"
  else
    echo "FAIL $name (expected $want, got $got)"
    sed 's/^/     /' "$work/log"
    failures=$((failures + 1))
  fi
}

# The expected file: every URL written https:/$()/host, because "//" starts a comment in an xcconfig.
expect pass "good values are written"
expected='// Written by scripts/write-production-values.sh for Promote'"'"'s build of Nudge. Never committed.
API_BASE_URL = https:/$()/api.example.up.railway.app
SUPABASE_URL = https:/$()/abcd.supabase.co
SUPABASE_PUBLISHABLE_KEY = sb_publishable_example
SENTRY_DSN = https:/$()/0123abcd@o1.ingest.sentry.io/42'
if [ "$(cat "$work/out.xcconfig" 2>/dev/null)" = "$expected" ]; then
  echo "ok   the file says exactly that, with each URL's // escaped"
else
  echo "FAIL the file's contents:"
  sed 's/^/     /' "$work/out.xcconfig"
  failures=$((failures + 1))
fi

expect fail "a missing API address stops it" PRODUCTION_URL=
expect fail "a plain-http API address stops it" PRODUCTION_URL=http://api.example.up.railway.app
expect fail "an API address with a path stops it" PRODUCTION_URL=https://api.example.up.railway.app/v1
expect pass "an API address with a port is fine" PRODUCTION_URL=https://api.example.com:8443
expect fail "an API address with a port but no host name stops it" PRODUCTION_URL=https://:8443
expect fail "an API address that's only a dot stops it" PRODUCTION_URL=https://.
expect fail "an API address that's only a hyphen stops it" PRODUCTION_URL=https://-
expect fail "a Supabase address with an empty label stops it" SUPABASE_URL=https://abcd..supabase.co
expect fail "a missing Supabase address stops it" SUPABASE_URL=
expect fail "a secret Supabase key stops it" SUPABASE_PUBLISHABLE_KEY=sb_secret_abc
expect fail "a missing Supabase key stops it" SUPABASE_PUBLISHABLE_KEY=
expect fail "a malformed Sentry DSN stops it" SENTRY_DSN_IOS=https://o1.ingest.sentry.io/42

[ "$failures" -eq 0 ] && echo "All write-production-values checks passed." || {
  echo "$failures check(s) failed."
  exit 1
}
