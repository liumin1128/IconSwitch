#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
BUILD_DIR="${BUILD_DIR:-$PWD/build}"
TEST="$BUILD_DIR/Panel"
if [ ! -d "$TEST/Sample.app" ]; then ./Tests/panel.sh; fi
swiftc -swift-version 5 -target "$(uname -m)-apple-macos14.4" -module-cache-path "$BUILD_DIR/cache" Sources/{IconEngine,PanelView,SwitchModel,UpdateMonitor}.swift Tests/LivePanelTests.swift -o "$TEST/LivePanel"
"$TEST/LivePanel" "$TEST"
