#!/usr/bin/env bash
# Tests scripts/evals-plan.sh against a stand-in for `gh` (no network, no model) and a scratch git repo. Each case names
# the behaviour it checks; the expected answers come from specs/010-nudge-agent/evals.md, "Run it".
set -uo pipefail

here=$(cd "$(dirname "$0")" && pwd)
workflow="$here/../.github/workflows/evals.yml"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/bin" "$work/repo"
today=$(date -u +%F)

# The stand-in answers from files: above-<branch> (the PRs based on that branch, "number branch" lines), files-<number>
# (a PR's changed files) and caches (one cache key a line). A file named "down" makes every call fail.
cat >"$work/bin/gh" <<'EOF'
#!/usr/bin/env bash
[ -e "$WORK/down" ] && { echo "HTTP 502" >&2; exit 1; }
args="$*"
key=${args##*key=} key=${key%%&*}
case "$args" in
  "pr list "*) for a; do [ "${prev:-}" = --base ] && cat "$WORK/above-$a" 2>/dev/null; prev=$a; done ;;
  *"/pulls/"*"/files"*) n=${args#*/pulls/}; cat "$WORK/files-${n%%/*}" ;;
  *"actions/caches?key=evals-verdict-"*) grep -m 1 "^$key" "$WORK/caches" || true ;;
  *"actions/caches?key=evals-day-"*) grep -c "^$key" "$WORK/caches" || true ;;
  *) echo "unexpected gh call: $*" >&2; exit 1 ;;
esac
EOF
chmod +x "$work/bin/gh"

# A repo with one file in each part the paths list names, or leaves out.
cd "$work/repo" || exit 1
git init -q && git config user.email t@t && git config user.name t
for f in apps/api/src/modules/ai/prompt.ts apps/api/src/modules/ai/reroll.ts apps/api/src/modules/agent/routes.ts \
  apps/api/src/rules/days.ts apps/api/src/rules/days.test.ts apps/api/evals/cases.ts apps/api/evals/run.ts \
  apps/api/src/modules/friends/routes.ts docs/copy.md; do
  mkdir -p "$(dirname "$f")" && echo one >"$f"
done
git add -A && git commit -qm one

failures=0
fail() {
  echo "FAIL: $1"
  sed 's/^/    /' "$work/output"
  failures=$((failures + 1))
}
# plan <event>: runs the script on the repo as it is now.
plan() {
  : >"$work/out"
  PATH="$work/bin:$PATH" WORK=$work GH_TOKEN=x GITHUB_REPOSITORY=Timmichi/nudge GITHUB_OUTPUT=$work/out \
    EVALS_WORKFLOW=$workflow EVENT=$1 PR=700 HEAD_BRANCH=feat bash "$here/evals-plan.sh" >"$work/output" 2>&1
}
code() { sed -n 's/^code=//p' "$work/out"; }
# expect <exit: 0|1> <run=true|run=false> <text the output must contain> <case name> [event]
expect() {
  plan "${5:-pull_request}"
  local status=$?
  if [ "$status" != "$1" ] || ! grep -qx "$2" "$work/out" || ! grep -qF -- "$3" "$work/output" "$work/out"; then
    fail "$4 (exit $status)"
  else
    echo "ok:   $4"
  fi
}
: >"$work/caches"

