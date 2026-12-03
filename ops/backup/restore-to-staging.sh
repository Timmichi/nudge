#!/usr/bin/env bash
# Restores an encrypted dump (dumps/<UTC time>.dump.age from R2) into STAGING: the restore rehearsal (task 29).
# The steps around it are in RUNBOOK.md, "Restore a backup". On the founder's Mac, from the repo root:
#
#   ops/backup/restore-to-staging.sh ~/Downloads/2026-12-03T030000Z.dump.age ~/Downloads/prod-ca-2021.crt
#
# The second file is Supabase's CA certificate (staging's dashboard): the connection is TLS with the server's
# certificate and name checked, so nothing is sent to an impostor. It asks for staging's database address (not
# shown as it's typed) and refuses any other database, asks before replacing anything, and reads the age key from
# the clipboard (copied from 1Password), clearing it straight after.
# In one transaction it empties staging's public and pgboss schemas and every auth table's rows (Auth's own
# migration history stays), loads the dump as ops/backup/README.md describes, and checks each table's row count
# against the dump's. Any error rolls everything back. pg_restore and psql run in the pinned Postgres 17 image, so
# nothing is installed on the Mac; the decrypted dump lives in a temporary folder deleted at the end.
set -euo pipefail

STAGING_REF=ashfqjsvlgqandaqdvxq
# Postgres 17.12 (Alpine), the same image as test-backup.sh: its pg_restore reads the job's pg_dump 17 dumps.
PG_IMAGE="postgres:17-alpine@sha256:f9cf3e1f0066f0eb0c48707d864f0ac5941e9ff454a072077d97a4d278d07d73"

fail() {
  echo "RESTORE_FAILED: $*" >&2
  exit 1
}

# is_staging_url <url>: true only for staging's Supabase database "postgres" through the session pooler (port 5432;
# the transaction pooler, 6543, can't hold the one transaction; the direct address is IPv6-only, which Docker on a
# Mac can't reach), with one plain host name and nothing after the path (options= or dbname= could switch the
# database). A "%" in the password must start a valid escape, and not %00: otherwise libpq's error prints the raw
# password.
is_staging_url() {
  local re='^postgres(ql)?://([^:@/]+)(:([^@/%]|%(0[1-9A-Fa-f]|[1-9A-Fa-f][0-9A-Fa-f]))*)?@([A-Za-z0-9.-]+)(:[0-9]+)?/([^?#]+)$'
  [[ $1 =~ $re ]] || return 1
  local user=${BASH_REMATCH[2]} host=${BASH_REMATCH[6]} port=${BASH_REMATCH[7]} db=${BASH_REMATCH[8]}
  [[ $db == postgres && $host == *.pooler.supabase.com && $user == "postgres.$STAGING_REF" ]] &&
    [[ -z $port || $port == :5432 ]]
}

# Runs inside the Postgres image, with the dump at /work/nudge.dump and the target in $DATABASE_URL.
# (read -d '', not $(cat <<...): bash 3.2, the Mac's, misparses apostrophes inside $( ).)
read -r -d '' IN_CONTAINER <<'SH' || true
set -eu
cd /work
# As README.md "Restoring": our schemas whole; of auth only its rows. Auth's sequences are moved at the very end
# instead (a rollback doesn't undo setval, so they only ever move forward).
pg_restore --list nudge.dump | awk '/ SCHEMA - (public|auth) / { next }
  / auth / && !/ TABLE DATA auth / { next } { print }' > nudge.list
pg_restore --use-list=nudge.list --no-owner --no-privileges --file=restore.sql nudge.dump
# Each table's row count in the dump (a COPY block has one line per row), checked again before committing.
awk '/^COPY .* FROM stdin;$/ { t = $2; n = 0; rows = 1; next }
  rows && /^\\\.$/ { print t, n; rows = 0; next } rows { n++ }' restore.sql > expected.txt
awk -v q="'" '{ printf "DO $$ BEGIN IF (SELECT count(*) FROM %s) <> %s THEN RAISE EXCEPTION %s%s has %% rows, the dump has %s%s, (SELECT count(*) FROM %s); END IF; END $$;\n", $1, $2, q, $1, $2, q, $1 }' \
  expected.txt > verify.sql
