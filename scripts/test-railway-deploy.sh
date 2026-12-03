#!/usr/bin/env bash
# Tests scripts/railway-deploy.sh against a stand-in for Railway's GraphQL API (no network, no real token).
# Each case names the behaviour it checks; the expected answers come from plan.md "The Railway service".
set -uo pipefail

here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap '[ -n "${stub_pid:-}" ] && kill "$stub_pid" 2>/dev/null; rm -rf "$work"' EXIT
token="test-token-$RANDOM$RANDOM"
image="ghcr.io/timmichi/nudge-api@sha256:$(printf 'a%.0s' {1..64})"

cat >"$work/stub.py" <<'EOF'
# A stand-in for Railway's API: answers by which operation was sent, shaped by the SCENARIO file.
import json, os, sys, time
from http.server import BaseHTTPRequestHandler, HTTPServer

work = sys.argv[1]
polls = {"n": 0}
cancelled = {"yes": False}
OLD = {"source": {"image": "ghcr.io/timmichi/nudge-api@sha256:" + "b" * 64},
       "preDeployCommand": "node_modules/.bin/prisma migrate deploy", "healthcheckPath": "/health/ready"}
applied = {}

def scenario():
    return open(os.path.join(work, "scenario")).read().strip()

class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        with open(os.path.join(work, "requests.log"), "a") as log:
            log.write(json.dumps({"token": self.headers.get("Project-Access-Token"), "query": body["query"],
                                  "variables": body["variables"]}) + "\n")
        q, v, s = body["query"], body["variables"], scenario()
        if self.headers.get("Project-Access-Token") != open(os.path.join(work, "token")).read().strip():
            data, errors = None, [{"message": "Not Authorized"}]
        elif "projectToken" in q:
            # A new run starts here: the service holds the previous settings (none on a first deploy).
            polls["n"] = 0
            cancelled["yes"] = False
            applied.clear()
            if s != "first-failed":
                applied.update(json.loads(json.dumps(OLD)))
            if s == "multi-pre-deploy-failed":
                applied["preDeployCommand"] = ["echo prepare", "node migrate.js"]
            data, errors = {"projectToken": {"projectId": "p1", "environmentId": "e1"}}, None
        elif "serviceInstances" in q:
            names = [] if s == "no-service" else ["api", "worker"]
            data = {"environment": {"serviceInstances": {"edges": [
                {"node": {"serviceId": "s-" + n, "serviceName": n}} for n in names]}}}
            errors = None
        elif "serviceInstanceUpdate" in q:
            if s == "refused":
                data, errors = None, [{"message": "Problem processing request"}]
            elif s == "restore-ignored" and v["input"]["source"]["image"] == OLD["source"]["image"]:
                data, errors = {"serviceInstanceUpdate": True}, None
            else:
                applied.update(v["input"])
                data, errors = {"serviceInstanceUpdate": True}, None
        elif "serviceInstance(" in q:
            image = applied.get("source", {}).get("image")
            if s == "staged" and image != OLD["source"]["image"]:
                image = "ghcr.io/other/image:latest"
            pre = applied.get("preDeployCommand")
            if s == "string-pre-deploy" and isinstance(pre, list) and len(pre) == 1:
                pre = pre[0]
            data = {"serviceInstance": {"source": {"image": image} if image else None, "preDeployCommand": pre,
                                        "healthcheckPath": applied.get("healthcheckPath")}}
            errors = None
        elif "deploymentCancel" in q:
            cancelled["yes"] = True
            if s == "stuck":
                time.sleep(0.5)  # slow, so a cancelled run's second signal arrives during its clean-up
            data, errors = {"deploymentCancel": True}, None
        elif "serviceInstanceDeployV2" in q:
            if s == "start-lost":
                data, errors = None, [{"message": "upstream timeout"}]
            else:
                data, errors = {"serviceInstanceDeployV2": "d1"}, None
        elif "deployment(" in q:
            polls["n"] += 1
            if s == "poll-error" and polls["n"] == 2:
                data, errors = None, [{"message": "Internal server error"}]
            elif cancelled["yes"]:
                status = {"stuck-goes-live": "SUCCESS", "stuck-unstoppable": "DEPLOYING"}.get(s, "REMOVED")
            else:
                status = {"failed": "FAILED", "first-failed": "FAILED", "multi-pre-deploy-failed": "FAILED", "restore-ignored": "FAILED", "crashed": "CRASHED",
                          "approval": "WAITING", "needs-approval": "NEEDS_APPROVAL", "removing": "REMOVING"}.get(
                    s, "DEPLOYING" if s.startswith("stuck") or s == "poll-error" else
                    ("SUCCESS" if polls["n"] >= 2 else "BUILDING"))
            if not (s == "poll-error" and polls["n"] == 2):
                data, errors = {"deployment": {"status": status}}, None
        else:
            data, errors = None, [{"message": "unknown operation"}]
        out = json.dumps({"data": data, **({"errors": errors} if errors else {})}).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        self.wfile.write(out)

