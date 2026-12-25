#!/bin/sh
# Builds Macropad.app next to this script. Needs only the Command Line Tools.
set -e
cd "$(dirname "$0")"
NAME=Macropad; ICON=macropad; APP="$NAME.app"; T="${TMPDIR:-/tmp}/macrotoy-build-$NAME"; N="$T/$APP"
rm -rf "$T"; mkdir -p "$N/Contents/MacOS" "$N/Contents/Resources"
if [ ! -f Resources/AppIcon.icns ]; then
  swiftc -module-cache-path "$T/cache" -target arm64-apple-macos15.0 Shared/icon.swift -o "$T/icon"; "$T/icon" "$ICON" "$T/AppIcon.iconset"; iconutil -c icns "$T/AppIcon.iconset" -o Resources/AppIcon.icns
fi
swiftc -O -wmo -Xlinker -dead_strip -module-cache-path "$T/cache" -swift-version 5 -target arm64-apple-macos15.0 Shared/Kit.swift Sources/*.swift -o "$N/Contents/MacOS/$NAME" 2>&1 | grep -E 'error' && exit 1
# The names in it are only for debugging. NAMES=1 ./build.sh keeps them, for reading a crash report.
[ -n "$NAMES" ] || strip -rSTx "$N/Contents/MacOS/$NAME" 2>/dev/null
cp Resources/Info.plist "$N/Contents/Info.plist"; cp Resources/AppIcon.icns "$N/Contents/Resources/"; [ -f Resources/Licences.txt ] && cp Resources/Licences.txt "$N/Contents/Resources/"
# SIGN_ID="your certificate" ./build.sh signs with that one, so macOS keeps the key-pressing permission from build to build.
codesign --force --options runtime --entitlements Resources/entitlements.plist --sign "${SIGN_ID:--}" "$N" 2>/dev/null; [ -x "$N/Contents/MacOS/$NAME" ]
# Swapped in whole, so a copy that is open keeps running on its own files until it is quit.
rm -rf "$APP"; mv "$N" "$APP"; rm -rf "$T"; echo "Built $PWD/$APP"
