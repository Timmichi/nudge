#!/usr/bin/env bash
# Tests scripts/image-size.sh in a throwaway git repo: the 200 KB rule, and its one exception for the app icon
# (spec section 9: PNGs directly in AppIcon.appiconset may be up to 1.5 MB). Usage: scripts/test-image-size.sh
set -uo pipefail
# This Mac's own git settings (signing, hooks, templates) must not affect the throwaway repos.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
script="$(cd "$(dirname "$0")" && pwd)/image-size.sh"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
icon="apps/ios/Sources/Assets.xcassets/AppIcon.appiconset"
failures=0

# The icon's Contents.json, naming the two files the app uses.
contents='{ "images" : [ { "filename" : "AppIcon-1024.png" }, { "filename" : "AppIcon-1024-tinted.png" } ] }'

# expect pass|fail <name> <path> <KB>: on top of a base commit, commits the icon's Contents.json and a file of that
# size at that path, then runs the check in that repo (in a subshell, so this script's folder never changes).
expect() {
  local want=$1 name=$2 path=$3 kb=$4 got
  rm -rf "$work/repo" && mkdir "$work/repo" || exit 1
  if (
    cd "$work/repo" &&
      git init -q && git -c user.name=t -c user.email=t@t commit -q --allow-empty -m base &&
      mkdir -p "$icon" "$(dirname "$path")" && printf '%s\n' "$contents" >"$icon/Contents.json" &&
      head -c $((kb * 1024)) /dev/zero >"$path" &&
      git add . && git -c user.name=t -c user.email=t@t commit -q -m change || { echo "SETUP FAILED"; exit 2; }
    "$script" HEAD~1
  ) >"$work/out" 2>&1; then got=pass; else got=fail; fi
  grep -q "SETUP FAILED" "$work/out" && { echo "Setup failed for: $name"; cat "$work/out"; exit 1; }
  if [ "$got" = "$want" ]; then echo "ok   $name"; else
    echo "FAIL $name (expected $want, got $got)"; sed 's/^/     /' "$work/out"; failures=$((failures + 1)); fi
}

expect pass "an image of 200 KB passes" "art/a.png" 200
expect fail "an image over 200 KB fails" "art/a.png" 201
expect pass "the app icon at 1.3 MB passes" "$icon/AppIcon-1024.png" 1300
expect fail "the app icon over 1.5 MB fails" "$icon/AppIcon-1024.png" 1537
expect pass "the tinted icon at 1.3 MB passes" "$icon/AppIcon-1024-tinted.png" 1300
expect fail "a big non-PNG in the icon folder fails" "$icon/AppIcon-1024.jpg" 300
expect fail "a big PNG in the icon folder that Contents.json doesn't name fails" "$icon/old-master.png" 300
expect fail "a big image in a folder inside the icon folder fails" "$icon/extra/a.png" 300
expect fail "a big image in another icon-named folder fails" "art/AppIcon.appiconset/a.png" 300

[ "$failures" -eq 0 ] && echo "All image-size checks passed." || { echo "$failures check(s) failed."; exit 1; }
