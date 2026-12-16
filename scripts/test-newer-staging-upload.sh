#!/usr/bin/env bash
# Tests scripts/newer-staging-upload.sh against a stand-in for `gh` (no network). A run skips its TestFlight upload only
# once a newer run on main has uploaded, or may have, since TestFlight refuses a lower build number; otherwise it
# uploads, even if main has moved on (plan.md "TestFlight", "Build numbers").
set -uo pipefail

here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/bin"
# The stand-in answers from files: run.json (this run), runs.json (main's runs) and jobs-<run id>.json (every attempt's
# jobs). Without filter=all it gives only the newest attempt's jobs, as GitHub does. A file named "down" makes every
# call fail.
cat >"$work/bin/gh" <<'EOF2'
#!/usr/bin/env bash
[ -e "$WORK/down" ] && { echo "HTTP 502" >&2; exit 1; }
for path; do :; done # the last argument
case $path in
  */actions/runs/100) cat "$WORK/run.json" ;;
  */actions/workflows/7/runs\?branch=main\&event=push\&*) cat "$WORK/runs.json" ;;
  */actions/runs/*/jobs\?*)
    id=${path%/jobs\?*} id=${id##*/}
    if [[ $path == *filter=all* ]]; then cat "$WORK/jobs-$id.json"
    else jq '[.[].jobs] | add | (map(.run_attempt) | max) as $n | [{jobs: map(select(.run_attempt == $n))}]' "$WORK/jobs-$id.json"
    fi
    ;;
  *) echo "unexpected gh call: $*" >&2; exit 1 ;;
esac
EOF2
chmod +x "$work/bin/gh"

# This run is CI run 50 (id 100). runs <number>...: main's runs, as one page; run N has id N+50.
echo '{"id": 100, "run_number": 50, "workflow_id": 7, "created_at": "2026-12-16T03:00:00Z"}' >"$work/run.json"
runs() { jq -n '[{workflow_runs: [$ARGS.positional[] | tonumber | {id: (. + 50), run_number: .}]}]' --args "$@" >"$work/runs.json"; }
# jobs <run id> <attempt:state>...: the run's upload job in each attempt (its other jobs have all run). State "waiting"
# (for a Mac, or for the upload before it), "cancelled" (replaced while waiting by a newer run's upload), "uploading",
# "uploaded", "upload-failed" (the upload step failed: it may have uploaded), or "failed-early" (a step before the
# upload failed, so the upload step was skipped).
jobs() {
  local id=$1; shift
  jq -n --argjson id "$id" '
    def steps($upload): [{name: "Set up job", conclusion: "success"}, {name: "Build, check, sign and upload Nudge Staging"} + $upload];
    [{jobs: [$ARGS.positional[] | split(":") | (.[0] | tonumber) as $a
    | {run_id: $id, run_attempt: $a, name: "publish-image / api", status: "completed", conclusion: "success", steps: steps({conclusion: "skipped"})},
      {run_id: $id, run_attempt: $a, name: "publish-image / app"} + {
        waiting: {status: "pending", conclusion: null, steps: []},
        cancelled: {status: "completed", conclusion: "cancelled", steps: []},
        uploading: {status: "in_progress", conclusion: null, steps: steps({status: "in_progress", conclusion: null})},
        uploaded: {status: "completed", conclusion: "success", steps: steps({conclusion: "success"})},
        "upload-failed": {status: "completed", conclusion: "failure", steps: steps({conclusion: "failure"})},
        "failed-early": {status: "completed", conclusion: "failure", steps: steps({conclusion: "skipped"})}}[.[1]]]}]' --args "$@" >"$work/jobs-$id.json"
}

failures=0
run() { PATH="$work/bin:$PATH" WORK=$work GITHUB_REPOSITORY=Timmichi/nudge GITHUB_RUN_ID=100 GITHUB_RUN_NUMBER=50 \
  bash "$here/newer-staging-upload.sh"; }
check() { # check <expected output> <case name>
  local got
  got=$(run 2>&1)
  if [ "$got" = "$1" ]; then echo "ok:   $2"; else echo "FAIL: $2 (got '$got', expected '$1')"; failures=$((failures + 1)); fi
}

jobs 100 1:uploading
runs 50
check "" "no newer run on main: upload"

runs 50 51
jobs 101 1:waiting
check "" "main has moved on, but the newer run's upload hasn't started: upload (it uploads a higher number later)"

jobs 101 1:uploaded
check "51" "a newer run has uploaded: skip"

jobs 101 1:upload-failed
check "51" "a newer run's upload step failed (it may have uploaded): skip"

jobs 101 1:cancelled
check "" "a newer run's upload was cancelled before it started: upload"

jobs 101 1:failed-early
check "" "a newer run failed before its upload step: upload"

runs 50 51 52
jobs 101 1:cancelled
jobs 102 1:uploaded
check "52" "of two newer runs, the later one has uploaded: skip"

runs 50 51
jobs 101 1:uploaded 2:waiting
check "51" "a newer run uploaded, then was re-run and waits: skip (its first build is already higher)"

runs 49 50
jobs 99 1:uploaded
check "" "only an older run has uploaded: upload"

touch "$work/down"
if run >/dev/null 2>&1; then
  echo "FAIL: a failed lookup must fail, not read as \"no newer upload\""
  failures=$((failures + 1))
else
  echo "ok:   a failed lookup fails (it doesn't read as \"no newer upload\")"
fi

[ "$failures" -eq 0 ] && echo "All newer-staging-upload checks passed." || {
  echo "$failures newer-staging-upload check(s) failed."
  exit 1
}
