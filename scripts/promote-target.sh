#!/usr/bin/env bash
# Decides what Promote puts on production (plan.md "promote.yml"): a commit staging ran successfully, and the digest
# staging ran for it, from staging's deployment record, with deploy-staging.yml's attestation on main for that commit.
#
# Usage (GH_TOKEN and GITHUB_REPOSITORY set): scripts/promote-target.sh [commit sha]
#   With no commit: what staging runs now (its newest record whose result is success). To roll back, give the
#   previous release's commit. Writes sha= and digest= to GITHUB_OUTPUT, when set.
#   RAILWAY_CHECKED=true goes past an unfinished production record (below).
set -euo pipefail

image=${IMAGE:-ghcr.io/timmichi/nudge-api}
wanted=${1:-}

fail() {
  echo "::error::$*" >&2
  exit 1
}

[ -z "$wanted" ] || [[ $wanted =~ ^[0-9a-f]{40}$ ]] || fail "'$wanted' isn't a full 40-character commit SHA."

# Every staging record, newest first (by id: created_at has one-second resolution), as "id sha digest". Read into a
# variable first, so a failed lookup stops here instead of looking like "no deployments yet".
records=$(gh api --paginate --slurp "repos/$GITHUB_REPOSITORY/deployments?environment=staging&per_page=100")
records=$(jq -r 'add // [] | sort_by(.id) | reverse | .[]
  | "\(.id) \(.sha) \(.payload | if type == "string" then (fromjson? // {}) else . end | .digest // "-")"' <<<"$records")

sha="" digest=""
while read -r id record_sha record_digest; do
  [ -n "$id" ] || break # no records at all
  [ -z "$wanted" ] || [ "$record_sha" = "$wanted" ] || continue # a rollback looks only at that commit's records
  states=$("$(dirname "$0")/deployment-states.sh" "$id") # newest first; a failed lookup stops here (set -e)
  if [ -z "$wanted" ]; then
    case $(head -n 1 <<<"$states") in
      success) sha=$record_sha digest=$record_digest; break ;;
      failure | error | inactive) ;; # ended without being what staging runs now
      *) fail "Staging's newest deploy hasn't finished (record $id, commit $record_sha): a deploy is running, or a run stopped before writing its result. Wait for it, or check what Railway runs and give the commit to promote." ;;
    esac
  elif grep -qx success <<<"$states"; then
    # Ran successfully on staging at some point (a record staging later moved on from reads inactive now).
    sha=$record_sha digest=$record_digest
    break
  fi
done <<<"$records"

if [ -z "$sha" ]; then
  [ -n "$wanted" ] || fail "Staging has no successful deploy yet, so there's nothing to promote."
  fail "$wanted never deployed successfully to staging, so it can't go to production."
fi
[[ $digest =~ ^sha256:[0-9a-f]{64}$ ]] ||
  fail "Staging's record for $sha names no image digest (it was deployed before Promote existed). Deploy it to staging again by hand (Actions, Deploy staging, Run workflow), then promote."

gh attestation verify "oci://$image@$digest" --repo "$GITHUB_REPOSITORY" \
  --signer-workflow "$GITHUB_REPOSITORY/.github/workflows/deploy-staging.yml" \
  --source-ref refs/heads/main --source-digest "$sha" >/dev/null ||
  fail "$image@$digest has no build attestation from deploy-staging.yml on main for $sha."

# Production's newest record must have a result: a deploy that was interrupted, or lost Railway's answer, may still
# go live, and a second one would change the same service underneath it. RAILWAY_CHECKED=true (the run's "I checked
# Railway" box) is the way past it once a person has looked.
production=$(gh api --paginate --slurp "repos/$GITHUB_REPOSITORY/deployments?environment=production&per_page=100")
newest=$(jq -r 'add // [] | max_by(.id) | .id // empty' <<<"$production")
if [ -n "$newest" ] && [ "${RAILWAY_CHECKED:-false}" != true ]; then
  states=$("$(dirname "$0")/deployment-states.sh" "$newest")
  case ${states%%$'\n'*} in
    success | failure | error | inactive) ;;
    *) fail "Production's last deploy (record $newest) has no result: a Promote is still running, or one stopped before Railway answered, so it may still go live. Check what production's api service runs in Railway, then run Promote again with \"I checked Railway\" ticked." ;;
  esac
fi

echo "Promoting $sha: $image@$digest, the image staging ran for it."
if [ -n "${GITHUB_OUTPUT:-}" ]; then printf 'sha=%s\ndigest=%s\n' "$sha" "$digest" >>"$GITHUB_OUTPUT"; fi
