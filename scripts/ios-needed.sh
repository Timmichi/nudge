#!/usr/bin/env bash
# Says whether CI's iOS job runs (.github/workflows/ci.yml, job ios-needed). The iOS machines are the scarce ones (a
# run can wait an hour for one), so on a pull request it answers "no" when:
# - the PR changes only files the iOS job never checks (docs, specs, the API server...);
# - an open PR stacked above this one (based on its branch, or on one of theirs) changes iOS files: that PR's run
#   builds this PR's code too. Tim chose this on 2026-12-20 (docs/decisions/2026-12-20-ios-top-of-stack.md).
# Every push to main runs it. A skipped iOS job counts as passed, so any doubt (a failed lookup, an empty file list)
# answers "yes": a skip comes only from a clear "no".
#
# Usage (GH_TOKEN, REPO and EVENT set; on a PR also PR, HEAD_BRANCH and HEAD_REPO): scripts/ios-needed.sh
#   Writes run=true|false to GITHUB_OUTPUT, when set.
set -uo pipefail

out=${GITHUB_OUTPUT:-/dev/null}

# Files that never change what the iOS job builds or checks. Anything else, including a new kind of file, runs it.
# apps/api/openapi.json is not on this list: the Swift client is generated from it.
SKIPPABLE='^(docs/|specs/|ops/|apps/api/(prisma|src|test)/|[^/]+\.md$|\.github/(pull_request_template\.md|workflows/(size|claude-code-review|secrets|deploy-staging|promote)\.yml)$)'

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

# PRs stacked above this one, nearest first. Only PRs from this repo count: one from a fork can't stand in for it.
queue=("$HEAD_BRANCH")
while [ ${#queue[@]} -gt 0 ]; do
  above=$(gh pr list --repo "$REPO" --base "${queue[0]}" --state open --limit 100 \
    --json number,headRefName,isCrossRepository \
    --jq '.[] | select(.isCrossRepository | not) | "\(.number) \(.headRefName)"') ||
    answer true "Couldn't read the PRs stacked above, so the iOS job runs."
  queue=("${queue[@]:1}")
  while read -r number branch; do
    [ -n "$number" ] || continue
    queue+=("$branch")
    theirs=$(ios_files "$number") || answer true "Couldn't tell what #$number, stacked above, changes, so the iOS job runs."
    [ -z "$theirs" ] ||
      answer false "The iOS job runs on #$number, stacked above this PR, which has this PR's code too. Merge the stack only after #$number's iOS job passes."
  done <<<"$above"
done
answer true "No open PR stacked above this one changes iOS files, so the iOS job runs here."
