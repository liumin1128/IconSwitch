import SwiftUI

enum MenuSymbol {
    static func make() -> NSImage {
        let image = NSImage(size: NSSize(width: 20, height: 18), flipped: true) { _ in
            guard let c = NSGraphicsContext.current?.cgContext else { return false }
            c.saveGState()
            defer { c.restoreGState() }
            c.setStrokeColor(NSColor.black.cgColor)
            c.setFillColor(NSColor.black.cgColor)
            c.setLineWidth(1.7)
            c.setLineCap(.round)
            c.setLineJoin(.round)
            c.translateBy(x: 10, y: 9)
            for _ in 0..<2 {
                c.move(to: CGPoint(x: -8, y: 0.55))
                c.addLine(to: CGPoint(x: -8, y: -1))
                c.addCurve(to: CGPoint(x: -3, y: -5.65), control1: CGPoint(x: -8, y: -4.5), control2: CGPoint(x: -6.5, y: -5.65))
                c.addLine(to: CGPoint(x: 5, y: -5.65))
                c.move(to: CGPoint(x: 2.75, y: -7.85))
                c.addLine(to: CGPoint(x: 5, y: -5.65))
                c.addLine(to: CGPoint(x: 2.75, y: -3.45))
                c.strokePath()
                c.rotate(by: .pi)
            }

            // Echo the app icon's four-point star in the space between the two arrows.
            let radius: CGFloat = 3.25
            c.setLineWidth(0.7)
            c.move(to: CGPoint(x: 0, y: -radius))
            for i in 0..<4 {
                c.addCurve(to: CGPoint(x: radius, y: 0),
                           control1: CGPoint(x: 0.65, y: -1), control2: CGPoint(x: 1, y: -0.65))
                if i != 3 { c.rotate(by: .pi / 2) }
            }
            c.closePath()
            c.drawPath(using: .fillStroke)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "换个图标"
        return image
    }
}

enum Ink {
    static let width: CGFloat = 280
    static let gutter: CGFloat = 28
    static let inset: CGFloat = 14
    static let cardSide = (width - gutter) / 2 - inset
    static let radius: CGFloat = 22
    static let headerHeight: CGFloat = 52
    static let initialHeight: CGFloat = headerHeight + cardSide + 12 + 34 + inset
}

// Only the panel backdrop samples the window behind it.
private struct PanelBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        view.wantsLayer = true
        view.layer?.cornerCurve = .continuous
        view.layer?.cornerRadius = Ink.radius
        view.layer?.masksToBounds = true
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

private extension View {
    func cardSurface(hovered: Bool, scheme: ColorScheme) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        // Flat highlight that follows the panel's tone without adding another blur.
        return self
            .background(Color.white.opacity(scheme == .dark ? 0.045 : 0.14), in: shape)
            .overlay {
                if hovered {
                    shape.strokeBorder(Color.accentColor.opacity(0.55), lineWidth: 1)
                        .allowsHitTesting(false)
                }
            }
    }

    @ViewBuilder func primaryAction(ready: Bool, reduce: Bool) -> some View {
        if #available(macOS 26.0, *), !reduce {
            if ready {
                self.buttonStyle(.glassProminent).buttonBorderShape(.capsule)
            } else {
                self.buttonStyle(.bordered).buttonBorderShape(.capsule)
            }
        } else {
            self.buttonStyle(.borderedProminent)
        }
    }
}

struct PanelView: View {
    @ObservedObject var model: SwitchModel
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    private var highlight: Bool { model.dropHighlight }

