#!/usr/bin/env bash
# Runs the API on this Mac for the app to talk to (spec 001, task 32). Usage: pnpm dev
#
# 1. Starts the local Postgres (docker-compose.yml) and makes its database `nudge_local`, kept apart from the
#    tests' `nudge_test`, so a test run never wipes what you were trying out.
# 2. Applies the migrations to `nudge_local`.
# 3. Points Debug builds at this Mac by name (apps/ios/Config/Local.xcconfig, not committed), so the app reaches
#    this server from the simulator and from an iPhone on the same Wi-Fi.
# 4. Starts the API with reload on save, test users allowed (APP_ENV=local), signing in through staging's Supabase.
#
# Stop it with Ctrl-C. The database keeps running; stop it with: pnpm --filter @nudge/api db:down
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
port=3000
database=nudge_local
database_url="postgresql://nudge:nudge-local-only@127.0.0.1:54329/$database"

fail() {
  echo "dev-api: $*" >&2
  exit 1
}

if lsof -nP -iTCP:"$port" -sTCP:LISTEN >/dev/null 2>&1; then
  fail "port $port is already in use. Stop whatever is running there (another pnpm dev?) and try again."
fi

docker info >/dev/null 2>&1 || fail "Docker isn't running. Open Docker Desktop and try again."
pnpm --dir "$root" --filter @nudge/api db:up >/dev/null

compose=(docker compose -f "$root/docker-compose.yml")
exists=$("${compose[@]}" exec -T postgres psql -U nudge -d nudge_test -tAc \
  "select 1 from pg_database where datname = '$database'")
if [ "$exists" != 1 ]; then
  "${compose[@]}" exec -T postgres createdb -U nudge "$database"
  echo "dev-api: made the local database $database."
fi

DATABASE_URL=$database_url pnpm --dir "$root" --filter @nudge/api db:migrate >/dev/null
echo "dev-api: migrations applied to $database."

# The Mac's Bonjour name, which the simulator and phones on the same Wi-Fi can resolve.
name=$(scutil --get LocalHostName 2>/dev/null) ||
  fail "this Mac has no local network name. Set one in System Settings > General > Sharing > Local hostname."
host="$name.local"
local_config="$root/apps/ios/Config/Local.xcconfig"
printf '%s\n' "// Written by scripts/dev-api.sh for this Mac; not committed. Debug builds call the API here." \
  "NUDGE_MAC_API = http:/\$()/$host:$port" >"$local_config"
echo "dev-api: Debug builds of the app will call http://$host:$port (simulator, and iPhones on this Wi-Fi)."

# Staging's Supabase signs users in for Debug builds too; its URL lives once, in the app's staging values.
supabase_url=$(sed -n 's|^SUPABASE_URL = https:/\$()/\([^ ]*\).*|https://\1|p' "$root/apps/ios/Config/Staging.values.xcconfig")
[[ $supabase_url == https://*.supabase.co ]] || fail "couldn't read SUPABASE_URL from apps/ios/Config/Staging.values.xcconfig."

cd "$root/apps/api"
exec env APP_ENV=local ALLOW_TEST_SIGN_IN=true PORT="$port" DATABASE_URL="$database_url" SUPABASE_URL="$supabase_url" \
  pnpm dev
