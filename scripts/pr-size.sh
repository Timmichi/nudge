#!/usr/bin/env bash
# Fails when a change has more than 400 hand-written lines (spec section 9), unless SIZE_EXCEPTION=true
# (the founder's "size-exception" label). Generated code, migrations and lockfiles don't count.
# Usage: scripts/pr-size.sh <base commit>
set -euo pipefail

base=${1:?usage: pr-size.sh <base commit>}
limit=400
excludes=(
  ':(exclude)apps/ios/Generated' ':(exclude)apps/api/openapi.json' ':(exclude)apps/api/prisma/migrations'
  ':(exclude)pnpm-lock.yaml' ':(glob,exclude)tools/*/Package.resolved' ':(exclude)apps/ios/Package.resolved'
)
# Count the net change the PR would make to its base: merge it with the base in memory, then diff the base against
# that result. When the PR below it was squash-merged, this branch still holds that PR's original commits, and a
# count from the merge base would count them again. Needs git 2.38 or later.
if tree=$(git merge-tree --write-tree "$base" HEAD); then
  range=("$base" "$tree")
else
  echo "Note: $base and HEAD conflict, so counting from their merge base instead (it can over-count a squash-merged parent)."
  range=("$base...HEAD")
fi
# Generated files are left out by git itself (pathspecs), so unusual filenames can't slip past a text match.
lines=$(git diff --numstat "${range[@]}" -- . "${excludes[@]}" \
  | awk -F'\t' '$1 != "-" { total += $1 + $2 } END { print total + 0 }')

summary="Hand-written lines changed: $lines (limit $limit; generated code, migrations and lockfiles not counted)."
echo "$summary"
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then echo "$summary" >> "$GITHUB_STEP_SUMMARY"; fi

if [ "$lines" -gt "$limit" ]; then
  if [ "${SIZE_EXCEPTION:-false}" = "true" ]; then
    echo "::warning::$lines lines is over $limit; the founder approved an exception (size-exception label)."
  else
    echo "::error::$lines hand-written lines is over $limit. Split it into stacked PRs, or the founder adds the size-exception label."
    exit 1
  fi
fi
