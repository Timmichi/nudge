#!/usr/bin/env bash
# Generates the app's API client from apps/api/openapi.json into apps/ios/Generated (committed).
# Nothing in the app is hand-written against the API (spec 001). CI regenerates and fails on any difference.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
# --force-resolved-versions: the generator's packages are exactly those in tools/openapi-generator/Package.resolved.
swift run --force-resolved-versions --package-path "$root/tools/openapi-generator" swift-openapi-generator generate \
  --config "$root/apps/ios/openapi-generator-config.yaml" \
  --output-directory "$root/apps/ios/Generated" \
  "$root/apps/api/openapi.json"
