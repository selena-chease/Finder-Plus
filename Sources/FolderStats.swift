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
    private let maxConcurrent = 2

    func request(_ url: URL) {
        guard stats[url] == nil, !queuedSet.contains(url) else { return }
        queuedSet.insert(url)
        queued.append(url)
        drain()
    }

    func invalidate(_ url: URL) {
        stats.removeValue(forKey: url)
    }

    private func drain() {
        while activeCount < maxConcurrent, !queued.isEmpty {
            let url = queued.removeFirst()
            activeCount += 1
            Task {
                let stat = await Task.detached(priority: .utility) {
                    Self.compute(url)
                }.value
                queuedSet.remove(url)
                activeCount -= 1
                stats[url] = stat
                drain()
            }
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
