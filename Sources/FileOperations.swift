import Foundation
import AppKit
import Darwin

enum ConflictResolution: String, CaseIterable {
    case keepBoth
    case replace
    case skip
}

enum FileOpsError: LocalizedError {
    case destinationExists(String)
    case invalidName
    case archiveFailed(String)
    case trashLocationUnavailable(String)
    case cancelled
    case wouldReplaceSource(String)
    case intoItself(String)
    case noLongerInTrash(String)
    case originUnknown(String)
    case originMissing(String)
    case locked(String)
    case appFolder(String)

    var errorDescription: String? {
        switch self {
        case .destinationExists(let name): return L("An item named “\(name)” already exists at the destination.")
        case .invalidName: return L("That name can’t be used.")
        case .archiveFailed(let name): return L("Couldn’t process the archive for “\(name)”.")
        case .trashLocationUnavailable(let name): return L("macOS did not report the Trash location for \(name). Restore it manually from Trash.")
        case .cancelled: return L("Transfer cancelled.")
        case .wouldReplaceSource(let name): return L("“\(name)” can’t replace a folder that contains it.")
        case .intoItself(let name): return L("“\(name)” can’t be copied or moved into itself.")
        case .noLongerInTrash(let name): return L("“\(name)” is no longer in the Trash.")
        case .originUnknown(let name): return L("The original location of “\(name)” isn’t known. Drag it out of the Trash instead.")
        case .originMissing(let name): return L("The folder “\(name)” was in no longer exists.")
        case .locked(let name): return L("“\(name)” is locked. Unlock it in Get Info first.")
        case .appFolder(let name): return L("“\(name)” is the folder of an app in iCloud Drive. It can’t be renamed, moved or deleted.")
        }
    }
}

final class CancellationFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }
}

/// One completed step of a file operation. Undo walks a journal backwards.
struct FileJournalEntry: Sendable {
    enum Kind: Sendable {
        case moved
        /// `to` is a new copy: Undo sends it to Trash and leaves `from` alone.
        case copied
        /// `to` was made from scratch (a folder, alias or archive); Undo sends it to Trash.
        case created
        /// `from` was sent to Trash and now lives at `to`.
        case trashed
        /// `from` stepped aside to `to` during a batch rename.
        case staged
    }

    let from: URL
    let to: URL
    var kind: Kind = .moved
}

extension Array where Element == FileJournalEntry {
    /// Number of items the user acted on. Files displaced by Replace are
    /// journaled for Undo but are not counted alongside moves and copies.
    var itemCount: Int {
        let transferred = filter { $0.kind == .moved || $0.kind == .copied }.count
        return transferred == 0 ? count : transferred
    }
}

struct TrashBatchError: LocalizedError {
    let journal: [FileJournalEntry]
    let cause: Error
    var errorDescription: String? {
        journal.isEmpty ? cause.localizedDescription :
            L("Moved \(journal.count) item\(L10n.s(journal.count)) to Trash before stopping. Undo is available. \(cause.localizedDescription)")
    }
}

/// A copy or move that stopped early, with the steps completed so far.
struct TransferBatchError: LocalizedError {
    let journal: [FileJournalEntry]
    let cause: Error

    var isCancellation: Bool {
        if case FileOpsError.cancelled = cause { return true }
        return false
    }

    var errorDescription: String? {
        journal.isEmpty ? cause.localizedDescription :
            L("\(journal.itemCount) item\(L10n.s(journal.itemCount)) finished before stopping. Undo is available. \(cause.localizedDescription)")
    }
}

/// A step that was undone, with what is needed to do it again.
struct RedoEntry: Sendable {
    let entry: FileJournalEntry
    /// Where Undo put a copied or created item in the Trash.
    var trashedAt: URL?
}

/// An Undo that stopped early. `remaining` can be undone again later.
struct UndoBatchError: LocalizedError {
    let undone: [FileJournalEntry]
    let remaining: [FileJournalEntry]
    /// Redoes the steps in `undone`.
    var redo: [RedoEntry] = []
    let cause: Error
    var errorDescription: String? { cause.localizedDescription }
}

