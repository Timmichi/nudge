#!/usr/bin/env bash
# Fails if this change adds or changes an image over 200 KB (spec sections 5 and 9).
# Usage: scripts/image-size.sh <base commit>   (compares <base>...HEAD)
set -euo pipefail

base=${1:?usage: image-size.sh <base commit>}
limit=$((200 * 1024))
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
  if [ "$size" -gt "$limit" ]; then
    echo "::error file=$path::$path is $((size / 1024)) KB; images in git must be 200 KB or less."
    too_big=$((too_big + 1))
  fi
done < "$list"

if [ "$too_big" -gt 0 ]; then
  echo "$too_big image(s) over 200 KB. Keep masters in Drive and commit an app-size copy."
  exit 1
fi
echo "No image over 200 KB."
