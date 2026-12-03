#!/usr/bin/env bash
# Installs one binary from a pinned GitHub release archive on a Linux CI runner, checked against its
# published sha256. Used by the install-<tool>.sh scripts, which hold each tool's pinned version.
# Usage: scripts/install-release.sh <owner/repo> <tag> <archive> <sha256> <binary> <install dir>
set -euo pipefail

repo=$1 tag=$2 archive=$3 sha256=$4 binary=$5 dir=$6

mkdir -p "$dir"
curl -fsSL -o "$dir/$archive" "https://github.com/$repo/releases/download/$tag/$archive"
echo "$sha256  $dir/$archive" | sha256sum -c -
tar -xzf "$dir/$archive" -C "$dir" "$binary"
rm "$dir/$archive"
