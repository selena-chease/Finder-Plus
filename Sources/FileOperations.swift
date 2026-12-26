import Foundation
import AppKit

enum ConflictResolution: String, CaseIterable {
    case keepBoth
    case replace
    case skip
}

enum FileOpsError: LocalizedError {
    case destinationExists(String)
    case invalidName
    case archiveFailed(String)
    case cancelled

    var errorDescription: String? {
        switch self {
        case .destinationExists(let name): return "An item named “\(name)” already exists at the destination."
        case .invalidName: return "That name can’t be used."
        case .archiveFailed(let name): return "Couldn’t process the archive for “\(name)”."
        case .cancelled: return "Transfer cancelled."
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

    static func copy(
        _ urls: [URL],
        to dir: URL,
        resolution: ConflictResolution = .keepBoth,
        cancelFlag: CancellationFlag? = nil,
        onProgress: ((Int, Int, String) -> Void)? = nil
    ) throws -> [URL] {
        let fm = FileManager.default
        var copied: [URL] = []
        for (idx, url) in urls.enumerated() {
            if cancelFlag?.isCancelled == true { throw FileOpsError.cancelled }
            onProgress?(idx + 1, urls.count, url.displayName)
            let direct = dir.appendingPathComponent(url.lastPathComponent)
            let exists = fm.fileExists(atPath: direct.path)
            let dest: URL
            if exists {
                switch resolution {
                case .skip:
                    continue
                case .replace:
                    try fm.trashItem(at: direct, resultingItemURL: nil)
                    dest = direct
                case .keepBoth:
                    dest = uniqueDestination(for: url, in: dir)
                }
            } else {
                dest = direct
            }
            try fm.copyItem(at: url, to: dest)
            copied.append(dest)
        }
        return copied
    }

    @discardableResult
    static func move(
        _ urls: [URL],
        to dir: URL,
        resolution: ConflictResolution = .keepBoth,
        cancelFlag: CancellationFlag? = nil,
        onProgress: ((Int, Int, String) -> Void)? = nil
    ) throws -> [(from: URL, to: URL)] {
        let fm = FileManager.default
        var moved: [(from: URL, to: URL)] = []
        for (idx, url) in urls.enumerated() {
            if cancelFlag?.isCancelled == true { throw FileOpsError.cancelled }
            onProgress?(idx + 1, urls.count, url.displayName)
            guard url.deletingLastPathComponent().standardizedFileURL != dir.standardizedFileURL else { continue }
            let direct = dir.appendingPathComponent(url.lastPathComponent)
            let exists = fm.fileExists(atPath: direct.path)
            let dest: URL
            if exists {
                switch resolution {
                case .skip:
                    continue
                case .replace:
                    try fm.trashItem(at: direct, resultingItemURL: nil)
                    dest = direct
                case .keepBoth:
                    dest = uniqueDestination(for: url, in: dir)
                }
            } else {
                dest = direct
            }
            try fm.moveItem(at: url, to: dest)
            moved.append((url, dest))
        }
        return moved
    }

    @discardableResult
    static func trash(_ urls: [URL]) throws -> [(from: URL, to: URL)] {
        var trashed: [(from: URL, to: URL)] = []
        for url in urls {
            var resulting: NSURL?
            try FileManager.default.trashItem(at: url, resultingItemURL: &resulting)
            if let dest = resulting as URL? {
                trashed.append((url, dest))
            }
        }
        return trashed
    }

    static func undo(_ journal: [(from: URL, to: URL)]) throws {
        for entry in journal.reversed() {
            if FileManager.default.fileExists(atPath: entry.to.path) {
                try FileManager.default.moveItem(at: entry.to, to: entry.from)
            }
        }
    }

    static func rename(_ url: URL, to newName: String) throws -> URL {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.contains("/"), !name.contains(":") else {
            throw FileOpsError.invalidName
        }
        let dest = url.deletingLastPathComponent().appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: dest.path) {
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
        try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
        guard Shell.run("/usr/bin/ditto", ["-x", "-k", url.path, dest.path]) != nil else {
            throw FileOpsError.archiveFailed(url.lastPathComponent)
        }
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
