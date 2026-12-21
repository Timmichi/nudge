#!/usr/bin/env bash
# Decides whether the Evals check calls the real model (specs/010-nudge-agent/evals.md, "Run it"). On a PR it doesn't
# when:
# - an open PR stacked above this one changes the chat's AI code: that PR's run tests this one's code too;
# - the chat's AI code here is the same as a PR run already tested (a rebase onto a main whose AI code didn't change):
#   that run's verdict stands, passed or failed;
# - today's runs (UTC, the whole repo's, the weekly one too) have used the day's budget.
# A run by hand always goes ahead. (Manual only since 2026-12-21: the workflow skips PRs and has no weekly run.)
#
# Usage (GH_TOKEN, GITHUB_REPOSITORY and EVENT set; on a PR also PR and HEAD_BRANCH): scripts/evals-plan.sh
#   Writes run=true|false, code= (a hash of the AI code) and day= to GITHUB_OUTPUT, when set. Exits 1 when the check
#   is red without a run: the same code failed before, or the budget is used.
set -euo pipefail

budget=${EVAL_DAY_BUDGET:-6}
out=${GITHUB_OUTPUT:-/dev/null}
server=${GITHUB_SERVER_URL:-https://github.com}

# The chat's AI code: the paths that start the check, read from the workflow so the two lists can't differ.
paths=()
while IFS= read -r p; do paths+=("$p"); done < <(awk '
  /^    paths:/ { on = 1; next }
  on && /^ *#/ { next }
  on && /^      - / { sub(/^      - /, ""); gsub(/"/, ""); print; next }
  on { exit }' "${EVALS_WORKFLOW:-.github/workflows/evals.yml}")
[ ${#paths[@]} -gt 0 ] || { echo "::error::No paths list in the Evals workflow." >&2; exit 1; }

# ai <file>: whether a changed file is AI code, read the way GitHub reads the list (a later "!" line takes it out).
ai() {
  local hit=false p
  for p in "${paths[@]}"; do
    if [[ $p == !* ]]; then
      p=${p#!}
      [[ $1 == ${p//\*\*/*} ]] && hit=false
    else
      [[ $1 == ${p//\*\*/*} ]] && hit=true
    fi
  done
  $hit
}

# The AI code as checked out (on a PR, the PR merged into its base): a hash of each file's path and contents.
specs=()
for p in "${paths[@]}"; do
  if [[ $p == !* ]]; then specs+=(":(exclude,glob)${p#!}"); else specs+=(":(glob)$p"); fi
done
code=$(git ls-files -s -- "${specs[@]}" | git hash-object --stdin)
day=$(date -u +%F)
echo "code=$code" >>"$out"
echo "day=$day" >>"$out"

go() {
  echo "run=true" >>"$out"
  exit 0
}
skip() { # skip <exit status> <the line on the check>
  echo "run=false" >>"$out"
  if [ "$1" = 0 ]; then echo "::notice::$2"; else echo "::error::$2"; fi
  exit "$1"
}

[ "$EVENT" = pull_request ] || go

# PRs stacked above this one: based on its branch, or on one of theirs. Read into variables first, so a failed lookup
# stops here instead of reading as "no stack".
top="" queue=("$HEAD_BRANCH")
while [ ${#queue[@]} -gt 0 ]; do
  above=$(gh pr list --repo "$GITHUB_REPOSITORY" --base "${queue[0]}" --state open \
    --json number,headRefName --jq '.[] | "\(.number) \(.headRefName)"')
  queue=("${queue[@]:1}")
  while read -r number branch; do
    [ -n "$number" ] || continue
    queue+=("$branch")
    files=$(gh api --paginate "repos/$GITHUB_REPOSITORY/pulls/$number/files?per_page=100" --jq '.[].filename')
    while read -r file; do
      if ai "$file"; then
        top=$number
        break
      fi
    done <<<"$files"
  done <<<"$above"
done
[ -z "$top" ] || skip 0 "The evals run on #$top, stacked above this PR, which has this PR's code too."

# The newest PR run with a verdict on this same code, keyed evals-verdict-<code>-<pass|fail>-<run id>-<attempt>.
earlier=$(gh api "repos/$GITHUB_REPOSITORY/actions/caches?key=evals-verdict-$code-&per_page=1&sort=created_at&direction=desc" \
  --jq '.actions_caches[0].key // ""')
if [ -n "$earlier" ]; then
  rest=${earlier#"evals-verdict-$code-"}
  verdict=${rest%%-*} rest=${rest#*-}
  url="$server/$GITHUB_REPOSITORY/actions/runs/${rest%%-*}"
  [ "$verdict" = pass ] && skip 0 "The chat's AI code here is the same as in $url, which passed, so it doesn't run again."
  skip 1 "The chat's AI code here is the same as in $url, which failed. A rebase doesn't run it again: change the code or the cases."
fi

used=$(gh api "repos/$GITHUB_REPOSITORY/actions/caches?key=evals-day-$day-&per_page=1" --jq '.total_count')
[ "$used" -lt "$budget" ] || skip 1 "Eval budget for today used; runs again tomorrow. ($used of $budget runs today, UTC.)"
go
