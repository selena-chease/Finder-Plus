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

    var errorDescription: String? {
        switch self {
        case .destinationExists(let name): return L("An item named “\(name)” already exists at the destination.")
        case .invalidName: return L("That name can’t be used.")
        case .archiveFailed(let name): return L("Couldn’t process the archive for “\(name)”.")
        case .trashLocationUnavailable(let name): return L("macOS did not report the Trash location for \(name). Restore it manually from Trash.")
        case .cancelled: return L("Transfer cancelled.")
        case .wouldReplaceSource(let name): return L("“\(name)” can’t replace a folder that contains it.")
        case .intoItself(let name): return L("“\(name)” can’t be copied or moved into itself.")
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

/// An Undo that stopped early. `remaining` can be undone again later.
struct UndoBatchError: LocalizedError {
    let undone: [FileJournalEntry]
    let remaining: [FileJournalEntry]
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
        let result = data.withUnsafeBytes {
            setxattr(url.path, attribute, $0.baseAddress, $0.count, 0, XATTR_NOFOLLOW)
        }
        guard result == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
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
    static func uniqueDestination(for url: URL, in dir: URL) -> URL {
        let fm = FileManager.default
        var dest = dir.appendingPathComponent(url.lastPathComponent)
        guard fm.fileExists(atPath: dest.path) else { return dest }
        let base = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension
        var i = 2
        repeat {
            let name = ext.isEmpty ? "\(base) \(i)" : "\(base) \(i).\(ext)"
            dest = dir.appendingPathComponent(name)
            i += 1
        } while fm.fileExists(atPath: dest.path)
        return dest
    }

    static func detectConflicts(urls: [URL], destination dir: URL) -> [URL] {
        let fm = FileManager.default
        return urls.filter { url in
            guard url.deletingLastPathComponent().standardizedFileURL != dir.standardizedFileURL else { return false }
            let dest = dir.appendingPathComponent(url.lastPathComponent)
            return fm.fileExists(atPath: dest.path)
        }
    }

    /// Copies items and returns the journal needed to undo them.
    /// Throws `TransferBatchError` if some items finished before the failure.
    static func copy(
        _ urls: [URL],
        to dir: URL,
        resolution: ConflictResolution = .keepBoth,
        cancelFlag: CancellationFlag? = nil,
        moveToTrash: (URL) throws -> URL = trashOne,
        onProgress: ((Int, Int, String) -> Void)? = nil
    ) throws -> [FileJournalEntry] {
        try transfer(urls, to: dir, kind: .copied, resolution: resolution, cancelFlag: cancelFlag,
                     moveToTrash: moveToTrash, onProgress: onProgress)
    }

    /// Moves items and returns the journal needed to undo them.
    /// Throws `TransferBatchError` if some items finished before the failure.
    @discardableResult
    static func move(
        _ urls: [URL],
        to dir: URL,
        resolution: ConflictResolution = .keepBoth,
        cancelFlag: CancellationFlag? = nil,
        moveToTrash: (URL) throws -> URL = trashOne,
        onProgress: ((Int, Int, String) -> Void)? = nil
    ) throws -> [FileJournalEntry] {
        try transfer(urls, to: dir, kind: .moved, resolution: resolution, cancelFlag: cancelFlag,
                     moveToTrash: moveToTrash, onProgress: onProgress)
    }

    private static func transfer(
        _ urls: [URL],
        to dir: URL,
        kind: FileJournalEntry.Kind,
        resolution: ConflictResolution,
        cancelFlag: CancellationFlag?,
        moveToTrash: (URL) throws -> URL,
        onProgress: ((Int, Int, String) -> Void)?
    ) throws -> [FileJournalEntry] {
        let fm = FileManager.default
        var journal: [FileJournalEntry] = []
        do {
            for (idx, url) in urls.enumerated() {
                if cancelFlag?.isCancelled == true { throw FileOpsError.cancelled }
                onProgress?(idx + 1, urls.count, url.displayName)
                let sameFolder = url.deletingLastPathComponent().standardizedFileURL == dir.standardizedFileURL
                if kind == .moved && sameFolder { continue }
                try checkNotIntoItself(url, destination: dir)
                var dest = dir.appendingPathComponent(url.lastPathComponent)
                var replaced: FileJournalEntry?
                if fm.fileExists(atPath: dest.path) {
                    switch resolution {
                    case .skip:
                        continue
                    case .replace where !sameFolder:
                        try checkReplaceable(dest, source: url)
                        replaced = FileJournalEntry(from: dest, to: try moveToTrash(dest), kind: .trashed)
                    case .replace, .keepBoth:
                        // Replacing an item with itself would trash the source.
                        dest = uniqueDestination(for: url, in: dir)
                    }
                }
                do {
                    if kind == .copied { try fm.copyItem(at: url, to: dest) }
                    else { try fm.moveItem(at: url, to: dest) }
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
        } catch {
            if journal.isEmpty { throw error }
            throw TransferBatchError(journal: journal, cause: error)
        }
        return journal
    }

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
    private static func itemExists(_ url: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: url.path)) != nil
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
        try FileManager.default.trashItem(at: url, resultingItemURL: &resulting)
        guard let dest = resulting as URL? else {
            throw FileOpsError.trashLocationUnavailable(url.lastPathComponent)
        }
        return dest
    }

    /// Reverses a journal, newest step first. Throws `UndoBatchError` with the
    /// steps that are still outstanding.
    static func undo(_ journal: [FileJournalEntry], moveToTrash: (URL) throws -> URL = trashOne) throws {
        for (index, entry) in journal.enumerated().reversed() {
            guard itemExists(entry.to) else { continue }
            do {
                if entry.kind == .copied { _ = try moveToTrash(entry.to) }
                else { try FileManager.default.moveItem(at: entry.to, to: entry.from) }
            } catch {
                throw UndoBatchError(undone: Array(journal[(index + 1)...]),
                                     remaining: Array(journal[...index]), cause: error)
            }
        }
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
        try FileManager.default.moveItem(at: url, to: dest)
        return dest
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

    static func compress(_ urls: [URL]) throws -> [URL] {
        var archives: [URL] = []
        for url in urls {
            let baseName = url.deletingPathExtension().lastPathComponent + ".zip"
            let probe = url.deletingLastPathComponent().appendingPathComponent(baseName)
            let dest = uniqueDestination(for: probe, in: url.deletingLastPathComponent())
            guard Shell.run("/usr/bin/ditto", ["-c", "-k", "--sequesterRsrc", "--keepParent", url.path, dest.path]) != nil else {
                throw FileOpsError.archiveFailed(url.lastPathComponent)
            }
            archives.append(dest)
        }
        return archives
    }

    @discardableResult
    static func extract(_ url: URL) throws -> URL {
        let dir = url.deletingLastPathComponent()
            .appendingPathComponent(url.deletingPathExtension().lastPathComponent, isDirectory: true)
        let dest = uniqueDestination(for: dir, in: url.deletingLastPathComponent())
        let source = url.resolvingSymlinksInPath()
        let quarantine = try ArchiveQuarantine.read(from: url) ?? ArchiveQuarantine.read(from: source)
        let fm = FileManager.default
        // Do not publish the extracted tree until quarantine propagation has
        // succeeded. The private stage is removed on success or failure.
        let stage = dir.deletingLastPathComponent().appendingPathComponent(".finderplus-extract-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stage, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: stage) }
        let output = stage.appendingPathComponent("contents", isDirectory: true)
        try fm.createDirectory(at: output, withIntermediateDirectories: false)
        guard Shell.run("/usr/bin/ditto", ["-x", "-k", source.path, output.path]) != nil else {
            throw FileOpsError.archiveFailed(url.lastPathComponent)
        }
        if let quarantine { try ArchiveQuarantine.propagate(quarantine, to: output) }
        try fm.moveItem(at: output, to: dest)
        return dest
    }

    static func directorySize(_ url: URL, maxFiles: Int = 50_000) -> Int64 {
        var total: Int64 = 0
        var count = 0
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .fileSizeKey, .isRegularFileKey]
        if let en = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: keys,
            options: [],
            errorHandler: { _, _ in true }
        ) {
            for case let fileURL as URL in en {
                count += 1
                if count > maxFiles { break }
                guard let rv = try? fileURL.resourceValues(forKeys: Set(keys)), rv.isRegularFile == true else { continue }
                total += Int64(rv.totalFileAllocatedSize ?? rv.fileSize ?? 0)
            }
        }
        return total
    }
}
