#!/usr/bin/env bash
# Builds the Roll Call release DMG: Developer ID signing, notarization and stapling.
#
# Usage: ROLLCALL_SIGN_IDENTITY="Developer ID Application: <name> (<team ID>)" scripts/release.sh
#
# 1. Builds "dist/Roll Call.app" with scripts/package-app.sh (ad-hoc signed).
# 2. Only when ROLLCALL_SIGN_IDENTITY is set (there is no default):
#    - re-signs the app with hardened runtime and a secure timestamp,
#    - makes dist/RollCall.dmg with hdiutil (the app, a link to /Applications and
#      "How to open Roll Call.txt") and signs it,
#    - submits it with xcrun notarytool using a keychain profile and waits,
#    - staples the ticket with xcrun stapler,
#    - prints the DMG path and its sha256.
#    Without ROLLCALL_SIGN_IDENTITY it stops after the ad-hoc build and says signing was skipped.
#
# The DMG is always named RollCall.dmg, with no version in its name. The download button in the
# README points at
#   https://github.com/holy-schmitt-dev/rollcall/releases/latest/download/RollCall.dmg
# and GitHub answers that address from the newest release, so the button never needs editing.
# Upload the DMG to each release under exactly that name.
#
# Options:
#   ROLLCALL_NOTARY_PROFILE  the keychain profile to notarize with. Default: rollcall-notary.
#   ROLLCALL_NOTARIZE=no     stop after signing the DMG, to check it on this Mac. A DMG made this
#                            way is not notarized, macOS will refuse to open it once downloaded,
#                            and it must not be published.
#
# Credentials: the signing identity lives in the login keychain and the notary credentials in a
# keychain profile, which the maintainer creates once on their own Mac with
# `xcrun notarytool store-credentials`. This script never reads, stores, prints or asks for a
# password, and never turns on shell tracing. It uploads nothing except the notarization
# submission to Apple, and never creates a tag or a GitHub release, and never pushes.

set -euo pipefail

fail() {
    echo "release: $*" >&2
    exit 1
}

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd -P)"
[[ -f "$ROOT/Package.swift" ]] || fail "Package.swift not found in $ROOT"
[[ $# -eq 0 ]] || fail "usage: ROLLCALL_SIGN_IDENTITY=\"Developer ID Application: ...\" scripts/release.sh"

APP_NAME="Roll Call"
NOTARY_PROFILE="${ROLLCALL_NOTARY_PROFILE:-rollcall-notary}"
NOTARIZE="${ROLLCALL_NOTARIZE:-yes}"
OUT="$ROOT/dist"
APP="$OUT/$APP_NAME.app"
CONTENTS="$APP/Contents"
DMG="$OUT/RollCall.dmg"
STAGE="$OUT/dmg-stage"
HOW_TO="$SCRIPT_DIR/dmg-resources/How to open Roll Call.txt"

[[ "$NOTARIZE" == "yes" || "$NOTARIZE" == "no" ]] || fail "ROLLCALL_NOTARIZE must be yes or no"
[[ "$NOTARY_PROFILE" =~ ^[A-Za-z0-9._-]+$ ]] || fail "ROLLCALL_NOTARY_PROFILE has unexpected characters"

# 1. Ad-hoc build.
"$SCRIPT_DIR/package-app.sh" "$OUT"
[[ -d "$APP" ]] || fail "package-app.sh did not produce $APP"

IDENTITY="${ROLLCALL_SIGN_IDENTITY:-}"
if [[ -z "$IDENTITY" ]]; then
    echo
    echo "release: signing skipped (ROLLCALL_SIGN_IDENTITY is not set)."
    echo "release: dist/$APP_NAME.app is ad-hoc signed only. No DMG was made and nothing was notarized."
    exit 0
fi
[[ "$IDENTITY" == "Developer ID Application:"* ]] \
    || fail "ROLLCALL_SIGN_IDENTITY must name a \"Developer ID Application: ...\" identity"

for tool in codesign ditto hdiutil xcrun shasum plutil; do
    command -v "$tool" >/dev/null || fail "$tool not found"
done
[[ -f "$HOW_TO" ]] || fail "missing scripts/dmg-resources/How to open Roll Call.txt"

VERSION="$(plutil -extract CFBundleShortVersionString raw -o - "$CONTENTS/Info.plist")"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "unexpected app version: $VERSION"

# 2. Developer ID signing, hardened runtime and secure timestamp. Roll Call needs no entitlements.
echo "release: signing with the Developer ID identity from ROLLCALL_SIGN_IDENTITY"
codesign --force --sign "$IDENTITY" --options runtime --timestamp "$APP"
codesign --verify --deep --strict --verbose=2 "$APP" || fail "app signature does not verify"

# 3. DMG with the app, a link to /Applications and the opening steps. Only our own staging folder
#    and DMG are replaced.
if [[ -e "$STAGE" ]]; then
    [[ -d "$STAGE" ]] || fail "unexpected item at $STAGE"
    rm -rf "$STAGE"
fi
if [[ -e "$DMG" ]]; then
    [[ -f "$DMG" ]] || fail "unexpected item at $DMG"
    rm -f "$DMG"
fi
mkdir -p "$STAGE"
ditto "$APP" "$STAGE/$APP_NAME.app"
ln -s /Applications "$STAGE/Applications"
cp "$HOW_TO" "$STAGE/How to open Roll Call.txt"
hdiutil create -volname "$APP_NAME" -srcfolder "$STAGE" -format UDZO -fs HFS+ "$DMG"
rm -rf "$STAGE"
codesign --force --sign "$IDENTITY" --timestamp "$DMG"
codesign --verify --strict "$DMG" || fail "DMG signature does not verify"

SHA256="$(shasum -a 256 "$DMG" | cut -d ' ' -f 1)"

if [[ "$NOTARIZE" == "no" ]]; then
    echo
    echo "release: ${DMG#"$ROOT/"} (Roll Call $VERSION)"
    echo "release: sha256 $SHA256"
    echo "release: NOT NOTARIZED (ROLLCALL_NOTARIZE=no). For checking on this Mac only. Do not publish it."
    exit 0
fi

# 4. Notarize with the stored keychain profile, then staple.
echo "release: submitting to Apple notarization with keychain profile $NOTARY_PROFILE"
xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$DMG"
xcrun stapler validate "$DMG" || fail "stapled ticket does not validate"

# 5. Result. Stapling changed the file, so the checksum is taken again.
SHA256="$(shasum -a 256 "$DMG" | cut -d ' ' -f 1)"
echo
echo "release: ${DMG#"$ROOT/"} (Roll Call $VERSION)"
echo "release: sha256 $SHA256"
echo "release: not uploaded, not tagged. To publish it as the newest release:"
echo "  gh release create v$VERSION dist/RollCall.dmg --title \"Roll Call $VERSION\" --generate-notes"
