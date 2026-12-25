#!/bin/sh
# Packs Macropad.app into dist/Macropad.dmg, the file people download. APP=some/Macropad.app ./dmg.sh packs another copy.
set -e
cd "$(dirname "$0")"; APP="${APP:-Macropad.app}"; codesign --verify --strict "$APP"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; mkdir -p "$T/Macropad" dist; ditto "$APP" "$T/Macropad/Macropad.app"; ln -s /Applications "$T/Macropad/Applications"
hdiutil create -volname Macropad -srcfolder "$T/Macropad" -fs HFS+ -format UDZO -imagekey zlib-level=9 -ov -quiet dist/Macropad.dmg
hdiutil verify -quiet dist/Macropad.dmg; echo "Made $PWD/dist/Macropad.dmg, $(du -h dist/Macropad.dmg | cut -f1 | tr -d ' ')"
