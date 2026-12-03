#!/usr/bin/env bash
# Deploys one image, pinned by digest, to one Railway service through Railway's public GraphQL API, with a project
# token (Railway scopes it to one environment of one project). It sets the service's settings, reads them back,
# starts a deployment and waits for it to succeed. Spec: plan.md "The Railway service" (task 21b; Promote reuses
# it for production in task 23).
#
# Usage: RAILWAY_TOKEN=<project token> scripts/railway-deploy.sh ghcr.io/<owner>/<name>@sha256:<digest>
#   RAILWAY_SERVICE  the service's name in that environment (default: api)
#   DEPLOY_ENVIRONMENT  staging (default) or production: only changes what the messages say, and how to roll back
#   DEPLOY_TIMEOUT   seconds to wait for the deployment (default: 900); DEPLOY_POLL seconds between checks (10)
#   RAILWAY_API      the API address (default: Railway's; tests point it at a stand-in)
# Writes to GITHUB_OUTPUT, when set: result=deployed (with deployment-id), failed (nothing new went live), or
# uncertain (a deployment may still go live, or the previous settings couldn't be put back: a person must look).
#
# Railway's docs: https://docs.railway.com/reference/public-api (project tokens use the Project-Access-Token
# header; projectToken returns the token's project and environment) and
# https://docs.railway.com/guides/manage-services (serviceInstanceUpdate, serviceInstanceDeployV2 returns the
# deployment's id). Every query below was checked against Railway's published schema (introspection).
set -euo pipefail

# What this run has changed, for on_exit to undo when it fails or is cancelled.
saved=""         # the service's settings before this deploy, once the new ones have been sent
deployment_id="" # the deployment this run started
pending=""       # "yes" while that deployment hasn't ended; "unknown" while asking Railway to start it

fail() {
  echo "::error::$*" >&2
  exit 1
}

output() { # output <name>=<value>: for the workflow's later steps
  if [ -n "${GITHUB_OUTPUT:-}" ]; then echo "$1" >>"$GITHUB_OUTPUT"; fi
}

# On any failure, and on a cancelled run, a deployment this run left pending is cancelled first: Railway has no time
# limit on the pre-deploy command, so it could otherwise finish and go live after the run reported failure. Then the
# previous settings are put back, so nothing later (a variable edit in Railway, say) redeploys a failed image.
# A failing API call inside $(...) only ends that subshell; the script then stops (set -e) and comes here.
on_exit() {
  local code=$?
  set +e
  trap '' INT TERM # a second signal doesn't start this over
  [ "$code" -ne 0 ] || return
  local result=failed
  if [ "$pending" = unknown ]; then
    # The request to start it failed, but Railway may have started it anyway (only the answer was lost).
    echo "::error::Railway may have started a deployment of $image without this run hearing back, so the service's settings are left naming it. Look at the service in Railway." >&2
    saved="" result=uncertain
  elif [ -n "$pending" ]; then
    stop_deployment
    case $? in
      0) code=0 result=deployed ;; # it went live anyway: the deploy counts as done, with its settings
      2) saved="" result=uncertain ;; # it may still go live: the settings stay naming its image
    esac
  fi
  # Settings that couldn't be put back may still name the failed image, so a later redeploy in Railway would use it.
  if [ -n "$saved" ] && ! restore "$saved"; then result=uncertain; fi
  [ "$result" = deployed ] || output "result=$result" # live() wrote the deployed case
  exit "$code"
}
trap on_exit EXIT
# GitHub cancels a run with SIGINT, then SIGTERM 7.5s later and SIGKILL 2.5s after that: clean up within that, so
# with short API calls and fewer checks.
trap 'echo "::warning::The run was cancelled." >&2; checks=2 poll=1 max_time=2; exit 130' INT TERM

image=${1:-}
[[ $image =~ ^[a-z0-9][a-z0-9./_-]*@sha256:[0-9a-f]{64}$ ]] || fail "Not an image pinned by digest: '$image'"
[ -n "${RAILWAY_TOKEN:-}" ] || fail "RAILWAY_TOKEN (a Railway project token) is not set."
api=${RAILWAY_API:-https://backboard.railway.com/graphql/v2}
service_name=${RAILWAY_SERVICE:-api}
target=${DEPLOY_ENVIRONMENT:-staging}
case $target in
  staging) rollback="Actions, Deploy staging, Run workflow, with the last good commit" ;;
  production) rollback="Actions, Promote, Run workflow, with the previous release's commit" ;;
  *) fail "DEPLOY_ENVIRONMENT must be staging or production, not '$target'." ;;
