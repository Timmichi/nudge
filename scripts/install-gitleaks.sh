#!/usr/bin/env bash
# Installs the pinned gitleaks release on a Linux CI runner.
# Usage: scripts/install-gitleaks.sh <install dir>   (the caller adds the dir to PATH)
set -euo pipefail

version=8.30.1
dir=${1:?usage: install-gitleaks.sh <install dir>}
"$(dirname "$0")/install-release.sh" gitleaks/gitleaks "v$version" "gitleaks_${version}_linux_x64.tar.gz" \
  551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb gitleaks "$dir"
"$dir/gitleaks" version
