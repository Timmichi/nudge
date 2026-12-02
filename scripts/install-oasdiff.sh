#!/usr/bin/env bash
# Installs a pinned oasdiff release on a Linux CI runner, checked against its published sha256.
# Usage: scripts/install-oasdiff.sh <install dir>   (the caller adds the dir to PATH)
set -euo pipefail

version=1.41.0
sha256=96365453163118e6503eb71742643d9ee67f91aedbaadd1a1ce9c6213e3b71c7
dir=${1:?usage: install-oasdiff.sh <install dir>}
archive="oasdiff_${version}_linux_amd64.tar.gz"

mkdir -p "$dir"
curl -fsSL -o "$dir/$archive" "https://github.com/oasdiff/oasdiff/releases/download/v${version}/${archive}"
echo "$sha256  $dir/$archive" | sha256sum -c -
tar -xzf "$dir/$archive" -C "$dir" oasdiff
rm "$dir/$archive"
"$dir/oasdiff" --version
