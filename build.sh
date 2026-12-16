#!/bin/bash
# Builds "build/Open Earbuds.app". Pass --install to copy it to /Applications and launch it.
# UNIVERSAL=1 builds for Apple silicon and Intel. VERSION=1.2 sets the version shown in the app.
set -euo pipefail
cd "$(dirname "$0")"

APP="build/Open Earbuds.app"
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/AppIcon.iconset build/preview

swiftc -swift-version 5 -O Tools/icon/main.swift Sources/Glyphs.swift -o build/make-icon
build/make-icon build/AppIcon.iconset build/preview
iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"

if [[ "${UNIVERSAL:-}" == "1" ]]; then
	# One binary for Apple silicon and Intel Macs, for the release download.
	for arch in arm64 x86_64; do
		swiftc -swift-version 5 -O -target "$arch-apple-macos13.0" Sources/*.swift -o "build/OpenEarbuds-$arch"
	done
	lipo -create build/OpenEarbuds-arm64 build/OpenEarbuds-x86_64 -output "$APP/Contents/MacOS/OpenEarbuds"
else
	swiftc -swift-version 5 -O Sources/*.swift -o "$APP/Contents/MacOS/OpenEarbuds"
fi
cp Info.plist "$APP/Contents/Info.plist"
if [[ -n "${VERSION:-}" ]]; then
	/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
fi
codesign --force --sign - "$APP"
echo "Built $APP"

if [[ "${1:-}" == "--install" ]]; then
	# Give the old copy a moment to exit, or the launch below can fail.
	pkill -x OpenEarbuds 2>/dev/null && sleep 1 || true
	rm -rf "/Applications/Open Earbuds.app"
	cp -R "$APP" /Applications/
	open "/Applications/Open Earbuds.app"
	echo "Installed and launched /Applications/Open Earbuds.app"
fi