server = HTTPServer(("127.0.0.1", 0), Handler)
open(os.path.join(work, "port"), "w").write(str(server.server_port))
server.serve_forever()
EOF
echo "$token" >"$work/token"
echo ok >"$work/scenario"
python3 "$work/stub.py" "$work" &
stub_pid=$!
disown "$stub_pid" # stopped by the trap above, without a "Terminated" line
for _ in $(seq 50); do [ -s "$work/port" ] && break; sleep 0.1; done
api="http://127.0.0.1:$(cat "$work/port")/graphql/v2"

failures=0
# run <scenario> <expect: ok|fail> <text the output must contain> <case name> [image]
run() {
  local scenario=$1 expect=$2 needle=$3 name=$4 img=${5:-$image} status
  echo "$scenario" >"$work/scenario"
  : >"$work/requests.log"
  : >"$work/out"
  RAILWAY_TOKEN=$token RAILWAY_API=$api DEPLOY_POLL=0 DEPLOY_TIMEOUT=2 GITHUB_OUTPUT=$work/out \
    bash "$here/railway-deploy.sh" "$img" >"$work/output" 2>&1
  status=$?
  if { [ "$expect" = ok ] && [ $status -ne 0 ]; } || { [ "$expect" = fail ] && [ $status -eq 0 ]; } ||
    ! grep -qF -- "$needle" "$work/output" || grep -qF -- "$token" "$work/output"; then
    echo "FAIL: $name (exit $status)"; sed 's/^/    /' "$work/output"; failures=$((failures + 1))
  else
    echo "ok:   $name"
  fi
}

run ok ok "Railway deployment d1: SUCCESS." "deploys, waiting through BUILDING to SUCCESS"
# What the stand-in received on that run: the token in its header, the right service, the exact settings.
if jq -e -s --arg t "$token" --arg image "$image" '
    all(.[]; .token == $t)
    and (map(select(.query | contains("serviceInstanceUpdate("))) | length == 1)
    and (map(select(.query | contains("serviceInstanceUpdate(")))[0].variables
         == {serviceId: "s-api", environmentId: "e1", input: {source: {image: $image},
             preDeployCommand: ["node_modules/.bin/prisma migrate deploy"], healthcheckPath: "/health/ready"}})
    and (map(select(.query | contains("serviceInstanceDeployV2")))[0].variables == {serviceId: "s-api", environmentId: "e1"})
  ' "$work/requests.log" >/dev/null; then
  echo "ok:   sends the token as Project-Access-Token and sets the image, pre-deploy command and health check on 'api'"
else
  echo "FAIL: the requests weren't as expected"; failures=$((failures + 1))
fi
grep -qx "deployment-id=d1" "$work/out" && echo "ok:   writes the deployment id to GITHUB_OUTPUT" ||
  { echo "FAIL: no deployment id in GITHUB_OUTPUT"; failures=$((failures + 1)); }
# result_is <result> <case name>: what the last run wrote to GITHUB_OUTPUT for the workflow's record.
result_is() {
  if [ "$(grep '^result=' "$work/out")" = "result=$1" ]; then echo "ok:   ...result=$1 ($2)"; else
    echo "FAIL: expected result=$1 ($2), got: $(grep '^result=' "$work/out" | tr '\n' ' ')"; failures=$((failures + 1)); fi
}
result_is deployed "a deploy that went live"

run string-pre-deploy ok "SUCCESS" "accepts the pre-deploy command read back as a plain string"
run staged fail "After the update" "refuses to deploy when the read-back image isn't the one set (e.g. only staged)"
run refused fail "Railway's API refused: Problem processing request" "stops on a GraphQL error, with Railway's message"
run no-service fail "no single service named 'api'" "stops when the environment has no service named api"
run failed fail "Put the service's previous settings back" "fails when the deployment fails, and puts the previous settings back"
result_is failed "a deployment that failed"
# The last update the stand-in received must be the previous settings.
if jq -e -s '[.[] | select(.query | contains("serviceInstanceUpdate("))] | last | .variables.input
    == {source: {image: ("ghcr.io/timmichi/nudge-api@sha256:" + ("b" * 64))},
        preDeployCommand: ["node_modules/.bin/prisma migrate deploy"], healthcheckPath: "/health/ready"}' \
  "$work/requests.log" >/dev/null; then
  echo "ok:   the restore sends exactly the previous image, pre-deploy command and health check"
else
  echo "FAIL: the restore didn't send the previous settings"; failures=$((failures + 1))
fi
run multi-pre-deploy-failed fail "Put the service's previous settings back" "a failed deploy restores a two-command pre-deploy list"
if jq -e -s '[.[] | select(.query | contains("serviceInstanceUpdate("))] | last | .variables.input.preDeployCommand
    == ["echo prepare", "node migrate.js"]' "$work/requests.log" >/dev/null; then
  echo "ok:   the restored pre-deploy list keeps both commands, in order"
else
  echo "FAIL: the two-command pre-deploy list wasn't restored as it was"; failures=$((failures + 1))
fi
run crashed fail "staging may be down" "a CRASHED deployment doesn't claim the previous one still serves"
grep -qF "keeps serving" "$work/output" &&
  { echo "FAIL: claims the previous deployment keeps serving after CRASHED"; failures=$((failures + 1)); } ||
  echo "ok:   ...and says nothing about the previous one serving"
