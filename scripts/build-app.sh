#!/usr/bin/env bash
# Builds dist/Facet.app from the Swift package and signs it.
# Signing identity: SIGN_IDENTITY from Local.env (git-ignored), ad-hoc ("-") by default.
set -euo pipefail
cd "$(dirname "$0")/.."

if [ -f Local.env ]; then
  # shellcheck disable=SC1091
  source Local.env
fi
SIGN_IDENTITY="${SIGN_IDENTITY:--}"

swift build -c release --product Facet
BIN="$(swift build -c release --show-bin-path)/Facet"

APP=dist/Facet.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Facet"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/Facet.icns "$APP/Contents/Resources/"
cp -R Sources/Facet/Resources/*.lproj "$APP/Contents/Resources/"

codesign --force --options runtime --timestamp=none \
  --entitlements Resources/Facet.entitlements \
  --sign "$SIGN_IDENTITY" "$APP"

echo "Built $APP (signed with ${SIGN_IDENTITY%% (*})"
