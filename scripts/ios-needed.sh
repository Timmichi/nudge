#!/usr/bin/env bash
# Says whether CI's iOS job runs (.github/workflows/ci.yml, job ios-needed). The iOS machines are the scarce ones (a
# run can wait an hour for one), so on a pull request it answers "no" when:
# - the PR changes only files the iOS job never checks (docs, specs, the API server...);
# - an open PR stacked above this one (based on its branch, or on one of theirs) changes iOS files and has this PR's
#   newest commit: that PR's run builds this PR's code too. Tim chose this on 2026-12-20 (docs/decisions/2026-12-20-ios-top-of-stack.md).
# Every push to main runs it. A skipped iOS job counts as passed, so any doubt (a failed lookup, an empty file list)
# answers "yes": a skip comes only from a clear "no".
#
# Usage (GH_TOKEN, REPO and EVENT set; on a PR also PR, IS_DRAFT, HEAD_BRANCH, HEAD_SHA and HEAD_REPO): scripts/ios-needed.sh
#   Writes run=true|false to GITHUB_OUTPUT, when set.
set -uo pipefail

out=${GITHUB_OUTPUT:-/dev/null}

# Files that never change what the iOS job builds or checks. Anything else, including a new kind of file, runs it.
# apps/api/openapi.json is not on this list: the Swift client is generated from it.
SKIPPABLE='^(docs/|specs/|ops/|apps/api/(prisma|src|test)/|[^/]+\.md$|\.github/(pull_request_template\.md|workflows/(size|claude-code-review|secrets|deploy-staging|testflight-staging|promote)\.yml)$)'

answer() { # answer <true|false> <the line on the check>
  echo "run=$1" >>"$out"
  echo "::notice::$2"
  exit 0
}

# ios_files <pr number>: the PR's files the iOS job checks, one a line. Renamed files list both names, so a file moved
# out of an iOS folder still counts. Fails when GitHub's API does, or when the PR lists no files at all (odd, so it
# counts as doubt).
ios_files() {
  local files
  files=$(gh api "repos/$REPO/pulls/$1/files" --paginate --jq '.[] | .filename, (.previous_filename // empty)') || return 1
  [ -n "$files" ] || return 1
  echo "$files" | grep -vE "$SKIPPABLE" || true
}

[ "$EVENT" = pull_request ] || answer true "Every push to main runs the iOS job."

mine=$(ios_files "$PR") || answer true "Couldn't tell what this PR changes, so the iOS job runs."
echo "Files that need the iOS job:"
echo "${mine:-none}"
[ -n "$mine" ] || answer false "This PR changes nothing the iOS job checks."

# A PR from a fork names a branch in its own repo, so a stack lookup by that name would find this repo's PRs instead.
[ "$HEAD_REPO" = "$REPO" ] || answer true "This PR comes from a fork, so the iOS job runs here."

# PRs stacked above this one, nearest first. A PR from a fork doesn't count, nor a draft above a PR that isn't one:
# they may never merge. (A stack opened as drafts still runs once.) Of those that change iOS files and already have
# this PR's newest commit, the highest is the one whose iOS job runs.
top="" queue=("$HEAD_BRANCH")
while [ ${#queue[@]} -gt 0 ]; do
  above=$(gh pr list --repo "$REPO" --base "${queue[0]}" --state open --limit 100 \
    --json number,headRefName,headRefOid,isCrossRepository,isDraft \
    --jq '.[] | select(.isCrossRepository | not) | "\(.number) \(.headRefName) \(.headRefOid) \(.isDraft)"') ||
    answer true "Couldn't read the PRs stacked above, so the iOS job runs."
  queue=("${queue[@]:1}")
  while read -r number branch sha draft; do
    [ -n "$number" ] || continue
    queue+=("$branch")
    [ "$draft" = false ] || [ "$IS_DRAFT" = true ] || continue
    theirs=$(ios_files "$number") || answer true "Couldn't tell what #$number, stacked above, changes, so the iOS job runs."
    [ -n "$theirs" ] || continue
    # A push to this branch alone leaves the PR above on the old code until the stack is pushed again.
    has=$(gh api "repos/$REPO/compare/$HEAD_SHA...$sha?per_page=1" --jq .status) ||
      answer true "Couldn't tell whether #$number, stacked above, has this PR's newest commit, so the iOS job runs."
    if [ "$has" = ahead ] || [ "$has" = identical ]; then top=$number; fi
  done <<<"$above"
done
[ -z "$top" ] ||
  answer false "The iOS job runs on #$top, stacked above this PR, which has this PR's code too. Merge the stack only after #$top's iOS job passes."
answer true "No open PR stacked above this one changes iOS files with this PR's newest commit, so the iOS job runs here."
