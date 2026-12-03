#!/usr/bin/env bash
# Fails if this change adds or changes an image over 200 KB (spec sections 5 and 9). The one exception is the app
# icon, which Apple requires at 1024 pixels: a PNG that the app's AppIcon.appiconset/Contents.json names may be up to
# 1.5 MB. Any other file, in that folder or elsewhere, keeps the 200 KB limit.
# Usage: scripts/image-size.sh <base commit>   (compares <base>...HEAD)
set -euo pipefail

base=${1:?usage: image-size.sh <base commit>}
limit=$((200 * 1024))
icon_dir="apps/ios/Sources/Assets.xcassets/AppIcon.appiconset/"
icon_limit=$((1536 * 1024))
# The icon files the asset catalog uses, as paths, one per line (none if the folder doesn't exist).
icon_files=$(git show "HEAD:${icon_dir}Contents.json" 2>/dev/null |
  grep -oE '"filename"[[:space:]]*:[[:space:]]*"[^"/]+"' | sed -E 's/.*"([^"]+)"$/\1/; s|^|'"$icon_dir"'|') || true
too_big=0

# Listed first, so a git failure stops the check instead of looking like "no images".
# -z keeps unusual names (café.png) unquoted; T catches a file whose type changed (a link becoming an image).
list=$(mktemp)
trap 'rm -f "$list"' EXIT
git diff --diff-filter=ACMRT --name-only -z "$base...HEAD" > "$list"

while IFS= read -r -d '' path; do
  shopt -s nocasematch
  [[ $path =~ \.(png|jpe?g|gif|webp|heic|heif|tiff?|bmp|svg|pdf)$ ]] || continue
  shopt -u nocasematch
  size=$(git cat-file -s "HEAD:$path")
  max=$limit
  # Only a PNG (the icon's format, any case) that the icon's Contents.json names.
  shopt -s nocasematch
  if [[ $path == *.png ]] && grep -qxF -- "$path" <<<"$icon_files"; then max=$icon_limit; fi
  shopt -u nocasematch
  if [ "$size" -gt "$max" ]; then
    echo "::error file=$path::$path is $((size / 1024)) KB; the limit for it is $((max / 1024)) KB."
    too_big=$((too_big + 1))
  fi
done < "$list"

if [ "$too_big" -gt 0 ]; then
  echo "$too_big image(s) over their size limit. Keep masters in Drive and commit an app-size copy."
  exit 1
fi
echo "No image over its size limit (200 KB; the app icon 1.5 MB)."
