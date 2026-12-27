import Foundation
import UniformTypeIdentifiers

struct FileItem: Identifiable, Hashable {
    let url: URL
    let name: String
    let isDirectory: Bool
    let isPackage: Bool
    let isHidden: Bool
    let size: Int64
    let modified: Date?
    let created: Date?
    let kind: String
    let tags: [String]
    var tagColorIndices: [String: Int] = [:]

    var id: URL { url }
    var isBrowsable: Bool { isDirectory && !isPackage }
    var ext: String { url.pathExtension.lowercased() }
    var group: FileKindGroup { FileKindGroup.of(self) }
}

enum ViewMode: String, CaseIterable, Identifiable {
    case icons, list, columns, gallery
    var id: String { rawValue }
    var label: String {
        switch self {
        case .icons: return "Icons"
        case .list: return "List"
        case .columns: return "Columns"
        case .gallery: return "Gallery"
        }
    }
    var symbol: String {
        switch self {
        case .icons: return "square.grid.2x2"
        case .list: return "list.bullet"
        case .columns: return "rectangle.split.3x1"
        case .gallery: return "rectangle.split.1x2"
        }
    }
}

enum SortKey: String, CaseIterable, Identifiable {
    case name, kind, date, size
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

enum Grouping: String, CaseIterable, Identifiable {
    case none = "None"
    case kind = "Kind"
    case date = "Date"
    case tags = "Tags"
    var id: String { rawValue }
}

/// Localized kind names per type identifier; a folder has few distinct types.
enum KindNames {
    private static let lock = NSLock()
    private static var names: [String: String?] = [:]

    static func description(for typeIdentifier: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        if let known = names[typeIdentifier] { return known }
        let resolved = UTType(typeIdentifier)?.localizedDescription
        names[typeIdentifier] = resolved
        return resolved
    }
}

enum DirectoryLoader {
    static let keys: Set<URLResourceKey> = [
        .isDirectoryKey, .isPackageKey, .fileSizeKey, .totalFileAllocatedSizeKey,
        .contentModificationDateKey, .creationDateKey, .isHiddenKey,
        .typeIdentifierKey,
    ]

    static func load(_ url: URL, showHidden: Bool) -> [FileItem] {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: Array(keys),
            options: showHidden ? [] : [.skipsHiddenFiles]
        ) else { return [] }
        return urls.compactMap { u in
            guard !Task.isCancelled else { return nil }
            guard let rv = try? u.resourceValues(forKeys: keys) else { return nil }
            let isDir = rv.isDirectory ?? false
            let isPkg = rv.isPackage ?? false
            let kind: String
            if ProtectedArchive.isProtected(u) {
                kind = "Password Protected Item"
            } else if isDir && !isPkg {
                kind = "Folder"
            } else if let tid = rv.typeIdentifier, let desc = KindNames.description(for: tid) {
                kind = desc
            } else {
                kind = u.pathExtension.isEmpty ? "Document" : u.pathExtension.uppercased()
            }
            // Read native tag metadata directly; Launch Services may be unavailable
            // or the URL tag-name cache may lag behind a Finder tag edit.
            // Skip .photoslibrary packages so macOS never prompts for Photos permission.
            let isPhotosLibrary = u.pathExtension.lowercased() == "photoslibrary"
            let nativeTags = isPhotosLibrary ? [] : FinderTag.definitions(on: u)
            let tagNames = isPhotosLibrary ? [] : (nativeTags.isEmpty
                ? (try? u.resourceValues(forKeys: [.tagNamesKey]))?.tagNames ?? []
                : nativeTags.map(\.name))
            return FileItem(
                url: u,
                name: u.displayName,
                isDirectory: isDir,
                isPackage: isPkg,
                isHidden: rv.isHidden ?? false,
                size: Int64(rv.totalFileAllocatedSize ?? rv.fileSize ?? 0),
                modified: rv.contentModificationDate,
                created: rv.creationDate,
                kind: kind,
                tags: tagNames,
                tagColorIndices: Dictionary(nativeTags.compactMap { tag in
                    tag.colorIndex.map { (tag.name, $0) }
                }, uniquingKeysWith: { first, _ in first })
            )
        }
    }

    static func sort(_ items: [FileItem], by key: SortKey, ascending: Bool) -> [FileItem] {
        let sorted = items.sorted { a, b in
            if a.isBrowsable != b.isBrowsable { return a.isBrowsable }
            let result: ComparisonResult
            switch key {
            case .name:
                result = a.name.localizedStandardCompare(b.name)
            case .kind:
                result = a.kind.localizedStandardCompare(b.kind)
                if result == .orderedSame { return a.name.localizedStandardCompare(b.name) == .orderedAscending }
            case .date:
                let da = a.modified ?? .distantPast
                let db = b.modified ?? .distantPast
                result = da.compare(db)
                if result == .orderedSame { return a.name.localizedStandardCompare(b.name) == .orderedAscending }
            case .size:
                if a.size == b.size { return a.name.localizedStandardCompare(b.name) == .orderedAscending }
                result = a.size < b.size ? .orderedAscending : .orderedDescending
            }
            return result == .orderedAscending
        }
        return ascending ? sorted : sorted.reversed()
    }
}

