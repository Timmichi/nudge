#!/usr/bin/env bash
# Installs the pinned Squawk release (a single binary) on a Linux CI runner.
# Usage: scripts/install-squawk.sh <install dir>   (the caller adds the dir to PATH)
set -euo pipefail

version=2.73.0
dir=${1:?usage: install-squawk.sh <install dir>}
"$(dirname "$0")/install-release.sh" sbdchd/squawk "v$version" squawk-linux-x64 \
  9ae3747ca5eafa48b4d5c535fc64b61e0735a763164193644aa6436cc97c4274 squawk "$dir"
"$dir/squawk" --version