/// A Redo that stopped early: `journal` can be undone, `remaining` redone later.
struct RedoBatchError: LocalizedError {
    let journal: [FileJournalEntry]
    let remaining: [RedoEntry]
    let cause: Error
    var errorDescription: String? { cause.localizedDescription }
}

enum ArchiveQuarantine {
    static let attribute = "com.apple.quarantine"

    static func read(from url: URL) throws -> Data? {
        let size = getxattr(url.path, attribute, nil, 0, 0, XATTR_NOFOLLOW)
        if size < 0 {
            if errno == ENOATTR { return nil }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        var data = Data(count: size)
        let count = data.withUnsafeMutableBytes {
            getxattr(url.path, attribute, $0.baseAddress, $0.count, 0, XATTR_NOFOLLOW)
        }
        guard count == size else { throw POSIXError(.EIO) }
        return data
    }

    static func apply(_ data: Data, to url: URL) throws {
        func set() -> Int32 {
            data.withUnsafeBytes { setxattr(url.path, attribute, $0.baseAddress, $0.count, 0, XATTR_NOFOLLOW) }
        }
        if set() == 0 { return }
        var code = errno
        // A read-only item can't be marked as it is. Archives of source trees
        // are full of them (every object of a git repository), and a downloaded
        // one could not be unpacked at all. Its permissions are opened for the
        // mark and set back.
        if code == EACCES || code == EPERM {
            var info = stat()
            if lstat(url.path, &info) == 0, info.st_mode & S_IFMT != S_IFLNK {
                let mode = info.st_mode & 0o7777
                if chmod(url.path, mode | S_IWUSR) == 0 {
                    let done = set() == 0
                    code = errno
                    chmod(url.path, mode)
                    if done { return }
                }
            }
        }
        throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
    }

    static func propagate(_ data: Data, to root: URL) throws {
        try apply(data, to: root)
        var traversalError: Error?
        let keys: Set<URLResourceKey> = [.isSymbolicLinkKey]
        guard let entries = FileManager.default.enumerator(at: root, includingPropertiesForKeys: Array(keys),
            options: [], errorHandler: { _, error in traversalError = error; return false }) else {
            throw POSIXError(.EIO)
        }
        for case let file as URL in entries {
            // The no-follow write also marks the symlink itself without
            // touching a potentially external target.
            try apply(data, to: file)
            if (try file.resourceValues(forKeys: keys)).isSymbolicLink == true {
                entries.skipDescendants()
            }
        }
        if let traversalError { throw traversalError }
    }
}

enum FileOps {
    /// A free name in `dir`: “Report 2.pdf” if “Report.pdf” is taken. `isFolder`
    /// says what gets the name when `url` is not the item itself.
    static func uniqueDestination(for url: URL, in dir: URL, isFolder: Bool? = nil) -> URL {
        var dest = dir.appendingPathComponent(url.lastPathComponent)
        guard itemExists(dest) else { return dest }
        // A folder's name may contain dots that are not an extension.
        let ext = isFolder ?? isPlainFolder(url) ? "" : url.pathExtension
        let base = ext.isEmpty ? url.lastPathComponent : url.deletingPathExtension().lastPathComponent
        var i = 2
        repeat {
            let name = ext.isEmpty ? "\(base) \(i)" : "\(base) \(i).\(ext)"
            dest = dir.appendingPathComponent(name)
            i += 1
        } while itemExists(dest)
        return dest
    }

    static func detectConflicts(urls: [URL], destination dir: URL) -> [URL] {
        return urls.filter { url in
            guard url.deletingLastPathComponent().standardizedFileURL != dir.standardizedFileURL else { return false }
            let dest = dir.appendingPathComponent(url.listedFileName)
            return itemExists(dest)
        }
    }

