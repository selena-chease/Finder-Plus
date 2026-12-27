import Foundation

@MainActor
final class FolderStats: ObservableObject {
    struct Stat {
        let count: Int
        let size: Int64
        let dominant: FileKindGroup
        let symbol: String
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

    // A folder card may be visible before the user has granted access to
    // its contents. Do not inspect sensitive roots or recursively traverse
    // their ancestors just to render a card.
    nonisolated(unsafe) private static let policy: NSCache<NSString, NSNumber> = {
        let cache = NSCache<NSString, NSNumber>()
        cache.countLimit = 4000
        return cache
    }()
    nonisolated private static let userHome = FileManager.default.homeDirectoryForCurrentUser

    /// The answer for the user's own home folder, remembered: folder cards ask
    /// on every redraw, and working it out touches the disk.
    nonisolated static func allowsAutomaticPreview(_ url: URL) -> Bool {
        let key = url.path as NSString
        if let known = policy.object(forKey: key) { return known.boolValue }
        let allowed = allowsAutomaticPreview(url, home: userHome)
        policy.setObject(NSNumber(value: allowed), forKey: key)
        return allowed
    }

    nonisolated static func allowsAutomaticPreview(_ url: URL, home: URL) -> Bool {
        let path = url.standardizedFileURL.path
        let homePath = home.standardizedFileURL.path
        let privateRoots = ["Desktop", "Documents", "Downloads", "Library"].map { home.appendingPathComponent($0).path }
        if privateRoots.contains(path) { return false }
        if path == "/" || path == homePath || homePath.hasPrefix(path + "/") { return false }
        if path == "/Volumes" || (path.hasPrefix("/Volumes/") && path.split(separator: "/").count == 2) { return false }
        // Recursing in Library can trigger per-app data requests.
        if path.hasPrefix(homePath + "/Library/") { return false }
        return true
    }

    /// `modified` is the folder's modification date as last listed. A folder
    /// whose date has changed since its stats were computed is measured again.
    func request(_ url: URL, automatic: Bool = false, modified: Date? = nil) {
        guard !automatic || Self.allowsAutomaticPreview(url) else { return }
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
        let fm = FileManager.default
        let children = (try? fm.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey, .fileSizeKey, .totalFileAllocatedSizeKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        let size = FileOps.directorySize(url, maxFiles: 4_000)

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
        return Stat(count: children.count, size: size, dominant: dominant, symbol: symbol)
    }

    nonisolated private static func symbolFor(folder: URL, dominant: FileKindGroup, children: [URL]) -> String {
        let name = folder.lastPathComponent.lowercased()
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
