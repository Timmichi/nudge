#!/usr/bin/env bash
# Deletes this Mac's copy of a branch once its work is in main, so the branch list only shows live work.
# A branch is deleted only when all four are true:
#   1. GitHub no longer has a branch of that name (it is deleted when the pull request merges);
#   2. a merged pull request came from a branch of that name;
#   3. this copy is exactly what that pull request merged, with no extra commits;
#   4. that merge is in main. A stacked pull request merges into the one below it, so 2 alone doesn't mean main has it.
# A branch that fails 3 or 4, or is open in a worktree, is kept and listed. A branch that never had a merged
# pull request (motion-prototype) is never touched.
# Runs when a Claude Code session starts (.claude/settings.json). Safe to run by hand: scripts/clean-branches.sh
set -euo pipefail

if ! fetch_error=$(git fetch --prune --quiet origin 2>&1); then
  echo "Branch cleanup skipped: git fetch failed: $(head -n 1 <<<"$fetch_error")"
  exit 0
fi

# Branches that only exist on this Mac: the only ones that could be leftovers.
candidates=""
while IFS= read -r branch; do
  [ "$branch" = main ] && continue
  git show-ref --verify --quiet "refs/remotes/origin/$branch" && continue
  candidates+="$branch"$'\n'
done < <(git for-each-ref --format='%(refname:short)' refs/heads)
[ -z "$candidates" ] && exit 0

# Ask GitHub about origin's repo, whatever other remotes this clone has.
repo=$(git remote get-url origin | sed -E 's#^(https://|ssh://)?(git@)?github\.com[:/]##; s#\.git$##')
in_worktree=$(git worktree list --porcelain | sed -n 's|^branch refs/heads/||p')
deleted="" kept=""
while IFS= read -r branch; do
  [ -z "$branch" ] && continue
  # Each merged pull request from this branch name, as "head-commit merge-commit" lines.
  if ! merged=$(gh pr list --repo "$repo" --state merged --head "$branch" --json headRefOid,mergeCommit \
    --jq '.[] | .headRefOid + " " + .mergeCommit.oid' 2>&1); then
    echo "Branch cleanup skipped: gh failed: $(head -n 1 <<<"$merged")"
    exit 0
  fi
  [ -z "$merged" ] && continue   # never had a merged pull request: local-only work, leave it alone
  # Another session (another worktree) may have deleted it a moment ago.
  tip=$(git rev-parse --verify --quiet "refs/heads/$branch") || continue
  merge_commit=$(awk -v t="$tip" '$1 == t { print $2; exit }' <<<"$merged")
  if [ -z "$merge_commit" ]; then
    kept+="  $branch: has commits that aren't in its merged pull request"$'\n'
  elif ! git merge-base --is-ancestor "$merge_commit" origin/main 2>/dev/null; then
    kept+="  $branch: its pull request merged into another branch that isn't in main yet"$'\n'
  elif grep -Fqx "$branch" <<<"$in_worktree"; then
    kept+="  $branch: open in a worktree (switch it to another branch first)"$'\n'
  elif git branch -D --quiet "$branch" 2>/dev/null; then
    # -D, not -d: after a squash merge, git alone can't tell the branch was merged. Checks 3 and 4 are the proof.
    deleted+="  $branch"$'\n'
  elif git show-ref --verify --quiet "refs/heads/$branch"; then
    kept+="  $branch: git refused to delete it"$'\n'
  fi   # else another session deleted it first: nothing to do
done <<<"$candidates"

[ -n "$deleted" ] && printf 'Deleted merged branches from this Mac:\n%s' "$deleted"
[ -n "$kept" ] && printf 'Kept, though their pull request is merged:\n%s' "$kept"
exit 0
