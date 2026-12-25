#!/bin/sh
# Draws the pictures in docs/images again, after the app's look has changed. Needs img2webp (brew install webp).
set -e
cd "$(dirname "$0")"; T="${TMPDIR:-/tmp}/macropad-pictures-build"; O=docs/images; rm -rf "$T"; mkdir -p "$T" "$O"
# Everything in the app except the last lines of main.swift, which would start it.
awk '/^let args/{exit} {print}' Sources/main.swift > "$T/App.swift"
swiftc -Onone -module-name Pictures -module-cache-path "$T/cache" -swift-version 5 -target arm64-apple-macos15.0 Shared/Kit.swift $(ls Sources/*.swift | grep -v /main.swift) "$T/App.swift" Pictures/*.swift -o "$T/Pictures" 2>&1 | grep -E 'error' && exit 1
iconutil -c iconset Resources/AppIcon.icns -o "$T/icon.iconset"; cp "$T/icon.iconset/icon_128x128@2x.png" "$O/macropad-icon.png"
"$T/Pictures" stills "$O" "$T/icon.iconset/icon_512x512.png"
# Without loss: with it, faint traces of the last frame stay in the dark parts.
film() { "$T/Pictures" "$1" "$T/$1"; img2webp -loop 0 -lossless -q 60 -m 3 -d 40 "$T/$1"/*.png -o "$O/$2.webp" >/dev/null; }
film hero mac-trackpad-volume-brightness-gestures & film fine mac-trackpad-fine-volume-steps & film apps mac-trackpad-layout-per-app & wait
rm -rf "$T"; echo "Pictures are in $PWD/$O"
