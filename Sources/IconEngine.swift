import AppKit
import CryptoKit
import ImageIO
import Security
import UniformTypeIdentifiers

struct Failure: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum Artwork {
    static func read(_ url: URL) throws -> Data {
        let props = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard props.isRegularFile == true, let size = props.fileSize, size <= 50 * 1024 * 1024 else {
            throw Failure("请选择小于 50 MB 的图片文件。")
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let type = CGImageSourceGetType(source) as String?, ["public.png", "public.jpeg", "com.apple.icns", "public.heic", "public.tiff", "com.microsoft.ico", "org.webmproject.webp", "com.compuserve.gif", "public.avif"].contains(type) else {
            throw Failure("无法识别图片，请尝试 PNG、JPG 或 ICNS 文件。")
        }
        // An ICNS file has several embedded sizes in no particular order.
        var index = 0, largest = 0
        if url.pathExtension.lowercased() == "icns" {
            for i in 0..<CGImageSourceGetCount(source) {
                let meta = CGImageSourceCopyPropertiesAtIndex(source, i, nil) as? [CFString: Any]
                let w = meta?[kCGImagePropertyPixelWidth] as? Int ?? 0
                if w > largest { index = i; largest = w }
            }
        }
        let options: [CFString: Any] = [
            kCGImageSourceThumbnailMaxPixelSize: 1024,
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary) else {
            throw Failure("无法读取图片，请检查文件是否完整。")
        }
        let edge = 1024
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: edge, height: edge, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw Failure("无法分配图像内存。")
        }
        ctx.interpolationQuality = .high
        let scale = CGFloat(edge) / CGFloat(max(image.width, image.height))
        let w = CGFloat(image.width) * scale, h = CGFloat(image.height) * scale
        ctx.draw(image, in: CGRect(x: (1024-w)/2, y: (1024-h)/2, width: w, height: h))
        guard let square = ctx.makeImage(), let png = NSBitmapImageRep(cgImage: square).representation(using: .png, properties: [:]) else {
            throw Failure("转换图标失败。")
        }
        return png
    }

    static func load(_ data: Data) throws -> NSImage {
        guard let image = NSImage(data: data), image.isValid else {
            throw Failure("图标数据已损坏。未修改应用。")
        }
        return image
    }
}

struct Target {
    let url: URL
    let name: String
    let identifier: String
    let team: String?
    let revision: String
    let writable: Bool

    init(_ input: URL) throws {
        let app = input.standardizedFileURL.resolvingSymlinksInPath()
        guard app.isFileURL, app.pathExtension.lowercased() == "app" else {
            throw Failure("请选择一个 .app 应用。")
        }
        let path = app.path
        guard !path.hasPrefix("/System/"), !path.hasPrefix("/Library/Apple/"),
              !path.hasPrefix("/usr/"), !path.hasPrefix("/bin/") else {
            throw Failure("这是受 macOS 保护的应用，无法直接替换图标。")
        }
        guard app.path != Bundle.main.bundleURL.resolvingSymlinksInPath().path else {
            throw Failure("请选取其他应用。")
        }
        // Read the current Info.plist directly. Bundle caches may outlive an atomic update.
        let info = app.appendingPathComponent("Contents/Info.plist")
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              attrs[.type] as? FileAttributeType == .typeDirectory,
              let bytes = try? Data(contentsOf: info), bytes.count < 4_194_304,
              let p = try? PropertyListSerialization.propertyList(from: bytes, format: nil) as? [String: Any],
              p["CFBundlePackageType"] as? String ?? "APPL" == "APPL",
              let id = p["CFBundleIdentifier"] as? String, !id.isEmpty,
              let exe = p["CFBundleExecutable"] as? String, !exe.contains("/"),
              FileManager.default.isExecutableFile(atPath: app.appendingPathComponent("Contents/MacOS/" + exe).path)
        else { throw Failure("无法读取应用信息。请选择已安装的普通 Mac 应用。") }
        let inode = (attrs[.systemFileNumber] as? NSNumber)?.stringValue ?? ""
        let version = p["CFBundleVersion"] as? String ?? ""
        let short = p["CFBundleShortVersionString"] as? String ?? ""
        self.url = app
        self.name = app.deletingPathExtension().lastPathComponent
        self.identifier = id
        self.revision = "\(inode):\(version):\(short)"
        self.writable = FileManager.default.isWritableFile(atPath: path)
        var code: SecStaticCode?
        var details: CFDictionary?
        if SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
           SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &details) == errSecSuccess {
            self.team = (details as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String
        } else { self.team = nil }
    }

