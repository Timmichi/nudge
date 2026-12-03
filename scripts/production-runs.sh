#!/usr/bin/env bash
# Prints the commit production runs now: the commit of production's newest deployment record whose newest state is
# success (nothing if none). Promote's app job uploads only while that is the commit it built, so a re-run of an older
# Promote never sends an app that doesn't match production's API (plan.md "TestFlight").
# Usage (GH_TOKEN and GITHUB_REPOSITORY set): scripts/production-runs.sh
set -euo pipefail

# Read into a variable first, so a failed lookup stops here instead of looking like "never deployed".
records=$(gh api --paginate --slurp "repos/$GITHUB_REPOSITORY/deployments?environment=production&per_page=100")
records=$(jq -r 'add // [] | sort_by(.id) | reverse | .[] | "\(.id) \(.sha)"' <<<"$records")

while read -r id sha; do
  [ -n "$id" ] || exit 0 # never deployed
  states=$("$(dirname "$0")/deployment-states.sh" "$id") # newest first; a failed lookup stops here (set -e)
  if [ "${states%%$'\n'*}" = success ]; then
    echo "$sha"
    exit 0
  fi
done <<<"$records"
