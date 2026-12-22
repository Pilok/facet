#!/usr/bin/env bash
# Draws the real menu, without a camera, into dist/menu/*.png (light and dark).
# Usage: scripts/render-menu.sh [en|fr]
# It uses sample presets and its own home folder: the installed app and its presets are not touched.
set -euo pipefail
cd "$(dirname "$0")/.."
LANGUAGE="${1:-en}"
WORK="$PWD/.build/render-menu"
OUT="$PWD/dist/menu"
APP="$WORK/Render.app/Contents"
SUPPORT="$WORK/home/Library/Application Support/Facet"

rm -rf "$WORK/Sources" "$WORK/home" "$OUT"
mkdir -p "$WORK/Sources/FacetHardware" "$APP/MacOS" "$APP/Resources" "$SUPPORT" "$OUT"
cp Tools/RenderMenu/Package.swift "$WORK/"
cp -R Sources/FacetCore Sources/Facet "$WORK/Sources/"
rm "$WORK/Sources/Facet/FacetApp.swift"
cp Tools/RenderMenu/main.swift "$WORK/Sources/Facet/"
cp Tools/RenderMenu/Fakes.swift Sources/FacetHardware/Refocuser.swift "$WORK/Sources/FacetHardware/"
cp -R Sources/Facet/Resources/*.lproj "$APP/Resources/"
sed 's/io\.github\.pilok\.facet/io.github.pilok.facet.render/' Resources/Info.plist > "$APP/Info.plist"

swift build --package-path "$WORK" --product Facet
cp "$WORK/.build/debug/Facet" "$APP/MacOS/Facet"

for appearance in light dark; do
  cp Tools/RenderMenu/presets.json "$SUPPORT/"  # each run starts from the same presets
  CFFIXED_USER_HOME="$WORK/home" "$APP/MacOS/Facet" "$OUT" "$appearance" -AppleLanguages "($LANGUAGE)"
done
echo "Menu drawn in dist/menu/"
