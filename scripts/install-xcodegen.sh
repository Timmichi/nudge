#!/usr/bin/env bash
# Installs the pinned XcodeGen release on a macOS CI runner, checked against its sha256 (zip, so not
# install-release.sh). Usage: scripts/install-xcodegen.sh <install dir>; the binary is <install dir>/xcodegen/bin/xcodegen.
set -euo pipefail

version=2.46.0
sha256=4d9e34b62172d645eed6457cac13fc222569974098ef4ee9c3368bedf0196806
dir=${1:?usage: install-xcodegen.sh <install dir>}

mkdir -p "$dir"
curl -fsSL -o "$dir/xcodegen.zip" "https://github.com/yonaskolb/XcodeGen/releases/download/$version/xcodegen.zip"
echo "$sha256  $dir/xcodegen.zip" | shasum -a 256 -c -
unzip -q -o "$dir/xcodegen.zip" -d "$dir"
rm "$dir/xcodegen.zip"
"$dir/xcodegen/bin/xcodegen" --version
