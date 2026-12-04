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

expect() {
  local name=$1 want=$2 sql=$3
  setup "$sql"
  scripts/check-migrations.sh HEAD~1 >"$work/out" 2>&1
  local got=$?
  if { [ "$want" = fail ] && [ "$got" -ne 0 ]; } || { [ "$want" = pass ] && [ "$got" -eq 0 ]; }; then
    echo "ok: $name"
  else
    echo "FAIL: $name (expected $want, exit $got)"; cat "$work/out"; failures=$((failures + 1))
  fi
  cd "$root" || exit 1
}

expect "a new required column with no default fails" fail \
  'ALTER TABLE "users" ADD COLUMN "time_zone" TEXT NOT NULL;'
expect "a new required column with a default passes" pass \
  "ALTER TABLE \"users\" ADD COLUMN \"time_zone\" TEXT NOT NULL DEFAULT 'UTC';"
expect "a new table passes" pass \
  'CREATE TABLE "notes" ("id" UUID NOT NULL, CONSTRAINT "notes_pkey" PRIMARY KEY ("id"));'
expect "dropping a column fails" fail \
  'ALTER TABLE "users" DROP COLUMN "id";'

[ "$failures" -eq 0 ] && echo "All migration-check cases passed." || exit 1
