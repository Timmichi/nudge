#!/usr/bin/env bash
# Tests scripts/check-migrations.sh on a throwaway git repo with the real .squawk.toml (squawk on PATH).
# The expected answers come from spec F1: a new required column with no default fails; a new table passes.
set -uo pipefail

here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
failures=0

# A repo with one existing table, then a branch that adds one migration.
setup() {
  rm -rf "$work/repo" && mkdir -p "$work/repo/scripts" "$work/repo/apps/api/prisma/migrations/0001_users"
  cd "$work/repo" || exit 1
  git init -q && git config user.email t@example.com && git config user.name test
  cp "$root/.squawk.toml" . && cp "$here/check-migrations.sh" scripts/
  printf 'CREATE TABLE "users" ("id" UUID NOT NULL, CONSTRAINT "users_pkey" PRIMARY KEY ("id"));\n' \
    > apps/api/prisma/migrations/0001_users/migration.sql
  git add -A && git commit -qm base
  mkdir -p apps/api/prisma/migrations/0002_change
  printf '%s\n' "$1" > apps/api/prisma/migrations/0002_change/migration.sql
  git add -A && git commit -qm change
}

# A "fail" case also needs Squawk's rule in the output, so a setup or git error can't pass as the expected failure.
expect() {
  local name=$1 want=$2 sql=$3 rule=${4:-}
  setup "$sql"
  scripts/check-migrations.sh HEAD~1 >"$work/out" 2>&1
  local got=$?
  if { [ "$want" = fail ] && [ "$got" -ne 0 ] && grep -q "$rule" "$work/out"; } || { [ "$want" = pass ] && [ "$got" -eq 0 ]; }; then
    echo "ok: $name"
  else
    echo "FAIL: $name (expected $want, exit $got)"; cat "$work/out"; failures=$((failures + 1))
  fi
  cd "$root" || exit 1
}

expect "a new required column with no default fails" fail \
  'ALTER TABLE "users" ADD COLUMN "time_zone" TEXT NOT NULL;' adding-required-field
expect "a new required column with a default passes" pass \
  "ALTER TABLE \"users\" ADD COLUMN \"time_zone\" TEXT NOT NULL DEFAULT 'UTC';"
expect "a new table passes" pass \
  'CREATE TABLE "notes" ("id" UUID NOT NULL, CONSTRAINT "notes_pkey" PRIMARY KEY ("id"));'
expect "dropping a column fails" fail \
  'ALTER TABLE "users" DROP COLUMN "id";' ban-drop-column

# A renamed migration folder with an unsafe change is still checked.
rename_case() {
  # A migration long enough that git pairs it with its renamed copy (a rename, R), and the rename adds one unsafe line.
  local body
  body=$(printf 'CREATE TABLE "notes_%s" ("id" UUID NOT NULL);\n' 1 2 3 4 5 6 7 8)
  setup "$body"
  git mv apps/api/prisma/migrations/0002_change apps/api/prisma/migrations/0002_renamed
  printf '%s\nALTER TABLE "users" ADD COLUMN "name" TEXT NOT NULL;\n' "$body" > apps/api/prisma/migrations/0002_renamed/migration.sql
  git add -A && git commit -qm rename
  git diff --name-status HEAD~1 HEAD | grep -q '^R' || { echo "FAIL: the rename case isn't a rename"; failures=$((failures + 1)); }
  if scripts/check-migrations.sh HEAD~1 >"$work/out" 2>&1 || ! grep -q adding-required-field "$work/out"; then
    echo "FAIL: a renamed migration is checked"; cat "$work/out"; failures=$((failures + 1))
  else
    echo "ok: a renamed migration is checked"
  fi
  cd "$root" || exit 1
}
rename_case

# A base commit that doesn't exist stops the check; it never passes as "no migrations".
setup 'SELECT 1;'
if scripts/check-migrations.sh 0000000000000000000000000000000000000000 >"$work/out" 2>&1; then
  echo "FAIL: a missing base commit fails the check"; cat "$work/out"; failures=$((failures + 1))
else
  echo "ok: a missing base commit fails the check"
fi
cd "$root" || exit 1

[ "$failures" -eq 0 ] && echo "All migration-check cases passed." || exit 1