    var body: some View {
        VStack(spacing: 0) {
            header
            choices
            Button(action: model.apply) {
                Label("替换图标", systemImage: "arrow.left.arrow.right")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 22)
                    .contentShape(Rectangle())
            }
            .controlSize(.large)
            .primaryAction(ready: model.canApply, reduce: reduceTransparency)
            .keyboardShortcut(.return, modifiers: [])
            .disabled(!model.canApply)
            .padding(.top, 12)
            if let message = model.notice {
                HStack(alignment: .top, spacing: 7) {
                    Image(systemName: message.warning ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(message.warning ? Color.orange : Color.green)
                    Text(message.text).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    Spacer(minLength: 0)
                    Button { model.notice = nil } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)) }
                        .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("关闭提示")
                }.font(.system(size: 12)).padding(.top, 12)
            }
            if !model.rows.isEmpty {
                history.padding(.top, Ink.inset)
            }
        }
        .padding(.bottom, model.rows.isEmpty ? Ink.inset : 0)
        .padding(.horizontal, Ink.inset)
        .frame(width: Ink.width)
        .fixedSize(horizontal: true, vertical: true)
        .background {
            if reduceTransparency {
                Color(nsColor: .windowBackgroundColor)
            } else {
                PanelBackdrop()
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Ink.radius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Ink.radius, style: .continuous)
                .strokeBorder(highlight ? Color.accentColor : Color.primary.opacity(0.13), lineWidth: highlight ? 2.5 : 0.5)
                .allowsHitTesting(false)
        }
        .onDrop(of: [.fileURL], isTargeted: $model.dropHighlight) { providers in
            guard !providers.isEmpty else { return false }
            let group = DispatchGroup()
            var files: [URL] = []
            for provider in providers.prefix(3) {
                group.enter()
                provider.loadDataRepresentation(forTypeIdentifier: "public.file-url") { data, _ in
                    let url = data.flatMap { URL(dataRepresentation: $0, relativeTo: nil) }
                    DispatchQueue.main.async {
                        if let url { files.append(url) }
                        group.leave()
                    }
                }
            }
            group.notify(queue: .main) { model.accept(files) }
            return true
        }
    }

    private var choices: some View {
        HStack(spacing: 0) {
            SelectCard(isApp: true, title: model.target?.name, image: model.targetIcon, busy: false,
                       choose: { model.choose(app: true) }, clear: model.resetApp)
            Image(systemName: "arrow.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: Ink.gutter)
                .accessibilityHidden(true)
            SelectCard(isApp: false, title: model.iconURL?.lastPathComponent, image: model.preview,
                       busy: model.loading, choose: { model.choose(app: false) }, clear: model.resetArt)
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            if let icon = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"), let image = NSImage(contentsOf: icon) {
                Image(nsImage: image).resizable().frame(width: 32, height: 32).padding(.leading, -3)
            } else {
                Image(nsImage: MenuSymbol.make()).foregroundStyle(.tint).frame(width: 32, height: 32)
            }
            Text("换个图标").font(.system(size: 16, weight: .semibold))
            Spacer()
            if model.target != nil || model.iconURL != nil {
                Button("清空", action: model.reset).buttonStyle(.plain)
                    .foregroundStyle(.secondary).font(.system(size: 12))
                    .padding(.trailing, 4)
            }
            Menu {
                Toggle("登录时启动", isOn: Binding(get: { model.login }, set: { enabled in
                    if enabled != model.login { model.toggleLogin() }
                }))
                Toggle("应用更新后自动重设", isOn: Binding(get: { model.automatic }, set: model.toggleAutomatic))
                    .help("仅在应用更新后丢失图标时重设。手动设置的其他图标会保留。")
                Divider()
                Button("使用说明") { model.help() }
                Divider()
                Button("退出换个图标") { NSApp.terminate(nil) }.keyboardShortcut("q")
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 19, weight: .regular))
                    .foregroundStyle(.primary).frame(width: 28, height: 28)
                    .contentShape(Circle())
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).tint(.primary).fixedSize().accessibilityLabel("设置与更多选项").help("设置与更多选项")
        }
        .frame(height: Ink.headerHeight)
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: 0) {
            Divider()
            HStack(spacing: 6) {
                Text("替换记录").font(.system(size: 12, weight: .medium))
                Text("\(model.rows.count)").font(.system(size: 11, weight: .medium, design: .rounded))
                    .padding(.horizontal, 5).padding(.vertical, 1).background(.primary.opacity(0.06), in: Capsule())
                Spacer()
            }.foregroundStyle(.secondary).padding(.top, 12).padding(.bottom, 5)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(model.rows) { row in
                        historyRow(row)
                    }
                }
            }
            .frame(height: CGFloat(min(4,model.rows.count)) * 49)
            .padding(.bottom, 10)
        }
    }

    private func historyRow(_ row: HistoryRow) -> some View {
        HStack(spacing: 7) {
            Image(nsImage: row.preview).resizable().scaledToFit().frame(width: 33, height: 33)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.record.name).font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
                if let note = row.status.note {
                    Text(note).font(.system(size: 10)).foregroundStyle(.orange).lineLimit(1).help(note)
                }
            }.help(row.record.path)
            Spacer(minLength: 3)
            Button("还原") { model.restore(row) }.controlSize(.small).fixedSize()
                .disabled(row.status == .missing || row.status == .different)
            Menu {
                Button("更换图标…") { model.reset(); model.accept([row.record.url]); model.choose(app: false) }
                    .disabled(row.status == .missing || row.status == .different)
                Button("重新应用") { model.reapply(row) }.disabled(row.status == .missing || row.status == .different)
                Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([row.record.url]) }
                    .disabled(row.status == .missing)
                Divider()
                Button("移除记录…", role: .destructive) { model.forget(row) }
            } label: {
                Image(systemName: "ellipsis").foregroundStyle(.secondary).frame(width: 20, height: 24)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).tint(.primary).fixedSize().accessibilityLabel("管理" + row.record.name)
        }.frame(height: 49)
    }
}


