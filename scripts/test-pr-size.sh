#!/usr/bin/env bash
# Tests scripts/pr-size.sh in a throwaway git repo: a PR stacked on a parent that was squash-merged into main counts
# only its own lines, not the parent's again. Usage: scripts/test-pr-size.sh
set -uo pipefail
# This Mac's own git settings (signing, hooks, templates) must not affect the throwaway repo.
# The real job summary is not for these throwaway runs.
unset GITHUB_STEP_SUMMARY
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
script="$(cd "$(dirname "$0")" && pwd)/pr-size.sh"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
failures=0
g() { git -c user.name=t -c user.email=t@t "$@"; }
lines_of() { seq 1 "$1" | sed "s/^/$2 /"; }

check() { # check <name> <want line count> <want exit>: runs the script on the repo built below
  local name=$1 want=$2 code=$3 out got
  out=$("$script" main 2>&1); got=$?
  if [ "$got" = "$code" ] && echo "$out" | grep -q "Hand-written lines changed: $want "; then echo "ok   $name"; else
    echo "FAIL $name (want $want lines, exit $code; got exit $got)"; echo "$out" | sed 's/^/     /'; failures=$((failures + 1)); fi
}

cd "$work" && git init -q -b main && g commit -q --allow-empty -m base || exit 1
# The parent PR: 300 lines on its own branch, in two commits.
g checkout -q -b parent && lines_of 150 p1 >parent1.txt && g add . && g commit -q -m parent-1 &&
  lines_of 150 p2 >parent2.txt && g add . && g commit -q -m parent-2 || exit 1
# The child PR starts on the parent's commits and adds 150 lines of its own.
g checkout -q -b child && lines_of 150 c >child.txt && g add . && g commit -q -m child || exit 1
# The parent is squash-merged into main: one new commit, not the parent's two.
g checkout -q main && g merge -q --squash parent >/dev/null && g commit -q -m "parent (squashed)" || exit 1
g checkout -q child

check "a child of a squash-merged parent counts only its own 150 lines" 150 0

# A change that really is over 400 lines still fails.
lines_of 300 big >big.txt && g add . && g commit -q -m big
check "over 400 lines of its own still fails" 450 1

# A conflict with main falls back to counting from the merge base (301 here: the parent's 300 lines and the clash),
# with a note. The PR can't merge until it is rebased anyway.
g checkout -q main && echo main >clash.txt && g add . && g commit -q -m main-clash &&
  g checkout -q -b clash parent && echo clash >clash.txt && g add . && g commit -q -m clash || exit 1
out=$("$script" main 2>&1); got=$?
if [ "$got" = 0 ] && echo "$out" | grep -q "^Note: .*conflict" && echo "$out" | grep -q "changed: 301 "; then echo "ok   a conflict falls back with a note"; else
  echo "FAIL a conflict falls back with a note (exit $got)"; echo "$out" | sed 's/^/     /'; failures=$((failures + 1)); fi

[ "$failures" = 0 ] && echo "All passed." || { echo "$failures failed."; exit 1; }
