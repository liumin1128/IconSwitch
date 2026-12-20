import AppKit

func expect(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
    guard try condition() else { throw Failure("FAIL " + message) }
    print("PASS " + message)
}

@main
struct Tests {
    static func main() {
        do { try run() } catch { print("FAIL", error); exit(1) }
    }
    static func run() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1]).standardizedFileURL
        let fm = FileManager.default
        let url = root.appendingPathComponent("Example.app")
        let icon = root.appendingPathComponent("test.icns")
        let png = root.appendingPathComponent("test.png")
        let data = try Artwork.read(icon)
        try expect(NSImage(data:data)?.size.width == 1024, "ICNS import")
        let pngData = try Artwork.read(png)
        try expect(NSImage(data:pngData)?.size.width == 1024, "PNG import")
        try expect((try? Artwork.read(url)) == nil, "invalid artwork rejected")
        try expect((try? Target(URL(fileURLWithPath: "/System/Applications/Calculator.app"))) == nil, "protected app rejected")
        let folder = root.appendingPathComponent("records")
        var library = IconLibrary(directory: folder)
        let app = try Target(url)
        try expect(try FinderIcon.read(url) == nil, "clean start")
        try library.apply(app, artwork: data)
        try expect(try FinderIcon.read(url) != nil, "custom icon on disk")
        library = IconLibrary(directory: folder)
        try expect(library.items.count == 1 && library.status(library.items[0]) == .active, "persisted after reopen")
        try library.apply(app, artwork: pngData)
        try expect(library.items.count == 1 && library.items[0].original == nil, "second change keeps original")
        try library.restore(library.items[0])
        try expect(try FinderIcon.read(url) == nil && library.items.isEmpty, "restore default")
        let other = NSImage(size: NSSize(width: 512, height: 512), flipped: false) { rect in
            NSColor.orange.setFill()
            rect.fill()
            return true
        }
        try expect(NSWorkspace.shared.setIcon(other, forFile: url.path, options: []), "manual preexisting icon")
        let prior = try FinderIcon.read(url)
        try library.apply(app, artwork: data)
        try expect(library.items[0].original == prior, "exact backup of existing custom icon")
        try library.restore(library.items[0])
        let restored = try Artwork.load(FinderIcon.read(url)!)
        let pixel = NSBitmapImageRep(data:restored.tiffRepresentation!)!
        let color = pixel.colorAt(x: pixel.pixelsWide/2, y: pixel.pixelsHigh/2)!.usingColorSpace(.sRGB)!
        try expect(color.redComponent > 0.9 && color.blueComponent < 0.2, "restore existing custom artwork")
        try FinderIcon.set(nil, on: app)
        try library.apply(app, artwork: data)
        let record = library.items[0]
        try FinderIcon.set(nil, on: app)
        try expect(library.status(record) == .outsideChange, "external removal detected")
        try library.apply(app, artwork: data, automatic: true)
        try expect(try FinderIcon.read(url) == nil, "no automatic overwrite of user edits")
        var detected = false
        let monitor = UpdateMonitor(settle: 0.2) {
            if library.status(record) == .newVersion {
                detected = true
                do { try library.apply(library.target(record), artwork: record.artwork, automatic: true) }
                catch { print(error) }
            }
        }
        monitor.watch([record])
        try fm.moveItem(at: url, to: root.appendingPathComponent("Previous.app"))
        try fm.copyItem(at: root.appendingPathComponent("New.app"), to: url)
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline && !detected { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
        withExtendedLifetime(monitor) {}
        try expect(detected && library.status(library.items[0]) == .active, "atomic update caught by live filesystem monitor and icon reapplied")
        let plist = url.appendingPathComponent("Contents/Info.plist")
        let originalPlist = try Data(contentsOf: plist)
        var metadata = try PropertyListSerialization.propertyList(from: originalPlist, format: nil) as! [String: Any]
        metadata["CFBundleVersion"] = "2"
        try PropertyListSerialization.data(fromPropertyList: metadata, format: .xml, options: 0).write(to: plist)
        try expect(library.status(library.items[0]) == .active, "retained custom icon after in-place update")
        try FinderIcon.set(nil, on: Target(url))
        try expect(library.status(library.items[0]) == .outsideChange, "manual reset respected after in-place update")
        try originalPlist.write(to: plist)
        try library.restore(library.items[0])
        try library.apply(Target(url), artwork: data)
        let last = library.items[0]
        try fm.moveItem(at: url, to: root.appendingPathComponent("Newer.app"))
        try fm.copyItem(at: root.appendingPathComponent("Different.app"), to: url)
        try expect(library.status(last) == .different, "identity mismatch detected")
        try expect((try? library.restore(last)) == nil, "mismatched restore refused")
        try fm.moveItem(at: url, to: root.appendingPathComponent("Unrelated.app"))
        try expect(library.status(last) == .missing, "missing application detected")
        try library.forget(last)
        try expect(IconLibrary(directory: folder).items.isEmpty, "forget removes only record")
    }
}
