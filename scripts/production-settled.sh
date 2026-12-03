#!/usr/bin/env bash
# Stops while production's newest deployment record has no result (plan.md "promote.yml"): a Promote that was
# interrupted, lost Railway's answer, or couldn't put the old settings back may still go live or leave the failed
# image set, and another deploy would change the same service underneath it. Promote runs it twice: in `target`,
# before you're asked to approve, and again in `api` once that run's turn has come.
#
# Usage (GH_TOKEN and GITHUB_REPOSITORY set): scripts/production-settled.sh [the record a person checked]
#   RAILWAY_CHECKED=true (the run's "I checked Railway" box) goes past the unfinished record that is newest now, and
#   writes checked=<its id> to GITHUB_OUTPUT. The `api` job passes that id, so it goes past only that same record,
#   never one a later run left unfinished.
set -euo pipefail

checked=${1:-}
production=$(gh api --paginate --slurp "repos/$GITHUB_REPOSITORY/deployments?environment=production&per_page=100")
newest=$(jq -r 'add // [] | max_by(.id) | .id // empty' <<<"$production")
[ -n "$newest" ] || exit 0 # production has never been deployed

states=$("$(dirname "$0")/deployment-states.sh" "$newest")
case ${states%%$'\n'*} in success | failure | error | inactive) exit 0 ;; esac

if [ -z "$checked" ] && [ "${RAILWAY_CHECKED:-false}" = true ]; then
  echo "Going past production's unfinished record $newest: this run says a person checked Railway."
  if [ -n "${GITHUB_OUTPUT:-}" ]; then echo "checked=$newest" >>"$GITHUB_OUTPUT"; fi
  exit 0
fi
[ "$newest" != "$checked" ] || { echo "Production's unfinished record $newest is the one checked when this run started."; exit 0; }
echo "::error::Production's last deploy (record $newest) has no result: a Promote is still running, or one stopped before Railway answered (or before its old settings were back), so it may still go live. Check production's api service in Railway, then run Promote again with \"I checked Railway\" ticked." >&2
exit 1
