#!/usr/bin/env bash
# Deletes this Mac's copy of a branch once its pull request is merged, so the branch list only shows live work.
# A branch is deleted only when all three are true:
#   1. GitHub no longer has a branch of that name (it is deleted when the pull request merges);
#   2. a merged pull request came from a branch of that name;
#   3. this copy is exactly what that pull request merged, with no extra commits.
# A branch that fails 3, or is open in a worktree, is kept and listed. A branch that never had a merged
# pull request (motion-prototype) is never touched.
# Runs when a Claude Code session starts (.claude/settings.json). Safe to run by hand: scripts/clean-branches.sh
set -euo pipefail

if ! git fetch --prune --quiet origin 2>/dev/null; then
  echo "Branch cleanup skipped: couldn't reach GitHub."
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

# Every merged pull request, as "branch-name head-commit" lines.
if ! merged=$(gh pr list --state merged --limit 1000 --json headRefName,headRefOid \
  --jq '.[] | .headRefName + " " + .headRefOid'); then
  echo "Branch cleanup skipped: couldn't list pull requests (is gh signed in?)."
  exit 0
fi

in_worktree=$(git worktree list --porcelain | sed -n 's|^branch refs/heads/||p')
deleted="" kept=""
while IFS= read -r branch; do
  [ -z "$branch" ] && continue
  # Never had a merged pull request: local-only work. Leave it alone.
  awk -v b="$branch" '$1 == b { found = 1 } END { exit !found }' <<<"$merged" || continue
  tip=$(git rev-parse "refs/heads/$branch")
  if ! grep -Fqx "$branch $tip" <<<"$merged"; then
    kept+="  $branch: has commits that aren't in its merged pull request"$'\n'
  elif grep -Fqx "$branch" <<<"$in_worktree"; then
    kept+="  $branch: open in a worktree (switch it to another branch first)"$'\n'
  else
    # -D, not -d: after a squash merge, git alone can't tell the branch was merged. Check 3 above is the proof.
    git branch -D --quiet "$branch"
    deleted+="  $branch"$'\n'
  fi
done <<<"$candidates"

[ -n "$deleted" ] && printf 'Deleted merged branches from this Mac:\n%s' "$deleted"
[ -n "$kept" ] && printf 'Kept, though their pull request is merged:\n%s' "$kept"
exit 0
