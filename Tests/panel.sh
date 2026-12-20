#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
BUILD_DIR="${BUILD_DIR:-$PWD/build}"
TEST="$BUILD_DIR/Panel"
mkdir -p "$TEST"
cp "$BUILD_DIR/AppIcon.icns" "$TEST/AppIcon.icns"
if [ ! -d "$TEST/Sample.app" ]; then
    mkdir -p "$TEST/Sample.app/Contents/MacOS"
    echo 'int main(void) {return 0;}' > "$TEST/test.c"
    clang "$TEST/test.c" -o "$TEST/Sample.app/Contents/MacOS/Test"
    cat > "$TEST/Sample.app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Test</string>
<key>CFBundleName</key><string>Sample</string>
<key>CFBundleIdentifier</key><string>com.iconswitch.paneltest</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
</dict></plist>
PLIST
    codesign --force --sign - "$TEST/Sample.app"
fi
swiftc -swift-version 5 -target "$(uname -m)-apple-macos13.0" -module-cache-path "$BUILD_DIR/cache" Sources/{IconEngine,PanelView,SwitchModel,UpdateMonitor}.swift Tests/PanelTests.swift -o "$TEST/PanelCheck"
"$TEST/PanelCheck" "$TEST"
