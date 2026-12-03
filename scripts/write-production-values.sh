#!/usr/bin/env bash
# Writes the real app's production values into an xcconfig file (plan.md "Configuration values", task 24). Promote's
# app job runs it before building Nudge, so production's addresses never live in the repo.
#
# Usage: scripts/write-production-values.sh <output file>   (apps/ios/Config/Production.values.xcconfig)
# Reads, from the "production" GitHub environment's variables:
#   PRODUCTION_URL             the API, https://host with no path (a port is fine)
#   SUPABASE_URL               production's Supabase project, https://host with no path
#   SUPABASE_PUBLISHABLE_KEY   its publishable key (sb_publishable_…; public by design)
#   SENTRY_DSN_IOS             the nudge-ios DSN, https://<key>@<host>/<project id>
# A missing or malformed value stops it before anything is written. Promote's api job also runs it, writing to a temp
# file, before production is touched, so a missing value stops the run before the API goes live, not after.
set -euo pipefail

fail() {
  echo "::error::$*" >&2
  exit 1
}

out=${1:?usage: write-production-values.sh <output file>}
# A host name: labels of letters, digits and inner hyphens, separated by single dots (so not ".", "-" or "a..b").
label='[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?'
host="$label(\.$label)*"
[[ ${PRODUCTION_URL:-} =~ ^https://$host(:[0-9]+)?$ ]] ||
  fail "PRODUCTION_URL must be the API's https address with no path, not '${PRODUCTION_URL:-}'."
[[ ${SUPABASE_URL:-} =~ ^https://$host$ ]] ||
  fail "SUPABASE_URL must be production's Supabase https address with no path, not '${SUPABASE_URL:-}'."
[[ ${SUPABASE_PUBLISHABLE_KEY:-} =~ ^sb_publishable_[A-Za-z0-9_-]+$ ]] ||
  fail "SUPABASE_PUBLISHABLE_KEY must be a Supabase publishable key (sb_publishable_…), not a secret key or empty."
[[ ${SENTRY_DSN_IOS:-} =~ ^https://[0-9a-f]+@$host/[0-9]+$ ]] ||
  fail "SENTRY_DSN_IOS must be the nudge-ios DSN (https://<key>@<host>/<project id>)."

# In an xcconfig, "//" starts a comment, so a URL is written https:/$()/host (as in Staging.values.xcconfig).
xcconfig_url() { printf '%s' "${1/:\/\//:/\$()/}"; }

{
  echo "// Written by scripts/write-production-values.sh for Promote's build of Nudge. Never committed."
  echo "API_BASE_URL = $(xcconfig_url "$PRODUCTION_URL")"
  echo "SUPABASE_URL = $(xcconfig_url "$SUPABASE_URL")"
  echo "SUPABASE_PUBLISHABLE_KEY = $SUPABASE_PUBLISHABLE_KEY"
  echo "SENTRY_DSN = $(xcconfig_url "$SENTRY_DSN_IOS")"
} >"$out"
