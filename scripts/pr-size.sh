#!/usr/bin/env bash
# Fails when a change has more than 400 hand-written lines (spec section 9), unless SIZE_EXCEPTION=true
# (the founder's "size-exception" label). Generated code, migrations and lockfiles don't count.
# Usage: scripts/pr-size.sh <base commit>
set -euo pipefail

base=${1:?usage: pr-size.sh <base commit>}
limit=400
# Generated files are left out by git itself (pathspecs), so unusual filenames can't slip past a text match.
lines=$(git diff --numstat "$base...HEAD" -- . \
    ':(exclude)apps/ios/Generated' ':(exclude)apps/api/openapi.json' ':(exclude)apps/api/prisma/migrations' \
    ':(exclude)pnpm-lock.yaml' ':(glob,exclude)tools/*/Package.resolved' \
  | awk -F'\t' '$1 != "-" { total += $1 + $2 } END { print total + 0 }')

summary="Hand-written lines changed: $lines (limit $limit; generated code, migrations and lockfiles not counted)."
echo "$summary"
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then echo "$summary" >> "$GITHUB_STEP_SUMMARY"; fi

if [ "$lines" -gt "$limit" ]; then
  if [ "${SIZE_EXCEPTION:-false}" = "true" ]; then
    echo "::warning::$lines lines is over $limit; the founder approved an exception (size-exception label)."
  else
    echo "::error::$lines hand-written lines is over $limit. Split it into stacked PRs, or the founder adds the size-exception label and a comment starting \"Size exception:\" with the reason."
    exit 1
  fi
fi
