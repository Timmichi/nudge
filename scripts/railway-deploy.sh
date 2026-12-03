#!/usr/bin/env bash
# Deploys one image, pinned by digest, to one Railway service through Railway's public GraphQL API, with a project
# token (Railway scopes it to one environment of one project). It sets the service's settings, reads them back,
# starts a deployment and waits for it to succeed. Spec: plan.md "The Railway service" (task 21b; Promote reuses
# it for production in task 23).
#
# Usage: RAILWAY_TOKEN=<project token> scripts/railway-deploy.sh ghcr.io/<owner>/<name>@sha256:<digest>
#   RAILWAY_SERVICE  the service's name in that environment (default: api)
#   DEPLOY_TIMEOUT   seconds to wait for the deployment (default: 900); DEPLOY_POLL seconds between checks (10)
#   RAILWAY_API      the API address (default: Railway's; tests point it at a stand-in)
#
# Railway's docs: https://docs.railway.com/reference/public-api (project tokens use the Project-Access-Token
# header; projectToken returns the token's project and environment) and
# https://docs.railway.com/guides/manage-services (serviceInstanceUpdate, serviceInstanceDeployV2 returns the
# deployment's id). Every query below was checked against Railway's published schema (introspection).
set -euo pipefail

# Set once the service's settings have been changed: from then on a failure puts the previous ones back, so
# nothing later (a variable edit in Railway, say) redeploys a failed image.
previous=""

fail() {
  echo "::error::$*" >&2
  if [ -n "$previous" ]; then
    local before=$previous
    previous="" # restore once, even if restoring fails
    restore "$before"
  fi
  exit 1
}

# GitHub cancels a run with SIGINT, then SIGTERM 7.5s later and SIGKILL 2.5s after that: in those 10 seconds, cancel
# the deployment this run started and put the settings back. A second signal doesn't start that over.
deployment_id=""
on_signal() {
  trap '' INT TERM
  poll=2
  if [ -n "$deployment_id" ]; then stop_deployment 2 "The run was cancelled while Railway deployment $deployment_id was pending."; fi
  fail "The run was cancelled."
}
trap on_signal INT TERM

