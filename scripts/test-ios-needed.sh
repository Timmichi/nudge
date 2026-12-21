#!/usr/bin/env bash
# Tests scripts/ios-needed.sh against a stand-in for `gh` (no network). Each case names the behaviour it checks; the
# expected answers come from the comment on CI's ios-needed job and Tim's decision of 2026-12-20
# (docs/decisions/2026-12-20-ios-top-of-stack.md).
set -uo pipefail

here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/bin"

# The stand-in answers from JSON files, run through the script's own --jq filter as gh would: above-<branch> (the PRs
# based on that branch) and files-<number> (a PR's changed files). Every PR above has this PR's newest commit, unless
# a file old-<its head commit> says it doesn't. A file named "down" makes every call fail, "list-down" only the stack
# lookup, "files-down-<number>" only that PR's files and "compare-down" only the newest-commit check.
cat >"$work/bin/gh" <<'EOF'
#!/usr/bin/env bash
[ -e "$WORK/down" ] && { echo "HTTP 502" >&2; exit 1; }
filter="" prev="" base=""
for a; do
  [ "$prev" = --jq ] && filter=$a
  [ "$prev" = --base ] && base=$a
  prev=$a
done
case "$*" in
  "pr list "*)
    [ -e "$WORK/list-down" ] && { echo "HTTP 502" >&2; exit 1; }
    jq -r "$filter" "$WORK/above-$base" 2>/dev/null || echo '[]' | jq -r "$filter" ;;
  "api repos/"*"/pulls/"*"/files"*)
    n=${2#*/pulls/} n=${n%%/*}
    [ -e "$WORK/files-down-$n" ] && { echo "HTTP 502" >&2; exit 1; }
    jq -r "$filter" "$WORK/files-$n" ;;
  "api repos/"*"/compare/head700..."*)
    [ -e "$WORK/compare-down" ] && { echo "HTTP 502" >&2; exit 1; }
    sha=${2#*...} sha=${sha%%\?*}
    if [ -e "$WORK/old-$sha" ]; then echo '{"status":"diverged"}'; else echo '{"status":"ahead"}'; fi | jq -r "$filter" ;;
  *) echo "unexpected gh call: $*" >&2; exit 1 ;;
esac
EOF
chmod +x "$work/bin/gh"

