#!/usr/bin/env bash
# Builds a release "Roll Call.app" from the SwiftPM package, ad-hoc signed.
#
# Usage: scripts/package-app.sh [output-directory]
#   output-directory defaults to dist/ in the repo and must be inside the repo.
#
# Result:
#   Roll Call.app/Contents/Info.plist                                  (from Support/Info.plist)
#   Roll Call.app/Contents/PkgInfo
#   Roll Call.app/Contents/MacOS/NetworkMap                            (CFBundleExecutable)
#   Roll Call.app/Contents/Resources/AppIcon.icns
#   Roll Call.app/Contents/Resources/NetworkMap_NetworkMapCore.bundle  (the maker registry)
#   Roll Call.app/Contents/Resources/LICENSE and THIRD_PARTY.md
#
# Only the app is built in release. The development tool words-probe is left out: it is not part of
# the app and does not build in release.
#
# Signing is ad-hoc ("-"), with no entitlements and no hardened runtime: the result runs on this Mac
# only. Developer ID signing and notarization are done by scripts/release.sh.
#
# For day-to-day work use scripts/make-app.sh instead. It wraps the debug build, which has the
# --demo and --capture launch options.
#
# The script never launches the app, writes only inside the repo (.build/ and the output directory)
# and makes no network calls (the package has no dependencies to fetch).

set -euo pipefail

fail() {
    echo "package-app: $*" >&2
    exit 1
}

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd -P)"
[[ -f "$ROOT/Package.swift" ]] || fail "Package.swift not found in $ROOT"

for tool in swift codesign plutil strings; do
    command -v "$tool" >/dev/null || fail "$tool not found"
done

