#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
BUILD_DIR="${BUILD_DIR:-$PWD/build}"
APP="$BUILD_DIR/IconSwitch.app"
mkdir -p "$BUILD_DIR/cache" "$APP/Contents/MacOS" "$APP/Contents/Resources"
if [ ! -f "$BUILD_DIR/AppIcon.icns" ] || [ Tools/MakeIcon.swift -nt "$BUILD_DIR/AppIcon.icns" ]; then
    swiftc -module-cache-path "$BUILD_DIR/cache" Tools/MakeIcon.swift -o "$BUILD_DIR/makeIcon"
    "$BUILD_DIR/makeIcon" "$BUILD_DIR/AppIcon.iconset"
    iconutil --convert icns --output "$BUILD_DIR/AppIcon.icns" "$BUILD_DIR/AppIcon.iconset"
fi
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp "$BUILD_DIR/AppIcon.icns" "$APP/Contents/Resources/"
swiftc -swift-version 5 -target "$(uname -m)-apple-macos13.0" -O -whole-module-optimization \
    -module-cache-path "$BUILD_DIR/cache" Sources/*.swift -o "$APP/Contents/MacOS/IconSwitch"
codesign --force --sign - --timestamp=none "$APP"
codesign --verify --strict --verbose "$APP"
echo "$APP"