    /// Copies items and returns the journal needed to undo them.
    /// Throws `TransferBatchError` if some items finished before the failure.
    static func copy(
        _ urls: [URL],
        to dir: URL,
        resolution: ConflictResolution = .keepBoth,
        cancelFlag: CancellationFlag? = nil,
        merge: Bool = false,
        moveToTrash: (URL) throws -> URL = trashOne,
        onProgress: ((Int, Int, String) -> Void)? = nil,
        onBytes: ((Int64, Int64, String) -> Void)? = nil
    ) throws -> [FileJournalEntry] {
        try transfer(urls, to: dir, kind: .copied, resolution: resolution, merge: merge, cancelFlag: cancelFlag,
                     moveToTrash: moveToTrash, onProgress: onProgress, onBytes: onBytes)
    }

    /// Moves items and returns the journal needed to undo them.
    /// Throws `TransferBatchError` if some items finished before the failure.
    @discardableResult
    static func move(
        _ urls: [URL],
        to dir: URL,
        resolution: ConflictResolution = .keepBoth,
        cancelFlag: CancellationFlag? = nil,
        merge: Bool = false,
        moveToTrash: (URL) throws -> URL = trashOne,
        onProgress: ((Int, Int, String) -> Void)? = nil,
        onBytes: ((Int64, Int64, String) -> Void)? = nil
    ) throws -> [FileJournalEntry] {
        try transfer(urls, to: dir, kind: .moved, resolution: resolution, merge: merge, cancelFlag: cancelFlag,
                     moveToTrash: moveToTrash, onProgress: onProgress, onBytes: onBytes)
    }

    private static func transfer(
        _ urls: [URL],
        to dir: URL,
        kind: FileJournalEntry.Kind,
        resolution: ConflictResolution,
        merge: Bool,
        cancelFlag: CancellationFlag?,
        moveToTrash: (URL) throws -> URL,
        onProgress: ((Int, Int, String) -> Void)?,
        onBytes: ((Int64, Int64, String) -> Void)?
    ) throws -> [FileJournalEntry] {
        var journal: [FileJournalEntry] = []
        // How many bytes are done once each item is. A move within a drive copies none.
        var marks: [Int64] = []
        if onBytes != nil {
            var sum: Int64 = 0
            for url in urls {
                if kind == .copied || FileCopier.crossesVolumes(url, to: dir) { sum += try FileCopier.size(of: url, cancelFlag: cancelFlag) }
                marks.append(sum)
            }
        }
        let copier = FileCopier(cancelFlag: cancelFlag,
                                meter: onBytes.map { TransferMeter(total: marks.last ?? 0, report: $0) })
        copier.meter?.advance(to: 0, name: "")
        do {
            for (idx, url) in urls.enumerated() {
                if cancelFlag?.isCancelled == true { throw FileOpsError.cancelled }
                onProgress?(idx + 1, urls.count, url.displayName)
                try transferItem(url, to: dir, kind: kind, resolution: resolution, merge: merge,
                                 copier: copier, moveToTrash: moveToTrash, journal: &journal)
                // Skipped files count as done too.
                if !marks.isEmpty { copier.meter?.advance(to: marks[idx], name: url.lastPathComponent) }
            }
        } catch {
            if journal.isEmpty { throw error }
            throw TransferBatchError(journal: journal, cause: error)
        }
        return journal
    }

