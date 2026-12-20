import AppKit
import SwiftUI
import Combine

final class ToolPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { orderOut(nil) }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { orderOut(nil) }
        else if event.modifierFlags.contains(.command) && event.charactersIgnoringModifiers == "q" {
            NSApp.terminate(nil)
        } else { super.keyDown(with: event) }
    }
}

private final class StatusDropZone: NSView {
    var open: (([URL]) -> Void)?
    var toggle: (() -> Void)?
    var menuAction: (() -> Void)?
    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { menuAction?() } else { toggle?() }
    }
    override func rightMouseDown(with event: NSEvent) { menuAction?() }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        (superview as? NSStatusBarButton)?.highlight(true)
        return .copy
    }
    override func draggingExited(_ sender: NSDraggingInfo?) { (superview as? NSStatusBarButton)?.highlight(false) }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        (superview as? NSStatusBarButton)?.highlight(false)
        guard let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self],
             options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty else { return false }
        open?(urls)
        return true
    }
}

final class Application: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var status: NSStatusItem!
    private var panel: ToolPanel!
    private var model: SwitchModel!
    private var host: NSHostingView<PanelView>!
    private var wake: NSObjectProtocol?
    private var changes: AnyCancellable?
    private var statusMove: NSObjectProtocol?
    private var receivedURLs: [URL] = []
    private var size: CGFloat = Ink.initialHeight
    private var closing = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        model = SwitchModel(library: IconLibrary(directory: root.appendingPathComponent("IconSwitch/Records")))
        setupMenu()
        setupPanel()
        model.requestFocus = { [weak self] in
            guard let self, self.panel.isVisible else { return }
            self.panel.makeKeyAndOrderFront(nil)
        }
        model.refresh()
        wake = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.model.refresh()
        }
        // Expose the panel on first launch, even when the notch or a menu bar utility hides the extra.
        if !UserDefaults.standard.bool(forKey: "panelShown") || !receivedURLs.isEmpty {
            UserDefaults.standard.set(true, forKey: "panelShown")
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.present()
                if !self.receivedURLs.isEmpty { self.model.accept(self.receivedURLs); self.receivedURLs = [] }
            }
        }
    }

    private func setupMenu() {
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.autosaveName = "IconSwitch"
        guard let button = status.button else { return }
        button.image = MenuSymbol.make()
        button.toolTip = "换个图标 · 可拖入应用或图片"
        button.setAccessibilityLabel("换个图标")
        button.target = self
        button.action = #selector(togglePanel)
        let drop = StatusDropZone(frame: button.bounds)
        drop.autoresizingMask = [.width, .height]
        drop.registerForDraggedTypes([.fileURL])
        drop.toggle = { [weak self] in self?.togglePanel() }
        drop.menuAction = { [weak self] in self?.showMenu() }
        drop.open = { [weak self] urls in self?.present(); self?.model.accept(urls) }
        button.addSubview(drop)
    }

    private func setupPanel() {
        panel = ToolPanel(contentRect: NSRect(x: 0, y: 0, width: Ink.width, height: size),
                          styleMask: [.borderless], backing: .buffered, defer: false)
        panel.title = "换个图标"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = false
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.delegate = self
        host = NSHostingView(rootView: PanelView(model: model))
        host.sizingOptions = [.intrinsicContentSize]
        panel.contentView = host
        changes = model.objectWillChange.debounce(for: .milliseconds(20), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.resizeToContents() }
        if let window = status.button?.window {
            statusMove = NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: window, queue: .main) { [weak self] _ in
                if self?.panel.isVisible == true { self?.position() }
            }
        }
    }

    private func resizeToContents() {
        guard panel.isVisible else { return }
        let height = ceil(host.fittingSize.height)
        if height > 100 && height != size {
            size = height
            position()
        }
    }

    private func position() {
        guard let screen = status.button?.window?.screen ?? NSScreen.main else { return }
        let frame = screen.visibleFrame
        let buttonFrame = status.button.flatMap { $0.window?.convertToScreen($0.convert($0.bounds, to: nil)) }
        let anchor = buttonFrame.flatMap { screen.frame.intersects($0) && $0.maxY >= screen.frame.maxY - 8 ? $0 : nil }
        let center = anchor?.midX ?? frame.midX
        let x = max(frame.minX+8, min(frame.maxX-Ink.width-8, center-Ink.width/2))
        let y = min(anchor?.minY ?? frame.maxY, frame.maxY) - size - 6
        panel.setFrame(NSRect(x: floor(x), y: max(frame.minY+5, y), width: Ink.width, height: size), display: true)
        panel.invalidateShadow()
    }

    @objc private func togglePanel() {
        if panel.isVisible || closing { panel.orderOut(nil) } else { present() }
    }
    @objc private func present() {
        guard panel != nil, !model.isPresenting else { return }
        model.refresh()
        model.updateLogin()
        let h = host.fittingSize.height
        if h > 100 { size = ceil(h) }
        position()
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self, self.panel.isVisible else { return }
            self.resizeToContents()
            self.position()
        }
    }
    private func showMenu() {
        panel.orderOut(nil)
        let menu = NSMenu()
        let open = menu.addItem(withTitle: "换个图标", action: #selector(present), keyEquivalent: "")
        open.target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出换个图标", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        status.menu = menu
        status.button?.performClick(nil)
        status.menu = nil
    }
    func windowDidResignKey(_ notification: Notification) {
        guard !model.isPresenting && panel.isVisible else { return }
        closing = true
        panel.orderOut(nil)
        DispatchQueue.main.async { [weak self] in self?.closing = false }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        present()
        return true
    }
    func application(_ application: NSApplication, open urls: [URL]) {
        if model == nil { receivedURLs = urls }
        else { present(); model.accept(urls) }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

@main
struct IconSwitchApp {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let application = Application()
        app.delegate = application
        withExtendedLifetime(application) { app.run() }
    }
}