    func matches(_ record: SavedIcon) -> Bool {
        url.path == record.path && identifier == record.identifier && team == record.team
    }

    func checkWrite() throws {
        if !writable {
            throw Failure("没有“\(name)”的写入权限。请在“系统设置 → 隐私与安全性 → App 管理”中检查授权。仅管理员可写的应用暂不支持。")
        }
    }
}

// Do not modify a resource fork directly. Read the icon family to preserve any previous
// Finder override and to distinguish our setting from a later user change.
enum FinderIcon {
    static func read(_ app: URL) throws -> Data? {
        let icon = app.appendingPathComponent("Icon\r")
        let fm = FileManager.default
        var info = [UInt8](repeating: 0, count: 32)
        let n = getxattr(app.path, "com.apple.FinderInfo", &info, 32, 0, 0)
        if n < 0 && errno != ENOATTR { throw Failure("无法检查已有图标，请确认已允许访问此应用。") }
        let hasFlag = n >= 10 && (info[8] & 4 != 0)
        if !fm.fileExists(atPath: icon.path) && !hasFlag { return nil }
        guard hasFlag, let attr = try? fm.attributesOfItem(atPath: icon.path),
              attr[.type] as? FileAttributeType == .typeRegular,
              (attr[.size] as? NSNumber)?.intValue == 0 else {
            throw Failure("应用包含非标准的自定义图标。为保护原文件，已停止操作。")
        }
        let count = getxattr(icon.path, "com.apple.ResourceFork", nil, 0, 0, XATTR_NOFOLLOW)
        guard count >= 24 && count <= 32 * 1024 * 1024 else { throw Failure("无法备份原有自定义图标，已停止操作。") }
        var fork = Data(count: count)
        let read = fork.withUnsafeMutableBytes { buf in
            getxattr(icon.path, "com.apple.ResourceFork", buf.baseAddress, count, 0, XATTR_NOFOLLOW)
        }
        guard read == count, let data = icns(in: fork) else {
            throw Failure("原图标格式不受支持，无法安全备份。")
        }
        return data
    }

    private static func icns(in data: Data) -> Data? {
        // The resource data area consists of big-endian length-prefixed records.
        func int(_ i: Int) -> Int { data[i..<(i+4)].reduce(0) { ($0 << 8) | Int($1) } }
        guard data.count >= 16 else { return nil }
        var i = int(0)
        let end = i + int(8)
        guard i >= 16, end <= data.count else { return nil }
        while i + 4 <= end {
            let len = int(i)
            i += 4
            guard len <= end - i else { return nil }
            if len >= 8 && int(i) == 0x69636e73 && int(i + 4) == len {
                return data.subdata(in: i..<(i+len))
            }
            i += len
        }
        return nil
    }

    static func digest(_ data: Data?) -> Data? { data.map { Data(SHA256.hash(data: $0)) } }

    @discardableResult
    static func set(_ data: Data?, on target: Target) throws -> Data? {
        try target.checkWrite()
        let image = try data.map(Artwork.load)
        let ok = NSWorkspace.shared.setIcon(image, forFile: target.url.path, options: [])
        let result = try read(target.url)
        guard ok, (result == nil) == (data == nil) else {
            throw Failure("无法写入“\(target.name)”。请检查“系统设置 → 隐私与安全性 → App 管理”中的授权，然后重试。")
        }
        return digest(result)
    }
}

struct SavedIcon: Codable, Identifiable {
    let id: UUID
    let name: String
    let path: String
    let identifier: String
    let team: String?
    var revision: String
    var created: Date
    var original: Data?
    var artwork: Data
    var appliedDigest: Data?
    var pending: Bool
    var url: URL { URL(fileURLWithPath: path) }
}

enum IconStatus: Equatable {
    case active, missing, different, outsideChange, newVersion, interrupted, error(String)
    var note: String? {
        switch self {
        case .active: return nil
        case .missing: return "未找到应用"
        case .different: return "应用身份已变化"
        case .outsideChange: return "图标已在外部更改"
        case .newVersion: return "应用已更新，等待重设"
        case .interrupted: return "操作中断，请检查图标"
        case .error(let text): return text
        }
    }
}