    private static func transferItem(
        _ url: URL,
        to dir: URL,
        kind: FileJournalEntry.Kind,
        resolution: ConflictResolution,
        merge: Bool,
        copier: FileCopier,
        moveToTrash: (URL) throws -> URL,
        journal: inout [FileJournalEntry]
    ) throws {
        let fm = FileManager.default
        let sameFolder = url.deletingLastPathComponent().standardizedFileURL == dir.standardizedFileURL
        if kind == .moved && SystemApplications.isListed(url, in: dir) { return }
        if kind == .moved { try checkNotAppFolder(url) }
        try checkNotIntoItself(url, destination: dir)
        var dest = dir.appendingPathComponent(url.listedFileName)
        var replaced: FileJournalEntry?
        if itemExists(dest) {
            if merge, !sameFolder, isPlainFolder(url), isPlainFolder(dest) {
                try mergeFolder(url, into: dest, kind: kind, resolution: resolution, copier: copier,
                                moveToTrash: moveToTrash, journal: &journal)
                return
            }
            switch resolution {
            case .skip:
                return
            case .replace where !sameFolder:
                try checkReplaceable(dest, source: url)
                replaced = FileJournalEntry(from: dest, to: try moveToTrash(dest), kind: .trashed)
            case .replace, .keepBoth:
                // Replacing an item with itself would trash the source.
                dest = uniqueDestination(for: url, in: dir)
            }
        }
        do {
            if kind == .copied { try copier.copy(url, to: dest) }
            else { try copier.move(url, to: dest) }
        } catch {
            // Put the replaced item back now. If a partial result is in
            // the way, leave both in place rather than lose either one.
            if let replaced, !itemExists(dest) {
                do { try fm.moveItem(at: replaced.to, to: replaced.from) }
                catch { journal.append(replaced) }
            }
            throw error
        }
        if let replaced { journal.append(replaced) }
        journal.append(FileJournalEntry(from: url, to: dest, kind: kind))
    }

    // MARK: Merging folders

    /// Finder's own view settings; they never take part in a merge.
    private static let folderSettings = ".DS_Store"

