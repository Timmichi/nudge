#!/usr/bin/env bash
# Re-resolves the iOS app's Swift packages from apps/ios/project.yml and writes every version, including the
# packages under the ones we name, to apps/ios/Package.resolved (the only versions CI builds). Commit the result.
#   scripts/update-ios-pins.sh            after changing a package in project.yml: only what that needs moves
#   scripts/update-ios-pins.sh --latest   also takes the newest allowed versions of everything underneath
set -euo pipefail

# The same tools as CI, so the file is written the way CI reads it.
[[ "$(xcodebuild -version)" == "Xcode 27"* ]] || { echo "Use Xcode 27, as CI does."; exit 1; }
[ "$(xcodegen --version)" = "Version: 2.46.0" ] || { echo "Use XcodeGen 2.46.0, as CI does."; exit 1; }

cd "$(dirname "$0")/../apps/ios"
resolved=Nudge.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved

xcodegen generate # copies the current pins in, so Xcode keeps every version it doesn't have to change
if [ "${1:-}" = "--latest" ]; then
  rm -f "$resolved" # resolve from project.yml alone
fi
xcodebuild -resolvePackageDependencies -project Nudge.xcodeproj -scheme "Nudge Staging"
cp "$resolved" Package.resolved
git diff --stat -- Package.resolved
