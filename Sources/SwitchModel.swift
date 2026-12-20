import AppKit
import Combine
import ServiceManagement
import UniformTypeIdentifiers

struct HistoryRow: Identifiable {
    let record: SavedIcon
    let preview: NSImage
    let status: IconStatus
    var id: UUID { record.id }
}
struct Notice {
    let text: String
    let warning: Bool
}

final class SwitchModel: ObservableObject {
    @Published var target: Target?
    @Published var targetIcon: NSImage?
    @Published var iconURL: URL?
    @Published var preview: NSImage?
    @Published var rows: [HistoryRow] = []
    @Published var notice: Notice?
    @Published var loading = false
    @Published var dropHighlight = false
    @Published var automatic: Bool
    @Published var login = false
    var isPresenting = false
    var requestFocus: (() -> Void)?
    private let defaults: UserDefaults
    private let library: IconLibrary
    private var art: Data?
    private var readToken = UUID()
    private var dismiss: DispatchWorkItem?
    private var failed: [UUID: String] = [:]
    private lazy var monitor = UpdateMonitor { [weak self] in self?.refresh() }

    init(library: IconLibrary, defaults: UserDefaults = .standard) {
        self.library = library
        self.defaults = defaults
        automatic = defaults.object(forKey: "automatic") as? Bool ?? true
        if library.readFailure { show("部分备份无法读取，请检查本地记录目录。", warning: true) }
    }

    var canApply: Bool { target?.writable == true && art != nil && !loading }

    func show(_ text: String, warning: Bool = false) {
        dismiss?.cancel()
        notice = Notice(text: text, warning: warning)
        if !warning {
            let hide = DispatchWorkItem { [weak self] in self?.notice = nil }
            dismiss = hide
            DispatchQueue.main.asyncAfter(deadline: .now()+5, execute: hide)
        }
    }

    func refresh() {
        if isPresenting { monitor.schedule(); return }
        var updated: [HistoryRow] = []
        for record in library.items {
            var item = record
            var status = library.status(record)
            if status == .active { item = library.items.first { $0.id == record.id } ?? record }
            if automatic && status == .newVersion && failed[record.id] == nil {
                do {
                    let app = try library.target(record)
                    try library.apply(app, artwork: record.artwork, automatic: true)
                    item = library.items.first { $0.id == record.id } ?? record
                    status = library.status(item)
                    if target?.url.path == item.path { updateTargetIcon() }
                } catch {
                    failed[item.id] = error.localizedDescription
                }
            }
            if status == .active { failed[item.id] = nil }
            if let text = failed[item.id], status == .newVersion { status = .error(text) }
            let thumb: NSImage
            if let cached = rows.first(where: { $0.id == item.id && $0.record.created == item.created }) {
                thumb = cached.preview
            } else {
                thumb = NSImage(data: item.artwork) ?? NSImage(size: NSSize(width: 32, height: 32))
            }
            updated.append(HistoryRow(record: item, preview: thumb, status: status))
        }
        rows = updated
        monitor.watch(automatic ? library.items : [])
    }

    func toggleAutomatic(_ enabled: Bool) {
        automatic = enabled
        defaults.set(enabled, forKey: "automatic")
        failed.removeAll()
        refresh()
    }

    func updateLogin() { login = SMAppService.mainApp.status == .enabled }
    func toggleLogin() {
        do {
            if login { try SMAppService.mainApp.unregister() }
            else if SMAppService.mainApp.status == .requiresApproval {
                SMAppService.openSystemSettingsLoginItems()
            } else { try SMAppService.mainApp.register() }
            updateLogin()
            if SMAppService.mainApp.status == .requiresApproval {
                show("请在系统设置的“登录项与扩展”中允许换个图标。", warning: true)
            }
        } catch { show("请先将应用移到“应用程序”文件夹，再设置登录时启动。", warning: true) }
    }

    func resetApp() { target = nil; targetIcon = nil; notice = nil }
    func resetArt() { readToken = UUID(); loading = false; art = nil; preview = nil; iconURL = nil; notice = nil }
    func reset() { resetApp(); resetArt() }

    func choose(app: Bool) {
        guard !isPresenting else { return }
        isPresenting = true
        defer { isPresenting = false; requestFocus?() }
        let panel = NSOpenPanel()
        panel.title = app ? "选择要换图标的应用" : "选择新图标"
        panel.prompt = "选择"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.treatsFilePackagesAsDirectories = false
        panel.allowedContentTypes = app ? [.applicationBundle] : [.png, .jpeg, .icns, .heic, .tiff, .ico, .webP, .gif]
        if app { panel.directoryURL = URL(fileURLWithPath: "/Applications") }
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK, let file = panel.url { accept([file]) }
    }

