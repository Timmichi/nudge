#!/usr/bin/env bash
# Tests scripts/clean-branches.sh on a throwaway repo, with a stand-in for gh that answers from made-up merged pull requests.
set -euo pipefail

script="$(cd "$(dirname "$0")" && pwd)/clean-branches.sh"
TMP=$(mktemp -d)
export TMP
trap 'rm -rf "$TMP"' EXIT
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com

# Stand-in for gh. Like the real one, it rejects unknown JSON fields and applies the caller's --jq to the JSON.
# prs.txt lines are "branch head-commit merge-commit". If race.txt names the branch asked about, it deletes that
# branch first, as another session starting at the same moment would.
mkdir "$TMP/bin"
cat >"$TMP/bin/gh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
[ -n "${FAKE_GH_FAIL:-}" ] && { echo "HTTP 401: Bad credentials" >&2; exit 1; }
[ "$1 $2" = "pr list" ] || { echo "stub: unexpected command: $*" >&2; exit 1; }
shift 2
head="" fields="" expr="" state=""
while [ $# -gt 0 ]; do
  case "$1" in
    --head) head=$2 ;; --json) fields=$2 ;; --jq) expr=$2 ;; --state) state=$2 ;; --repo) ;;
    *) echo "stub: unknown flag $1" >&2; exit 1 ;;
  esac
  shift 2
done
[ "$state" = merged ] || { echo "stub: expected --state merged" >&2; exit 1; }
for f in ${fields//,/ }; do
  case $f in headRefOid | mergeCommit | headRefName | baseRefName | number) ;; *) echo "Unknown JSON field: \"$f\"" >&2; exit 1 ;; esac
done
if [ -f "$TMP/race.txt" ] && [ "$(cat "$TMP/race.txt")" = "$head" ]; then git branch -D -q "$head"; fi
touch "$TMP/prs.txt"
awk -v h="$head" '$1 == h { printf "{\"headRefOid\":\"%s\",\"mergeCommit\":{\"oid\":\"%s\"}}\n", $2, $3 }' "$TMP/prs.txt" |
  jq -s -r "$expr"
EOF
chmod +x "$TMP/bin/gh"
export PATH="$TMP/bin:$PATH"

git init -q --bare -b main "$TMP/origin.git"
git clone -q "$TMP/origin.git" "$TMP/work" 2>/dev/null
cd "$TMP/work"
git commit -q --allow-empty -m start && git push -q origin main

# branch NAME [FROM]: commit on a new branch and push it.
branch() { git switch -q -c "$1" "${2:-main}" && git commit -q --allow-empty -m "$1" && git push -q origin "$1"; }
# merge_pr BRANCH INTO: merge it on GitHub's side, record the pull request, and delete GitHub's branch.
merge_pr() {
  local head
  head=$(git rev-parse "$1")
  git switch -q "$2" && git merge -q --no-ff -m "Merge $1" "$1" && git push -q origin "$2"
  echo "$1 $head $(git rev-parse HEAD)" >>"$TMP/prs.txt"
  git push -q origin --delete "$1"
}

branch merged-clean && merge_pr merged-clean main                    # deleted
branch merged-extra && merge_pr merged-extra main
git switch -q merged-extra && git commit -q --allow-empty -m "unpushed work"   # kept: extra commit
branch stack-1 && branch stack-2 stack-1 && merge_pr stack-2 stack-1  # kept: merged into stack-1, not main
branch still-open && merge_pr still-open main && git push -q origin still-open # kept quietly: on GitHub again
git switch -q -c local-only main && git commit -q --allow-empty -m prototype   # kept quietly: never had a pull request
branch in-worktree && merge_pr in-worktree main
branch raced && merge_pr raced main && echo raced >"$TMP/race.txt"    # another session deletes it mid-run
git switch -q main
git worktree add -q "$TMP/wt" in-worktree                            # kept: open in a worktree

fail=0
expect() { if [[ "$2" != *"$3"* ]]; then echo "FAIL: $1: expected \"$3\" in: $2"; fail=1; else echo "ok: $1"; fi; }
branches() { git for-each-ref --format='%(refname:short)' refs/heads | sort | tr '\n' ' '; }

# If gh fails, it shows gh's error and deletes nothing.
before=$(branches)
output=$(FAKE_GH_FAIL=1 "$script")
expect "a gh failure shows gh's error" "$output" "gh failed: HTTP 401: Bad credentials"
expect "a gh failure deletes nothing" "$(branches)" "$before"

output=$("$script") || { echo "FAIL: the script exited non-zero"; fail=1; }
expect "merged and clean is deleted" "$output" "Deleted merged branches from this Mac:
  merged-clean"
expect "a branch with extra commits is kept" "$output" "merged-extra: has commits that aren't in its merged pull request"
expect "a stacked branch whose merge isn't in main is kept" "$output" "stack-2: its pull request merged into another branch that isn't in main yet"
expect "a branch open in a worktree is kept" "$output" "in-worktree: open in a worktree"
expect "branches left" "$(branches)" "in-worktree local-only main merged-extra stack-1 stack-2 still-open "
for quiet in still-open local-only raced; do
  [[ "$output" != *"$quiet"* ]] && echo "ok: $quiet isn't mentioned" || { echo "FAIL: $quiet mentioned: $output"; fail=1; }
done

# With GitHub unreachable it shows git's error and deletes nothing.
git remote set-url origin "$TMP/missing.git"
before=$(branches)
output=$("$script")
expect "offline is skipped with git's reason" "$output" "git fetch failed: fatal:"
expect "offline deletes nothing" "$(branches)" "$before"

exit "$fail"