esac
timeout=${DEPLOY_TIMEOUT:-900}
poll=${DEPLOY_POLL:-10}
checks=6     # times to look where a cancelled deployment ended up
max_time=30 # seconds per API call
# Railway's input takes the pre-deploy command as a list of commands; it may read back as a list or a string.
pre_deploy='["node_modules/.bin/prisma migrate deploy"]'
health_path="/health/ready"

# gql <query> [variables as JSON]: prints the answer's data. A GraphQL error stops the script with Railway's own
# message. The token goes in a header read from a file descriptor, so it never appears in a command line or output.
gql() {
  local variables=${2:-'{}'} body response
  body=$(jq -n --arg query "$1" --argjson variables "$variables" '{query: $query, variables: $variables}')
  response=$(curl -sS --max-time "$max_time" -X POST "$api" -H 'Content-Type: application/json' \
    -H @<(printf 'Project-Access-Token: %s\n' "$RAILWAY_TOKEN") --data "$body") ||
    fail "Railway's API couldn't be reached."
  if jq -e '(.errors // []) | length > 0' <<<"$response" >/dev/null 2>&1; then
    fail "Railway's API refused: $(jq -r '[.errors[].message] | join("; ")' <<<"$response")"
  fi
  jq -e '.data | type == "object"' <<<"$response" >/dev/null 2>&1 || fail "Railway's API answered something unexpected."
  jq -c '.data' <<<"$response"
}

# The token's project environment, then the service named $service_name in it.
token=$(gql 'query { projectToken { projectId environmentId } }')
environment_id=$(jq -r '.projectToken.environmentId // empty' <<<"$token")
[ -n "$environment_id" ] || fail "RAILWAY_TOKEN isn't a Railway project token (it names no environment)."

instances=$(gql 'query ($id: String!) { environment(id: $id) { serviceInstances { edges { node { serviceId serviceName } } } } }' \
  "$(jq -n --arg id "$environment_id" '{id: $id}')")
service_id=$(jq -r --arg name "$service_name" \
  '[.environment.serviceInstances.edges[].node | select(.serviceName == $name) | .serviceId] | if length == 1 then .[0] else empty end' \
  <<<"$instances")
[ -n "$service_id" ] || fail "The token's environment has no single service named '$service_name'."
ids=$(jq -n --arg s "$service_id" --arg e "$environment_id" '{serviceId: $s, environmentId: $e}')

settings_query='query ($serviceId: String!, $environmentId: String!) {
  serviceInstance(serviceId: $serviceId, environmentId: $environmentId) { source { image } preDeployCommand healthcheckPath }
}'
update_mutation='mutation ($serviceId: String!, $environmentId: String!, $input: ServiceInstanceUpdateInput!) {
  serviceInstanceUpdate(serviceId: $serviceId, environmentId: $environmentId, input: $input)
}'

settings_of() { # the compared settings, as one line of JSON (the pre-deploy command always a list)
  jq -c '.serviceInstance | {image: .source.image,
    preDeployCommand: (.preDeployCommand | if type == "string" then [.] else . end), healthcheckPath}'
}

# restore <settings as read before the update>: writes them back, then reads them to check. On the very first deploy
# there's no previous image, and nothing is restored. Called from on_exit, so it reports errors and returns 1.
restore() {
  local image_before now
  image_before=$(jq -r '.serviceInstance.source.image // empty' <<<"$1")
  if [ -z "$image_before" ]; then
    echo "The service had no image before this deploy, so there are no settings to put back." >&2
    return
  fi
  if ! (gql "$update_mutation" "$(jq --argjson before "$(settings_of <<<"$1")" '. + {input: {source: {image: $before.image},
      preDeployCommand: $before.preDeployCommand, healthcheckPath: $before.healthcheckPath}}' <<<"$ids")" >/dev/null); then
    echo "::error::Couldn't put the service's previous settings back: set them in Railway to $(settings_of <<<"$1")." >&2
    return 1
  fi
  now=$(gql "$settings_query" "$ids") || now=""
  if [ "$(settings_of <<<"$now")" = "$(settings_of <<<"$1")" ]; then
    echo "Put the service's previous settings back (image $image_before)." >&2
  else
    echo "::error::After putting them back, the service's settings are '$(settings_of <<<"$now")', not $(settings_of <<<"$1"). Set them in Railway." >&2
    return 1
  fi
}

deployment_status() {
  gql 'query ($id: String!) { deployment(id: $id) { status } }' "$(jq -n --arg id "$deployment_id" '{id: $id}')" |
    jq -r '.deployment.status // empty'
}

