#!/usr/bin/env bash
# Tests scripts/clean-branches.sh on a throwaway repo, with a stand-in for gh that lists made-up merged pull requests.
set -euo pipefail

script="$(cd "$(dirname "$0")" && pwd)/clean-branches.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com

# The stand-in gh prints whatever merged pull requests the test writes to prs.txt.
mkdir "$tmp/bin"
printf '#!/usr/bin/env bash\ncat "%s/prs.txt"\n' "$tmp" >"$tmp/bin/gh"
chmod +x "$tmp/bin/gh"
export PATH="$tmp/bin:$PATH"

git init -q --bare -b main "$tmp/origin.git"
git clone -q "$tmp/origin.git" "$tmp/work" 2>/dev/null
cd "$tmp/work"
git commit -q --allow-empty -m start && git push -q origin main

# branch NAME: commit on a new branch from main and push it.
branch() { git switch -q -c "$1" main && git commit -q --allow-empty -m "$1" && git push -q origin "$1"; }
merged() { echo "$1 $(git rev-parse "$1")" >>"$tmp/prs.txt"; git push -q origin --delete "$1"; }

branch merged-clean && merged merged-clean                     # deleted
branch merged-extra && merged merged-extra
git commit -q --allow-empty -m "unpushed work"                 # kept: extra commit
branch still-open                                              # kept: still on GitHub
echo "still-open $(git rev-parse still-open)" >>"$tmp/prs.txt"
git switch -q -c local-only main && git commit -q --allow-empty -m prototype   # kept: never had a pull request
branch in-worktree && merged in-worktree
git switch -q main
git worktree add -q "$tmp/wt" in-worktree                      # kept: open in a worktree

output=$("$script")
left=$(git for-each-ref --format='%(refname:short)' refs/heads | sort | tr '\n' ' ')

fail=0
expect() { if [[ "$2" != *"$3"* ]]; then echo "FAIL: $1: expected \"$3\" in: $2"; fail=1; else echo "ok: $1"; fi; }
expect "merged and clean is deleted" "$output" "Deleted merged branches from this Mac:
  merged-clean"
[[ " $left" != *" merged-clean "* ]] || { echo "FAIL: merged-clean still exists"; fail=1; }
expect "a branch with extra commits is kept" "$output" "merged-extra: has commits that aren't in its merged pull request"
expect "a branch open in a worktree is kept" "$output" "in-worktree: open in a worktree"
expect "branches left" "$left" "in-worktree local-only main merged-extra still-open "
[[ "$output" != *still-open* && "$output" != *local-only* ]] && echo "ok: still-open and local-only aren't mentioned" \
  || { echo "FAIL: still-open or local-only mentioned: $output"; fail=1; }

# With GitHub unreachable it says so and deletes nothing.
git remote set-url origin "$tmp/missing.git"
before=$(git for-each-ref refs/heads | wc -l)
output=$("$script")
expect "offline is skipped" "$output" "couldn't reach GitHub"
[ "$(git for-each-ref refs/heads | wc -l)" = "$before" ] && echo "ok: offline deletes nothing" || { echo "FAIL: offline deleted"; fail=1; }

exit "$fail"
