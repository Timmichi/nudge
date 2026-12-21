#!/usr/bin/env bash
# Builds, checks, signs and uploads the iPhone app to TestFlight (spec 001, plan.md "TestFlight"). For CI on macOS.
#
# Usage: scripts/ios-archive.sh staging|production [--no-upload]
#   --no-upload  exports the signed .ipa into the work folder instead of uploading it (needs no API key).
#
# Needs apps/ios/Nudge.xcodeproj generated (xcodegen) and, in the environment (never printed):
#   DIST_CERT_P12, DIST_CERT_PASSWORD      the Apple Distribution certificate (.p12, base64) and its password
#   PROFILE                                this app's App Store provisioning profile (base64)
#   BUILD_NUMBER                           the build number (CFBundleVersion), e.g. "57.1"
#   ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8  the App Store Connect API key (App Manager); not with --no-upload
#
# Signing is manual (decided 2026-12-02): the certificate goes into a temporary keychain made and deleted here, the
# profile is installed for this run only, and nothing is created on Apple's side. Before uploading it refuses an app
# that contains the test sign-in (after proving that search works on an optimised build), that lacks the Sign in
# with Apple entitlement, or whose "Send test error" button is wrong for it (Staging must have it, Production never).
set -euo pipefail

TEST_SIGN_IN_MARKER="test-sign-in-button" # SessionStore.testSignInButtonID, compiled only into Debug builds
TEST_ERROR_MARKER="send-test-error-button" # SendTestErrorButton, compiled only into Debug and Staging builds
INSPECTOR_SIGN_IN_MARKER="copy-inspector-sign-in" # InspectorSignIn.rowID, compiled only into Debug and Staging builds
SIGN_IN_WITH_APPLE="com.apple.developer.applesignin"
PROFILE_DIRS=("$HOME/Library/MobileDevice/Provisioning Profiles" "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles")

fail() {
  echo "::error::$*" >&2
  exit 1
}

# --- Checks on a built app (the tests call these directly) ---

# contains <app> <marker>: true if the marker is anywhere in the app (code lives in the binary or, in Debug,
# Nudge.debug.dylib). A search that fails, rather than finding nothing, stops the run instead of passing as "absent".
contains() {
  local app=$1 marker=$2 status=0
  [ -d "$app" ] || fail "No app at $app, so nothing was checked."
  grep -r -a -q -F "$marker" "$app" || status=$?
  [ "$status" -le 1 ] || fail "Couldn't search $app (grep exit $status), so nothing was checked."
  return "$status"
}

# The test sign-in must not be anywhere in the app.
require_no_test_sign_in() {
  local app=$1
  if contains "$app" "$TEST_SIGN_IN_MARKER"; then
    fail "$app contains \"$TEST_SIGN_IN_MARKER\": the test sign-in must never reach TestFlight. Not uploading."
  fi
}

# The control: a build with the button compiled in must contain the marker, or the search above proves nothing.
require_test_sign_in_found() {
  local app=$1
  contains "$app" "$TEST_SIGN_IN_MARKER" \
    || fail "A build with the test sign-in compiled in has no \"$TEST_SIGN_IN_MARKER\": the search can't see it."
}

# The "Send test error" button (plan.md "Sentry and uptime") and "Copy sign-in for the chat inspector" must be in
# Staging, which also proves the search can see them in an optimised build, and never in Production: the copy row
# hands out your sign-in.
require_test_error_button_for() {
  local app=$1 target=$2 marker
  for marker in "$TEST_ERROR_MARKER" "$INSPECTOR_SIGN_IN_MARKER"; do
    if [ "$target" = staging ]; then
      contains "$app" "$marker" \
        || fail "The Staging app has no \"$marker\": the search can't see it, or the row is missing."
    elif contains "$app" "$marker"; then
      fail "$app contains \"$marker\": Staging's test rows must never reach the real app. Not uploading."
    fi
  done
}

# The local network usage text is for Xcode builds only (project.yml removes it from these builds). A TestFlight build
# that still has it would show a prompt about "the Nudge server running on your Mac".
require_no_local_network_text() {
  local app=$1 plist=$1/Info.plist
  [ -f "$plist" ] || fail "No Info.plist in $app, so nothing was checked."
  plutil -lint -s "$plist" >/dev/null 2>&1 || fail "$plist can't be read, so nothing was checked."
  if /usr/libexec/PlistBuddy -c "Print :NSLocalNetworkUsageDescription" "$plist" >/dev/null 2>&1; then
    fail "$app still has NSLocalNetworkUsageDescription, which only Xcode builds may have. Not uploading."
  fi
}

