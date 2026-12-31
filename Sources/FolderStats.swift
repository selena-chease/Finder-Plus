import Foundation

@MainActor
final class FolderStats: ObservableObject {
    /// The one of the app.
    static let shared = FolderStats()

    struct Stat {
        let count: Int
        let size: Int64
        let dominant: FileKindGroup
        let symbol: String
        /// False if macOS or the file permissions keep the folder closed.
        var readable = true
        /// False when the folder holds more than was counted: the size is then
        /// the least it can be.
        var complete = true
        /// False when only the items were counted: the size was not asked for.
        var sized = true

        /// The same without the size.
        var countOnly: Stat {
            Stat(count: count, size: 0, dominant: dominant, symbol: symbol, readable: readable, sized: false)
        }

        /// Empty for zero: the folder is empty, or its size is not known.
        /// "≥" marks a size that is at least this much.
        var sizeText: String { Formatters.atLeast(size, exact: complete) }
        /// The line under a folder's name: item count and size.
        var summary: String { summary(size: sizeText) }
        /// The same under an icon, where the size is short and has no "≥".
        var iconSummary: String { summary(size: Formatters.short(size)) }

        private func summary(size text: String) -> String {
            guard readable else { return L("No access") }
            return size > 0 ? L("\(count) items · \(text)") : L("\(count) items")
        }
    }

    @Published private(set) var stats: [URL: Stat] = [:]
    /// Whether folders are looked through for their size, or only their items counted.
    /// Views have this in the id of their `task`, so they ask again when it changes.
    @Published var measuresSizes = true {
        didSet {
            guard measuresSizes != oldValue else { return }
            // What is being measured now is done anew, the other way.
            running.values.forEach { $0.cancel() }
            guard !measuresSizes else { return }
            stats = stats.mapValues(\.countOnly)
            finished = finished.mapValues(\.countOnly)
        }
    }
    private var queued: [URL] = []
    private var queuedSet: Set<URL> = []
    private var running: [URL: Task<Stat, Never>] = [:]
    /// The views waiting for a folder, and the folders asked for without waiting.
    private var waiting: [URL: [UUID: CheckedContinuation<Void, Never>]] = [:]
    private var kept: Set<URL> = []
    private var stale: Set<URL> = []
    private var latestModified: [URL: Date] = [:]
    private var computedFor: [URL: Date] = [:]
    /// Tests set it to 0 to hold the queue.
    var maxConcurrent = 2
    /// Results wait here briefly, so a folder full of folders redraws a few
    /// times instead of once per measured folder.
    private var finished: [URL: Stat] = [:]
    private var publishing: Task<Void, Never>?

    /// `modified` is the folder's modification date as last listed. A folder
    /// whose date has changed since its stats were computed is measured again.
    func request(_ url: URL, modified: Date? = nil) {
        ask(url, modified: modified)
        if queuedSet.contains(url) { kept.insert(url) }
    }