// Accessed exclusively from the main thread. One atomic file per target keeps the
// original icon available even if the process exits between write and verification.
final class IconLibrary {
    private let directory: URL
    private(set) var items: [SavedIcon] = []
    private(set) var readFailure = false
    init(directory: URL) {
        self.directory = directory
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            for file in files where file.pathExtension == "plist" {
                do {
                    let entry = try PropertyListDecoder().decode(SavedIcon.self, from: Data(contentsOf: file))
                    guard file.lastPathComponent == entry.id.uuidString + ".plist" else { readFailure = true; continue }
                    items.append(entry)
                } catch { readFailure = true }
            }
            items.sort { $0.created > $1.created }
        } catch { readFailure = true }
    }

    private func file(_ item: SavedIcon) -> URL { directory.appendingPathComponent(item.id.uuidString + ".plist") }

    private func save(_ item: SavedIcon) throws {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try encoder.encode(item).write(to: file(item), options: .atomic)
        items.removeAll { $0.id == item.id }
        items.append(item)
        items.sort { $0.created > $1.created }
    }

    func forget(_ item: SavedIcon) throws {
        try FileManager.default.removeItem(at: file(item))
        items.removeAll { $0.id == item.id }
    }

    func target(_ item: SavedIcon) throws -> Target {
        let current = try Target(item.url)
        guard current.matches(item) else { throw Failure("应用身份已变化，已停止修改。请先核对路径，再移除旧记录。") }
        return current
    }

    func status(_ item: SavedIcon) -> IconStatus {
        guard FileManager.default.fileExists(atPath: item.path) else { return .missing }
        do {
            let app = try Target(item.url)
            guard app.matches(item) else { return .different }
            if item.pending { return .interrupted }
            let current = try FinderIcon.read(app.url)
            if current != nil && FinderIcon.digest(current) == item.appliedDigest {
                // Some updaters preserve Finder metadata. Mark the update as seen so a
                // subsequent manual reset on this version stays in effect.
                if app.revision != item.revision, let stored = items.first(where: { $0.id == item.id }),
                   stored.created == item.created && !stored.pending {
                    var migrated = stored
                    migrated.revision = app.revision
                    try save(migrated)
                }
                return .active
            }
            if current == nil && app.revision != item.revision { return .newVersion }
            return .outsideChange
        } catch { return .error(error.localizedDescription) }
    }

    func apply(_ selected: Target, artwork: Data, automatic: Bool = false) throws {
        let app = try Target(selected.url)
        guard app.identifier == selected.identifier, app.team == selected.team, app.url.path == selected.url.path else {
            throw Failure("应用在选中后发生了变化，请重新选择。")
        }
        try app.checkWrite()
        _ = try Artwork.load(artwork)
        let old = items.first { $0.path == app.url.path }
        if let old, !app.matches(old) { throw Failure("该路径已有其他应用的备份。请先核对并移除旧记录。") }
        let previous = try FinderIcon.read(app.url)
        if automatic {
            guard let old, previous == nil, !old.pending, old.revision != app.revision else { return }
        }
        if let previous { _ = try Artwork.load(previous) }
        var record = old ?? SavedIcon(id: UUID(), name: app.name, path: app.url.path, identifier: app.identifier,
                                team: app.team, revision: app.revision, created: Date(), original: previous,
                                artwork: artwork, appliedDigest: nil, pending: true)
        if let old, !old.pending, previous != nil, FinderIcon.digest(previous) != old.appliedDigest {
            record.original = previous
        }
        record.artwork = artwork
        record.revision = app.revision
        record.pending = true
        if !automatic { record.created = Date() }
        try save(record)
        do {
            record.appliedDigest = try FinderIcon.set(artwork, on: app)
        } catch {
            if let check = try? checkedUnchanged(app, previous), check {
                if let old { try save(old) } else { try forget(record) }
            }
            throw error
        }
        record.pending = false
        try save(record)
    }

    private func checkedUnchanged(_ app: Target, _ previous: Data?) throws -> Bool {
        try FinderIcon.read(app.url) == previous
    }

    func restore(_ item: SavedIcon, allowConflict: Bool = false) throws {
        let app = try target(item)
        let current = try FinderIcon.read(app.url)
        if !allowConflict && (item.pending || (current != nil && FinderIcon.digest(current) != item.appliedDigest)) {
            throw Failure("发现新的图标，已保留当前设置。请确认后再还原。")
        }
        if current != item.original {
            try FinderIcon.set(item.original, on: app)
        }
        try forget(item)
    }
}
