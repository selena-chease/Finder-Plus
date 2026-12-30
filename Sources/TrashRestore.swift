import Foundation

/// Remembers where items this app moved to the Trash came from.
final class TrashOrigins: @unchecked Sendable {
    struct Record: Codable, Equatable {
        let original: String
        /// Tells the item apart from a later one that took the same Trash name.
        let inode: UInt64
    }

    static let shared = TrashOrigins(file: FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Finder Plus/trash-origins.json"))

    private let file: URL
    private let lock = NSLock()
    private var loaded: [String: Record]?

    init(file: URL) { self.file = file }

    private let saving = DispatchQueue(label: "finderplus.trash-origins", qos: .utility)
    private var saveScheduled = false

    /// Remembers one item. The file is written a moment later, once for a whole
    /// batch: checking and rewriting every record for each item made moving a few
    /// thousand files to the Trash take a minute longer.
    func record(original: URL, trashed: URL) {
        guard let inode = Self.inode(trashed) else { return }
        lock.lock()
        defer { lock.unlock() }
        var records = load()
        records[trashed.path] = Record(original: original.path, inode: inode)
        loaded = records
        guard !saveScheduled else { return }
        saveScheduled = true
        saving.asyncAfter(deadline: .now() + 0.5) { [self] in flush() }
    }

    /// Writes what `record` remembered, without the items that have left the Trash
    /// since. Also called before the app quits.
    func flush() {
        lock.lock()
        defer { lock.unlock() }
        guard saveScheduled else { return }
        saveScheduled = false
        // Items that left the Trash need no record. Ones on an ejected drive are kept.
        let records = load().filter { path, record in
            let now = Self.inode(URL(fileURLWithPath: path))
            return now == record.inode || (now == nil && !Self.isOnMountedVolume(path))
        }
        loaded = records
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(records).write(to: file, options: .atomic)
    }

    func original(of trashed: URL) -> URL? {
        lock.lock()
        defer { lock.unlock() }
        guard let record = load()[trashed.path], record.inode == Self.inode(trashed) else { return nil }
        return URL(fileURLWithPath: record.original)
    }

    private func load() -> [String: Record] {
        if let loaded { return loaded }
        let read = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String: Record].self, from: $0) } ?? [:]
        loaded = read
        return read
    }

    private static func inode(_ url: URL) -> UInt64? {
        var info = stat()
        return lstat(url.path, &info) == 0 ? UInt64(info.st_ino) : nil
    }

    private static func isOnMountedVolume(_ path: String) -> Bool {
        let parts = path.split(separator: "/")
        guard parts.first == "Volumes", parts.count > 1 else { return true }
        return FileManager.default.fileExists(atPath: "/Volumes/" + parts[1])
    }
}

/// Reads the “put back” locations Finder stores in a Trash folder's `.DS_Store`.
/// The format is undocumented, so every offset is checked and anything
/// unexpected reads as “unknown”.
enum FinderPutBack {
    struct Origin: Equatable {
        var folder: String?
        var name: String?
    }

    /// Trash name → original folder (relative to the drive's root) and name.
    static func origins(inStoreAt url: URL) -> [String: Origin] {
        guard let data = try? Data(contentsOf: url), data.count < 64 * 1024 * 1024 else { return [:] }
        return origins(in: [UInt8](data))
    }

    static func origins(in bytes: [UInt8]) -> [String: Origin] {
        func u32(_ at: Int) -> Int? {
            guard at >= 0, at + 4 <= bytes.count else { return nil }
            return bytes[at..<at + 4].reduce(0) { $0 << 8 | Int($1) }
        }
        func tag(_ at: Int) -> String? {
            guard at >= 0, at + 4 <= bytes.count else { return nil }
            return String(bytes: bytes[at..<at + 4], encoding: .ascii)
        }
        func utf16(_ at: Int, _ units: Int) -> String? {
            guard at >= 0, units >= 0, units < 65_536, at + units * 2 <= bytes.count else { return nil }
            return String(bytes: bytes[at..<at + units * 2], encoding: .utf16BigEndian)
        }

        // Header: 1, "Bud1", offset of the allocator's own block. Offsets skip the first 4 bytes.
        guard u32(0) == 1, tag(4) == "Bud1", let rootOffset = u32(8) else { return [:] }
        let root = rootOffset + 4
        guard let blockCount = u32(root), blockCount > 0, blockCount < 1_000_000 else { return [:] }
        /// A block's address holds its offset, with its size as a power of two in the low 5 bits.
        func block(_ index: Int) -> Int? {
            guard index >= 0, index < blockCount, let address = u32(root + 8 + index * 4) else { return nil }
            return (address & ~0x1f) + 4
        }
        // The table of blocks is padded to 256 entries; the directory of named blocks follows.
        var cursor = root + 8 + (blockCount + 255) / 256 * 256 * 4
        guard let entries = u32(cursor), entries < 1_000 else { return [:] }
        cursor += 4
        var treeBlock: Int?
        for _ in 0..<entries {
            guard cursor < bytes.count else { return [:] }
            let length = Int(bytes[cursor])
            guard cursor + 1 + length + 4 <= bytes.count else { return [:] }
            if String(bytes: bytes[(cursor + 1)..<(cursor + 1 + length)], encoding: .ascii) == "DSDB" { treeBlock = u32(cursor + 1 + length) }
            cursor += 1 + length + 4
        }
        guard let treeBlock, let tree = block(treeBlock), let top = u32(tree) else { return [:] }

        var result: [String: Origin] = [:]
        /// Reads one record and returns the position after it.
        func record(_ start: Int) -> Int? {
            guard let units = u32(start), let name = utf16(start + 4, units) else { return nil }
            var at = start + 4 + units * 2
            guard let key = tag(at), let type = tag(at + 4) else { return nil }
            at += 8
            switch type {
            case "bool": return at + 1
            case "long", "shor", "type": return at + 4
            case "comp", "dutc": return at + 8
            case "blob":
                guard let length = u32(at) else { return nil }
                return at + 4 + length
            case "ustr":
                guard let length = u32(at), let text = utf16(at + 4, length) else { return nil }
                if key == "ptbL" { result[name, default: Origin()].folder = text }
                if key == "ptbN" { result[name, default: Origin()].name = text }
                return at + 4 + length * 2
            default: return nil
            }
        }
        var visited = Set<Int>()
        func node(_ index: Int) {
            guard visited.insert(index).inserted, visited.count < 100_000,
                  let start = block(index), let last = u32(start), let count = u32(start + 4), count < 1_000_000 else { return }
            var at = start + 8
            for _ in 0..<count {
                if last != 0 {
                    guard let child = u32(at) else { return }
                    node(child)
                    at += 4
                }
                guard let next = record(at) else { return }
                at = next
            }
            if last != 0 { node(last) }
        }
        node(top)
        return result
    }
}