live() { # the deployment is live: its settings stay, and a late cancel changes nothing
  trap '' INT TERM
  pending="" saved=""
  output "deployment-id=$deployment_id"
  output result=deployed
}

crash_note() { # crash_note <status>: what an ended deployment means for what $target serves
  if [ "$1" = CRASHED ]; then
    echo " If it crashed after going live, $target may be down: check $health_path, and roll back by hand ($rollback) if it doesn't answer."
  else
    echo " The previous deployment keeps serving."
  fi
}

# stop_deployment: cancels the pending deployment, then looks up to $checks times where it ended up. Returns 0 if it
# went live anyway, 1 if it stopped, 2 if that can't be told.
stop_deployment() {
  local state="" i
  echo "::warning::Cancelling Railway deployment $deployment_id." >&2
  (gql 'mutation ($id: String!) { deploymentCancel(id: $id) }' "$(jq -n --arg id "$deployment_id" '{id: $id}')" >/dev/null)
  for ((i = 1; i <= checks; i++)); do
    state=$(deployment_status) || state=""
    case $state in SUCCESS | FAILED | CRASHED | REMOVED | REMOVING | SKIPPED) break ;; esac
    [ "$i" -eq "$checks" ] || sleep "$poll"
  done
  case $state in
    SUCCESS)
      echo "::warning::Railway deployment $deployment_id went live before it could be cancelled: $target runs $image, and its settings stay." >&2
      live
      return 0 ;;
    FAILED | CRASHED | REMOVED | REMOVING | SKIPPED)
      echo "::error::Railway deployment $deployment_id was stopped ($state).$(crash_note "$state")" >&2
      return 1 ;;
    *)
      echo "::error::Railway deployment $deployment_id couldn't be confirmed stopped (last seen: ${state:-unknown}). It may still go live, so the service's settings are left naming $image. Look at the service in Railway." >&2
      return 2 ;;
  esac
}

before=$(gql "$settings_query" "$ids")

# The settings come from here on every deploy, so what runs is what the repository says.
saved=$before
gql "$update_mutation" "$(jq --arg image "$image" --argjson pre "$pre_deploy" --arg health "$health_path" \
  '. + {input: {source: {image: $image}, preDeployCommand: $pre, healthcheckPath: $health}}' <<<"$ids")" >/dev/null

# Read them back: if Railway only staged the change, or changed something else, nothing is deployed.
expected=$(jq -n --arg image "$image" --argjson pre "$pre_deploy" --arg health "$health_path" \
  '{serviceInstance: {source: {image: $image}, preDeployCommand: $pre, healthcheckPath: $health}}' | settings_of)
actual=$(gql "$settings_query" "$ids" | settings_of)
[ "$actual" = "$expected" ] || fail "After the update, Railway's service settings are $actual, not $expected."

pending=unknown # until Railway answers with the deployment's id
deployment_id=$(gql 'mutation ($serviceId: String!, $environmentId: String!) {
  serviceInstanceDeployV2(serviceId: $serviceId, environmentId: $environmentId)
}' "$ids" | jq -r '.serviceInstanceDeployV2 // empty')
[ -n "$deployment_id" ] || fail "Railway started no deployment."
pending=yes
echo "Railway deployment $deployment_id: $image to '$service_name'."

# Railway marks it SUCCESS once the pre-deploy migrations ran and the health check answered. A failure before that
# leaves the previous deployment serving; CRASHED can also come after it went live, when the previous one is gone.
deadline=$((SECONDS + timeout))
while :; do
  status=$(deployment_status)
  case $status in
    SUCCESS)
      live
      echo "Railway deployment $deployment_id: SUCCESS."
      exit 0
      ;;
    FAILED | CRASHED | REMOVED | REMOVING | SKIPPED)
      pending=""
      fail "Railway deployment $deployment_id ended $status; its logs are on Railway.$(crash_note "$status")"
      ;;
    SLEEPING) fail "Railway deployment $deployment_id is SLEEPING: app sleeping must be off for this service." ;;
    # Railway's docs list WAITING as "waiting for approval"; its schema also has NEEDS_APPROVAL.
    WAITING | NEEDS_APPROVAL) fail "Railway deployment $deployment_id is waiting for someone to approve it in Railway." ;;
    "") fail "Railway returned no status for deployment $deployment_id." ;;
  esac
  if [ "$SECONDS" -ge "$deadline" ]; then
    echo "::warning::Railway deployment $deployment_id is still $status after ${timeout}s." >&2
    exit 1
  fi
  sleep "$poll" & wait $! # in the background, so a cancel signal is handled at once
done
