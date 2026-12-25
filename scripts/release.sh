#!/usr/bin/env bash
# Makes the disk image people download: dist/release/Facet-<version>.dmg, signed and notarized by Apple.
#   scripts/release.sh          full release. Needs a clean working tree and the notary profile below.
#   scripts/release.sh --draft  same image without Apple's notarization, to check it on this Mac.
#                               macOS refuses it on any other Mac.
#
# Once per Mac: a "Developer ID Application" certificate in the keychain, and
#   xcrun notarytool store-credentials facet --apple-id <Apple ID> --team-id <team>
# which asks for an app-specific password (account.apple.com) and keeps it in the keychain.
# NOTARY_PROFILE in Local.env replaces the name "facet".
set -euo pipefail
cd "$(dirname "$0")/.."

fail() { echo "release: $*" >&2; exit 1; }

DRAFT=
case "${1:-}" in
  --draft) DRAFT=1 ;;
  "") ;;
  *) fail "unknown option $1" ;;
esac
if [ -f Local.env ]; then
  # shellcheck disable=SC1091
  source Local.env
fi
PROFILE="${NOTARY_PROFILE:-facet}"
VERSION="$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)"
APP=dist/release/Facet.app
DMG="dist/release/Facet-$VERSION${DRAFT:+-draft}.dmg"
WORK="$(mktemp -d)"
trap 'hdiutil detach -quiet "$WORK/mount" 2>/dev/null || true; rm -rf "$WORK"' EXIT

if [ -z "$DRAFT" ]; then
  [ -z "$(git status --porcelain)" ] || fail "commit or put aside the changes first"
  xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null 2>&1 ||
    fail "no usable notary profile \"$PROFILE\", see the top of this script"
fi

# notarytool can end without an error on a refused file: the status decides.
notarize() {
  local answer status id
  echo "Sending $(basename "$1") to Apple, usually a few minutes..."
  answer="$(xcrun notarytool submit "$1" --keychain-profile "$PROFILE" --wait --output-format json)" || true
  status="$(plutil -extract status raw - <<<"$answer" 2>/dev/null || true)"
  id="$(plutil -extract id raw - <<<"$answer" 2>/dev/null || true)"
  if [ "$status" != Accepted ]; then
    [ -z "$id" ] || xcrun notarytool log "$id" --keychain-profile "$PROFILE" >&2 || true
    fail "Apple did not accept $(basename "$1") (${status:-no answer})"
  fi
}

swift test
scripts/build-app.sh --release

BINARY="$APP/Contents/MacOS/Facet"
[ "$(lipo -archs "$BINARY" | tr ' ' '\n' | sort | xargs)" = "arm64 x86_64" ] || fail "the app must run on Apple silicon and Intel"
# Linked with a recent SDK, the menu draws three times fewer images during its movements.
[ "$(vtool -show-build "$BINARY" | awk '$1 == "sdk" { print $2 }' | sort -u)" = 14.0 ] || fail "the app must keep SDK 14.0"

if [ -z "$DRAFT" ]; then
  # The app carries its own ticket, so it opens offline once copied out of the image.
  ditto -c -k --keepParent "$APP" "$WORK/Facet.zip"
  notarize "$WORK/Facet.zip"
  xcrun stapler staple -q "$APP"
fi

mkdir "$WORK/image" "$WORK/mount"
cp -R "$APP" "$WORK/image/"
ln -s /Applications "$WORK/image/Applications"
rm -f "$DMG"
hdiutil create -quiet -volname Facet -srcfolder "$WORK/image" -fs APFS -format UDZO "$DMG"
codesign --timestamp --sign "${RELEASE_IDENTITY:-Developer ID Application}" "$DMG"
if [ -z "$DRAFT" ]; then
  notarize "$DMG"
  xcrun stapler staple -q "$DMG"
fi

# What people get, read back from the image.
codesign --verify --strict "$DMG"
hdiutil attach -quiet -readonly -nobrowse -mountpoint "$WORK/mount" "$DMG"
codesign --verify --deep --strict "$WORK/mount/Facet.app"
[ "$(readlink "$WORK/mount/Applications")" = /Applications ] || fail "no shortcut to Applications in the image"
if [ -z "$DRAFT" ]; then
  spctl --assess --type execute "$WORK/mount/Facet.app" || fail "macOS refuses the app"
  spctl --assess --type open --context context:primary-signature "$DMG" || fail "macOS refuses the image"
fi

echo "Made $DMG ($(du -h "$DMG" | cut -f1 | xargs))${DRAFT:+, a draft: not notarized}"
shasum -a 256 "$DMG"