# Output directory: default dist/, otherwise the argument (relative to the current directory).
# It must resolve to a path inside the repo, so nothing outside the repo is ever written or removed.
OUT_ARG="${1:-$ROOT/dist}"
[[ $# -le 1 ]] || fail "usage: scripts/package-app.sh [output-directory]"
[[ "$OUT_ARG" == /* ]] || OUT_ARG="$(pwd -P)/$OUT_ARG"
case "/$OUT_ARG/" in
    */../*|*/./*) fail "output directory must not contain . or .. components: $OUT_ARG" ;;
esac
case "$OUT_ARG/" in
    "$ROOT"/?*) ;;
    *) fail "output directory must be inside the repo ($ROOT): $OUT_ARG" ;;
esac
mkdir -p "$OUT_ARG"
OUT="$(cd "$OUT_ARG" && pwd -P)"
case "$OUT/" in
    "$ROOT"/?*) ;;
    *) fail "output directory resolves outside the repo: $OUT" ;;
esac
case "$OUT/" in
    "$ROOT/Sources/"*|"$ROOT/Tests/"*|"$ROOT/Fixtures/"*|"$ROOT/Support/"*|"$ROOT/scripts/"*|"$ROOT/docs/"*|"$ROOT/.git/"*)
        fail "output directory must not be a source folder: $OUT" ;;
esac

APP_NAME="Roll Call"
EXECUTABLE="NetworkMap"
BUNDLE_ID="com.holyschmittstudios.NetworkMap"
RESOURCES="NetworkMap_NetworkMapCore.bundle"
APP="$OUT/$APP_NAME.app"
CONTENTS="$APP/Contents"

PLIST_SRC="$ROOT/Support/Info.plist"
ICON_SRC="$ROOT/Support/AppIcon.icns"
[[ -f "$PLIST_SRC" ]] || fail "missing Support/Info.plist"
[[ -f "$ICON_SRC" ]] || fail "missing Support/AppIcon.icns"
plutil -lint "$PLIST_SRC" >/dev/null || fail "Support/Info.plist is not a valid plist"

# 1. Build the app in release.
cd "$ROOT"
echo "package-app: swift build -c release --product $EXECUTABLE"
swift build -c release --product "$EXECUTABLE"
BIN="$(swift build -c release --show-bin-path)"
[[ -x "$BIN/$EXECUTABLE" ]] || fail "built executable not found: $BIN/$EXECUTABLE"
[[ -d "$BIN/$RESOURCES" ]] || fail "built resource bundle not found: $BIN/$RESOURCES"

# The binary must not carry paths from the Mac that built it.
if strings -a "$BIN/$EXECUTABLE" | grep -q "/Users/"; then
    fail "the built executable contains a path from this Mac's home folder"
fi

# 2. Lay out the bundle. Only the previous app in the output directory is replaced.
if [[ -e "$APP" ]]; then
    [[ "$APP" == "$OUT/$APP_NAME.app" && -d "$APP" ]] || fail "unexpected item at $APP"
    rm -rf "$APP"
fi
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"
cp "$PLIST_SRC" "$CONTENTS/Info.plist"
printf 'APPL????' > "$CONTENTS/PkgInfo"
cp "$BIN/$EXECUTABLE" "$CONTENTS/MacOS/$EXECUTABLE"
chmod 755 "$CONTENTS/MacOS/$EXECUTABLE"
cp "$ICON_SRC" "$CONTENTS/Resources/AppIcon.icns"
cp -R "$BIN/$RESOURCES" "$CONTENTS/Resources/$RESOURCES"
cp "$ROOT/LICENSE" "$CONTENTS/Resources/LICENSE"
cp "$ROOT/THIRD_PARTY.md" "$CONTENTS/Resources/THIRD_PARTY.md"

# 3. Sign ad-hoc.
codesign --force --sign - --timestamp=none "$APP"

# 4. Verify the result.
required=(
    "$CONTENTS/Info.plist"
    "$CONTENTS/PkgInfo"
    "$CONTENTS/MacOS/$EXECUTABLE"
    "$CONTENTS/Resources/AppIcon.icns"
    "$CONTENTS/Resources/LICENSE"
    "$CONTENTS/Resources/THIRD_PARTY.md"
)
for path in "${required[@]}"; do
    [[ -f "$path" ]] || fail "missing ${path#"$OUT/"}"
done
[[ -x "$CONTENTS/MacOS/$EXECUTABLE" ]] || fail "not executable: Contents/MacOS/$EXECUTABLE"
for table in makers.tsv maker-names.tsv; do
    [[ -n "$(find "$CONTENTS/Resources/$RESOURCES" -name "$table" -print)" ]] || fail "missing $table"
done
plutil -lint "$CONTENTS/Info.plist" || fail "Info.plist failed plutil -lint"
[[ "$(plutil -extract CFBundleIdentifier raw -o - "$CONTENTS/Info.plist")" == "$BUNDLE_ID" ]] \
    || fail "CFBundleIdentifier is wrong"
[[ "$(plutil -extract CFBundleExecutable raw -o - "$CONTENTS/Info.plist")" == "$EXECUTABLE" ]] \
    || fail "CFBundleExecutable is wrong"
[[ "$(plutil -extract CFBundleName raw -o - "$CONTENTS/Info.plist")" == "$APP_NAME" ]] \
    || fail "CFBundleName is wrong"
[[ "$(plutil -extract CFBundleIconFile raw -o - "$CONTENTS/Info.plist")" == "AppIcon" ]] \
    || fail "CFBundleIconFile is wrong"
[[ -n "$(plutil -extract NSLocalNetworkUsageDescription raw -o - "$CONTENTS/Info.plist")" ]] \
    || fail "NSLocalNetworkUsageDescription is missing"
codesign --verify --deep --strict --verbose=2 "$APP" || fail "app signature does not verify"

echo
echo "package-app: built ${APP#"$ROOT/"}"
(cd "$OUT" && find "$APP_NAME.app" -print | LC_ALL=C sort)
echo
echo "package-app: ad-hoc signed for this Mac only. Not notarized. Not launched."
