#!/bin/bash
# Builds "build/Open Earbuds.app". Pass --install to copy it to /Applications and launch it.
set -euo pipefail
cd "$(dirname "$0")"

APP="build/Open Earbuds.app"
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/AppIcon.iconset build/preview

swiftc -swift-version 5 -O Tools/icon/main.swift Sources/Glyphs.swift -o build/make-icon
build/make-icon build/AppIcon.iconset build/preview
iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"

swiftc -swift-version 5 -O Sources/*.swift -o "$APP/Contents/MacOS/OpenEarbuds"
cp Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"
echo "Built $APP"

if [[ "${1:-}" == "--install" ]]; then
	pkill -x OpenEarbuds 2>/dev/null || true
	rm -rf "/Applications/Open Earbuds.app"
	cp -R "$APP" /Applications/
	open "/Applications/Open Earbuds.app"
	echo "Installed and launched /Applications/Open Earbuds.app"
fi
