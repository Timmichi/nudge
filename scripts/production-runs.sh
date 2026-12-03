#!/usr/bin/env bash
# Prints the commit production surely runs now: the commit of production's newest deployment record, if that record's
# newest state is success. Nothing if production was never deployed, or if the newest record failed or hasn't
# finished: production may then serve that commit or an older one. Promote's app job uploads only when this is the
# commit it built, so it never sends an app that may not match production's API (plan.md "TestFlight").
# Usage (GH_TOKEN and GITHUB_REPOSITORY set): scripts/production-runs.sh
set -euo pipefail

# Read into a variable first, so a failed lookup stops here instead of looking like "never deployed".
records=$(gh api --paginate --slurp "repos/$GITHUB_REPOSITORY/deployments?environment=production&per_page=100")
records=$(jq -r 'add // [] | sort_by(.id) | reverse | .[] | "\(.id) \(.sha)"' <<<"$records")

read -r id sha <<<"${records%%$'\n'*}" || true
[ -n "${id:-}" ] || exit 0 # never deployed
states=$("$(dirname "$0")/deployment-states.sh" "$id") # newest first; a failed lookup stops here (set -e)
if [ "${states%%$'\n'*}" = success ]; then echo "$sha"; fi
