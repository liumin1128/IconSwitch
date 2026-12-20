import Foundation

/// One event source per distinct path. Watching the parent also catches atomic bundle swaps.
final class UpdateMonitor {
    private var sources: [String: DispatchSourceFileSystemObject] = [:]
    private var delay: DispatchWorkItem?
    private let callback: () -> Void
    private let settle: TimeInterval

    init(settle: TimeInterval = 3, callback: @escaping () -> Void) {
        self.settle = settle
        self.callback = callback
    }

    func watch(_ records: [SavedIcon]) {
        var paths = Set<String>()
        for entry in records {
            paths.insert(entry.url.deletingLastPathComponent().path)
            paths.insert(entry.path)
            paths.insert(entry.url.appendingPathComponent("Contents").path)
            paths.insert(entry.url.appendingPathComponent("Contents/Info.plist").path)
        }
        for path in Array(sources.keys) where !paths.contains(path) {
            sources.removeValue(forKey: path)?.cancel()
        }
        for path in paths where sources[path] == nil {
            let fd = open(path, O_EVTONLY | O_CLOEXEC)
            if fd < 0 { continue }
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd,
                eventMask: [.write, .rename, .delete, .revoke, .attrib], queue: .main)
            source.setCancelHandler { close(fd) }
            source.setEventHandler { [weak self] in
                guard let self, let current = self.sources[path] else { return }
                if !current.data.intersection([.rename, .delete, .revoke]).isEmpty {
                    self.sources.removeValue(forKey: path)?.cancel()
                }
                self.schedule()
            }
            sources[path] = source
            source.resume()
        }
    }
    func schedule() {
        delay?.cancel()
        let task = DispatchWorkItem { [weak self] in self?.callback() }
        delay = task
        DispatchQueue.main.asyncAfter(deadline: .now() + settle, execute: task)
    }
    deinit {
        delay?.cancel()
        for source in sources.values { source.cancel() }
    }
}
