import SwiftUI
import AppKit

@main
struct TestPanel {
    static func main() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        let test = root.appendingPathComponent("Sample.app")
        let image = root.appendingPathComponent("AppIcon.icns")
        let library = IconLibrary(directory: root.appendingPathComponent("TempRecords"))
        let defaults = UserDefaults(suiteName: "test.iconswitch."+UUID().uuidString)!
        defaults.set(true, forKey: "understandsIconChange")
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let glyph = MenuSymbol.make()
        guard glyph.isTemplate, glyph.size.width <= 22, glyph.size.height <= 22 else {
            throw Failure("Status item is too large or not a template image")
        }
        print("PASS menu template", glyph.size)
        let model = SwitchModel(library:library, defaults:defaults)
        let panel = NSPanel(contentRect:NSRect(x:0,y:0,width:Ink.width,height:Ink.initialHeight), styleMask: [.borderless], backing: .buffered, defer: false)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        let host = NSHostingView(rootView: PanelView(model:model))
        panel.contentView = host
        var sizes: [String: CGSize] = [:]
        func snap(_ name: String, dark: Bool = false) throws {
            panel.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
            let size = host.fittingSize
            sizes[name] = size
            print(name, size)
            panel.setContentSize(size)
            host.frame = NSRect(origin: .zero,size:size)
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            let bitmap = host.bitmapImageRepForCachingDisplay(in:host.bounds)!
            host.cacheDisplay(in:host.bounds,to:bitmap)
            try bitmap.representation(using:.png,properties:[:])!.write(to:root.appendingPathComponent(name+".png"))
        }
        try snap("Blank")
        try snap("Dark", dark:true)
        model.accept([test,image])
        let limit = Date().addingTimeInterval(4)
        while model.loading && Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
        try snap("Ready")
        guard model.canApply else { throw Failure(model.notice?.text ?? "No selection") }
        model.apply()
        try snap("Done")
        guard sizes["Blank"] == sizes["Dark"], sizes["Blank"] == sizes["Ready"],
              let done = sizes["Done"], let blank = sizes["Blank"], done.height > blank.height,
              blank.width == 280, Ink.cardSide == 112, blank.height < 280, done.width == blank.width else { throw Failure("Panel dimensions") }
        guard let row = model.rows.first else { throw Failure(model.notice?.text ?? "No record") }
        model.restore(row)
        guard model.rows.isEmpty, try FinderIcon.read(test) == nil else { throw Failure("Not restored") }
        model.accept([URL(fileURLWithPath: "/System/Applications/Calendar.app")])
        try snap("Warning", dark:true)
        print("PASS panel selection, apply, restore, protected app")
        defaults.removeObject(forKey:"understandsIconChange")
    }
}