# The app must know where its servers are: an empty value (Production's when write-production-values.sh didn't run)
# would ship an app that can't sign in or reach the API. Addresses must be https.
require_app_values() {
  local app=$1 plist=$1/Info.plist key value
  [ -f "$plist" ] || fail "No Info.plist in $app, so nothing was checked."
  for key in NudgeAPIBaseURL NudgeSupabaseURL NudgeSupabasePublishableKey NudgeSentryDSN; do
    value=$(/usr/libexec/PlistBuddy -c "Print :$key" "$plist" 2>/dev/null) || value=""
    [ -n "$value" ] || fail "$app has no $key. Not uploading."
    case $key in
      *URL | *DSN) [[ $value == https://* ]] || fail "$app's $key isn't an https address: '$value'. Not uploading." ;;
    esac
  done
}

# Signing must keep the app's entitlements: without this one, Sign in with Apple fails on the phone.
require_sign_in_with_apple() {
  local app=$1 entitlements
  entitlements=$(codesign -d --entitlements :- "$app" 2>/dev/null) || fail "$app isn't signed."
  grep -q -F "<key>$SIGN_IN_WITH_APPLE</key>" <<<"$entitlements" \
    || fail "$app is signed without $SIGN_IN_WITH_APPLE, so Sign in with Apple would fail. Not uploading."
}

# Reminders' pings come by Apple's push service, which needs aps-environment = production in an App Store build. A
# profile made before Push Notifications was turned on for the app id lacks it.
require_push() {
  local app=$1 entitlements value
  entitlements=$(mktemp)
  codesign -d --entitlements :- "$app" >"$entitlements" 2>/dev/null || { rm -f "$entitlements"; fail "$app isn't signed."; }
  value=$(/usr/libexec/PlistBuddy -c "Print :aps-environment" "$entitlements" 2>/dev/null) || value=""
  rm -f "$entitlements"
  [ "$value" = production ] || fail "$app is signed with aps-environment '${value:-none}', not production, so reminders' pings would never arrive. Make the App Store profile again with Push Notifications on. Not uploading."
}

# --- The certificate and profile ---

# Imports the .p12 into a new keychain at $1 (password $2) and puts it first in the search list, so Xcode finds the
# identity. The previous list is saved in ORIGINAL_KEYCHAINS for restore_keychains.
ORIGINAL_KEYCHAINS=()
import_certificate() {
  local keychain=$1 keychain_password=$2 p12=$3 p12_password=$4 line
  security create-keychain -p "$keychain_password" "$keychain"
  security set-keychain-settings -lut 3600 "$keychain" # stays unlocked for the hour a run can take
  security unlock-keychain -p "$keychain_password" "$keychain"
  security import "$p12" -k "$keychain" -f pkcs12 -P "$p12_password" -T /usr/bin/codesign -T /usr/bin/security >/dev/null \
    || fail "The certificate couldn't be imported: wrong DIST_CERT_PASSWORD, or DIST_CERT_P12 isn't a .p12."
  # Lets codesign use the key without a prompt, which would hang a CI run.
  security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$keychain_password" "$keychain" >/dev/null
  while IFS= read -r line; do
    line=${line#"${line%%[![:space:]]*}"} # trim leading spaces
    ORIGINAL_KEYCHAINS+=("${line//\"/}")
  done < <(security list-keychains -d user)
  security list-keychains -d user -s "$keychain" "${ORIGINAL_KEYCHAINS[@]}"
}

restore_keychains() {
  local keychain=$1
  if [ ${#ORIGINAL_KEYCHAINS[@]} -gt 0 ]; then security list-keychains -d user -s "${ORIGINAL_KEYCHAINS[@]}"; fi
  [ -e "$keychain" ] && security delete-keychain "$keychain"
  return 0
}

# Reads a decoded profile: sets PROFILE_UUID, PROFILE_NAME, PROFILE_TEAM, and checks it's for $2 (the bundle ID).
# $3 is where its plist goes: inside the work folder, so it's deleted even if reading it fails halfway.
read_profile() {
  local profile=$1 bundle_id=$2 plist=$3 app_id
  security cms -D -i "$profile" >"$plist" 2>/dev/null || fail "The provisioning profile can't be read."
  PROFILE_UUID=$(/usr/libexec/PlistBuddy -c 'Print :UUID' "$plist")
  PROFILE_NAME=$(/usr/libexec/PlistBuddy -c 'Print :Name' "$plist")
  PROFILE_TEAM=$(/usr/libexec/PlistBuddy -c 'Print :TeamIdentifier:0' "$plist")
  app_id=$(/usr/libexec/PlistBuddy -c 'Print :Entitlements:application-identifier' "$plist")
  rm -f "$plist"
  [ "$app_id" = "$PROFILE_TEAM.$bundle_id" ] || fail "The provisioning profile is for $app_id, not $PROFILE_TEAM.$bundle_id."
}

install_profile() {
  local profile=$1 dir
  for dir in "${PROFILE_DIRS[@]}"; do
    mkdir -p "$dir"
    cp "$profile" "$dir/$PROFILE_UUID.mobileprovision"
  done
}

remove_profile() {
  local dir
  [ -n "${PROFILE_UUID:-}" ] || return 0
  for dir in "${PROFILE_DIRS[@]}"; do rm -f "$dir/$PROFILE_UUID.mobileprovision"; done
}

# --- The run ---

# Set by main. Globals, not locals, because the EXIT trap runs after main has returned.
WORK=""
KEYCHAIN=""
cleanup() {
  [ -n "$KEYCHAIN" ] && restore_keychains "$KEYCHAIN"
  remove_profile
  [ -n "$WORK" ] && rm -rf "$WORK"
  return 0
}

main() {
  local target=${1:-} upload=true scheme configuration bundle_id
  [ "${2:-}" = "--no-upload" ] && upload=false
  case $target in
    staging) scheme="Nudge Staging" configuration=Staging bundle_id=so.trynudge.app.staging ;;
    production) scheme="Nudge" configuration=Production bundle_id=so.trynudge.app ;;
    *) fail "usage: scripts/ios-archive.sh staging|production [--no-upload]" ;;
  esac

  local name
  for name in DIST_CERT_P12 DIST_CERT_PASSWORD PROFILE BUILD_NUMBER; do
    [ -n "${!name:-}" ] || fail "$name isn't set."
  done
  if $upload; then
    for name in ASC_KEY_ID ASC_ISSUER_ID ASC_KEY_P8; do [ -n "${!name:-}" ] || fail "$name isn't set."; done
  fi
  [[ $BUILD_NUMBER =~ ^[0-9]+(\.[0-9]+){0,2}$ ]] || fail "BUILD_NUMBER must be up to three numbers with dots, not '$BUILD_NUMBER'."

  local root project
  root=$(cd "$(dirname "$0")/.." && pwd)
  project="$root/apps/ios/Nudge.xcodeproj"
  [ -d "$project" ] || fail "No $project: run xcodegen generate in apps/ios first."
  # Whatever happens, the certificate, key and profile leave this machine's search paths.
  trap cleanup EXIT
  WORK=$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/ios-archive.XXXXXX")
  KEYCHAIN="$WORK/signing.keychain-db"
  local work=$WORK keychain=$KEYCHAIN
  # Packages cloned once by the workflow's pin check (CLONED_PACKAGES_DIR) are reused by every build below.
  local packages=()
  if [ -n "${CLONED_PACKAGES_DIR:-}" ]; then packages=(-clonedSourcePackagesDirPath "$CLONED_PACKAGES_DIR"); fi

  base64 --decode <<<"$PROFILE" >"$work/app.mobileprovision"
  base64 --decode <<<"$DIST_CERT_P12" >"$work/certificate.p12"
  read_profile "$work/app.mobileprovision" "$bundle_id" "$work/profile.plist"
  install_profile "$work/app.mobileprovision"
  import_certificate "$keychain" "$(openssl rand -hex 24)" "$work/certificate.p12" "$DIST_CERT_PASSWORD"
  rm -f "$work/certificate.p12"
  security find-identity -v -p codesigning "$keychain" | grep -q "Apple Distribution" \
    || fail "The certificate isn't a valid Apple Distribution identity."
  echo "Signing as Apple Distribution, team $PROFILE_TEAM, profile \"$PROFILE_NAME\"."

  # 1. The control: the same configuration with DEBUG forced on (only the app target reads NUDGE_EXTRA_CONDITIONS)
  #    must contain the test sign-in, so the search on the real build below is known to work on an optimised build.
  xcodebuild build -project "$project" -scheme "$scheme" -configuration "$configuration" \
    -destination "generic/platform=iOS" -derivedDataPath "$work/control" ${packages[@]+"${packages[@]}"} CODE_SIGNING_ALLOWED=NO \
    NUDGE_EXTRA_CONDITIONS=DEBUG -quiet
  require_test_sign_in_found "$work/control/Build/Products/$configuration-iphoneos/Nudge.app"

  # 2. The archive, signed manually with the distribution certificate and the profile.
  local archive="$work/Nudge.xcarchive"
  xcodebuild archive -project "$project" -scheme "$scheme" -configuration "$configuration" \
    -destination "generic/platform=iOS" -archivePath "$archive" -derivedDataPath "$work/dd" ${packages[@]+"${packages[@]}"} \
    CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="Apple Distribution" DEVELOPMENT_TEAM="$PROFILE_TEAM" \
    NUDGE_PROVISIONING_PROFILE="$PROFILE_NAME" OTHER_CODE_SIGN_FLAGS="--keychain $keychain" \
    CURRENT_PROJECT_VERSION="$BUILD_NUMBER" -quiet
  local archived_app="$archive/Products/Applications/Nudge.app"
  require_no_test_sign_in "$archived_app"
  require_test_error_button_for "$archived_app" "$target"
  require_no_local_network_text "$archived_app"
  require_app_values "$archived_app"
  require_sign_in_with_apple "$archived_app"
  require_push "$archived_app"

  # 3. Export it signed for the App Store and check what comes out. The upload below exports the same archive again
  #    with the same profile and certificate, so it signs identically; the archive itself was checked above too.
  export_app "$archive" "$work" export "$bundle_id"
  rm -rf "$work/ipa" && mkdir "$work/ipa"
  unzip -q "$work/export/Nudge.ipa" -d "$work/ipa"
  require_no_test_sign_in "$work/ipa/Payload/Nudge.app"
  require_test_error_button_for "$work/ipa/Payload/Nudge.app" "$target"
  require_no_local_network_text "$work/ipa/Payload/Nudge.app"
  require_app_values "$work/ipa/Payload/Nudge.app"
  require_sign_in_with_apple "$work/ipa/Payload/Nudge.app"
  require_push "$work/ipa/Payload/Nudge.app"
  echo "Checked: no test sign-in, \"Send test error\" button right for $target, no local network text, server addresses set, Sign in with Apple and push entitlements present, build $BUILD_NUMBER."

  if $upload; then
    local key="$work/AuthKey.p8"
    (umask 077 && printf '%s\n' "$ASC_KEY_P8" >"$key")
    # -allowProvisioningUpdates lets xcodebuild talk to Apple with the key; with manual signing it creates nothing.
    export_app "$archive" "$work" upload "$bundle_id" -allowProvisioningUpdates \
      -authenticationKeyPath "$key" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID"
    rm -f "$key"
    echo "Uploaded $scheme build $BUILD_NUMBER to App Store Connect. It appears in TestFlight once Apple has processed it."
  else
    cp "$work/export/Nudge.ipa" "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/Nudge-$target-$BUILD_NUMBER.ipa"
    echo "Not uploaded (--no-upload): ${RUNNER_TEMP:-${TMPDIR:-/tmp}}/Nudge-$target-$BUILD_NUMBER.ipa"
  fi
}

# export_app <archive> <work dir> export|upload <bundle id> [xcodebuild authentication flags...]
export_app() {
  local archive=$1 work=$2 destination=$3 bundle_id=$4
  shift 4
  local options="$work/export-$destination.plist"
  cat >"$options" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>$destination</string>
  <key>teamID</key><string>$PROFILE_TEAM</string>
  <key>signingStyle</key><string>manual</string>
  <key>signingCertificate</key><string>Apple Distribution</string>
  <key>provisioningProfiles</key>
  <dict><key>$bundle_id</key><string>$PROFILE_NAME</string></dict>
  <!-- CI sets the build number; Xcode mustn't change it. -->
  <key>manageAppVersionAndBuildNumber</key><false/>
</dict>
</plist>
EOF
  xcodebuild -exportArchive -archivePath "$archive" -exportPath "$work/$destination" -exportOptionsPlist "$options" "$@"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then main "$@"; fi
