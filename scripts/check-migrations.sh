#!/usr/bin/env bash
# Runs Squawk on every migration added or changed between <base> and HEAD (in CI, HEAD is the PR merged into its base), using the repo's .squawk.toml.
# Fails when Squawk finds a change that would break a database that already has rows.
# Usage: scripts/check-migrations.sh <base commit>   (run from anywhere inside the repo; squawk on PATH)
set -euo pipefail

base=${1:?usage: check-migrations.sh <base commit>}
root=$(git rev-parse --show-toplevel)
cd "$root"

migrations=()
while IFS= read -r file; do
  migrations+=("$file")
done < <(git diff --name-only --diff-filter=AM "$base" HEAD -- 'apps/api/prisma/migrations/*/migration.sql')

if [ ${#migrations[@]} -eq 0 ]; then
  echo "No migrations added or changed."
  exit 0
fi
printf 'Checking %s\n' "${migrations[@]}"
squawk --config .squawk.toml "${migrations[@]}"
