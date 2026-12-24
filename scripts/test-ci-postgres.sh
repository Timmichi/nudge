#!/usr/bin/env bash
# Tests scripts/ci-postgres.sh against a stand-in for `docker` (no network): one mirror refusing doesn't fail the run, and
# the tests always get the image under the name ops/staging/test-agent-role.sh uses.
set -uo pipefail

here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/bin"
# A pull fails when its registry is listed in "refusing". Every call is written down.
cat >"$work/bin/docker" <<'EOF2'
#!/usr/bin/env bash
echo "$*" >>"$WORK/calls"
if [ "$1" = pull ]; then
  for host in $(cat "$WORK/refusing"); do [[ $* == *"$host"* ]] && { echo "Data limit exceeded" >&2; exit 1; }; done
fi
exit 0
EOF2
printf '#!/usr/bin/env bash\n' >"$work/bin/sleep"
chmod +x "$work/bin/docker" "$work/bin/sleep"

failures=0
# check <what> <registries refusing> <exit code> <a call it must make, or ""> <a call it must not make, or "">
check() {
  local what=$1 code
  echo "$2" >"$work/refusing"; : >"$work/calls"
  WORK="$work" PATH="$work/bin:$PATH" "$here/ci-postgres.sh" >/dev/null 2>&1; code=$?
  if [ "$code" -eq "$3" ] && { [ -z "$4" ] || grep -qF -- "$4" "$work/calls"; } && { [ -z "$5" ] || ! grep -qF -- "$5" "$work/calls"; }; then
    echo "ok: $what"
  else
    echo "FAILED: $what (exit $code, wanted $3)"; cat "$work/calls"; failures=$((failures + 1))
  fi
}

amazon=public.ecr.aws/docker/library/postgres:17-alpine
google=mirror.gcr.io/library/postgres:17-alpine
check "Amazon answers: Google isn't asked" "" 0 "$amazon -c fsync=off" "$google"
check "Amazon refuses: Google's copy, under Amazon's name" "public.ecr.aws" 0 "tag $google $amazon" ""
check "both refuse: the run fails and nothing starts" "public.ecr.aws mirror.gcr.io" 1 "" "run -d"
[ "$failures" -eq 0 ]
