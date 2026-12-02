#!/usr/bin/env bash
# Installs a pinned gitleaks release on a Linux CI runner, checked against its published sha256.
# Usage: scripts/install-gitleaks.sh <install dir>   (the caller adds the dir to PATH)
set -euo pipefail

version=8.30.1
sha256=551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb
dir=${1:?usage: install-gitleaks.sh <install dir>}
archive="gitleaks_${version}_linux_x64.tar.gz"

mkdir -p "$dir"
curl -fsSL -o "$dir/$archive" "https://github.com/gitleaks/gitleaks/releases/download/v${version}/${archive}"
echo "$sha256  $dir/$archive" | sha256sum -c -
tar -xzf "$dir/$archive" -C "$dir" gitleaks
rm "$dir/$archive"
"$dir/gitleaks" version
