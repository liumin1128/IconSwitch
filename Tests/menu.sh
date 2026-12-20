#!/bin/bash
# Use the actual menu and panel from the product with an isolated record store.
set -euo pipefail
cd "$(dirname "$0")/.."
BUILD_DIR="${BUILD_DIR:-$PWD/build}"
TEST_DIR=$(mktemp -d "$BUILD_DIR/Menu.XXXXXXXX")
FILE="$TEST_DIR/MenuCheck.swift"
sed -e '/^@main/,$d' -e 's|let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)\[0\]|let root = URL(fileURLWithPath: CommandLine.arguments[1])|' -e 's/UserDefaults.standard/testDefaults/g' -e 's|model = SwitchModel(library: IconLibrary(directory: root.appendingPathComponent("IconSwitch/Records")))|let testDefaults = UserDefaults(suiteName: "test.switch." + UUID().uuidString)!; model = SwitchModel(library: IconLibrary(directory: root.appendingPathComponent("IconSwitch/Records")), defaults: testDefaults)|' Sources/Application.swift > "$FILE"
cat >> "$FILE" <<'SWIFT'
extension Application {
    func testSettings(_ previous: Bool) {
        let observed = NotificationCenter.default.addObserver(forName:NSMenu.didBeginTrackingNotification,object:nil, queue:.main) { note in
            guard let menu = note.object as? NSMenu else { return }
            let timer = Timer(timeInterval:0.25, repeats:false) { _ in
                print("Settings",menu.items.map { ($0.title,$0.state.rawValue) })
                guard let i = menu.items.firstIndex(where: { $0.title == "应用更新后自动重设" }),
                      menu.items.contains(where: { $0.title == "登录时启动" }),
                      menu.items[i].state == (previous ? .on : .off) else {
                    print("FAIL settings menu contents"); exit(8)
                }
                menu.cancelTracking()
                menu.performActionForItem(at:i)
            }
            RunLoop.main.add(timer, forMode:.common)
        }
        let point = CGPoint(x: self.panel.frame.width - 24, y: self.panel.frame.height - 26)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = NSEvent.mouseEvent(with:type,location:point,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,
                windowNumber:panel.windowNumber, context:nil,eventNumber:1,clickCount:1,pressure:1)!
            NSApp.postEvent(event,atStart:false)
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+1.1) {
            NotificationCenter.default.removeObserver(observed)
            guard self.model.automatic != previous else {print("FAIL settings action");exit(9)}
            if previous { self.testSettings(false) }
            else {print("PASS settings toggled off and on"); NSApp.terminate(nil)}
        }
    }
    func check() {
        print("Before click", panel.isVisible, panel.frame, status.button as Any, status.button?.subviews as Any)

        guard let button = status.button, let area = button.subviews.compactMap({ $0 as? StatusDropZone }).first, panel.isVisible, panel.frame.width == Ink.width else {
            print("FAIL no panel"); exit(1)
        }
        print("PASS status and initial window", panel.frame, button.bounds, area.bounds)
        guard let event = NSEvent.mouseEvent(with:.leftMouseDown,location:.zero,modifierFlags:[],timestamp:0,
            windowNumber:button.window!.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1) else { exit(2) }
        guard button.hitTest(CGPoint(x:button.frame.midX, y:button.frame.midY)) === area else {
            print("FAIL menu hit test"); exit(3)
        }
        area.mouseDown(with:event)
        guard !panel.isVisible else { print("FAIL hide"); exit(4) }
        print("PASS mouse click hides panel")
        DispatchQueue.main.asyncAfter(deadline: .now()+0.15) {
            area.mouseDown(with: event)
            guard self.panel.isVisible else { print("FAIL reopen"); exit(5) }
            print("PASS mouse click reopens panel")
            self.panel.cancelOperation(nil)
            guard !self.panel.isVisible else { print("FAIL Escape"); exit(6) }
            print("PASS Escape hides panel")
            self.present()
            let previousHeight = self.panel.frame.height
            self.model.show("临时提示",warning:true)
            DispatchQueue.main.asyncAfter(deadline: .now()+0.45) {
                print("Dimensions after update", self.panel.frame,self.host.frame,self.host.fittingSize, self.panel.isVisible, self.panel.occlusionState, self.status.button?.window?.frame as Any, self.panel.screen?.visibleFrame as Any, self.size)
                guard self.panel.frame.height > previousHeight else { print("FAIL resize"); exit(7) }
                print("PASS dynamic height")
                self.testSettings(true)
            }
        }
    }
}
@main
struct MenuCheck {
    static func main() {
        guard !NSScreen.screens.isEmpty else {
            print("SKIP menu test requires a WindowServer session")
            return
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = Application()
        app.delegate = delegate
        DispatchQueue.main.asyncAfter(deadline:.now()+1.2) { delegate.check() }
        withExtendedLifetime(delegate) { app.run() }
    }
}
SWIFT
swiftc -swift-version 5 -target "$(uname -m)-apple-macos13.0" -module-cache-path "$BUILD_DIR/cache" Sources/{IconEngine,PanelView,SwitchModel,UpdateMonitor}.swift "$FILE" -o "$TEST_DIR/MenuCheck"
"$TEST_DIR/MenuCheck" "$TEST_DIR"
