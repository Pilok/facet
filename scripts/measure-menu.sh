#!/usr/bin/env bash
# Opens the real menu for about 20 seconds, with a fake camera, and checks its window while the parts move.
# Usage: scripts/measure-menu.sh [SDK version]. The measures go to dist/menu/window.csv.
# macOS sizes the window differently for an app linked with an old SDK, as SwiftPM does here, or with a
# recent one: `measure-menu.sh 27.3` checks the second case.
# It is an app of its own, with its own presets: the installed app is not touched. Leave the mouse alone while it runs.
set -euo pipefail
cd "$(dirname "$0")/.."
WORK="$PWD/.build/measure-menu"
OUT="$PWD/dist/menu/window.csv"
APP="$WORK/FacetMeasure.app"
RUN="$WORK/run"

rm -rf "$WORK/Sources" "$RUN" "$APP"
mkdir -p "$WORK/Sources/FacetHardware" "$APP/Contents/MacOS" "$APP/Contents/Resources" "$RUN/Library/Application Support/Facet" "$(dirname "$OUT")"
cp Tools/RenderMenu/Package.swift "$WORK/"
cp -R Sources/FacetCore Sources/Facet "$WORK/Sources/"
cp Tools/MeasureMenu/Bench.swift "$WORK/Sources/Facet/"
cp Tools/RenderMenu/Fakes.swift Sources/FacetHardware/Refocuser.swift "$WORK/Sources/FacetHardware/"

# The bench holds the layout, and marks the lines it follows. Each change must find its place.
edit() {
  grep -qF "$2" "$WORK/Sources/Facet/$1" || { echo "Not found in $1: $2" >&2; exit 1; }
  FROM="$2" TO="$3" perl -0pi -e 's/\Q$ENV{FROM}\E/$ENV{TO}/' "$WORK/Sources/Facet/$1"
}
edit FacetApp.swift 'layout = MenuLayout()' 'layout = Bench.layout'
edit FacetApp.swift 'AppModel()' 'AppModel(preferences: Bench.preferences)'
edit MenuView.swift 'canCapture: canCapture).frame(height: 50)' 'canCapture: canCapture).frame(height: 50).background(Marker("header"))'
edit MenuView.swift 'canCapture: canCapture).frame(height: 52)' 'canCapture: canCapture).frame(height: 52).background(Marker("presets"))'
edit MenuView.swift '.background(WindowVisibility' '.background(Marker("panel")).background(WindowVisibility'
edit Controls.swift '.focusable(enabled)' '.evenIfInactive().focusable(enabled)'

cp -R Sources/Facet/Resources/*.lproj "$APP/Contents/Resources/"
sed 's/io\.github\.pilok\.facet/io.github.pilok.facet.measure/' Resources/Info.plist > "$APP/Contents/Info.plist"
cp Tools/RenderMenu/presets.json "$RUN/Library/Application Support/Facet/"
swift build --package-path "$WORK" --product Facet
cp "$WORK/.build/debug/Facet" "$APP/Contents/MacOS/Facet"
if [ -n "${1:-}" ]; then vtool -set-build-version macos 14.0 "$1" -replace -output "$APP/Contents/MacOS/Facet" "$APP/Contents/MacOS/Facet" 2>/dev/null; fi
codesign --force --sign - "$APP" 2>/dev/null

rm -f "$WORK/log.txt" "$WORK/errors.txt"
open -n -W --env "CFFIXED_USER_HOME=$RUN" --env "MEASURES=$OUT" --stdout "$WORK/log.txt" --stderr "$WORK/errors.txt" "$APP"
cat "$WORK/log.txt"
if grep -q "^FAIL" "$WORK/log.txt" || ! grep -q "Command-Q quits" "$WORK/log.txt"; then echo "The menu failed, see above." >&2; exit 1; fi
echo "Measures in dist/menu/window.csv"