    func accept(_ urls: [URL]) {
        let apps = urls.filter { $0.pathExtension.lowercased() == "app" }
        let images = urls.filter { $0.pathExtension.lowercased() != "app" }
        guard (1...2).contains(urls.count), apps.count <= 1, images.count <= 1, urls.allSatisfy({ $0.isFileURL }) else {
            show("请一次拖入一个应用和一张图片。", warning: true)
            return
        }
        notice = nil
        if let input = apps.first {
            resetApp()
            do {
                let app = try Target(input)
                target = app
                updateTargetIcon()
                try app.checkWrite()
            } catch {
                if !images.isEmpty { resetArt() }
                show(error.localizedDescription, warning: true)
                return
            }
        }
        if let image = images.first {
            resetArt()
            loading = true
            let token = readToken
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let result = Result { try Artwork.read(image) }
                DispatchQueue.main.async { [weak self] in
                    guard let self, token == self.readToken else { return }
                    self.loading = false
                    do {
                        let bytes = try result.get()
                        self.preview = try Artwork.load(bytes)
                        self.art = bytes
                        self.iconURL = image
                    } catch { self.show(error.localizedDescription, warning: true) }
                }
            }
        }
    }

    private func updateTargetIcon() {
        guard let target else { return }
        if let data = try? FinderIcon.read(target.url), let image = NSImage(data: data) {
            targetIcon = image
        } else { targetIcon = NSWorkspace.shared.icon(forFile: target.url.path) }
    }

    @discardableResult
    func confirm(_ title: String, _ text: String, action: String, destructive: Bool = false) -> Bool {
        isPresenting = true
        defer { isPresenting = false; requestFocus?() }
        let alert = NSAlert()
        alert.alertStyle = destructive ? .warning : .informational
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: action)
        alert.addButton(withTitle: "取消")
        if destructive { alert.buttons[0].hasDestructiveAction = true }
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func finish(_ message: String) {
        reset()
        show(message)
    }

    func apply() {
        guard let selected = target, let art, canApply else { return }
        if !defaults.bool(forKey: "understandsIconChange") {
            guard confirm("为“\(selected.name)”设置自定义图标？",
                "会通过系统接口写入 Finder 图标，并在本机备份原图标设置。部分应用的严格签名校验可能因此失败。若遇到异常，可在记录中还原。\n\n系统可能会请求“App 管理”权限。之后替换时不再显示此提示。",
                action: "替换图标") else { return }
            defaults.set(true, forKey: "understandsIconChange")
        }
        do {
            try library.apply(selected, artwork: art)
            finish("已替换“\(selected.name)”的图标")
        } catch { show(error.localizedDescription, warning: true) }
        refresh()
    }

    func restore(_ row: HistoryRow) {
        let item = row.record
        let status = library.status(item)
        let conflict = status == .outsideChange || status == .interrupted
        if conflict && !confirm("还原“\(item.name)”的图标？", "图标可能已在其他地方更改。还原将覆盖当前图标并移除本地备份。", action: "还原", destructive: true) { return }
        do {
            try library.restore(item, allowConflict: conflict)
            if target?.url.path == item.path { resetApp() }
            show("已还原“\(item.name)”的图标")
        } catch { show(error.localizedDescription, warning: true) }
        refresh()
    }

    func reapply(_ row: HistoryRow) {
        do {
            let app = try library.target(row.record)
            let state = library.status(row.record)
            if state == .outsideChange || state == .interrupted {
                guard confirm("重新应用保存的图标？", "这会替换“\(app.name)”目前显示的图标。", action: "重新应用") else { return }
            }
            try library.apply(app, artwork: row.record.artwork)
            if target?.url.path == row.record.path { updateTargetIcon() }
            show("已重新应用“\(app.name)”的图标")
        } catch { show(error.localizedDescription, warning: true) }
        refresh()
    }

    func forget(_ row: HistoryRow) {
        guard confirm("移除“\(row.record.name)”的记录？", "只删除本机备份并停止自动重设。应用当前的图标会保留，之后无法通过这条记录还原。", action: "移除记录", destructive: true) else { return }
        do { try library.forget(row.record); show("已移除记录") }
        catch { show(error.localizedDescription, warning: true) }
        refresh()
    }

    func help() {
        isPresenting = true
        defer { isPresenting = false; requestFocus?() }
        let alert = NSAlert()
        alert.messageText = "换个图标  ·  1.4.2"
        alert.informativeText = """
        拖入一个可写的第三方应用和一张图片，或点选面板中的两个位置。非正方形图片会等比居中，空白处保持透明。

        还原会恢复首次替换前的自定义图标。若原来没有自定义图标，则恢复应用的默认图标。

        若 Dock 仍显示旧图标，请尝试退出并重新打开目标应用。某些应用会自行绘制 Dock 图标。工具无法更改其他应用的菜单栏图标。

        若写入失败，请检查“系统设置 → 隐私与安全性 → App 管理”。系统应用和仅管理员可写的应用暂不支持。
        """
        alert.addButton(withTitle: "知道了")
        alert.runModal()
    }
}
