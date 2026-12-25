#!/usr/bin/env bash
# Draws the pictures of the README, docs/images/*.webp: the real menus on a desktop, with a photo in place of the video.
# hero-animated.webp is a film of the menu, at its true speed. hero.webp is its first image.
# Usage: PICTURE=<photo, 16:9> scripts/readme-images.sh
# The photo is not in the repository: its licence allows it in a composition, not on its own. See Credits in the README.
# Needs Google Chrome, cwebp and img2webp (brew install webp).
set -euo pipefail
cd "$(dirname "$0")/.."
: "${PICTURE:?PICTURE is the photo to show in the menu}"
[ -f "$PICTURE" ] || { echo "No photo at $PICTURE" >&2; exit 1; }
CHROME="${CHROME:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"
WORK="$PWD/.build/readme-images"

export PICTURE="$(cd "$(dirname "$PICTURE")" && pwd)/$(basename "$PICTURE")"
rm -rf "$WORK"; mkdir -p "$WORK/film" "$WORK/images" docs/images
FILM="$WORK/film" scripts/render-menu.sh en | grep filmed
SCALE=4 scripts/render-menu.sh en > /dev/null
cp -R Tools/ReadmeImages "$WORK/board"
cp -R dist/menu/en "$WORK/board/menus"
shot() {  # name, height, view
  "$CHROME" --headless=new --user-data-dir="$WORK/chrome-$1" --force-device-scale-factor=2 --default-background-color=00000000 --hide-scrollbars \
    --window-size="1280,$2" --screenshot="$WORK/$1.png" "file://$WORK/board/board.html$3" 2> /dev/null
}
draw() { shot "$1" "$2" "#$1"; cwebp -quiet -q 90 -alpha_q 100 -m 6 "$WORK/$1.png" -o "docs/images/$1.webp"; }
animate() {
  shot background 764 "?film#hero"
  swiftc -O Tools/ReadmeImages/film.swift -o "$WORK/film-tool"
  # shellcheck disable=SC2046
  (cd "$WORK" && ./film-tool background.png film images 1.5 > images.txt && img2webp -loop 0 -kmax 0 -lossy -q 90 -m 4 $(cat images.txt) -o film.webp > /dev/null)
  mv "$WORK/film.webp" docs/images/hero-animated.webp
}
draw hero 764 & A=$!
draw menus 850 & B=$!
draw details 330 & C=$!
animate & D=$!
wait $A; wait $B; wait $C; wait $D
ls -l docs/images/*.webp
