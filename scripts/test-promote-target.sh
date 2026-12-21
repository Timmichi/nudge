#!/usr/bin/env bash
# Tests scripts/promote-target.sh against a stand-in for `gh` (no network). Each case names the behaviour it checks;
# the expected answers come from plan.md "promote.yml".
set -uo pipefail

here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/bin"
a=$(printf 'a%.0s' {1..40}) b=$(printf 'b%.0s' {1..40}) c=$(printf 'c%.0s' {1..40})
da="sha256:$(printf '1%.0s' {1..64})" db="sha256:$(printf '2%.0s' {1..64})"

# The stand-in answers from files: deployments.json, statuses-<id>.json, "attest" (ok or bad) and checks.json (the
# commit's ios check runs). A file named
# "down" makes every API call fail, and "statuses-down" only the statuses lookups. Every call is logged.
cat >"$work/bin/gh" <<'EOF'
#!/usr/bin/env bash
echo "$*" >>"$WORK/calls.log"
[ -e "$WORK/down" ] && { echo "HTTP 502" >&2; exit 1; }
case "$1 $*" in
  attestation*) [ "$(cat "$WORK/attest")" = ok ] ;;
  *deployments\?environment=staging*) cat "$WORK/deployments.json" ;;
  *commits/*/check-runs\?check_name=ios\&*) cat "$WORK/checks.json" ;;
  *deployments\?environment=production*) cat "$WORK/production.json" 2>/dev/null || echo '[]' ;; # none by default
  *statuses*)
    [ -e "$WORK/statuses-down" ] && { echo "HTTP 503" >&2; exit 1; }
    for path; do :; done # the last argument: repos/<owner>/<repo>/deployments/<id>/statuses
    path=${path%/statuses}
    cat "$WORK/statuses-${path##*/}.json"
    ;;
  *) echo "unexpected gh call: $*" >&2; exit 1 ;;
esac
EOF
chmod +x "$work/bin/gh"

# records <id|sha|digest|created>...: staging's records, given oldest first; "-" for no digest. Pages of one each.
records() {
  local r out="["
  for r in "$@"; do
    IFS="|" read -r id sha digest created <<<"$r"
    out+=$(jq -n --argjson id "$id" --arg sha "$sha" --arg d "$digest" --arg t "$created" \
      '[{id: $id, sha: $sha, created_at: $t, payload: (if $d == "-" then {} else {digest: $d} end)}]'),
  done
  echo "${out%,}]" >"$work/deployments.json"
}
# states <id> <state>...: a record's statuses, given oldest first. Like GitHub, the stand-in answers newest first, and
# all in the same second, so only the status ids order them.
states() {
  local id=$1 i=0 s list=""
  shift
  for s in "$@"; do
    list="{\"id\":$((id * 10 + i)),\"state\":\"$s\",\"created_at\":\"2026-12-03T00:00:00Z\"}${list:+,}$list"
    i=$((i + 1))
  done
  echo "[[$list]]" >"$work/statuses-$id.json"
}

failures=0
# run <expect: ok|fail> <text the output must contain> <case name> [commit]
run() {
  local expect=$1 needle=$2 name=$3 status
  : >"$work/calls.log"
  : >"$work/out"
  PATH="$work/bin:$PATH" WORK=$work GH_TOKEN=x GITHUB_REPOSITORY=Timmichi/nudge GITHUB_OUTPUT=$work/out \
    bash "$here/promote-target.sh" ${4:+"$4"} >"$work/output" 2>&1
  status=$?
  if { [ "$expect" = ok ] && [ $status -ne 0 ]; } || { [ "$expect" = fail ] && [ $status -eq 0 ]; } ||
    ! grep -qF -- "$needle" "$work/output" "$work/out"; then
    echo "FAIL: $name (exit $status)"; sed 's/^/    /' "$work/output"; failures=$((failures + 1))
  else
    echo "ok:   $name"
  fi
}

echo ok >"$work/attest"
# ios <conclusion or status>...: the commit's ios check runs, oldest first, from GitHub Actions (passed by default).
ios() {
  jq -n '{check_runs: [$ARGS.positional | to_entries[] | {id: (.key + 1), app: {slug: "github-actions"}}
    + (if .value | test("^(queued|in_progress)$") then {status: .value, conclusion: null}
       else {status: "completed", conclusion: .value} end)]}' --args "$@" >"$work/checks.json"
}
ios success
# a ran, then b ran (so a reads inactive now), then c failed.
records "1|$a|$da|2026-12-01T00:00:00Z" "2|$b|$db|2026-12-02T00:00:00Z" "3|$c|-|2026-12-03T00:00:00Z"
states 1 in_progress success inactive
states 2 in_progress success
states 3 in_progress failure
run ok "sha=$b" "with no commit, takes what staging runs now (skips a newer failed deploy)"
grep -qx "digest=$db" "$work/out" && echo "ok:   ...with the digest staging ran for it" ||
  { echo "FAIL: the digest isn't the one staging's record names"; failures=$((failures + 1)); }
