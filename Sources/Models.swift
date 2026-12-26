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

enum DirectoryLoader {
    static let keys: Set<URLResourceKey> = [
        .isDirectoryKey, .isPackageKey, .fileSizeKey, .totalFileAllocatedSizeKey,
        .contentModificationDateKey, .creationDateKey, .isHiddenKey,
    ]

    static func load(_ url: URL, showHidden: Bool) -> [FileItem] {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: Array(keys),
            options: showHidden ? [] : [.skipsHiddenFiles]
        ) else { return [] }
        return urls.compactMap { u in
            guard let rv = try? u.resourceValues(forKeys: keys) else { return nil }
            let isDir = rv.isDirectory ?? false
            let isPkg = rv.isPackage ?? false
            let kind: String
            if ProtectedArchive.isProtected(u) {
                kind = "Password Protected Item"
            } else if isDir && !isPkg {
                kind = "Folder"
            } else if let tid = (try? u.resourceValues(forKeys: [.typeIdentifierKey]))?.typeIdentifier,
                      let t = UTType(tid), let desc = t.localizedDescription {
                kind = desc
            } else {
                kind = u.pathExtension.isEmpty ? "Document" : u.pathExtension.uppercased()
            }
            // Read native tag metadata directly; Launch Services may be unavailable
            // or the URL tag-name cache may lag behind a Finder tag edit.
            let nativeTags = FinderTag.definitions(on: u)
            let tagNames = nativeTags.isEmpty
                ? (try? u.resourceValues(forKeys: [.tagNamesKey]))?.tagNames ?? []
                : nativeTags.map(\.name)
            return FileItem(
                url: u,
                name: fm.displayName(atPath: u.path),
                isDirectory: isDir,
                isPackage: isPkg,
                isHidden: rv.isHidden ?? false,
                size: Int64(rv.totalFileAllocatedSize ?? rv.fileSize ?? 0),
                modified: rv.contentModificationDate,
                created: rv.creationDate,
                kind: kind,
                tags: tagNames,
                tagColorIndices: Dictionary(nativeTags.map { ($0.name, $0.colorIndex ?? 0) },
                                            uniquingKeysWith: { first, _ in first })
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
        return FileManager.default.displayName(atPath: path)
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