failures=0
# files <number> <file>...: the PR's changed files.
files() {
  local n=$1
  shift
  printf '%s\n' "$@" | jq -R '{filename: .}' | jq -s . >"$work/files-$n"
}
# above <branch> <number> <head branch> [cross|draft]: one more open PR based on that branch, its head commit
# head<number> (cross: from a fork).
above() {
  local list="$work/above-$1"
  [ -e "$list" ] || echo '[]' >"$list"
  jq --argjson n "$2" --arg b "$3" --argjson x "$([ "${4:-}" = cross ] && echo true || echo false)" \
    --argjson d "$([ "${4:-}" = draft ] && echo true || echo false)" \
    '. + [{number: $n, headRefName: $b, headRefOid: "head\($n)", isCrossRepository: $x, isDraft: $d}]' "$list" \
    >"$list.new" && mv "$list.new" "$list"
}
reset() { rm -f "$work"/above-* "$work"/files-* "$work"/old-* "$work"/*down*; }
# expect <run=true|run=false> <text the output must contain> <case name> [event] [head repo] [this PR a draft: true]
expect() {
  : >"$work/out"
  PATH="$work/bin:$PATH" WORK=$work GH_TOKEN=x REPO=Timmichi/nudge GITHUB_OUTPUT=$work/out EVENT=${4:-pull_request} \
    PR=700 IS_DRAFT=${6:-false} HEAD_BRANCH=feat HEAD_SHA=head700 HEAD_REPO=${5:-Timmichi/nudge} bash "$here/ios-needed.sh" >"$work/output" 2>&1
  local status=$?
  if [ "$status" != 0 ] || [ "$(cat "$work/out")" != "$1" ] || ! grep -qF -- "$2" "$work/output"; then
    echo "FAIL: $3 (exit $status, wrote: $(tr '\n' ' ' <"$work/out"))"
    sed 's/^/    /' "$work/output"
    failures=$((failures + 1))
  else
    echo "ok:   $3"
  fi
}

reset
files 700 apps/ios/Sources/Today/TodayView.swift docs/copy.md
expect run=true "No open PR stacked above" "an iOS PR with no PR above runs"
expect run=true "Every push to main" "a push to main runs" push

files 700 docs/copy.md apps/api/src/modules/friends/routes.ts
expect run=false "changes nothing the iOS job checks" "a PR with only docs and server code skips"
files 700 apps/api/openapi.json
expect run=true "No open PR stacked above" "a change to openapi.json runs (the Swift client comes from it)"
jq '.[0] += {previous_filename: "apps/ios/Sources/Old.swift"}' <<<'[{"filename":"docs/old.md"}]' >"$work/files-700"
expect run=true "No open PR stacked above" "a file moved out of an iOS folder still counts"

files 700 apps/ios/Sources/Today/TodayView.swift
above feat 701 mid
files 701 apps/ios/Sources/Friends/FriendView.swift
expect run=false "The iOS job runs on #701" "a PR above that changes iOS files runs instead"
grep -qF "Merge the stack only after #701's iOS job passes" "$work/output" &&
  echo "ok:   ...and the line says to merge only after #701's iOS job passes" ||
  { echo "FAIL: the line doesn't say when to merge"; failures=$((failures + 1)); }

files 701 apps/api/src/modules/friends/routes.ts docs/copy.md
expect run=true "No open PR stacked above" "a PR above that changes only server code and docs doesn't take over"
above mid 702 top
files 702 apps/ios/Project.yml
expect run=false "The iOS job runs on #702" "a PR two above that changes iOS files runs instead"
files 701 apps/ios/Sources/Friends/FriendView.swift
expect run=false "The iOS job runs on #702" "with iOS files in both PRs above, the top one runs (#701 skips for it too)"
touch "$work/old-head702"
expect run=false "The iOS job runs on #701" "a PR above without this PR's newest commit doesn't take over"
files 701 docs/copy.md
expect run=true "No open PR stacked above" "...and if it is the only one with iOS files, this PR runs"
rm "$work/above-mid" && above mid 703 forked cross && above mid 704 wip draft
files 703 apps/ios/Sources/Today/TodayView.swift
files 704 apps/ios/Sources/Today/TodayView.swift
expect run=true "No open PR stacked above" "a fork's PR or a draft above doesn't stand in for this one"
expect run=false "The iOS job runs on #704" "...but a draft above does stand in for a draft" pull_request Timmichi/nudge true

reset
files 700 apps/ios/Sources/Today/TodayView.swift
above feat 701 mid
files 701 apps/ios/Sources/Friends/FriendView.swift
expect run=true "comes from a fork" "a PR from a fork runs, whatever is above a branch of the same name" pull_request someone/nudge
echo '[]' >"$work/files-701"
expect run=true "Couldn't tell what #701, stacked above, changes" "a PR above with no files listed doesn't take over"

files 701 apps/ios/Sources/Friends/FriendView.swift
touch "$work/files-down-701"
expect run=true "Couldn't tell what #701, stacked above, changes" "a failed lookup of a PR above's files runs"
rm "$work/files-down-701" && touch "$work/compare-down"
expect run=true "Couldn't tell whether #701, stacked above, has this PR's newest commit" "a failed newest-commit check runs"
rm "$work/compare-down" && touch "$work/list-down"
expect run=true "Couldn't read the PRs stacked above" "a failed lookup of the PRs above runs"
rm "$work/list-down" && touch "$work/down"
expect run=true "Couldn't tell what this PR changes" "a failed lookup of this PR's files runs"

[ "$failures" -eq 0 ] || { echo "$failures failed"; exit 1; }
echo "All passed."
