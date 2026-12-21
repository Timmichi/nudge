#!/usr/bin/env bash
# Tests scripts/ios-archive.sh's checks and its keychain handling on this Mac, with throwaway files only: no real
# certificate, profile or key, and nothing is built or uploaded. Usage: scripts/test-ios-archive.sh
set -uo pipefail

here=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=ios-archive.sh
source "$here/ios-archive.sh"
set +e # the checks under test exit on failure; each runs in a subshell below

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
failures=0

# expect pass|fail <name> <command...>: runs the command in a subshell and checks how it ended.
expect() {
  local want=$1 name=$2 got
  shift 2
  if ("$@") >"$work/out" 2>&1; then got=pass; else got=fail; fi
  if [ "$got" = "$want" ]; then
    echo "ok   $name"
  else
    echo "FAIL $name (expected $want, got $got)"
    sed 's/^/     /' "$work/out"
    failures=$((failures + 1))
  fi
}

# --- The test sign-in search (expected answers: plan.md "TestFlight", the upload refuses the marker) ---
mkdir -p "$work/clean.app" "$work/leaked.app/Frameworks"
printf 'ordinary app contents' >"$work/clean.app/Nudge"
printf 'xx\0test-sign-in-button\0yy' >"$work/leaked.app/Frameworks/Nudge.debug.dylib" # deep in the bundle, binary
expect pass "a clean app passes the no-test-sign-in check" require_no_test_sign_in "$work/clean.app"
expect fail "an app containing the marker, even deep inside, is refused" require_no_test_sign_in "$work/leaked.app"
expect fail "a missing app is refused, not reported clean" require_no_test_sign_in "$work/missing.app"
expect pass "the control finds the marker where it was compiled in" require_test_sign_in_found "$work/leaked.app"
expect fail "the control fails when the marker can't be found" require_test_sign_in_found "$work/clean.app"
expect fail "the control fails on a missing app" require_test_sign_in_found "$work/missing.app"
mkdir -p "$work/unreadable.app"
printf 'test-sign-in-button' >"$work/unreadable.app/Nudge"
chmod 000 "$work/unreadable.app/Nudge"
expect fail "a search that can't read the app stops, not reported clean" require_no_test_sign_in "$work/unreadable.app"
chmod 600 "$work/unreadable.app/Nudge"

# --- The "Send test error" button and "Copy sign-in for the chat inspector" (plan.md "Sentry and uptime"; Tim's
# option A, 2026-12-20: Staging only) ---
mkdir -p "$work/staging.app" "$work/copy-row.app" "$work/error-button.app"
printf 'xx\0send-test-error-button\0yy\0copy-inspector-sign-in\0' >"$work/staging.app/Nudge"
printf 'xx\0copy-inspector-sign-in\0yy' >"$work/copy-row.app/Nudge"
printf 'xx\0send-test-error-button\0yy' >"$work/error-button.app/Nudge"
expect pass "a Staging app with the button passes" require_test_error_button_for "$work/staging.app" staging
expect fail "a Staging app without the button is refused (the search must see it)" require_test_error_button_for "$work/clean.app" staging
expect pass "a Production app without the button passes" require_test_error_button_for "$work/clean.app" production
expect fail "a Production app with the button is refused" require_test_error_button_for "$work/staging.app" production
expect fail "a missing app is refused for either target" require_test_error_button_for "$work/missing.app" production
expect fail "a Production app with only the copy sign-in row is refused" require_test_error_button_for "$work/copy-row.app" production
expect fail "a Staging app without the copy sign-in row is refused (the search must see it)" require_test_error_button_for "$work/error-button.app" staging

# --- The local network text (expected: project.yml removes it from every TestFlight build) ---
mkdir -p "$work/plain.app" "$work/local-net.app"
/usr/libexec/PlistBuddy -c "Add :CFBundleName string Nudge" "$work/plain.app/Info.plist" >/dev/null
cp "$work/plain.app/Info.plist" "$work/local-net.app/Info.plist"
/usr/libexec/PlistBuddy -c "Add :NSLocalNetworkUsageDescription string text" "$work/local-net.app/Info.plist" >/dev/null
expect pass "an app without the local network text passes" require_no_local_network_text "$work/plain.app"
expect fail "an app that still has the local network text is refused" require_no_local_network_text "$work/local-net.app"
expect fail "an app with no Info.plist is refused, not reported clean" require_no_local_network_text "$work/clean.app"
mkdir -p "$work/broken-plist.app" && printf 'not a plist' >"$work/broken-plist.app/Info.plist"
expect fail "an unreadable Info.plist is refused, not reported clean" require_no_local_network_text "$work/broken-plist.app"

