#!/usr/bin/env bash
# Installs the pinned oasdiff release on a Linux CI runner.
# Usage: scripts/install-oasdiff.sh <install dir>   (the caller adds the dir to PATH)
set -euo pipefail

version=1.41.0
dir=${1:?usage: install-oasdiff.sh <install dir>}
"$(dirname "$0")/install-release.sh" oasdiff/oasdiff "v$version" "oasdiff_${version}_linux_amd64.tar.gz" \
  96365453163118e6503eb71742643d9ee67f91aedbaadd1a1ce9c6213e3b71c7 oasdiff "$dir"
"$dir/oasdiff" --version
