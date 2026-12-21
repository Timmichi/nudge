#!/usr/bin/env bash
# Prints the run number of a newer CI run on main whose TestFlight upload job has uploaded, or may have, or nothing.
# TestFlight refuses a build number lower than one it already has, and builds count from CI's run number, so
# deploy-staging.yml's app job uploads only when this prints nothing: no newer run has uploaded a higher number, and a
# newer run that hasn't started its job will upload a higher one after this one (one upload at a time, in its
# concurrency group). A newer job counts once a runner has picked it up (it has steps; one waiting for a Mac or for the
# upload before it, skipped, or cancelled while waiting has none), unless its upload step shows as skipped: it failed
# before the upload, or skipped it for an even newer run, which then counts itself. Every attempt counts: a re-run
# that waits doesn't undo the upload its first attempt made (plan.md "TestFlight").
# Usage (GH_TOKEN, GITHUB_REPOSITORY, GITHUB_RUN_ID and GITHUB_RUN_NUMBER set, as in a job CI runs):
#   scripts/newer-staging-upload.sh
set -euo pipefail

# The upload job, as CI's runs name it (ci.yml's publish-app job calls testflight-staging.yml, whose job is `app`),
# and its upload step. If the step is renamed, every started job counts: a run may skip needlessly, but never uploads
# a lower number. If the job is renamed, rename it here too, or newer uploads go unseen.
job="publish-app / app"
step="Build, check, sign and upload Nudge Staging"

# Each lookup is read into a variable first, so a failed one stops here instead of looking like "no newer upload".
run=$(gh api "repos/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID")
created=$(jq -r .created_at <<<"$run") workflow=$(jq -r .workflow_id <<<"$run")
# This workflow's pushes to main since this run was created (a re-run keeps its created time), oldest first.
runs=$(gh api --paginate --slurp \
  "repos/$GITHUB_REPOSITORY/actions/workflows/$workflow/runs?branch=main&event=push&created=%3E%3D$created&per_page=100")
runs=$(jq -r --argjson mine "$GITHUB_RUN_NUMBER" \
  '[.[].workflow_runs[] | select(.run_number > $mine)] | sort_by(.run_number) | .[] | "\(.id) \(.run_number)"' <<<"$runs")

while read -r id number; do
  [ -n "$id" ] || break # no newer run
  jobs=$(gh api --paginate --slurp "repos/$GITHUB_REPOSITORY/actions/runs/$id/jobs?filter=all&per_page=100")
  uploaded=$(jq --arg job "$job" --arg step "$step" '[.[].jobs[] | select(.name == $job and (.steps | length) > 0)
    | select(any(.steps[]; .name == $step and .conclusion == "skipped") | not)] | length' <<<"$jobs")
  if [ "$uploaded" -gt 0 ]; then
    echo "$number"
    break
  fi
done <<<"$runs"
