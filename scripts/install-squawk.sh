#!/usr/bin/env bash
# Installs the pinned Squawk release (a single binary) on a Linux CI runner, checked against its published sha256.
# Usage: scripts/install-squawk.sh <install dir>   (the caller adds the dir to PATH)
set -euo pipefail

version=2.73.0
sha256=9ae3747ca5eafa48b4d5c535fc64b61e0735a763164193644aa6436cc97c4274
dir=${1:?usage: install-squawk.sh <install dir>}

mkdir -p "$dir"
curl -fsSL -o "$dir/squawk" "https://github.com/sbdchd/squawk/releases/download/v$version/squawk-linux-x64"
echo "$sha256  $dir/squawk" | sha256sum -c -
chmod +x "$dir/squawk"
"$dir/squawk" --version
