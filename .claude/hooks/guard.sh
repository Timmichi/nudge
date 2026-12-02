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
  while IFS= read -r ref || [ -n "$ref" ]; do  # also the last line if it has no newline
    case $ref in ''|'#'*) continue ;; esac
    [[ $lower == *"$(printf '%s' "$ref" | tr '[:upper:]' '[:lower:]')"* ]] && block "the command names production ($ref)."
  done < "$refs"
fi

# .env files (layer 2: agents cannot read them).
# Any ".env" or ".env.<name>" that isn't part of a longer name (.envrc is fine); globs like .env* count.
env_re='(^|[^A-Za-z0-9_.-])\.env(\.[A-Za-z0-9_-]+)?([^A-Za-z0-9_-]|$)'
[[ $cmd =~ $env_re ]] && block "the command touches a .env file."

# Only the founder approves a PR over 400 lines (the size-exception label), so Claude Code may not add it.
if [[ $lower == *size-exception* ]] && [[ $lower =~ (add-label|/labels|label[[:space:]]+add) ]]; then
  block "only the founder adds the size-exception label."
fi

# Wiping the database.
[[ $lower =~ prisma(@[^[:space:]]+)?[[:space:]]+migrate[[:space:]]+reset ]] && block "prisma migrate reset wipes the database."
[[ $lower =~ prisma(@[^[:space:]]+)?[[:space:]]+db[[:space:]]+push.*--force-reset ]] && block "prisma db push --force-reset wipes the database."
[[ $lower =~ supabase[[:space:]]+db[[:space:]]+reset ]] && block "supabase db reset wipes the database."
[[ $lower =~ (^|[[:space:]/])dropdb([[:space:]]|$) ]] && block "dropdb deletes a database."
drop_re='drop[[:space:]]+(table|schema|database|view|materialized|index|type|function|role|owned|extension|sequence|trigger|column)([[:space:]]|$)'
trunc_re='truncate[[:space:]]+(table[[:space:]]+)?["a-z_]'
# Allowed only when the command's connection target is a _test database: the path of a postgres:// URL,
# or a -d/--dbname/dbname= value. A _test table name, a comment or a $VARIABLE target doesn't count, and a
# URL whose query could switch the database (database=, dbname=, options=) is refused.
test_target_re='postgres(ql)?://[^[:space:]"'\'']*/[a-z0-9_]+_test([?[:space:]"'\'']|$)|(^|[[:space:]])(-d|--dbname)(=|[[:space:]]+)[a-z0-9_]+_test([[:space:]"'\'']|$)|dbname=[a-z0-9_]+_test([[:space:]"'\'']|$)'
override_re='[?&](database|dbname|options)='
if [[ $lower =~ $drop_re || $lower =~ $trunc_re ]]; then
  if ! [[ $lower =~ $test_target_re ]] || [[ $lower =~ $override_re ]]; then
    block "DROP and TRUNCATE are only allowed on a connection that names a database ending in _test."
  fi
fi

# Git: checked one simple command at a time.
git_re='(^|[[:space:]])git(([[:space:]]+-[Cc][[:space:]]+[^[:space:]]+)|([[:space:]]+--?[A-Za-z-]+(=[^[:space:]]+)?))*[[:space:]]+'
segments=${cmd//&&/$'\n'}
segments=${segments//||/$'\n'}
segments=${segments//;/$'\n'}
segments=${segments//|/$'\n'}
# Which folder a command runs in: the hook's cwd, changed by any earlier "cd", and by "git -C <dir>".
resolve() { # base path -> absolute path (quotes stripped, ~ expanded)
  local base=$1 path=$2
  path=${path//\"/}
  path=${path//\'/}
  [[ $path == "~"* ]] && path="$HOME${path:1}"
  [[ $path == /* ]] || path="$base/$path"
  printf '%s' "$path"
}
dir=$cwd

while IFS= read -r seg; do
  if [[ $seg =~ ^[[:space:]]*cd[[:space:]]+([^[:space:]]+) ]]; then
    dir=$(resolve "$dir" "${BASH_REMATCH[1]}")
    continue
  fi
  repo=$dir
  # Only a -C before the subcommand is a folder ("git -C dir push"); after it, -C means something else
  # ("git commit -C <commit>") or is just text in a message.
  if [[ $seg =~ (^|[[:space:]])git(([[:space:]]+(-[Cc][[:space:]]+[^[:space:]]+|--?[A-Za-z-]+(=[^[:space:]]+)?))*)[[:space:]]+[a-z] ]]; then
    opts=${BASH_REMATCH[2]}
    if [[ $opts =~ -C[[:space:]]+([^[:space:]]+) ]]; then repo=$(resolve "$dir" "${BASH_REMATCH[1]}"); fi
  fi

  if [[ $seg =~ ${git_re}push([[:space:]]|$)(.*) ]]; then
    args=" ${BASH_REMATCH[7]} "
    args=${args//\"/}
    args=${args//\'/}
    [[ $args =~ [[:space:]](--force[^[:space:]]*|-[A-Za-z]*f[A-Za-z]*)[[:space:]] ]] && block "force push is not allowed."
    [[ $args =~ [[:space:]]\+[^[:space:]]+ ]] && block "force push (a + refspec) is not allowed."
    [[ $args =~ [[:space:]](--all|--mirror)[[:space:]] ]] && block "pushing every branch would push main."
    [[ $args =~ [[:space:]:](refs/heads/)?main[[:space:]] ]] && block "pushing to main is not allowed; open a pull request."
    branch=$(git -C "$repo" branch --show-current 2>/dev/null || true)
    [ "$branch" = "main" ] && block "that checkout is on main; pushing from it is not allowed. Work on a branch."
  fi

  if [[ $seg =~ ${git_re}commit([[:space:]]|$) ]]; then
    command -v gitleaks >/dev/null 2>&1 || block "gitleaks is not installed, so the commit can't be checked for secrets (brew install gitleaks)."
    root=$(git -C "$repo" rev-parse --show-toplevel 2>/dev/null) || block "can't find the repository to scan before this commit."
    # Staged and unstaged changes, then new files not yet added (a "git add x && git commit" runs after this check).
    gitleaks git --pre-commit --staged --redact --no-banner "$root" >&2 || block "gitleaks found a secret in the staged changes."
    gitleaks git --pre-commit --redact --no-banner "$root" >&2 || block "gitleaks found a secret in the unstaged changes."
    # New files are copied to one folder and scanned in a single run, so many files can't outlast the hook's timeout.
    untracked=$(mktemp -d)
    while IFS= read -r -d '' f; do
      mkdir -p "$untracked/$(dirname "$f")" && cp "$root/$f" "$untracked/$f"
    done < <(git -C "$root" ls-files --others --exclude-standard -z)
    found=0
    gitleaks dir --redact --no-banner "$untracked" >&2 || found=1
    rm -rf "$untracked"
    [ "$found" -eq 0 ] || block "gitleaks found a secret in a new file."
  fi
done <<< "$segments"

exit 0
