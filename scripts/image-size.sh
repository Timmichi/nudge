#!/usr/bin/env bash
# Fails if this change adds or changes an image over 200 KB (spec sections 5 and 9). The one exception is the app
# icon, which Apple requires at 1024 pixels: a PNG in the app's AppIcon.appiconset may be up to 1.5 MB.
# Usage: scripts/image-size.sh <base commit>   (compares <base>...HEAD)
set -euo pipefail

base=${1:?usage: image-size.sh <base commit>}
limit=$((200 * 1024))
icon_dir="apps/ios/Sources/Assets.xcassets/AppIcon.appiconset/"
icon_limit=$((1536 * 1024))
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
  # Directly inside the icon folder only, and only a PNG (the icon's format).
  if [[ $path == "$icon_dir"* && $path != "$icon_dir"*/* && $path == *.png ]]; then max=$icon_limit; fi
  if [ "$size" -gt "$max" ]; then
    echo "::error file=$path::$path is $((size / 1024)) KB; the limit for it is $((max / 1024)) KB."
    too_big=$((too_big + 1))
  fi
done < "$list"

if [ "$too_big" -gt 0 ]; then
  echo "$too_big image(s) over 200 KB. Keep masters in Drive and commit an app-size copy."
  exit 1
fi
echo "No image over 200 KB."
