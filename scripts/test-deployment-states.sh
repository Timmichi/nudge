#!/usr/bin/env bash
# Tests scripts/deployment-states.sh against a stand-in for `gh`. The expected answers come from GitHub's statuses
# as seen on deployment 8250988373: in_progress and failure posted in the same second, failure with the higher id.
set -uo pipefail

here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/bin"
cat >"$work/bin/gh" <<'EOF'
#!/usr/bin/env bash
[ -e "$WORK/down" ] && { echo "HTTP 502" >&2; exit 1; }
cat "$WORK/statuses.json"
EOF
chmod +x "$work/bin/gh"

failures=0
# check <expected states, comma-separated> <case name>: statuses.json holds the stand-in's answer.
check() {
  local got
  got=$(PATH="$work/bin:$PATH" WORK=$work GITHUB_REPOSITORY=Timmichi/nudge bash "$here/deployment-states.sh" 7 | paste -sd, -)
  if [ "$got" = "$1" ]; then echo "ok:   $2"; else echo "FAIL: $2 (got '$got', expected '$1')"; failures=$((failures + 1)); fi
}

# GitHub answers newest first, in pages; same second, so only the id tells them apart.
echo '[[{"id": 12, "state": "failure", "created_at": "2026-12-03T08:49:37Z"},
        {"id": 11, "state": "in_progress", "created_at": "2026-12-03T08:49:37Z"}]]' >"$work/statuses.json"
check "failure,in_progress" "two statuses in the same second: the higher id is the newest (a fast failure isn't unfinished)"
echo '[[{"id": 30, "state": "inactive", "created_at": "2026-12-03T09:10:00Z"}],
       [{"id": 21, "state": "success", "created_at": "2026-12-03T09:00:05Z"},
        {"id": 20, "state": "in_progress", "created_at": "2026-12-03T09:00:00Z"}]]' >"$work/statuses.json"
check "inactive,success,in_progress" "reads every page, newest first"
echo '[[]]' >"$work/statuses.json"
check "" "a record with no status yet prints nothing"
touch "$work/down"
if PATH="$work/bin:$PATH" WORK=$work GITHUB_REPOSITORY=Timmichi/nudge bash "$here/deployment-states.sh" 7 >/dev/null 2>&1; then
  echo "FAIL: a failed lookup must fail, not print nothing"; failures=$((failures + 1))
else
  echo "ok:   a failed lookup fails (it doesn't read as \"no status\")"
fi

[ "$failures" -eq 0 ] && echo "All deployment-states checks passed." || { echo "$failures deployment-states check(s) failed."; exit 1; }
