#!/usr/bin/env bash
# Warns (never fails) when a change has more than 400 hand-written lines (spec section 9).
# Generated code, migrations and lockfiles don't count. Usage: scripts/pr-size.sh <base commit>
set -euo pipefail

base=${1:?usage: pr-size.sh <base commit>}
limit=400
generated='^(apps/ios/Generated/|apps/api/openapi\.json$|apps/api/prisma/migrations/|pnpm-lock\.yaml$|tools/[^/]+/Package\.resolved$)'

lines=$(git diff --numstat "$base...HEAD" \
  | awk -F'\t' -v gen="$generated" '$1 != "-" && $3 !~ gen { total += $1 + $2 } END { print total + 0 }')

summary="Hand-written lines changed: $lines (limit $limit; generated code, migrations and lockfiles not counted)."
echo "$summary"
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then echo "$summary" >> "$GITHUB_STEP_SUMMARY"; fi
if [ "$lines" -gt "$limit" ]; then
  echo "::warning::$lines hand-written lines is over $limit. This PR needs the founder's explicit review, or splitting into stacked PRs (not split just to get under the number)."
fi
