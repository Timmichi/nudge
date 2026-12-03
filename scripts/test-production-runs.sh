#!/usr/bin/env bash
# Tests scripts/production-runs.sh against a stand-in for `gh`: production's newest record names the commit production
# runs if it succeeded (plan.md "TestFlight"); if it failed or hasn't finished, production may serve either commit, so
# nothing is printed.
set -uo pipefail

here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/bin"
# The stand-in answers the deployments list from deployments.json, and a record's statuses from statuses-<id>.json.
cat >"$work/bin/gh" <<'EOF'
#!/usr/bin/env bash
[ -e "$WORK/down" ] && { echo "HTTP 502" >&2; exit 1; }
for arg; do
  if [[ $arg =~ /deployments/([0-9]+)/statuses ]]; then cat "$WORK/statuses-${BASH_REMATCH[1]}.json"; exit; fi
done
cat "$WORK/deployments.json"
EOF
chmod +x "$work/bin/gh"

a=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
b=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
failures=0
run() { PATH="$work/bin:$PATH" WORK=$work GITHUB_REPOSITORY=Timmichi/nudge bash "$here/production-runs.sh"; }
check() { # check <expected output> <case name>
  local got
  got=$(run 2>/dev/null)
  if [ "$got" = "$1" ]; then echo "ok:   $2"; else echo "FAIL: $2 (got '$got', expected '$1')"; failures=$((failures + 1)); fi
}

echo '[[{"id": 2, "sha": "'$b'"}, {"id": 1, "sha": "'$a'"}]]' >"$work/deployments.json"
echo '[[{"id": 21, "state": "success"}, {"id": 20, "state": "in_progress"}]]' >"$work/statuses-2.json"
echo '[[{"id": 11, "state": "success"}]]' >"$work/statuses-1.json"
check "$b" "the newest record succeeded: its commit"

echo '[[{"id": 22, "state": "failure"}, {"id": 20, "state": "in_progress"}]]' >"$work/statuses-2.json"
check "" "the newest record failed: nothing (production may serve it or the older one)"

echo '[[{"id": 20, "state": "in_progress"}]]' >"$work/statuses-2.json"
check "" "the newest record hasn't finished: nothing"

echo '[[]]' >"$work/deployments.json"
check "" "never deployed: nothing"

touch "$work/down"
if run >/dev/null 2>&1; then
  echo "FAIL: a failed lookup must fail, not print nothing"
  failures=$((failures + 1))
else
  echo "ok:   a failed lookup fails (it doesn't read as \"never deployed\")"
fi

[ "$failures" -eq 0 ] && echo "All production-runs checks passed." || {
  echo "$failures production-runs check(s) failed."
  exit 1
}
