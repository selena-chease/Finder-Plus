import Foundation

@MainActor
final class FolderStats: ObservableObject {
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
    private var queued: [URL] = []
    private var queuedSet: Set<URL> = []
    private var activeCount = 0
    private var stale: Set<URL> = []
    private var latestModified: [URL: Date] = [:]
    private var computedFor: [URL: Date] = [:]
    private let maxConcurrent = 2
    /// Results wait here briefly, so a folder full of folders redraws a few
    /// times instead of once per measured folder.
    private var finished: [URL: Stat] = [:]
    private var publishing: Task<Void, Never>?

    /// `modified` is the folder's modification date as last listed. A folder
    /// whose date has changed since its stats were computed is measured again.
    func request(_ url: URL, modified: Date? = nil) {
        // A folder first measured without a date (list rows, the preview pane)
        // takes the first date seen, so that later changes are still noticed.
        if let modified, computedFor[url] == nil, stats[url] != nil || finished[url] != nil {
            computedFor[url] = modified
        }
        let changed = modified != nil && computedFor[url] != nil && computedFor[url] != modified
        if let modified { latestModified[url] = modified }
        guard changed || (stats[url] == nil && finished[url] == nil && !queuedSet.contains(url)) else { return }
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
        while activeCount < maxConcurrent, !queued.isEmpty {
            let url = queued.removeFirst()
            let modified = latestModified[url]
            activeCount += 1
            Task {
                let stat = await Task.detached(priority: .utility) {
                    Self.compute(url)
                }.value
                activeCount -= 1
                publish(stat, for: url)
                computedFor[url] = modified
                if stale.remove(url) != nil {
                    queued.append(url)
                } else {
                    queuedSet.remove(url)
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

    nonisolated private static func compute(_ url: URL) -> Stat {
        let sources = SystemApplications.sources(of: url) + CloudDrive.linkedFolders(in: url)
        var children: [URL] = []
        do {
            children = try SystemApplications.contents(
                listedIn: url,
                keys: [.isDirectoryKey, .isPackageKey, .fileSizeKey, .totalFileAllocatedSizeKey],
                options: [.skipsHiddenFiles]
            )
        } catch CocoaError.fileReadNoPermission {
            return Stat(count: 0, size: 0, dominant: .folders, symbol: "folder.fill", readable: false)
        } catch {}
        var complete = true
        let size = usedSpace(ofVolume: url) ?? sources.reduce(Int64(0)) { sum, source in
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
        return Stat(count: children.count, size: size, dominant: dominant, symbol: symbol, complete: complete)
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