enum Formatters {
    static let bytes: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.countStyle = .file
        return f
    }()

    static let date: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f
    }()

    static func size(_ bytes: Int64) -> String {
        bytes == 0 ? "--" : bytes.string
    }
}

private extension Int64 {
    var string: String { Formatters.bytes.string(fromByteCount: self) }
}

extension URL {
    static let startupDiskName: String = {
        let root = URL(fileURLWithPath: "/")
        if let name = (try? root.resourceValues(forKeys: [.volumeNameKey]))?.volumeName,
           !name.isEmpty, name != "/" {
            return name
        }
        let fmName = FileManager.default.displayName(atPath: "/")
        return (fmName.isEmpty || fmName == "/") ? "Macintosh HD" : fmName
    }()

    var displayName: String {
        if path == "/" { return URL.startupDiskName }
        let raw = lastPathComponent
        if let friendly = URL.friendlySpecialName(for: raw, parent: deletingLastPathComponent().lastPathComponent) {
            return friendly
        }
        let fmName = FileManager.default.displayName(atPath: path)
        if let friendly = URL.friendlySpecialName(for: fmName, parent: deletingLastPathComponent().lastPathComponent) {
            return friendly
        }
        return fmName
    }

    private static let labelNames: NSCache<NSURL, NSString> = {
        let cache = NSCache<NSURL, NSString>()
        cache.countLimit = 2000
        return cache
    }()

    /// `displayName` for text drawn on screen. It asks the disk once at most and
    /// never a mounted drive, which may have stopped responding.
    var labelName: String {
        if let known = URL.labelNames.object(forKey: self as NSURL) { return known as String }
        let name = path.hasPrefix("/Volumes/")
            ? URL.friendlySpecialName(for: lastPathComponent, parent: deletingLastPathComponent().lastPathComponent) ?? lastPathComponent
            : displayName
        URL.labelNames.setObject(name as NSString, forKey: self as NSURL)
        return name
    }

    private static let knownCloudContainerNames: [String: String] = [
        "com~apple~CloudDocs": "iCloud Drive",
        "com~apple~Pages": "Pages",
        "com~apple~Numbers": "Numbers",
        "com~apple~Keynote": "Keynote",
        "com~apple~Preview": "Preview",
        "com~apple~TextEdit": "TextEdit",
        "com~apple~ScriptEditor2": "Script Editor",
        "com~apple~QuickTimePlayerX": "QuickTime Player",
        "com~apple~Automator": "Automator",
        "com~apple~mail": "Mail",
        "com~apple~shoebox": "Wallet",
        "iCloud~is~workflow~my~workflows": "Shortcuts",
    ]

    static func friendlySpecialName(for component: String, parent: String) -> String? {
        if let exact = knownCloudContainerNames[component] {
            return exact
        }
        if component == "Mobile Documents" && parent == "Library" {
            return "iCloud Drive"
        }
        // Generic iCloud app containers like com~apple~Freeform or iCloud~md~obsidian
        if component.contains("~"),
           (component.hasPrefix("com~") || component.hasPrefix("iCloud~") || component.hasPrefix("org~") || component.hasPrefix("net~")) {
            let parts = component.split(separator: "~").map(String.init)
            if let tail = parts.last, !tail.isEmpty {
                let cleaned = tail.replacingOccurrences(of: "-", with: " ")
                    .replacingOccurrences(of: "_", with: " ")
                return cleaned.prefix(1).uppercased() + cleaned.dropFirst()
            }
        }
        // CloudStorage providers under ~/Library/CloudStorage/
        if parent == "CloudStorage" {
            if component.hasPrefix("GoogleDrive") { return L("Google Drive") }
            if component == "OneDrive-Personal" { return "OneDrive" }
            if component.hasPrefix("OneDrive-") {
                let suffix = String(component.dropFirst("OneDrive-".count))
                return suffix.isEmpty ? "OneDrive" : "OneDrive – \(suffix)"
            }
            if component.hasPrefix("Dropbox") { return "Dropbox" }
            if component.hasPrefix("Box-") { return "Box" }
            if component.hasPrefix("ProtonDrive") { return L("Proton Drive") }
        }
        return nil
    }

    var isBrowsableDirectory: Bool {
        let rv = try? resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
        return (rv?.isDirectory ?? false) && !(rv?.isPackage ?? false)
    }

    var shortPath: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if path.hasPrefix(home) {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }

    var breadcrumb: String {
        let home = FileManager.default.homeDirectoryForCurrentUser
        if path == home.path { return home.lastPathComponent }
        if path.hasPrefix(home.path + "/") {
            return path.dropFirst(home.path.count + 1).split(separator: "/").joined(separator: " › ")
        }
        return path.split(separator: "/").joined(separator: " › ")
    }
}