    /// A real folder: not a package such as an app, and not a link to a folder.
    static func isPlainFolder(_ url: URL) -> Bool {
        let rv = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey])
        return rv?.isDirectory == true && rv?.isPackage != true && rv?.isSymbolicLink != true
    }

    private static func mergeFolder(
        _ source: URL,
        into target: URL,
        kind: FileJournalEntry.Kind,
        resolution: ConflictResolution,
        copier: FileCopier,
        moveToTrash: (URL) throws -> URL,
        journal: inout [FileJournalEntry]
    ) throws {
        let fm = FileManager.default
        // Merging a folder into one inside it, or around it, has no sensible result.
        if isSameOrAncestor(target, of: source) { throw FileOpsError.wouldReplaceSource(source.lastPathComponent) }
        for child in try fm.contentsOfDirectory(at: source, includingPropertiesForKeys: nil).sorted(by: { $0.path < $1.path })
        where child.lastPathComponent != folderSettings {
            if copier.cancelFlag?.isCancelled == true { throw FileOpsError.cancelled }
            try transferItem(child, to: target, kind: kind, resolution: resolution, merge: true,
                             copier: copier, moveToTrash: moveToTrash, journal: &journal)
        }
        guard kind == .moved else { return }
        // Skipped items keep their folder; an emptied one goes to Trash, so Undo can bring it back.
        let left = try fm.contentsOfDirectory(atPath: source.path).filter { $0 != folderSettings }
        if left.isEmpty { journal.append(FileJournalEntry(from: source, to: try moveToTrash(source), kind: .trashed)) }
    }

    /// Whether any conflict is between two folders, which can be merged.
    static func canMerge(_ conflicts: [URL], into dir: URL) -> Bool {
        conflicts.contains { isPlainFolder($0) && isPlainFolder(dir.appendingPathComponent($0.lastPathComponent)) }
    }

    /// The items that still clash once folders of the same name are merged.
    static func mergeClashes(_ urls: [URL], destination dir: URL) -> [URL] {
        var clashes: [URL] = []
        for url in urls where url.deletingLastPathComponent().standardizedFileURL != dir.standardizedFileURL {
            let dest = dir.appendingPathComponent(url.listedFileName)
            guard itemExists(dest) else { continue }
            guard isPlainFolder(url), isPlainFolder(dest) else { clashes.append(url); continue }
            let children = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
            clashes += mergeClashes(children.filter { $0.lastPathComponent != folderSettings }, destination: dest)
        }
        return clashes
    }

    // MARK: Checks

    private static func isSameOrAncestor(_ candidate: URL, of url: URL) -> Bool {
        let a = candidate.standardizedFileURL.path, b = url.standardizedFileURL.path
        return a == b || b.hasPrefix(a.hasSuffix("/") ? a : a + "/")
    }

    /// Replacing must never trash the source itself or a folder containing it.
    private static func checkReplaceable(_ existing: URL, source: URL) throws {
        if isSameOrAncestor(existing, of: source) {
            throw FileOpsError.wouldReplaceSource(source.lastPathComponent)
        }
    }

    private static func checkNotIntoItself(_ source: URL, destination: URL) throws {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: source.path, isDirectory: &isDir), isDir.boolValue else { return }
        if isSameOrAncestor(source, of: destination) {
            throw FileOpsError.intoItself(source.lastPathComponent)
        }
    }

    /// Like `fileExists`, but also true for a symlink whose target is missing.
    static func itemExists(_ url: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: url.path)) != nil
    }

    /// Whether moving to the Trash failed because the drive has none.
    static func hasNoTrash(_ error: Error) -> Bool {
        let cause = (error as? TrashBatchError)?.cause ?? error
        let ns = cause as NSError
        return ns.domain == NSCocoaErrorDomain && ns.code == NSFeatureUnsupportedError
    }

    @discardableResult
    static func trash(_ urls: [URL], moveToTrash: (URL) throws -> URL = trashOne) throws -> [FileJournalEntry] {
        var trashed: [FileJournalEntry] = []
        for url in urls {
            do {
                let dest = try moveToTrash(url)
                trashed.append(FileJournalEntry(from: url, to: dest, kind: .trashed))
            } catch {
                throw TrashBatchError(journal: trashed, cause: error)
            }
        }
        return trashed
    }

    private static func trashOne(_ url: URL) throws -> URL {
        var resulting: NSURL?
        try explainingLock(of: url) { try FileManager.default.trashItem(at: url, resultingItemURL: &resulting) }
        guard let dest = resulting as URL? else {
            throw FileOpsError.trashLocationUnavailable(url.lastPathComponent)
        }
        TrashOrigins.shared.record(original: url, trashed: dest)
        return dest
    }

    /// Reverses a journal, newest step first, and returns what `redo` needs.
    /// Throws `UndoBatchError` with the steps that are still outstanding.
    @discardableResult
    static func undo(_ journal: [FileJournalEntry], moveToTrash: (URL) throws -> URL = trashOne) throws -> [RedoEntry] {
        var redo: [RedoEntry] = []
        for (index, entry) in journal.enumerated().reversed() {
            guard itemExists(entry.to) else { continue }
            do {
                if entry.kind == .copied || entry.kind == .created {
                    redo.insert(RedoEntry(entry: entry, trashedAt: try moveToTrash(entry.to)), at: 0)
                } else {
                    try FileManager.default.moveItem(at: entry.to, to: entry.from)
                    redo.insert(RedoEntry(entry: entry), at: 0)
                }
            } catch {
                throw UndoBatchError(undone: Array(journal[(index + 1)...]),
                                     remaining: Array(journal[...index]), redo: redo, cause: error)
            }
        }
        return redo
    }

    /// Does undone steps again, in their original order. Nothing is overwritten:
    /// if something new took an item's place, Redo stops there.
    static func redo(_ entries: [RedoEntry], moveToTrash: (URL) throws -> URL = trashOne) throws -> [FileJournalEntry] {
        var journal: [FileJournalEntry] = []
        for (index, step) in entries.enumerated() {
            let entry = step.entry
            do {
                switch entry.kind {
                case .trashed:
                    journal.append(FileJournalEntry(from: entry.from, to: try moveToTrash(entry.from), kind: .trashed))
                case .copied, .created:
                    // The Trash may have been emptied since.
                    guard let trashed = step.trashedAt, itemExists(trashed) else { throw FileOpsError.noLongerInTrash(entry.to.lastPathComponent) }
                    try FileManager.default.moveItem(at: trashed, to: entry.to)
                    journal.append(entry)
                case .moved, .staged:
                    try FileManager.default.moveItem(at: entry.from, to: entry.to)
                    journal.append(entry)
                }
            } catch {
                throw RedoBatchError(journal: journal, remaining: Array(entries[index...]), cause: error)
            }
        }
        return journal
    }

    static func rename(_ url: URL, to newName: String) throws -> URL {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.contains("/"), !name.contains(":") else {
            throw FileOpsError.invalidName
        }
        let dest = url.deletingLastPathComponent().appendingPathComponent(name)
        if name == url.lastPathComponent { return url }
        // A case-only rename finds its own file on case-insensitive volumes.
        let caseOnly = name.compare(url.lastPathComponent, options: [.caseInsensitive]) == .orderedSame
        if !caseOnly, FileManager.default.fileExists(atPath: dest.path) {
            throw FileOpsError.destinationExists(name)
        }
        try explainingLock(of: url) { try FileManager.default.moveItem(at: url, to: dest) }
        return dest
    }

    /// An app no longer finds its documents when this folder has another name or place.
    static func checkNotAppFolder(_ url: URL) throws {
        if let name = CloudDrive.appName(of: url) { throw FileOpsError.appFolder(name) }
    }

    /// macOS blames the permissions of the folder when an item in it is locked.
    static func explainingLock(of url: URL, _ change: () throws -> Void) throws {
        try checkNotAppFolder(url)
        do { try change() } catch {
            let locked = try? URL(fileURLWithPath: url.path).resourceValues(forKeys: [.isUserImmutableKey]).isUserImmutable
            throw locked == true ? FileOpsError.locked(url.lastPathComponent) : error
        }
    }

    @discardableResult
    static func newFolder(in dir: URL, named name: String) throws -> URL {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("/"), !trimmed.contains(":") else {
            throw FileOpsError.invalidName
        }
        let dest = dir.appendingPathComponent(trimmed)
        if FileManager.default.fileExists(atPath: dest.path) {
            throw FileOpsError.destinationExists(trimmed)
        }
        try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: false)
        return dest
    }

    /// Copies items next to themselves, named the way Finder does: “Report copy”, “Report copy 2”.
    static func duplicate(_ urls: [URL]) throws -> [FileJournalEntry] {
        try each(urls) { url in
            let dest = derivedDestination(for: url, suffix: L("copy"))
            try FileManager.default.copyItem(at: url, to: dest)
            return FileJournalEntry(from: url, to: dest, kind: .copied)
        }
    }

    /// Makes Finder aliases, which keep pointing at an item after it moves.
    static func makeAliases(_ urls: [URL]) throws -> [FileJournalEntry] {
        try each(urls) { url in
            let data = try url.bookmarkData(options: .suitableForBookmarkFile, includingResourceValuesForKeys: nil, relativeTo: nil)
            let dest = derivedDestination(for: url, suffix: L("alias"))
            try URL.writeBookmarkData(data, to: dest)
            return FileJournalEntry(from: dest, to: dest, kind: .created)
        }
    }

    /// Where an alias or symbolic link leads; nil for anything else. A missing
    /// target or an unmounted drive never prompts or mounts.
    static func aliasTarget(_ url: URL) -> URL? {
        guard (try? url.resourceValues(forKeys: [.isAliasFileKey]))?.isAliasFile == true else { return nil }
        return try? URL(resolvingAliasFileAt: url, options: [.withoutUI, .withoutMounting])
    }

    /// Puts the items into a new folder beside the first one.
    static func newFolder(containing urls: [URL], named name: String) throws -> [FileJournalEntry] {
        guard let first = urls.first else { return [] }
        // The same rules as for New Folder: an empty name would name the folder
        // after the one it is in, and a "/" would cut the name short.
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.contains("/"), !name.contains(":") else { throw FileOpsError.invalidName }
        let parent = first.deletingLastPathComponent()
        let folder = uniqueDestination(for: parent.appendingPathComponent(name, isDirectory: true), in: parent, isFolder: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        let created = FileJournalEntry(from: folder, to: folder, kind: .created)
        do { return [created] + (try move(urls, to: folder)) }
        catch let partial as TransferBatchError { throw TransferBatchError(journal: [created] + partial.journal, cause: partial.cause) }
        catch { throw TransferBatchError(journal: [created], cause: error) }
    }

    /// Creates an empty file under a name nothing else in the folder has.
    static func newFile(in dir: URL, named name: String) throws -> FileJournalEntry {
        let dest = uniqueDestination(for: dir.appendingPathComponent(name), in: dir, isFolder: false)
        try Data().write(to: dest, options: .withoutOverwriting)
        return FileJournalEntry(from: dest, to: dest, kind: .created)
    }

    /// Runs one step per item. If an item fails, the finished ones stay undoable.
    private static func each(_ urls: [URL], _ step: (URL) throws -> FileJournalEntry) throws -> [FileJournalEntry] {
        var journal: [FileJournalEntry] = []
        for url in urls {
            do { journal.append(try step(url)) }
            catch {
                if journal.isEmpty { throw error }
                throw TransferBatchError(journal: journal, cause: error)
            }
        }
        return journal
    }

    private static func derivedDestination(for url: URL, suffix: String) -> URL {
        let dir = url.enclosingFolder
        // A folder's name may contain dots that are not an extension.
        let ext = isPlainFolder(url) ? "" : url.pathExtension
        let base = ext.isEmpty ? url.listedFileName : url.deletingPathExtension().lastPathComponent
        let name = "\(base) \(suffix)" + (ext.isEmpty ? "" : ".\(ext)")
        var dest = dir.appendingPathComponent(name)
        var i = 2
        while itemExists(dest) {
            dest = dir.appendingPathComponent("\(base) \(suffix) \(i)" + (ext.isEmpty ? "" : ".\(ext)"))
            i += 1
        }
        return dest
    }

    /// Leaves out items inside another given folder: they go along with it.
    /// The tree view can select a folder and its contents together.
    static func withoutNested(_ urls: [URL]) -> [URL] {
        guard urls.count > 1 else { return urls }
        let selected = Set(urls.map(\.standardizedFileURL.path))
        return urls.filter { url in
            var parent = (url.standardizedFileURL.path as NSString).deletingLastPathComponent
            while parent != "/", !parent.isEmpty {
                if selected.contains(parent) { return false }
                parent = (parent as NSString).deletingLastPathComponent
            }
            return true
        }
    }

    /// Dropping copies between drives and moves within one, like Finder.
    /// `⌥` always copies and `⌘` always moves.
    static func dropCopies(_ urls: [URL], to dir: URL, option: Bool, command: Bool) -> Bool {
        if option { return true }
        if command { return false }
        guard let target = volume(of: dir) else { return false }
        return urls.contains { url in volume(of: url).map { !$0.isEqual(target) } ?? false }
    }

    private static func volume(of url: URL) -> NSObjectProtocol? {
        (try? url.resourceValues(forKeys: [.volumeIdentifierKey]))?.volumeIdentifier
    }

    /// Space a folder's contents take up, or the file itself when `url` is one.
    static func directorySize(_ url: URL, maxFiles: Int = 50_000) -> Int64 {
        measure(url, maxFiles: maxFiles).size
    }

    /// The same, saying whether everything was counted. A folder with more than
    /// `maxFiles` items is measured only that far, so its size is a lower bound
    /// and must not be shown as if it were exact.
    static func measure(_ url: URL, maxFiles: Int = 50_000) -> (size: Int64, complete: Bool) {
        var total: Int64 = 0
        var count = 0
        var complete = true
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .fileSizeKey, .isRegularFileKey]
        // The enumerator below finds nothing in a file.
        if let rv = try? url.resourceValues(forKeys: Set(keys)), rv.isRegularFile == true {
            return (Int64(rv.totalFileAllocatedSize ?? rv.fileSize ?? 0), true)
        }
        if let en = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: keys,
            options: [],
            errorHandler: { _, _ in true }
        ) {
            for case let fileURL as URL in en {
                count += 1
                // Also when the view that asked has gone: nobody waits for the rest.
                if count > maxFiles || (count % 256 == 0 && Task.isCancelled) { complete = false; break }
                guard let rv = try? fileURL.resourceValues(forKeys: Set(keys)), rv.isRegularFile == true else { continue }
                total += Int64(rv.totalFileAllocatedSize ?? rv.fileSize ?? 0)
            }
        }
        return (total, complete)
    }
}