# --- The app's server values (expected: plan.md "Configuration values"; Production's come from Promote) ---
values_app() { # values_app <name> [key=value...]: an app whose Info.plist has good values, with the ones given
  local app="$work/$1.app" pair
  shift
  mkdir -p "$app" && plutil -create xml1 "$app/Info.plist"
  for pair in NudgeAPIBaseURL=https://api.example.com NudgeSupabaseURL=https://abcd.supabase.co \
    NudgeSupabasePublishableKey=sb_publishable_example NudgeSentryDSN=https://k@o1.ingest.sentry.io/1 "$@"; do
    plutil -replace "${pair%%=*}" -string "${pair#*=}" "$app/Info.plist"
  done
}
values_app good-values
values_app no-api NudgeAPIBaseURL=
values_app no-key NudgeSupabasePublishableKey=
values_app http-api NudgeAPIBaseURL=http://api.example.com
# The empty cases must really hold an empty value (the key present), as an app built with "API_BASE_URL =" would.
[ "$(plutil -extract NudgeAPIBaseURL raw "$work/no-api.app/Info.plist")" = "" ] ||
  { echo "FAIL the no-api app doesn't hold an empty NudgeAPIBaseURL"; failures=$((failures + 1)); }
expect pass "an app with all its server values passes" require_app_values "$work/good-values.app"
expect fail "an app without the API address is refused" require_app_values "$work/no-api.app"
expect fail "an app without the Supabase key is refused" require_app_values "$work/no-key.app"
expect fail "an app whose API address isn't https is refused" require_app_values "$work/http-api.app"
expect fail "an app with no Info.plist is refused" require_app_values "$work/clean.app"

# --- The Sign in with Apple entitlement (expected: the signed app must carry it) ---
printf 'int main(void) { return 0; }\n' | clang -x c - -o "$work/tool" 2>/dev/null
cp "$work/tool" "$work/with-siwa"
cp "$work/tool" "$work/without-siwa"
cp "$work/tool" "$work/unsigned"
codesign --remove-signature "$work/unsigned" 2>/dev/null
cat >"$work/siwa.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>com.apple.developer.applesignin</key><array><string>Default</string></array></dict></plist>
EOF
cat >"$work/other.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>com.apple.security.get-task-allow</key><true/></dict></plist>
EOF
codesign -f -s - --entitlements "$work/siwa.plist" "$work/with-siwa" 2>/dev/null
codesign -f -s - --entitlements "$work/other.plist" "$work/without-siwa" 2>/dev/null
expect pass "a binary signed with Sign in with Apple passes" require_sign_in_with_apple "$work/with-siwa"
expect fail "a binary signed without Sign in with Apple is refused" require_sign_in_with_apple "$work/without-siwa"
expect fail "an unsigned binary is refused" require_sign_in_with_apple "$work/unsigned"
for env in production development; do
  cp "$work/tool" "$work/push-$env"
  printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?>' \
    '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">' \
    "<plist version=\"1.0\"><dict><key>aps-environment</key><string>$env</string></dict></plist>" >"$work/push-$env.plist"
  codesign -f -s - --entitlements "$work/push-$env.plist" "$work/push-$env" 2>/dev/null
done
expect pass "a binary signed for production push passes" require_push "$work/push-production"
expect fail "a binary signed for sandbox push is refused" require_push "$work/push-development"
expect fail "a binary signed without push is refused" require_push "$work/with-siwa"
expect fail "an unsigned binary is refused for push" require_push "$work/unsigned"

# --- The keychain: a throwaway self-signed certificate, imported and then removed without a trace ---
openssl req -x509 -newkey rsa:2048 -nodes -keyout "$work/key.pem" -out "$work/cert.pem" -days 1 \
  -subj "/CN=Nudge throwaway test certificate" -addext "keyUsage=critical,digitalSignature" \
  -addext "extendedKeyUsage=codeSigning" 2>/dev/null
openssl pkcs12 -export -inkey "$work/key.pem" -in "$work/cert.pem" -out "$work/test.p12" \
  -passout pass:throwaway-p12-password -legacy 2>/dev/null \
  || openssl pkcs12 -export -inkey "$work/key.pem" -in "$work/cert.pem" -out "$work/test.p12" \
    -passout pass:throwaway-p12-password 2>/dev/null