DEPLOY_ENVIRONMENT=production run crashed fail "production may be down: check /health/ready, and roll back by hand (Actions, Promote" \
  "on production, a CRASHED deployment points at Promote for the rollback"
DEPLOY_ENVIRONMENT=prod run ok fail "DEPLOY_ENVIRONMENT must be staging or production" "refuses an unknown environment"
run start-lost fail "may have started a deployment" "if starting the deployment fails, says it may have started, and leaves the settings"
grep -qF "Put the service's previous settings back" "$work/output" &&
  { echo "FAIL: put the settings back although a deployment may have started"; failures=$((failures + 1)); } ||
  echo "ok:   ...the settings stay naming the image that may have started"
result_is uncertain "a start request with no answer"
run first-failed fail "no image before this deploy" "on a first deploy that fails, says there's nothing to put back"
run staged fail "Put the service's previous settings back" "a refused read-back also puts the previous settings back"
run removing fail "ended REMOVING" "stops at once when Railway replaces the deployment (REMOVING)"
run approval fail "waiting for someone to approve it" "fails clearly when Railway waits for an approval (WAITING)"
run needs-approval fail "waiting for someone to approve it" "...and on the schema's NEEDS_APPROVAL too"
run stuck fail "was stopped (REMOVED)" "past the timeout, cancels the deployment and puts the settings back"
grep -q deploymentCancel "$work/requests.log" && echo "ok:   the timeout sent deploymentCancel" ||
  { echo "FAIL: no deploymentCancel after the timeout"; failures=$((failures + 1)); }
run stuck-goes-live ok "went live before it could be cancelled" "counts a deployment that went live during the cancel as deployed (settings stay)"
result_is deployed "went live during the cancel"
run stuck-unstoppable fail "couldn't be confirmed stopped" "says so when the deployment can't be confirmed stopped (settings stay)"
grep -qF "Put the service's previous settings back" "$work/output" &&
  { echo "FAIL: put the settings back although the deployment may still go live"; failures=$((failures + 1)); } ||
  echo "ok:   leaves the settings naming the image that may still go live"
result_is uncertain "a deployment that can't be confirmed stopped"
run poll-error fail "was stopped (REMOVED)" "a failed status call while waiting cancels the deployment, then puts the settings back"
grep -qF "Put the service's previous settings back" "$work/output" && grep -q deploymentCancel "$work/requests.log" &&
  echo "ok:   ...both the cancel and the restore were sent" ||
  { echo "FAIL: a failed status call didn't cancel and restore"; failures=$((failures + 1)); }
run restore-ignored fail "After putting them back, the service's settings are" "says so when Railway doesn't take the previous settings back"
result_is uncertain "the failed image may still be the service's setting, so the record stays unfinished until someone checks"

# cancelled <scenario> <expect: ok|fail> <text the output must contain> <case name>: GitHub cancels the run while it
# waits for Railway (SIGINT, then SIGTERM).
cancelled() {
  local scenario=$1 expect=$2 needle=$3 name=$4 pid status
  echo "$scenario" >"$work/scenario"
  : >"$work/requests.log"
  # Job control on, so the script starts with SIGINT handled as usual (a plain background job ignores it).
  set -m
  RAILWAY_TOKEN=$token RAILWAY_API=$api DEPLOY_POLL=1 DEPLOY_TIMEOUT=60 bash "$here/railway-deploy.sh" "$image" >"$work/output" 2>&1 &
  pid=$!
  set +m
  for _ in $(seq 100); do grep -q 'deployment(id' "$work/requests.log" 2>/dev/null && break; sleep 0.1; done
  kill -INT "$pid"
  # SIGTERM once the clean-up has started (the stand-in takes 0.5 s to answer the cancel).
  for _ in $(seq 100); do grep -q deploymentCancel "$work/requests.log" && break; sleep 0.05; done
  kill -TERM "$pid" 2>/dev/null
  wait "$pid"
  status=$?
  if { [ "$expect" = ok ] && [ $status -ne 0 ]; } || { [ "$expect" = fail ] && [ $status -eq 0 ]; } ||
    ! grep -qF -- "$needle" "$work/output" || ! grep -q deploymentCancel "$work/requests.log"; then
    echo "FAIL: $name (exit $status)"; sed 's/^/    /' "$work/output"; failures=$((failures + 1))
  else
    echo "ok:   $name"
  fi
}
cancelled stuck fail "Put the service's previous settings back" "a cancelled run cancels the deployment and puts the settings back (a second signal doesn't stop that)"
cancelled stuck-goes-live ok "went live before it could be cancelled" "a cancelled run whose deployment went live anyway counts it as deployed"
run ok fail "Not an image pinned by digest" "refuses an image given by tag, not digest" "ghcr.io/timmichi/nudge-api:latest"
echo wrong-token >"$work/token"
run ok fail "Railway's API refused: Not Authorized" "stops when Railway refuses the token"

[ "$failures" -eq 0 ] && echo "All Railway deploy checks passed." || { echo "$failures Railway deploy check(s) failed."; exit 1; }
