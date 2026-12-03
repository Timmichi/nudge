#!/usr/bin/env bash
# Checks a deployed API from outside, over its public address (plan.md "The outside check"):
# - /health/ready answers 200 and /health reports the commit just deployed, retried together for up to about five
#   minutes, while the previous deployment may still answer. A different or missing commit means the environment's
#   Railway token may belong to another project, or the new deployment never took over.
# - /v1/me without a token answers 401.
# Railway already waited for its own /health/ready check.
# Usage: scripts/check-live.sh https://<the API's address> <the 40-character commit just deployed>
set -euo pipefail

url=${1:?usage: check-live.sh <https address> <commit>}
expected=${2:?usage: check-live.sh <https address> <commit>}
[[ $expected =~ ^[0-9a-f]{40}$ ]] || { echo "::error::'$expected' isn't a full 40-character commit SHA."; exit 1; }
attempts=${CHECK_LIVE_ATTEMPTS:-30}
pause=${CHECK_LIVE_PAUSE:-10}

ready="" commit=""
for ((i = 1; i <= attempts; i++)); do
  ready=$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "$url/health/ready" || true)
  # An old server answers without the field, which counts as a mismatch.
  commit=$(curl -s --max-time 10 "$url/health" | jq -r '.commit // ""' 2>/dev/null || true)
  [ "$ready" = 200 ] && [ "$commit" = "$expected" ] && break
  if [ "$i" -lt "$attempts" ]; then sleep "$pause"; fi
done
[ "$ready" = 200 ] || { echo "::error::$url/health/ready answers $ready, not 200."; exit 1; }
if [ "$commit" != "$expected" ]; then
  echo "::error::$url answers with commit ${commit:-(none)}, expected $expected: the environment's Railway token may belong to another project, or the new deployment never took over."
  exit 1
fi
me=$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "$url/v1/me" || true)
[ "$me" = 401 ] || { echo "::error::$url/v1/me without a token answers $me, not 401."; exit 1; }
echo "$url runs $expected."
