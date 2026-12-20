import SwiftUI
import AppKit
import ScreenCaptureKit

private final class PreviewPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

@main
struct Live {
    // Blurry labels can pass an offscreen cacheDisplay test. Check sharp edges
    // within the two text regions of the composited application window.
    static func checkLabels(_ bitmap: NSBitmapImageRep) throws {
        for center in [Int(Ink.inset + Ink.cardSide / 2), bitmap.pixelsWide - Int(Ink.inset + Ink.cardSide / 2)] {
            var edges = 0
            let labelY = Int(Ink.headerHeight + Ink.cardSide / 2 + 26)
            for y in (labelY-11)..<(labelY+11) {
                var last: CGFloat?
                for x in (center-45)..<(center+45) {
                    guard let c = bitmap.colorAt(x:x, y:y)?.usingColorSpace(.sRGB) else { continue }
                    let l = 0.21*c.redComponent + 0.72*c.greenComponent + 0.07*c.blueComponent
                    if let last, abs(last-l) > 0.21 { edges += 1 }
                    last = l
                }
            }
            guard edges > 35 else { throw Failure("Missing or blurred card label at x=\(center)") }
        }
    }

    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            do { try await check() } catch { print(error); exit(1) }
            NSApp.terminate(nil)
        }
        app.run()
    }

    @MainActor static func check() async throws {
        let root = URL(fileURLWithPath:CommandLine.arguments[1])
        let library = IconLibrary(directory:root.appendingPathComponent("LiveTestRecords"))
        let model = SwitchModel(library:library,defaults:UserDefaults(suiteName:"test.icon."+UUID().uuidString)!)
        let panel = PreviewPanel(contentRect: NSRect(x:0,y:0,width: Ink.width,height: 300),styleMask:.borderless,backing:.buffered,defer:false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hidesOnDeactivate = false
        panel.title = "IconSwitch UI Test"
        let host = NSHostingView(rootView:PanelView(model:model))
        host.sizingOptions = [.intrinsicContentSize]
        panel.contentView = host
        panel.level = .floating
        let frame = NSScreen.main!.visibleFrame
        func snap(_ name:String, dark:Bool) async throws {
            panel.appearance = NSAppearance(named:dark ? .darkAqua:.aqua)
            try await Task.sleep(nanoseconds:80_000_000)
            let size = host.fittingSize
            panel.setFrame(NSRect(x:frame.maxX-size.width-35,y:frame.maxY-size.height-20,width:size.width,height:size.height),display:true)
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
            try await Task.sleep(nanoseconds:500_000_000)
            let shareable = try await SCShareableContent.currentProcess
            guard let win = shareable.windows.first(where:{Int($0.windowID)==panel.windowNumber}) else {throw Failure("Panel unavailable")}
            let filter=SCContentFilter(desktopIndependentWindow:win)
            let config=SCStreamConfiguration()
            config.showsCursor=false
            config.ignoreShadowsSingleWindow=true
            config.width=Int(size.width)
            config.height=Int(size.height)
            let cg = try await SCScreenshotManager.captureImage(contentFilter:filter,configuration:config)
            let target = root.appendingPathComponent("Live"+name+".png")
            let bitmap = NSBitmapImageRep(cgImage: cg)
            try bitmap.representation(using:.png,properties:[:])!.write(to:target)
            guard bitmap.pixelsWide == 280 else { throw Failure("Unexpected panel width") }
            try checkLabels(bitmap)
            print("PASS",name,size,"sharp labels")
        }
        try await snap("Dark",dark:true)
        try await snap("Light",dark:false)
        model.accept([root.appendingPathComponent("Sample.app"),root.appendingPathComponent("AppIcon.icns")])
        let limit = Date().addingTimeInterval(4)
        while model.loading && Date() < limit { try await Task.sleep(nanoseconds:50_000_000) }
        guard model.canApply else { throw Failure("Selection failed") }
        try await snap("Ready",dark:true)
        let record = SavedIcon(id: UUID(), name: "An Extremely Long App Name for Layout Tests",
            path: root.appendingPathComponent("Sample.app").path, identifier:"com.iconswitch.paneltest",
            team:nil, revision:"1", created:Date(), original:nil, artwork:Data(),
            appliedDigest:nil, pending:false)
        model.rows = [HistoryRow(record:record, preview:model.preview!, status:.active)]
        model.reset()
        try await snap("History",dark:true)
        panel.orderOut(nil)
    }
}
