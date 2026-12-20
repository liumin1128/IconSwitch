#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
BUILD_DIR="${BUILD_DIR:-$PWD/build}"
mkdir -p "$BUILD_DIR"
TEST_DIR=$(mktemp -d "$BUILD_DIR/Fixture.XXXXXXXX")
printf '%s\n' 'int main(void) {return 0;}' > "$TEST_DIR/test.c"
for name in Example New Different; do
  DEST="$TEST_DIR/$name.app"
  mkdir -p "$DEST/Contents/MacOS"
  clang "$TEST_DIR/test.c" -o "$DEST/Contents/MacOS/Fixture"
  identifier="com.iconswitch.fixture"
  if [ "$name" = Different ]; then identifier="com.iconswitch.other"; fi
  cat > "$DEST/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Fixture</string>
<key>CFBundleName</key><string>Fixture</string>
<key>CFBundleIdentifier</key><string>$identifier</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
</dict></plist>
PLIST
  codesign --force --sign - "$DEST"
done
cp "$BUILD_DIR/AppIcon.icns" "$TEST_DIR/test.icns"
cp "$BUILD_DIR/AppIcon.iconset/icon_256x256.png" "$TEST_DIR/test.png"
swiftc -swift-version 5 -target "$(uname -m)-apple-macos13.0" -module-cache-path "$BUILD_DIR/cache" Sources/IconEngine.swift Sources/UpdateMonitor.swift Tests/CoreTests.swift -o "$BUILD_DIR/test"
"$BUILD_DIR/test" "$TEST_DIR"
