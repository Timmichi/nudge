#!/usr/bin/env bash
# Checks a deployed API from outside, over its public address: /health/ready answers 200 (retried for up to about
# five minutes), and /v1/me without a token answers 401. Railway already waited for its own /health/ready check.
# Usage: scripts/check-live.sh https://<the API's address>
set -euo pipefail

url=${1:?usage: check-live.sh <https address>}
ready=""
for _ in $(seq 30); do
  ready=$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "$url/health/ready" || true)
  [ "$ready" = 200 ] && break
  sleep 10
done
[ "$ready" = 200 ] || { echo "::error::$url/health/ready answers $ready, not 200."; exit 1; }
me=$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "$url/v1/me" || true)
[ "$me" = 401 ] || { echo "::error::$url/v1/me without a token answers $me, not 401."; exit 1; }