    /// The same for the `task` of a view, which ends once the folder is measured.
    /// When the view goes first, and nobody else waits, the folder is not measured:
    /// those of the folder opened next would have to wait for it.
    func measure(_ url: URL, modified: Date? = nil) async {
        guard !Task.isCancelled else { return }
        ask(url, modified: modified)
        guard queuedSet.contains(url) else { return }
        let id = UUID()
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                waiting[url, default: [:]][id] = continuation
                // Cancelled before it was noted here, so `onCancel` may have found nothing.
                if Task.isCancelled { leave(url, id) }
            }
        } onCancel: { Task { @MainActor in self.leave(url, id) } }
    }

    private func leave(_ url: URL, _ id: UUID) {
        guard let continuation = waiting[url]?.removeValue(forKey: id) else { return }
        continuation.resume()
        guard waiting[url]?.isEmpty == true else { return }
        waiting[url] = nil
        guard !kept.contains(url) else { return }
        if let task = running[url] {
            task.cancel()
        } else if let index = queued.firstIndex(of: url) {
            queued.remove(at: index)
            queuedSet.remove(url)
        }
    }

    private func isWanted(_ url: URL) -> Bool { kept.contains(url) || waiting[url] != nil }

    private func ask(_ url: URL, modified: Date?) {
        // A folder first measured without a date (list rows, the preview pane)
        // takes the first date seen, so that later changes are still noticed.
        if let modified, computedFor[url] == nil, stats[url] != nil || finished[url] != nil {
            computedFor[url] = modified
        }
        let changed = modified != nil && computedFor[url] != nil && computedFor[url] != modified
        if let modified { latestModified[url] = modified }
        let known = finished[url] ?? stats[url]
        guard changed || ((known == nil || (measuresSizes && known?.sized == false)) && !queuedSet.contains(url)) else { return }
        enqueue(url)
    }

    private func enqueue(_ url: URL) {
        if queuedSet.contains(url) {
            // Already waiting or being measured: that result may predate the
            // change, so measure once more when it finishes.
            if !queued.contains(url) { stale.insert(url) }
            return
        }
        queuedSet.insert(url)
        queued.append(url)
        drain()
    }

    private func drain() {
        while running.count < maxConcurrent, !queued.isEmpty {
            let url = queued.removeFirst()
            let modified = latestModified[url]
            let sizes = measuresSizes
            let work = Task.detached(priority: .utility) { Self.compute(url, sizes: sizes) }
            running[url] = work
            Task {
                let stat = await work.value
                running[url] = nil
                // Given up halfway, or measured the way it was set before.
                let useless = work.isCancelled || sizes != measuresSizes
                if !useless {
                    publish(stat, for: url)
                    computedFor[url] = modified
                }
                let changed = stale.remove(url) != nil
                if changed || useless, isWanted(url) {
                    queued.append(url)
                } else {
                    queuedSet.remove(url)
                    kept.remove(url)
                    waiting.removeValue(forKey: url)?.values.forEach { $0.resume() }
                }
                drain()
            }
        }
    }

    private func publish(_ stat: Stat, for url: URL) {
        finished[url] = stat
        guard publishing == nil else { return }
        publishing = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard let self else { return }
            self.publishing = nil
            let batch = self.finished
            self.finished = [:]
            self.stats.merge(batch) { _, new in new }
        }
    }

    nonisolated private static func compute(_ url: URL, sizes: Bool) -> Stat {
        var children: [URL] = []
        do {
            children = try SystemApplications.contents(
                listedIn: url,
                keys: [.isDirectoryKey, .isPackageKey, .fileSizeKey, .totalFileAllocatedSizeKey],
                options: [.skipsHiddenFiles]
            )
        } catch CocoaError.fileReadNoPermission {
            return Stat(count: 0, size: 0, dominant: .folders, symbol: "folder.fill", readable: false, sized: sizes)
        } catch {}
        var complete = true
        let size = !sizes ? 0 : usedSpace(ofVolume: url) ?? (SystemApplications.sources(of: url) + CloudDrive.linkedFolders(in: url)).reduce(Int64(0)) { sum, source in
            let measured = FileOps.measure(source, maxFiles: 4_000)
            if !measured.complete { complete = false }
            return sum + measured.size
        }

        var counts: [FileKindGroup: Int] = [:]
        for child in children.prefix(200) {
            let rv = try? child.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .fileSizeKey, .totalFileAllocatedSizeKey])
            let item = FileItem(
                url: child,
                name: child.lastPathComponent,
                isDirectory: rv?.isDirectory ?? false,
                isPackage: rv?.isPackage ?? false,
                isHidden: false,
                size: Int64(rv?.totalFileAllocatedSize ?? rv?.fileSize ?? 0),
                modified: nil,
                created: nil,
                kind: "",
                tags: []
            )
            if !item.isBrowsable {
                counts[item.group, default: 0] += 1
            }
        }
        let dominant = counts.max { $0.value < $1.value }?.key ?? .folders
        let symbol = symbolFor(folder: url, dominant: dominant, children: children)
        return Stat(count: children.count, size: size, dominant: dominant, symbol: symbol, complete: complete, sized: sizes)
    }

    /// The space in use on a drive, which macOS knows without a look at its
    /// files; nil for a folder that is not the top of a drive.
    nonisolated private static func usedSpace(ofVolume url: URL) -> Int64? {
        guard let rv = try? url.resourceValues(forKeys: [.isVolumeKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey]),
              rv.isVolume == true, let total = rv.volumeTotalCapacity, let free = rv.volumeAvailableCapacity else { return nil }
        return Int64(max(0, total - free))
    }

    nonisolated private static func symbolFor(folder: URL, dominant: FileKindGroup, children: [URL]) -> String {
        let name = folder.listedFileName.lowercased()
        if name.contains("screenshot") || name.contains("wallpaper") || name == "pictures" || name == "photos" || name == "images" {
            return "photo"
        }
        if name.contains("archive") || name.contains("backup") || name == "archives" {
            return "archivebox"
        }
        if name.contains("installer") || name == "installers" {
            return "shippingbox"
        }
        if name == "documents" || name == "docs" {
            return "doc.text"
        }
        if name == "downloads" || name == "browserdownloads" {
            return "arrow.down.circle"
        }
        if name == "music" || name == "audio" {
            return "music.note"
        }
        if name == "movies" || name == "videos" {
            return "film"
        }
        let codeMarkers = ["package.json", "Cargo.toml", "go.mod", "requirements.txt", "Podfile", "Makefile", "src", "Package.swift"]
        if children.contains(where: { codeMarkers.contains($0.lastPathComponent) }) {
            return "chevron.left.forwardslash.chevron.right"
        }
        if children.contains(where: { $0.lastPathComponent == ".git" }) {
            return "arrow.triangle.branch"
        }
        switch dominant {
        case .folders: return "folder.fill"
        default: return dominant.symbol
        }
    }
}