before=$(security list-keychains -d user)
keychain="$work/test.keychain-db"
# Even if a check below fails, this Mac's keychain search list ends exactly as it started.
restore_search_list() {
  local list=() line
  while IFS= read -r line; do
    line=${line#"${line%%[![:space:]]*}"}
    list+=("${line//\"/}")
  done <<<"$before"
  security list-keychains -d user -s "${list[@]}"
}
trap 'restore_search_list; rm -rf "$work"' EXIT
import_and_check() {
  trap 'restore_keychains "$keychain"' EXIT
  import_certificate "$keychain" "throwaway-keychain-password" "$work/test.p12" "throwaway-p12-password"
  security list-keychains -d user | grep -q -F "$keychain" || { echo "keychain not in the search list"; exit 1; }
  security find-identity -p codesigning "$keychain" | grep -q "Nudge throwaway test certificate" \
    || { echo "identity not found"; exit 1; }
}
expect pass "a .p12 is imported into a temporary keychain that Xcode can search" import_and_check
expect pass "afterwards the keychain is deleted" test ! -e "$keychain"
expect pass "afterwards the search list is exactly as before" test "$(security list-keychains -d user)" = "$before"

# The import must stop by itself on a wrong password: it runs here with errexit off, so only its own check can stop it.
wrong_password() {
  trap 'restore_keychains "$work/wrong.keychain-db"' EXIT
  import_certificate "$work/wrong.keychain-db" "throwaway-keychain-password" "$work/test.p12" "wrong-password-must-not-print"
  echo "carried on after a failed import"
}
expect fail "a wrong certificate password stops the import" wrong_password
cp "$work/out" "$work/wrong.out"
expect fail "and it doesn't carry on afterwards" grep -q "carried on after a failed import" "$work/wrong.out"
expect pass "and says why" grep -q "couldn't be imported" "$work/wrong.out"
expect fail "and its message doesn't contain the password" grep -q wrong-password-must-not-print "$work/wrong.out"

# --- Cleanup on the way out, success included (main's EXIT trap runs after main has returned) ---
cleanup_after_success() {
  WORK=$(mktemp -d)
  KEYCHAIN="$WORK/signing.keychain-db"
  trap cleanup EXIT
  touch "$WORK/certificate-and-key-leftovers"
  echo "$WORK" >"$here/../.cleanup-test-path"
  exit 0
}
expect pass "a successful run exits 0 after cleaning up" cleanup_after_success
leftover=$(cat "$here/../.cleanup-test-path")
rm -f "$here/../.cleanup-test-path"
expect pass "and its work folder (certificate, key, archive) is gone" test ! -e "$leftover"

# --- The run refuses to start without what it needs, and never echoes a secret ---
run_main() { env -i HOME="$HOME" PATH="$PATH" TMPDIR="$work" "$@" bash "$here/ios-archive.sh" staging; }
expect fail "a run without the certificate stops" run_main BUILD_NUMBER=1 PROFILE=x DIST_CERT_PASSWORD=x
expect fail "a malformed build number stops" run_main BUILD_NUMBER=abc PROFILE=x DIST_CERT_P12=x DIST_CERT_PASSWORD=x \
  ASC_KEY_ID=x ASC_ISSUER_ID=x ASC_KEY_P8=x
expect fail "an upload run without the API key stops" run_main BUILD_NUMBER=1 PROFILE=x DIST_CERT_P12=x DIST_CERT_PASSWORD=x
# Everything set, so the run gets as far as decoding the secrets and reading the profile (which isn't a real one).
garbage=$(printf 'not a real profile' | base64)
run_main BUILD_NUMBER=1 PROFILE="$garbage" DIST_CERT_P12="$garbage" DIST_CERT_PASSWORD=secret-that-must-not-print \
  ASC_KEY_ID=x ASC_ISSUER_ID=x ASC_KEY_P8=key-that-must-not-print >"$work/run.out" 2>&1
expect pass "a run with a bad profile stops with a message" grep -q "provisioning profile can't be read" "$work/run.out"
expect fail "and nothing it prints contains the password or the key" grep -q -E 'secret-that-must-not-print|key-that-must-not-print' "$work/run.out"
expect fail "an unknown target stops" bash "$here/ios-archive.sh" sandbox

echo
if [ "$failures" -eq 0 ]; then echo "All ios-archive checks passed."; else echo "$failures failed."; exit 1; fi