extension FileOps {
    /// The drive a Trash folder belongs to: “/” for the home and iCloud Trash.
    private static func driveRoot(ofTrash trash: URL) -> URL {
        let parts = trash.standardizedFileURL.pathComponents
        if parts.count > 3, parts[1] == "Volumes" { return URL(fileURLWithPath: "/Volumes/" + parts[2], isDirectory: true) }
        return URL(fileURLWithPath: "/", isDirectory: true)
    }

    /// Where an item directly inside a Trash folder came from.
    static func originalLocation(of trashed: URL, records: TrashOrigins = .shared,
                                 finder: [String: FinderPutBack.Origin]? = nil) -> URL? {
        if let known = records.original(of: trashed) { return known }
        let trash = trashed.deletingLastPathComponent()
        let origins = finder ?? FinderPutBack.origins(inStoreAt: trash.appendingPathComponent(".DS_Store"))
        guard let origin = origins[trashed.lastPathComponent],
              let folder = origin.folder, !folder.split(separator: "/").contains("..") else { return nil }
        let name = origin.name ?? trashed.lastPathComponent
        guard !name.isEmpty, !name.contains("/") else { return nil }
        return driveRoot(ofTrash: trash).appendingPathComponent(folder, isDirectory: true)
            .appendingPathComponent(name).standardizedFileURL
    }

    /// Moves items from the Trash back to where they were. If something else has
    /// the name now, the returning item gets a number instead.
    static func putBack(_ urls: [URL], records: TrashOrigins = .shared) throws -> [FileJournalEntry] {
        var journal: [FileJournalEntry] = []
        var stores: [URL: [String: FinderPutBack.Origin]] = [:]
        // One item that can't go back, such as one another app put in the Trash,
        // doesn't keep the others there: the first reason is reported at the end.
        var firstError: Error?
        for url in urls {
            do {
                let trash = url.deletingLastPathComponent()
                let finder = stores[trash] ?? FinderPutBack.origins(inStoreAt: trash.appendingPathComponent(".DS_Store"))
                stores[trash] = finder
                guard let original = originalLocation(of: url, records: records, finder: finder) else {
                    throw FileOpsError.originUnknown(url.lastPathComponent)
                }
                let parent = original.deletingLastPathComponent()
                guard parent.isBrowsableDirectory else { throw FileOpsError.originMissing(original.lastPathComponent) }
                let dest = uniqueDestination(for: original, in: parent, isFolder: isPlainFolder(url))
                try FileManager.default.moveItem(at: url, to: dest)
                journal.append(FileJournalEntry(from: url, to: dest))
            } catch {
                if firstError == nil { firstError = error }
            }
        }
        if let firstError {
            if journal.isEmpty { throw firstError }
            throw TransferBatchError(journal: journal, cause: firstError)
        }
        return journal
    }

    struct EmptyTrashResult {
        var deleted = 0
        var failed: [String] = []
    }

    /// What Empty Trash would delete, or nil if the Trash can't be read.
    static func trashContents(_ folders: [URL]) -> [URL]? {
        var items: [URL] = [], blocked = false
        for folder in folders {
            guard let found = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { blocked = true; continue }
            items += found.filter { $0.lastPathComponent != ".DS_Store" }
        }
        return items.isEmpty && blocked ? nil : items
    }

    /// Permanently deletes exactly the items the user confirmed. One item that
    /// can't be deleted, such as a locked file, doesn't stop the others.
    static func deleteForever(_ items: [URL]) -> EmptyTrashResult {
        var result = EmptyTrashResult()
        for item in items where itemExists(item) {
            do { try FileManager.default.removeItem(at: item); result.deleted += 1 }
            catch { result.failed.append(item.lastPathComponent) }
        }
        return result
    }
}