grep -qF -- "attestation verify oci://ghcr.io/timmichi/nudge-api@$db --repo Timmichi/nudge --signer-workflow Timmichi/nudge/.github/workflows/deploy-staging.yml --source-ref refs/heads/main --source-digest $b" "$work/calls.log" &&
  echo "ok:   ...after checking its attestation: this workflow, on main, from that commit" ||
  { echo "FAIL: the attestation check isn't the expected one"; failures=$((failures + 1)); }

grep -qF "commits/$b/check-runs?check_name=ios" "$work/calls.log" &&
  echo "ok:   ...after checking that commit's ios job passed" ||
  { echo "FAIL: it didn't look up that commit's ios job"; failures=$((failures + 1)); }

# Staging deploys before CI's ios job finishes (decided 2026-12-20): Promote waits for it to pass.
ios in_progress
run fail "haven't finished (in_progress)" "stops while the commit's ios job is still running"
ios failure
run fail "didn't pass CI's iOS checks (the ios job: failure)" "refuses a commit whose ios job failed"
ios failure success
run ok "sha=$b" "goes ahead when a re-run of a failed ios job passed (the newest run counts)"
ios success failure
run fail "didn't pass CI's iOS checks" "refuses when the newest ios run failed, though an older one passed"
ios
run fail "never ran" "refuses a commit with no ios check run"
echo '{"check_runs": [{"id": 1, "app": {"slug": "someone-else"}, "status": "completed", "conclusion": "success"}]}' \
  >"$work/checks.json"
run fail "never ran" "ignores an ios check run from another app"
ios success

run ok "sha=$a" "a commit staging ran before (a rollback) is accepted, with its own digest" "$a"
grep -qx "digest=$da" "$work/out" || { echo "FAIL: the rollback's digest isn't a's"; failures=$((failures + 1)); }
grep -qE "deployments/[23]/statuses" "$work/calls.log" &&
  { echo "FAIL: a rollback looked up other commits' records"; failures=$((failures + 1)); }
run fail "never deployed successfully to staging" "refuses a commit whose staging deploy failed" "$c"
run fail "never deployed successfully to staging" "refuses a commit staging never ran" "$(printf 'd%.0s' {1..40})"
run fail "isn't a full 40-character commit SHA" "refuses a short SHA" "${b:0:7}"

echo bad >"$work/attest"
run fail "has no build attestation" "refuses an image without main's attestation for that commit"
echo ok >"$work/attest"

states 3 in_progress
run fail "Staging's newest deploy hasn't finished" "with no commit, stops while a newer staging deploy has no result"
run ok "sha=$b" "...but a commit given by hand still goes ahead" "$b"
states 3 in_progress failure

# Production's own records (ids 8 and 9): the newest must have a result.
echo '[[{"id": 8, "sha": "x"}, {"id": 9, "sha": "y"}]]' >"$work/production.json"
states 8 in_progress success
states 9 in_progress
run fail "Production's last deploy (record 9) has no result" "stops while production's newest deploy has no result"
RAILWAY_CHECKED=true run ok "checked=9" "...unless the run says a person checked Railway (it names the record checked)"
# The api job's second check, once its turn comes: it goes past only the record checked when the run started.
settled() { # settled <expect: ok|fail> <case name> [record checked]
  if PATH="$work/bin:$PATH" WORK=$work GITHUB_REPOSITORY=Timmichi/nudge bash "$here/production-settled.sh" ${3:+"$3"} \
    >"$work/output" 2>&1; then got=ok; else got=fail; fi
  if [ "$got" = "$1" ]; then echo "ok:   $2"; else echo "FAIL: $2"; sed 's/^/    /' "$work/output"; failures=$((failures + 1)); fi
}
settled ok "the api job goes past the record checked when the run started" 9
settled fail "the api job stops on an unfinished record nobody checked"
echo '[[{"id": 8, "sha": "x"}, {"id": 9, "sha": "y"}, {"id": 10, "sha": "z"}]]' >"$work/production.json"
states 10 in_progress
settled fail "the api job stops when a later run left a newer record unfinished, though 9 was checked" 9
echo '[[{"id": 8, "sha": "x"}, {"id": 9, "sha": "y"}]]' >"$work/production.json"
states 9 in_progress failure
run ok "sha=$b" "goes ahead once production's newest deploy has a result (even a failure)"
rm "$work/production.json"

records "1|$a|-|2026-12-01T00:00:00Z"
states 1 in_progress success
run fail "names no image digest" "refuses a record without a digest (deployed before Promote existed)"

records
run fail "Staging has no successful deploy yet" "with no records at all, says there's nothing to promote"

records "1|$a|$da|2026-12-01T00:00:00Z"
touch "$work/statuses-down"
run fail "HTTP 503" "a failed statuses lookup stops, instead of reading as \"never deployed\"" "$a"
grep -qF "never deployed" "$work/output" &&
  { echo "FAIL: ...but it said the commit never deployed"; failures=$((failures + 1)); }
rm "$work/statuses-down"
touch "$work/down"
run fail "HTTP 502" "a failed lookup stops, instead of looking like no deploys"
grep -q . "$work/out" && { echo "FAIL: wrote outputs after a failed lookup"; failures=$((failures + 1)); }

[ "$failures" -eq 0 ] && echo "All Promote target checks passed." || { echo "$failures Promote target check(s) failed."; exit 1; }
