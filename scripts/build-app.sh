#!/usr/bin/env bash
# Builds Facet.app from the Swift package and signs it.
#   scripts/build-app.sh            dist/Facet.app, for this Mac.
#                                   Signed with SIGN_IDENTITY from Local.env (git-ignored), ad hoc ("-") by default.
#   scripts/build-app.sh --release  dist/release/Facet.app, for Apple silicon and Intel.
#                                   Signed with a "Developer ID Application" certificate and a timestamp. Used by release.sh.
set -euo pipefail
cd "$(dirname "$0")/.."

if [ -f Local.env ]; then
  # shellcheck disable=SC1091
  source Local.env
fi

if [ "${1:-}" = "--release" ]; then
  APP=dist/release/Facet.app
  IDENTITY="${RELEASE_IDENTITY:-Developer ID Application}"
  TIMESTAMP=--timestamp
  BINARIES=()
  for ARCH in arm64 x86_64; do
    BUILD=(swift build -c release --product Facet --triple "$ARCH-apple-macosx14.0" --scratch-path ".build/release-$ARCH")
    "${BUILD[@]}"
    BINARIES+=("$("${BUILD[@]}" --show-bin-path)/Facet")
  done
else
  APP=dist/Facet.app
  IDENTITY="${SIGN_IDENTITY:--}"
  TIMESTAMP=--timestamp=none
  swift build -c release --product Facet
  BINARIES=("$(swift build -c release --show-bin-path)/Facet")
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create "${BINARIES[@]}" -output "$APP/Contents/MacOS/Facet"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/Facet.icns "$APP/Contents/Resources/"
cp -R Sources/Facet/Resources/*.lproj "$APP/Contents/Resources/"

codesign --force --options runtime "$TIMESTAMP" \
  --entitlements Resources/Facet.entitlements \
  --sign "$IDENTITY" "$APP"

echo "Built $APP ($(lipo -archs "$APP/Contents/MacOS/Facet"), signed with ${IDENTITY%% (*})"
