#!/usr/bin/env bash
# Checks a deployed API from outside, over its public address (plan.md "The outside check"):
# - /health/ready answers 200 and /health reports the commit just deployed, retried together for up to about five
#   minutes (20 tries of at most 15 s), while the previous deployment may still answer. A different or missing
#   commit means the environment's Railway token may belong to another project, or the new deployment never took
#   over. A server built before /health reported its commit has no field, so rolling back to one fails here even
#   though Railway deployed it (plan.md says what to do then).
# - /v1/me without a token answers 401.
# Railway already waited for its own /health/ready check, and only sends traffic to a deployment that passed it.
# Usage: scripts/check-live.sh https://<the API's address> <the 40-character commit just deployed>
set -euo pipefail

url=${1:?usage: check-live.sh <https address> <commit>}
expected=${2:?usage: check-live.sh <https address> <commit>}
[[ $expected =~ ^[0-9a-f]{40}$ ]] || { echo "::error::'$expected' isn't a full 40-character commit SHA."; exit 1; }
attempts=${CHECK_LIVE_ATTEMPTS:-20}
pause=${CHECK_LIVE_PAUSE:-5}

ready="" commit=""
for ((i = 1; i <= attempts; i++)); do
  ready=$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 "$url/health/ready" || true)
  # A server built before /health reported its commit answers without the field, which counts as a mismatch.
  commit=$(curl -s --max-time 5 "$url/health" | jq -r '.commit // ""' 2>/dev/null || true)
  [ "$ready" = 200 ] && [ "$commit" = "$expected" ] && break
  if [ "$i" -lt "$attempts" ]; then sleep "$pause"; fi
done
[ "$ready" = 200 ] || { echo "::error::$url/health/ready answers $ready, not 200."; exit 1; }
if [ "$commit" != "$expected" ]; then
  echo "::error::$url answers with commit ${commit:-(none)}, expected $expected: the environment's Railway token may belong to another project, or the new deployment never took over.$([ -z "$commit" ] && echo " No commit at all is also what a server built before /health reported one answers: see plan.md \"The outside check\" for a rollback to one.")"
  exit 1
fi
me=$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "$url/v1/me" || true)
[ "$me" = 401 ] || { echo "::error::$url/v1/me without a token answers $me, not 401."; exit 1; }
echo "$url runs $expected."
