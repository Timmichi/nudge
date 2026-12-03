#!/usr/bin/env bash
# Re-resolves the iOS app's Swift packages from apps/ios/project.yml and writes every version, including the
# packages under the ones we name, to apps/ios/Package.resolved (the file CI builds with). Run it after
# changing a package in project.yml, or to take newer versions of the packages underneath; commit the result.
set -euo pipefail

cd "$(dirname "$0")/../apps/ios"
resolved=Nudge.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved

xcodegen generate
# The generate step copied the old pins in; remove them so Xcode resolves from project.yml alone.
rm -f "$resolved"
xcodebuild -resolvePackageDependencies -project Nudge.xcodeproj -scheme "Nudge Staging"
cp "$resolved" Package.resolved
git diff --stat -- Package.resolved