image=${1:-}
[[ $image =~ ^[a-z0-9][a-z0-9./_-]*@sha256:[0-9a-f]{64}$ ]] || fail "Not an image pinned by digest: '$image'"
[ -n "${RAILWAY_TOKEN:-}" ] || fail "RAILWAY_TOKEN (a Railway project token) is not set."
api=${RAILWAY_API:-https://backboard.railway.com/graphql/v2}
service_name=${RAILWAY_SERVICE:-api}
timeout=${DEPLOY_TIMEOUT:-900}
poll=${DEPLOY_POLL:-10}
# Railway's input takes the pre-deploy command as a list of commands; it may read back as a list or a string.
pre_deploy='["node_modules/.bin/prisma migrate deploy"]'
health_path="/health/ready"

# gql <query> [variables as JSON]: prints the answer's data. A GraphQL error stops the script with Railway's own
# message. The token goes in a header read from a file descriptor, so it never appears in a command line or output.
gql() {
  local variables=${2:-'{}'} body response
  body=$(jq -n --arg query "$1" --argjson variables "$variables" '{query: $query, variables: $variables}')
  response=$(curl -sS --max-time 30 -X POST "$api" -H 'Content-Type: application/json' \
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

# restore <settings as read before the update>: writes them back. On the very first deploy there's no previous
# image, and nothing is restored.
restore() {
  local image_before
  image_before=$(jq -r '.serviceInstance.source.image // empty' <<<"$1")
  if [ -z "$image_before" ]; then
    echo "The service had no image before this deploy, so there are no settings to put back." >&2
    return
  fi
  # Written back exactly as read (a string becomes a one-item list, as Railway's input takes lists).
  gql "$update_mutation" "$(jq --argjson before "$1" '. + {input: {
      source: {image: $before.serviceInstance.source.image},
      preDeployCommand: ($before.serviceInstance.preDeployCommand | if type == "string" then [.] else . end),
      healthcheckPath: $before.serviceInstance.healthcheckPath}}' <<<"$ids")" >/dev/null
  echo "Put the service's previous settings back (image $image_before)." >&2
}

before=$(gql "$settings_query" "$ids")

# The settings come from here on every deploy, so what runs is what the repository says.
previous=$before
gql "$update_mutation" "$(jq --arg image "$image" --argjson pre "$pre_deploy" --arg health "$health_path" \
  '. + {input: {source: {image: $image}, preDeployCommand: $pre, healthcheckPath: $health}}' <<<"$ids")" >/dev/null

# Read them back: if Railway only staged the change, or changed something else, nothing is deployed.
settings=$(gql "$settings_query" "$ids")
actual_image=$(jq -r '.serviceInstance.source.image // empty' <<<"$settings")
actual_pre=$(jq -c '.serviceInstance.preDeployCommand | if type == "string" then [.] else (. // []) end' <<<"$settings")
actual_health=$(jq -r '.serviceInstance.healthcheckPath // empty' <<<"$settings")
[ "$actual_image" = "$image" ] || fail "Railway's service image is '$actual_image', not $image, after the update."
[ "$actual_pre" = "$(jq -c . <<<"$pre_deploy")" ] || fail "Railway's pre-deploy command is '$actual_pre', not '$pre_deploy', after the update."
[ "$actual_health" = "$health_path" ] || fail "Railway's health check path is '$actual_health', not $health_path, after the update."

# stop_deployment <checks> <reason>: the deployment is still pending past the deadline, or the run was cancelled.
# Railway has no time limit on the pre-deploy command, so a slow migration could still finish and go live after this
# run reported failure: cancel it, then check up to <checks> times where it ended up. Returns only if it went live.
stop_deployment() {
  local before=$previous state="" i
  previous="" # from here this function decides whether to restore
  echo "::error::$2 Cancelling it." >&2
  (gql 'mutation ($id: String!) { deploymentCancel(id: $id) }' "$(jq -n --arg id "$deployment_id" '{id: $id}')" >/dev/null) || true
  for ((i = 0; i < $1; i++)); do
    state=$(gql 'query ($id: String!) { deployment(id: $id) { status } }' "$(jq -n --arg id "$deployment_id" '{id: $id}')" |
      jq -r '.deployment.status // empty') || state=""
    case $state in SUCCESS | FAILED | CRASHED | REMOVED | REMOVING | SKIPPED) break ;; esac
    sleep "$poll" & wait $!
  done
  case $state in
    SUCCESS)
      echo "::warning::Railway deployment $deployment_id went live before it could be cancelled: staging runs $image, and its settings stay." >&2
      return ;;
    FAILED | CRASHED | REMOVED | REMOVING | SKIPPED)
      previous=$before
      fail "Railway deployment $deployment_id was stopped ($state). The previous deployment keeps serving." ;;
    *)
      echo "::error::Railway deployment $deployment_id couldn't be confirmed stopped (last seen: ${state:-unknown}). It may still go live, so the service's settings are left naming $image. Look at the service in Railway." >&2
      exit 1 ;;
  esac
}

deployment_id=$(gql 'mutation ($serviceId: String!, $environmentId: String!) {
  serviceInstanceDeployV2(serviceId: $serviceId, environmentId: $environmentId)
}' "$ids" | jq -r '.serviceInstanceDeployV2 // empty')
[ -n "$deployment_id" ] || fail "Railway started no deployment."
echo "Railway deployment $deployment_id: $image to '$service_name'."

# Railway marks it SUCCESS once the pre-deploy migrations ran and the health check answered; a failure leaves the
# previous deployment serving.
deadline=$((SECONDS + timeout))
while :; do
  status=$(gql 'query ($id: String!) { deployment(id: $id) { status } }' "$(jq -n --arg id "$deployment_id" '{id: $id}')" |
    jq -r '.deployment.status // empty')
  case $status in
    SUCCESS)
      previous="" # live: the new settings stay
      trap - INT TERM # and a late cancel doesn't touch the live deployment
      echo "Railway deployment $deployment_id: SUCCESS."
      break
      ;;
    FAILED | CRASHED | REMOVED | REMOVING | SKIPPED) fail "Railway deployment $deployment_id ended $status. The previous deployment keeps serving; its logs are on Railway." ;;
    SLEEPING) fail "Railway deployment $deployment_id is SLEEPING: app sleeping must be off for this service." ;;
    NEEDS_APPROVAL) fail "Railway deployment $deployment_id is waiting for someone to approve it in Railway." ;;
    "") fail "Railway returned no status for deployment $deployment_id." ;;
  esac
  if [ "$SECONDS" -ge "$deadline" ]; then
    stop_deployment 6 "Railway deployment $deployment_id is still $status after ${timeout}s."
    trap - INT TERM
    break # it went live while being cancelled: the deploy succeeded, late
  fi
  sleep "$poll" & wait $! # in the background, so a cancel signal is handled at once
done
if [ -n "${GITHUB_OUTPUT:-}" ]; then echo "deployment-id=$deployment_id" >>"$GITHUB_OUTPUT"; fi
