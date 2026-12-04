#!/usr/bin/env bash
# Runs Squawk on every migration added or changed between <base> and HEAD (in CI, HEAD is the PR merged into its base), using the repo's .squawk.toml.
# Fails when Squawk finds a change that would break a database that already has rows.
# Usage: scripts/check-migrations.sh <base commit>   (squawk on PATH). In CI <base> is the PR's base commit, the
# first parent of the merge commit CI checks out; locally, use the commit your branch started from.
set -euo pipefail

base=${1:?usage: check-migrations.sh <base commit>}
root=$(git rev-parse --show-toplevel)
cd "$root"

# Listed into a file first, so a git failure (a base commit that isn't there) stops the check instead of looking
# like "no migrations". Renamed or copied migration files are checked too (R, C).
list=$(mktemp)
trap 'rm -f "$list"' EXIT
git diff --name-only --diff-filter=ACMR "$base" HEAD -- 'apps/api/prisma/migrations/*/migration.sql' > "$list"
migrations=()
while IFS= read -r file; do
  migrations+=("$file")
done < "$list"

if [ ${#migrations[@]} -eq 0 ]; then
  echo "No migrations added or changed."
  exit 0
fi
printf 'Checking %s\n' "${migrations[@]}"
squawk --config .squawk.toml "${migrations[@]}"