private struct SelectCard: View {
    let isApp: Bool
    let title: String?
    let image: NSImage?
    let busy: Bool
    let choose: () -> Void
    let clear: () -> Void
    @StateObject private var hover = HoverState()
    private var hovered: Bool { hover.value }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    private var prompt: String { isApp ? "选择应用" : "选择图标" }
    private var hint: String {
        if let title { return title + " · 点击更换" }
        return isApp ? "选择或拖入 .app 文件" : "选择或拖入 PNG、JPG、ICNS 等图片"
    }

    var body: some View {
        Button(action: choose) {
            VStack(spacing: 0) {
                Group {
                    if busy { ProgressView().controlSize(.small) }
                    else if let image {
                        Image(nsImage: image).resizable().scaledToFit()
                            .shadow(color: .black.opacity(0.10), radius: 2, y: 1)
                    } else { badge }
                }
                .frame(width: 46, height: 46)
                .padding(.bottom, 6)
                Text(busy ? "正在读取…" : (title ?? prompt))
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1).truncationMode(.middle)
            }
            .padding(.horizontal, 8)
            .frame(width: Ink.cardSide, height: Ink.cardSide)
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .cardSurface(hovered: hovered, scheme: scheme)
        .onHover { hover.value = $0 }
        .help(hint)
        .accessibilityLabel(prompt + (title.map { "，已选" + $0 } ?? ""))
        .overlay(alignment: .topTrailing) {
            if image != nil {
                Button(action: clear) {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 14)).foregroundStyle(.secondary).padding(8)
                }.buttonStyle(.plain).accessibilityLabel("移除选择")
            }
        }
    }

    private var badge: some View {
        Image(systemName: isApp ? "square.grid.2x2.fill" : "photo.on.rectangle.angled")
            .font(.system(size: isApp ? 28 : 27, weight: .medium))
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(isApp ? Color.accentColor : Color.purple)
            .scaleEffect(hovered && !reduceMotion ? 1.07 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: hovered)
            .accessibilityHidden(true)
    }
}
private final class HoverState: ObservableObject { @Published var value = false }
