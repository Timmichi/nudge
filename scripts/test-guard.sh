#!/usr/bin/env bash
# Tests .claude/hooks/guard.sh: every command below must be blocked or allowed as marked.
# Run: scripts/test-guard.sh   (CI runs it on every pull request)
set -u

here=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# A copy of the hook beside a production-refs.txt, so the refs rule is tested without touching the real file.
mkdir -p "$work/hook"
cp "$here/.claude/hooks/guard.sh" "$work/hook/guard.sh"
# No newline at the end, on purpose: the guard must still read the last line.
printf '# test ref\nabcprodref123' > "$work/hook/production-refs.txt"
hook="$work/hook/guard.sh"

# Two throwaway repos: one on main, one on a feature branch.
mkrepo() {
  git init -q -b "$2" "$1"
  git -C "$1" -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m init
}
mkrepo "$work/on-main" main
mkrepo "$work/on-feature" feature

fails=0
check() { # expect(block|allow) cwd command [PATH override] [text the block reason must contain]
  local expect=$1 dir=$2 cmd=$3 path=${4:-$PATH} reason=${5:-} code err
  err=$(jq -n --arg c "$cmd" --arg d "$dir" '{tool_name:"Bash",tool_input:{command:$c},cwd:$d}' \
    | PATH=$path "$hook" 2>&1 >/dev/null)
  code=$?
  if [ -n "$reason" ] && [[ $err != *"$reason"* ]]; then code="$code, but the reason was: $err"; fi
  if { [ "$expect" = block ] && [ "$code" = 2 ]; } || { [ "$expect" = allow ] && [ "$code" = 0 ]; }; then
    printf 'ok    %-5s  %s\n' "$expect" "$cmd"
  else
    printf 'FAIL  %-5s  %s  (exit %s)\n' "$expect" "$cmd" "$code"
    fails=$((fails + 1))
  fi
}

F=$work/on-feature
M=$work/on-main

# Force push and pushing to main
check block "$F" 'git push --force origin feature'
check block "$F" 'git push -f'
check block "$F" 'git push -uf origin feature'
check block "$F" 'git push --force-with-lease origin feature'
check block "$F" 'git push origin +feature'
check block "$F" 'git push origin main'
check block "$F" 'git push origin HEAD:main'
check block "$F" "git push origin 'main'"
check block "$F" 'git push origin "HEAD:main"'
check block "$F" 'git push origin feature:refs/heads/main'
check block "$F" 'git -C . push origin main'
check block "$F" 'git push --all'
check block "$F" 'git status && git push origin main'
check block "$M" 'git push'
check block "$M" 'git push -u origin HEAD'
check allow "$F" 'git push -u origin feature'
check allow "$F" 'git push origin p1-task01-guardrails'
check allow "$F" 'git push --follow-tags origin feature'
check allow "$F" 'git commit -m "push to main later, then force"'
check allow "$F" 'git log --grep force'
check block "$F" "git -C $M push"
check block "$F" "cd $M && git push"
check block "$F" "cd $M; git push -u origin HEAD"
check allow "$M" "cd $F && git push -u origin feature"

# The founder's size exception
check block "$F" 'gh pr edit 3 --add-label size-exception'
check block "$F" 'gh api repos/Timmichi/nudge/issues/3/labels -f "labels[]=size-exception"'
check allow "$F" 'gh pr list --label size-exception'

# Wiping the database
check block "$F" 'npx prisma migrate reset'
check block "$F" 'pnpm prisma db push --force-reset'
check block "$F" 'psql "$DATABASE_URL" -c "DROP TABLE users"'
check block "$F" "psql -c 'truncate friends'"
check block "$F" 'psql -c "drop schema public cascade" postgres://localhost/nudge'
check block "$F" 'psql "$DATABASE_URL" -c "DROP TABLE ab_test"'
check block "$F" "psql \"\$STAGING_URL\" -c 'truncate friends' # before e2e_test"
check block "$F" 'psql "postgres://localhost/nudge_test?options=-csearch_path%3Dx" -c "DROP TABLE users"'
check block "$F" 'psql "postgres://localhost/nudge_test?dbname=nudge" -c "DROP TABLE users"'
check allow "$F" 'psql postgres://localhost/nudge_test -c "DROP TABLE users"'
check allow "$F" 'psql -d nudge_test -c "DROP TABLE users"'
check allow "$F" 'pnpm prisma migrate deploy'
check block "$F" 'npx prisma@latest migrate reset'
check block "$F" 'supabase db reset --linked'
check block "$F" 'dropdb nudge'
check block "$F" 'psql -c "ALTER TABLE friends DROP COLUMN phone"'
check allow "$F" 'psql -d nudge_test -c "ALTER TABLE friends DROP COLUMN phone"'
check allow "$F" 'echo "drop me a line"'

# Production and .env files
check block "$F" 'echo $PRODUCTION_DATABASE_URL'
check block "$F" 'psql postgres://postgres.abcprodref123@pooler.example.com/postgres'
check block "$F" 'cat .env'
check block "$F" 'source apps/api/.env.local'
check block "$F" 'cat .env*'
check block "$F" 'cat apps/api/.env?'
check block "$F" 'cat {.env,README.md}'
check block "$F" 'head .env[.]local'
# The real list: it names production, and the real hook refuses each ref in it, in any case.
real_refs=$(grep -v -e '^#' -e '^[[:space:]]*$' "$here/.claude/hooks/production-refs.txt")
[ -n "$real_refs" ] || { echo "FAIL  .claude/hooks/production-refs.txt names no production ref"; fails=$((fails + 1)); }
for ref in $real_refs; do
  hook="$here/.claude/hooks/guard.sh" check block "$F" "supabase link --project-ref $ref" "$PATH" "names production"
  hook="$here/.claude/hooks/guard.sh" check block "$F" "curl https://$(tr '[:lower:]' '[:upper:]' <<<"$ref").supabase.co" "$PATH" "names production"
done
check allow "$F" 'cat .envrc'
check allow "$F" 'cat .gitignore'
check allow "$F" 'ls -la'

# Commits are scanned for secrets, and refused without gitleaks
# Without gitleaks on PATH (jq kept), a commit is refused for that reason, not another.
nogitleaks="$(dirname "$(command -v jq)"):/usr/bin:/bin"
check block "$F" 'git commit -m x' "$nogitleaks" 'gitleaks is not installed'
key="ghp_$(LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom | head -c 36)"
printf 'token = "%s"\n' "$key" > "$F/leak.txt"
check block "$F" 'git add leak.txt && git commit -m leak'
rm "$F/leak.txt"
check allow "$F" 'git commit --allow-empty -m clean'
printf 'token = "%s"\n' "$key" > "$F/leak2.txt"
check block "$F" 'git commit -m "use git -C"' "$PATH" 'found a secret'
check block "$F" 'git commit -C HEAD' "$PATH" 'found a secret'
rm "$F/leak2.txt"

echo
if [ $fails -eq 0 ]; then echo "All guard checks passed."; else echo "$fails guard check(s) failed."; exit 1; fi
