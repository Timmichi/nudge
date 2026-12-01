#!/usr/bin/env bash
# Layer 3 guardrail (spec section 9): Claude Code runs this before every Bash command.
# It reads the hook's JSON on stdin. Exit 2 blocks the command and shows the reason; exit 0 lets it run.
# Tested by scripts/test-guard.sh, which CI runs on every pull request.
set -u

block() {
  echo "Blocked by .claude/hooks/guard.sh: $1" >&2
  exit 2
}

command -v jq >/dev/null 2>&1 || block "jq is not installed, so the command can't be checked."

input=$(cat)
cmd=$(printf '%s' "$input" | jq -r '.tool_input.command // empty') || block "could not read the hook input."
cwd=$(printf '%s' "$input" | jq -r '.cwd // empty')
[ -n "$cwd" ] || cwd=$PWD
[ -n "$cmd" ] || exit 0

lower=$(printf '%s' "$cmd" | tr '[:upper:]' '[:lower:]')

# Anything naming production. The production Supabase project ref goes in production-refs.txt
# (one per line) once the project exists; a ref is not a secret.
if [[ $cmd == *PRODUCTION_DATABASE_URL* ]]; then
  block "the command names the production database."
fi
refs="$(dirname "$0")/production-refs.txt"
if [ -f "$refs" ]; then
  while IFS= read -r ref; do
    case $ref in ''|'#'*) continue ;; esac
    [[ $lower == *"$(printf '%s' "$ref" | tr '[:upper:]' '[:lower:]')"* ]] && block "the command names production ($ref)."
  done < "$refs"
fi

# .env files (layer 2: agents cannot read them).
env_re='(^|[[:space:]/=<"'\''])\.env(\.[A-Za-z0-9_-]+)?([[:space:]"'\'';|&)<>]|$)'
[[ $cmd =~ $env_re ]] && block "the command touches a .env file."

# Wiping the database.
[[ $lower =~ prisma[[:space:]]+migrate[[:space:]]+reset ]] && block "prisma migrate reset wipes the database."
[[ $lower =~ prisma[[:space:]]+db[[:space:]]+push.*--force-reset ]] && block "prisma db push --force-reset wipes the database."
drop_re='drop[[:space:]]+(table|schema|database|view|materialized|index|type|function|role|owned|extension|sequence|trigger)([[:space:]]|$)'
trunc_re='truncate[[:space:]]+(table[[:space:]]+)?["a-z_]'
test_db_re='[a-z0-9_]+_test([^a-z0-9_]|$)'
if [[ $lower =~ $drop_re || $lower =~ $trunc_re ]] && ! [[ $lower =~ $test_db_re ]]; then
  block "DROP and TRUNCATE are only allowed on a database whose name ends in _test."
fi

# Git: checked one simple command at a time.
git_re='(^|[[:space:]])git(([[:space:]]+-[Cc][[:space:]]+[^[:space:]]+)|([[:space:]]+--?[A-Za-z-]+(=[^[:space:]]+)?))*[[:space:]]+'
segments=${cmd//&&/$'\n'}
segments=${segments//||/$'\n'}
segments=${segments//;/$'\n'}
segments=${segments//|/$'\n'}
branch=$(git -C "$cwd" branch --show-current 2>/dev/null || true)

while IFS= read -r seg; do
  if [[ $seg =~ ${git_re}push([[:space:]]|$)(.*) ]]; then
    args=" ${BASH_REMATCH[7]} "
    [[ $args =~ [[:space:]](--force[^[:space:]]*|-[A-Za-z]*f[A-Za-z]*)[[:space:]] ]] && block "force push is not allowed."
    [[ $args =~ [[:space:]]\+[^[:space:]]+ ]] && block "force push (a + refspec) is not allowed."
    [[ $args =~ [[:space:]](--all|--mirror)[[:space:]] ]] && block "pushing every branch would push main."
    [[ $args =~ [[:space:]:](refs/heads/)?main[[:space:]] ]] && block "pushing to main is not allowed; open a pull request."
    [ "$branch" = "main" ] && block "you are on main; pushing from it is not allowed. Work on a branch."
  fi

  if [[ $seg =~ ${git_re}commit([[:space:]]|$) ]]; then
    command -v gitleaks >/dev/null 2>&1 || block "gitleaks is not installed, so the commit can't be checked for secrets (brew install gitleaks)."
    root=$(git -C "$cwd" rev-parse --show-toplevel 2>/dev/null) || continue
    # Staged and unstaged changes, then new files not yet added (a "git add x && git commit" runs after this check).
    gitleaks git --pre-commit --staged --redact --no-banner "$root" >&2 || block "gitleaks found a secret in the staged changes."
    gitleaks git --pre-commit --redact --no-banner "$root" >&2 || block "gitleaks found a secret in the unstaged changes."
    while IFS= read -r -d '' f; do
      gitleaks dir --redact --no-banner "$root/$f" >&2 || block "gitleaks found a secret in $f."
    done < <(git -C "$root" ls-files --others --exclude-standard -z)
  fi
done <<< "$segments"

exit 0