# The restore recreates Prisma's migration history, so the agent's user loses its revoke on it (agent-role.sql).
cat >> verify.sql <<'SQL'
DO $$ BEGIN
  IF to_regrole('nudge_agent') IS NOT NULL AND to_regclass('public._prisma_migrations') IS NOT NULL THEN
    REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON public._prisma_migrations FROM nudge_agent;
  END IF;
END $$;
-- Last: each auth sequence moves up to at least its column's highest restored value, never down. Sequence changes
-- outlive a rollback, and one that only moved forward leaves a gap at worst, never a clash.
DO $$
DECLARE r record; top bigint; next_id bigint;
BEGIN
  FOR r IN SELECT format('%I.%I', sn.nspname, s.relname) AS seq, format('%I.%I', tn.nspname, t.relname) AS tbl,
      a.attname AS col
    FROM pg_class s JOIN pg_namespace sn ON sn.oid = s.relnamespace
    JOIN pg_depend d ON d.objid = s.oid AND d.deptype IN ('a', 'i') AND d.refobjsubid > 0
    JOIN pg_class t ON t.oid = d.refobjid JOIN pg_namespace tn ON tn.oid = t.relnamespace
    JOIN pg_attribute a ON a.attrelid = t.oid AND a.attnum = d.refobjsubid
    WHERE s.relkind = 'S' AND sn.nspname = 'auth'
  LOOP
    EXECUTE format('SELECT max(%I)::bigint FROM %s', r.col, r.tbl) INTO top;
    -- The id it would hand out next (a sequence that has never been used hands out last_value itself).
    EXECUTE format('SELECT CASE WHEN is_called THEN last_value + 1 ELSE last_value END FROM %s', r.seq) INTO next_id;
    IF top >= next_id THEN PERFORM setval(r.seq, top); END IF;
  END LOOP;
END $$;
SQL
cat > empty.sql <<'SQL'
-- Triggers are off while loading, as Supabase's own restore does. Set here, inside the transaction, not as a
-- connection option: Supabase's pooler drops startup options it doesn't know.
SET LOCAL session_replication_role = replica;
SET LOCAL client_min_messages = warning;
-- Staging's own rows go first: the dump brings its own. pg-boss's schema is recreated by the dump.
DROP SCHEMA IF EXISTS pgboss CASCADE;
DO $$
DECLARE r record;
BEGIN
  -- Everything in public that isn't an extension's: tables, views, sequences, routines, types. By name with
  -- IF EXISTS, because dropping a table also drops its views and sequences.
  FOR r IN SELECT format('DROP %s IF EXISTS %I.%I CASCADE', CASE c.relkind WHEN 'v' THEN 'VIEW'
      WHEN 'm' THEN 'MATERIALIZED VIEW' WHEN 'S' THEN 'SEQUENCE' WHEN 'f' THEN 'FOREIGN TABLE' WHEN 'c' THEN 'TYPE'
      ELSE 'TABLE' END, n.nspname, c.relname) AS q
    FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public' AND c.relkind IN ('r', 'p', 'v', 'm', 'S', 'f', 'c')
      AND NOT EXISTS (SELECT 1 FROM pg_depend d WHERE d.objid = c.oid AND d.deptype = 'e')
  LOOP EXECUTE r.q; END LOOP;
  FOR r IN SELECT format('DROP ROUTINE IF EXISTS %I.%I(%s) CASCADE', n.nspname, p.proname,
      pg_get_function_identity_arguments(p.oid)) AS q
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.prokind IN ('f', 'p')
      AND NOT EXISTS (SELECT 1 FROM pg_depend d WHERE d.objid = p.oid AND d.deptype = 'e')
  LOOP EXECUTE r.q; END LOOP;
  FOR r IN SELECT format('DROP TYPE IF EXISTS %I.%I CASCADE', n.nspname, t.typname) AS q
    FROM pg_type t JOIN pg_namespace n ON n.oid = t.typnamespace
    WHERE n.nspname = 'public' AND t.typtype IN ('e', 'd')
      AND NOT EXISTS (SELECT 1 FROM pg_depend d WHERE d.objid = t.oid AND d.deptype = 'e')
  LOOP EXECUTE r.q; END LOOP;
  -- Supabase owns auth's tables: only their rows are replaced, and Auth's migration history stays. Each is locked
  -- against writes until the commit, so no sign-in can add a row after the counts are checked.
  FOR r IN SELECT format('%I.%I', schemaname, tablename) AS t
    FROM pg_tables WHERE schemaname = 'auth' AND tablename <> 'schema_migrations'
  LOOP
    EXECUTE format('LOCK TABLE %s IN EXCLUSIVE MODE', r.t);
    EXECUTE format('DELETE FROM %s', r.t);
  END LOOP;
