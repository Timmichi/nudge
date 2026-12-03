#!/usr/bin/env bash
# Writes GitHub's deployment record for an API deploy, naming the commit and image digest actually deployed (plan.md
# "deploy-staging.yml": GitHub's automatic record would name main's newest commit). Promote reads staging's records.
#
# Usage (in a workflow step: GH_TOKEN, GITHUB_REPOSITORY, GITHUB_SERVER_URL, GITHUB_RUN_ID and GITHUB_OUTPUT set):
#   deployment-record.sh start <staging|production> <commit sha> <digest>   writes id=<the record's id> to GITHUB_OUTPUT
#   deployment-record.sh finish <staging|production> <id> <deploy step outcome> <deploy script result> <url>
set -euo pipefail

action=${1:?usage: deployment-record.sh start|finish ...}
environment=${2:?the environment: staging or production}
case $environment in staging | production) ;; *) echo "::error::Unknown environment '$environment'." >&2; exit 1 ;; esac
api="repos/$GITHUB_REPOSITORY/deployments"
log_url="$GITHUB_SERVER_URL/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID"

case $action in
  start)
    sha=${3:?the commit sha} digest=${4:?the image digest}
    id=$(jq -n --arg sha "$sha" --arg env "$environment" --arg digest "$digest" '{ref: $sha, environment: $env,
          auto_merge: false, required_contexts: [], payload: {digest: $digest},
          description: "API image deployed to \($env)"}' |
      gh api -X POST "$api" --input - --jq .id)
    echo "id=$id" >>"$GITHUB_OUTPUT" # first, so the record always gets a final state, even if the next call fails
    gh api -X POST "$api/$id/statuses" -f state=in_progress -f log_url="$log_url" >/dev/null
    ;;
  finish)
    id=${3:?the record id} outcome=${4?the deploy step outcome} result=${5?the deploy script result} url=${6:?the URL}
    # The record follows Railway's result, as the deploy script reports it. The workflows pass "failed" instead
    # when the outside check found the environment doesn't answer with this commit (plan.md "The outside check").
    case "$outcome/$result" in
      skipped/*) state=failure ;; # nothing was sent to Railway
      */deployed) state=success ;;
      */failed) state=failure ;;
      *) # uncertain, or the script was stopped before it could say
        echo "::warning::The $environment deployment record $id is left unfinished: Railway may still put this commit live, or the service's settings may still name it. Check what Railway runs and its settings, then deploy the right commit by hand.$([ "$environment" = staging ] && echo " Until then, older commits won't deploy to staging automatically.")"
        exit 0
        ;;
    esac
    gh api -X POST "$api/$id/statuses" -f state="$state" -f environment_url="$url" -f log_url="$log_url" >/dev/null
    ;;
  *) echo "::error::Unknown action '$action'." >&2; exit 1 ;;
esac
