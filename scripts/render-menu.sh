#!/usr/bin/env bash
# Draws the real menu, without a camera, into dist/menu/<language>/*.png (light and dark), and checks its states.
# Usage: scripts/render-menu.sh [en|fr|all] [part of a state's name]
# It uses sample presets and its own home folders: the installed app and its presets are not touched.
set -euo pipefail
cd "$(dirname "$0")/.."
LANGUAGES="${1:-all}"
[ "$LANGUAGES" != all ] || LANGUAGES="en fr"
[ -z "${2:-}" ] || export ONLY="$2"
SHARES=3
WORK="$PWD/.build/render-menu"
OUT="$PWD/dist/menu"
APP="$WORK/Render.app/Contents"

rm -rf "$WORK/Sources" "$WORK/runs" "$OUT"
mkdir -p "$WORK/Sources/FacetHardware" "$WORK/runs" "$APP/MacOS" "$APP/Resources"
cp Tools/RenderMenu/Package.swift "$WORK/"
cp -R Sources/FacetCore Sources/Facet "$WORK/Sources/"
rm "$WORK/Sources/Facet/FacetApp.swift"
# Two things only the render may set: Composer's alert without Composer, and a shorter screen.
sed -i '' 's/@Published private(set) var status =/@Published var status =/' "$WORK/Sources/Facet/AppModel.swift"
sed -i '' 's/static let screenMargin/nonisolated(unsafe) static var screenMargin/' "$WORK/Sources/Facet/MenuWindow.swift"
cp Tools/RenderMenu/main.swift "$WORK/Sources/Facet/"
cp Tools/RenderMenu/Fakes.swift Sources/FacetHardware/Refocuser.swift "$WORK/Sources/FacetHardware/"
cp -R Sources/Facet/Resources/*.lproj "$APP/Resources/"
sed 's/io\.github\.pilok\.facet/io.github.pilok.facet.render/' Resources/Info.plist > "$APP/Info.plist"

swift build --package-path "$WORK" --product Facet
cp "$WORK/.build/debug/Facet" "$APP/MacOS/Facet"

draw() {
  local run="$WORK/runs/$1-$2-$3"
  mkdir -p "$run/Library/Application Support/Facet" "$OUT/$1"
  cp Tools/RenderMenu/presets.json "$run/Library/Application Support/Facet/"
  CFFIXED_USER_HOME="$run" "$APP/MacOS/Facet" "$OUT/$1" "$2" "$3/$SHARES" -AppleLanguages "($1)" > "$run.log" 2>&1
}
JOBS=()
for language in $LANGUAGES; do
  for appearance in dark light; do
    for ((share = 0; share < SHARES; share++)); do
      draw "$language" "$appearance" "$share" & JOBS+=($!)
    done
  done
done
STATUS=0
for job in "${JOBS[@]}"; do wait "$job" || STATUS=1; done
cat "$WORK"/runs/*.log
[ $STATUS = 0 ] || { echo "A state failed, see above." >&2; exit 1; }
echo "Menu drawn in dist/menu/"