END $$;
SQL
echo "The backup's tables and row counts (each is checked before committing):"
sed 's/^/  /' expected.txt
# One transaction: anything that fails (a leftover object, a refused row, a count that differs) changes nothing.
# Only errors are printed, tersely: no notices, query results, or the row an error was about. psql exits 3 when a
# statement failed (rolled back) and 2 when the connection was lost (the commit may or may not have happened). It's
# the last command, so its exit code is the result.
psql "$DATABASE_URL" -X -q \
  -v ON_ERROR_STOP=1 -v VERBOSITY=terse --output=/dev/null --single-transaction -f empty.sql -f restore.sql -f verify.sql
SH

# restore_dump <folder with nudge.dump> <database url> [docker run options...]
restore_dump() {
  local work=$1 url=$2
  shift 2
  DATABASE_URL="$url" docker run --rm -e DATABASE_URL -e HOME=/tmp --user "$(id -u):$(id -g)" \
    -v "$work:/work" "$@" --entrypoint sh "$PG_IMAGE" -c "$IN_CONTAINER"
}

WORK=""
cleanup() {
  pbcopy </dev/null 2>/dev/null || true # the private key leaves the clipboard, whatever happened
  [ -n "$WORK" ] && rm -rf "$WORK"
  return 0
}

main() {
  local dump=${1:-} ca=${2:-} url answer
  [ -f "$dump" ] && [ -f "$ca" ] ||
    fail "usage: ops/backup/restore-to-staging.sh <the downloaded .dump.age file> <Supabase's CA certificate .crt>"
  local tool
  for tool in age docker pbpaste pbcopy; do command -v "$tool" >/dev/null || fail "$tool isn't installed."; done
  docker info >/dev/null 2>&1 || fail "Docker isn't running: open Docker Desktop, then try again."

  read -rsp "Staging's database address (Session pooler URI; not shown): " url
  echo
  case $url in
    *'?'*) fail "Remove everything from the \"?\" on (it adds options), then run it again. Nothing was changed." ;;
    *':6543/'*) fail "That's the Transaction pooler: use the Session pooler address (port 5432, as in Railway). Nothing was changed." ;;
    *"db.$STAGING_REF.supabase.co"*) fail "That's the direct address, which Docker on a Mac can't reach: use the Session pooler one (from Railway). Nothing was changed." ;;
  esac
  is_staging_url "$url" ||
    fail "That isn't staging's Session pooler address (project $STAGING_REF, database postgres; a password with /, @ or % must be URL-encoded). Nothing was changed."
  echo "This replaces ALL of staging's data and accounts with the ones in $(basename "$dump")."
  read -rp "Type RESTORE STAGING to go ahead: " answer
  [ "$answer" = "RESTORE STAGING" ] || fail "Not confirmed. Nothing was changed."
  read -rp "Copy the whole note \"Nudge backup age key\" from 1Password, then press Enter. " _

  trap cleanup EXIT
  WORK=$(mktemp -d)
  cp "$ca" "$WORK/ca.crt"
  age --decrypt --identity <(pbpaste) --output "$WORK/nudge.dump" "$dump" 2>"$WORK/err" ||
    fail "Couldn't decrypt it (is the whole note copied?): $(cat "$WORK/err"). Nothing was changed."
  pbcopy </dev/null
  echo "Decrypted; the key is off the clipboard. Restoring into staging in one transaction..."
  # TLS with the certificate and host name checked against Supabase's CA, before the password is sent.
  local status=0
  restore_dump "$WORK" "$url" -e PGSSLMODE=verify-full -e PGSSLROOTCERT=/work/ca.crt || status=$?
  case $status in
    0) ;;
    2) fail "The connection failed or dropped (see above). If it dropped at the very end, staging may already hold the backup: running this again is safe, it replaces everything again." ;;
    *) fail "The restore stopped (see above) and was rolled back, so staging is unchanged." ;;
  esac
  echo "RESTORE_OK: staging holds the backup's data; every table above matches the dump."
  echo "Next: start staging again (RUNBOOK.md, \"Restore a backup\", step 7)."
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then main "$@"; fi