# Rule 2: only the AI code counts, the evals' runner and reports not.
plan pull_request && first=$(code)
[ -n "$first" ] && echo "ok:   gives a hash of the AI code" || fail "no code hash"
same() { # same <yes|no> <file> <case name>: whether the hash stays the same after a change to that file
  echo two >>"$1" && git commit -qam "$1"
  plan pull_request
  local now
  now=$(code)
  if { [ "$2" = yes ] && [ "$now" = "$first" ]; } || { [ "$2" = no ] && [ "$now" != "$first" ]; }; then
    echo "ok:   $3"
  else
    fail "$3"
  fi
  first=$now
}
same apps/api/evals/run.ts yes "a change to the evals' runner isn't a change to the AI code"
same docs/copy.md yes "a change outside the AI code (a rebase onto a new main) leaves the hash as it was"
same apps/api/src/modules/friends/routes.ts yes "nor does a change to another server module"
same apps/api/src/modules/ai/reroll.ts yes "nor one to rerolls, which no case tests"
same apps/api/src/rules/days.test.ts yes "nor one to a rule's unit tests"
same apps/api/src/modules/ai/prompt.ts no "a change to the prompt changes the hash"
same apps/api/src/rules/days.ts no "...as does one to a rule"
same apps/api/evals/cases.ts no "...and one to the cases"
code=$first

# Rule 1: a stacked PR above runs instead, and the same AI code isn't run twice.
expect 0 run=true "" "a PR with no stack, no earlier run and budget left runs"
grep -qx "day=$today" "$work/out" && echo "ok:   ...and names today's UTC day for its budget mark" || fail "no day= output"
echo "701 mid" >"$work/above-feat"
printf 'apps/ios/Sources/Chat/ChatStore.swift\napps/api/evals/run.ts\n' >"$work/files-701"
expect 0 run=true "" "a PR above that changes only the runner and the app doesn't take over the run"
echo "702 top" >"$work/above-mid"
printf 'docs/copy.md\napps/api/evals/cases.ts\n' >"$work/files-702"
expect 0 run=false "The evals run on #702" "a PR two above that changes the cases runs instead"
rm "$work/above-feat" "$work/above-mid"

echo "evals-verdict-$code-pass-555-1" >"$work/caches"
expect 0 run=false "actions/runs/555, which passed" "the same AI code as a run that passed: green, no run"
echo "evals-verdict-$code-fail-556-2" >"$work/caches"
expect 1 run=false "actions/runs/556, which failed" "the same AI code as a run that failed: red, no run"
echo "evals-verdict-0000-fail-557-1" >"$work/caches"
expect 0 run=true "" "a verdict on other AI code doesn't count"

# Rule 3: at most 6 runs a UTC day, but the weekly run and a run by hand always go.
for i in 1 2 3 4 5; do echo "evals-day-$today-90$i-1"; done >"$work/caches"
echo "evals-day-2026-01-01-800-1" >>"$work/caches"
expect 0 run=true "" "5 runs today (and one on another day) leave room for a 6th"
echo "evals-day-$today-906-1" >>"$work/caches"
expect 1 run=false "Eval budget for today used; runs again tomorrow or on the weekly run." "the 7th run today is red, with the line saying when it runs"
expect 0 run=true "" "...but the weekly run goes ahead" schedule
expect 0 run=true "" "...and so does a run by hand" workflow_dispatch

touch "$work/down"
plan pull_request && fail "a failed lookup went ahead" || {
  grep -qx run=true "$work/out" && fail "a failed lookup wrote run=true" || echo "ok:   a failed lookup stops, instead of running or skipping"
}

# The rules left out of the AI code: nothing in the AI code imports them, directly or through another rule.
src="$here/../apps/api/src"
unused=$(sed -n 's#^      - "!apps/api/src/rules/\([a-z-]*\)\.ts"$#\1#p' "$workflow")
[ -n "$unused" ] || fail "no rules left out of the AI code"
for name in $unused; do
  users=$(grep -rlE "rules/$name\"|\"\./$name\"" "$src/modules/ai" "$src/modules/agent" "$src/rules" --include='*.ts' |
    grep -v '\.test\.ts$' | grep -vE "/rules/($(echo $unused | tr ' ' '|'))\.ts$")
  [ -z "$users" ] && echo "ok:   the chat's code doesn't use rules/$name.ts" || { echo "$users" >"$work/output"; fail "rules/$name.ts is left out of the AI code but used by:"; }
done

[ "$failures" -eq 0 ] || { echo "$failures failed"; exit 1; }
echo "All passed."
