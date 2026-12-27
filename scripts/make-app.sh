#!/bin/bash
# Builds the package and wraps the executable into a signed "build/Roll Call.app",
# so macOS treats it as an app (its own Local Network permission, its own name).
set -euo pipefail
cd "$(dirname "$0")/.."

swift build
BIN="$(swift build --show-bin-path)"
APP="build/Roll Call.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/NetworkMap" "$APP/Contents/MacOS/NetworkMap"
cp Support/Info.plist "$APP/Contents/Info.plist"
cp Support/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
for bundle in "$BIN"/*.bundle; do
  [ -e "$bundle" ] && cp -R "$bundle" "$APP/Contents/Resources/"
done

pick() { security find-identity -v -p codesigning | sed -n "s/.*\"\($1[^\"]*\)\".*/\1/p" | head -1; }
IDENTITY="$(pick 'Apple Development')"
[ -n "$IDENTITY" ] || IDENTITY="$(pick 'Developer ID Application')"
if [ -n "$IDENTITY" ]; then KIND="${IDENTITY%%:*}"; else IDENTITY="-"; KIND="ad hoc"; fi

codesign --force --sign "$IDENTITY" "$APP" >/dev/null
echo "Built $APP (signed: $KIND)"
