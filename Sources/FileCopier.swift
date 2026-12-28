import Foundation
import Darwin

/// Adds up the bytes of a transfer. Used from the one thread that does the copying.
final class TransferMeter {
    private(set) var done: Int64 = 0
    let total: Int64
    private let report: (Int64, Int64, String) -> Void

    init(total: Int64, report: @escaping (Int64, Int64, String) -> Void) {
        self.total = total
        self.report = report
    }

    /// Never goes back or past the total, even if files changed since they were measured.
    func advance(to bytes: Int64, name: String) {
        done = max(done, min(bytes, total))
        if total > 0 { report(done, total, name) }
    }
}

/// Copies files and folders like `FileManager`, but reports every megabyte and
/// can stop in the middle of a file. What was copied before a failure or a
/// cancel is removed again, so a half-finished copy never stays behind.
struct FileCopier {
    var cancelFlag: CancellationFlag?
    var meter: TransferMeter?

    private struct Entry {
        let source: String
        let copy: String
        let isFolder: Bool
    }

    // MARK: Copy and move

    func copy(_ source: URL, to dest: URL) throws {
        _ = try copyTree(source.path, to: dest.path, variant: "Copy")
    }

    /// Between drives the original goes only once everything is copied. Within
    /// a drive this is a rename.
    func move(_ source: URL, to dest: URL) throws {
        guard Self.crossesVolumes(source, to: dest.deletingLastPathComponent()) else {
            try FileOps.explainingLock(of: source) { try FileManager.default.moveItem(at: source, to: dest) }
            return
        }
        // Found out now rather than after copying gigabytes.
        try checkRemovable(source.path, to: dest.path)
        let entries = try copyTree(source.path, to: dest.path, variant: "Move")
        // Children come after their folder, so backwards they go first. Only what
        // was copied is removed: a file added meanwhile keeps its folder.
        for entry in entries.reversed() {
            if entry.isFolder { unlink(entry.source + "/.DS_Store") }
            guard (entry.isFolder ? rmdir(entry.source) : unlink(entry.source)) == 0 || errno == ENOENT else {
                throw Self.error(errno, entry.source, entry.copy, variant: "Remove")
            }
        }
    }

    static func crossesVolumes(_ source: URL, to folder: URL) -> Bool {
        var from = stat(), to = stat()
        guard lstat(source.path, &from) == 0, stat(folder.path, &to) == 0 else { return false }
        return from.st_dev != to.st_dev
    }

    /// The bytes in a file or folder.
    static func size(of url: URL, cancelFlag: CancellationFlag? = nil) throws -> Int64 {
        var total: Int64 = 0
        try walk(url.path, cancelFlag: cancelFlag) { _, info, _ in
            if info.st_mode & S_IFMT == S_IFREG { total += Int64(info.st_size) }
        }
        return total
    }

    // MARK: Steps

    private func copyTree(_ source: String, to dest: String, variant: String) throws -> [Entry] {
        var made: [Entry] = []
        do {
            try copyItem(source, to: dest, variant: variant, made: &made)
        } catch {
            Self.discard(made)
            throw error
        }
        return made
    }

    private func copyItem(_ source: String, to dest: String, variant: String, made: inout [Entry]) throws {
        var info = stat(), taken = stat()
        guard lstat(source, &info) == 0 else { throw Self.error(errno, source, dest, variant: variant) }
        guard lstat(dest, &taken) != 0 else { throw Self.error(EEXIST, source, dest, variant: variant) }
        guard info.st_mode & S_IFMT == S_IFDIR else {
            try copyFile(source, to: dest, size: Int64(info.st_size), variant: variant)
            made.append(Entry(source: source, copy: dest, isFolder: false))
            return
        }
        guard mkdir(dest, 0o700) == 0 else { throw Self.error(errno, source, dest, variant: variant) }
        made.append(Entry(source: source, copy: dest, isFolder: true))
        for name in try FileManager.default.contentsOfDirectory(atPath: source) {
            if cancelFlag?.isCancelled == true { throw FileOpsError.cancelled }
            try copyItem(source + "/" + name, to: dest + "/" + name, variant: variant, made: &made)
        }
        // Dates, permissions, tags and locks come last: filling the folder
        // would change its date, and a read-only one could not be filled.
        let from = open(source, O_RDONLY), to = open(dest, O_RDONLY)
        defer { if from >= 0 { close(from) }; if to >= 0 { close(to) } }
        guard from >= 0, to >= 0, fcopyfile(from, to, nil, copyfile_flags_t(COPYFILE_METADATA)) == 0 else {
            throw Self.error(errno, source, dest, variant: variant)
        }
    }

    private final class Context {
        let meter: TransferMeter?
        let cancelFlag: CancellationFlag?
        let start: Int64
        let name: String
        var failure: Int32?
        init(_ copier: FileCopier, name: String) {
            meter = copier.meter
            cancelFlag = copier.cancelFlag
            start = copier.meter?.done ?? 0
            self.name = name
        }
    }

    /// A file or a link itself. On one APFS drive this makes an instant clone.
    private func copyFile(_ source: String, to dest: String, size: Int64, variant: String) throws {
        guard let state = copyfile_state_alloc() else { throw Self.error(ENOMEM, source, dest, variant: variant) }
        defer { copyfile_state_free(state) }
        let context = Context(self, name: (source as NSString).lastPathComponent)
        let callback: copyfile_callback_t = { what, stage, state, _, _, info in
            let code = errno
            guard what == COPYFILE_COPY_DATA, let state, let info else { return COPYFILE_CONTINUE }
            let context = Unmanaged<Context>.fromOpaque(info).takeUnretainedValue()
            // Going on after a failed read or write would try it again for ever.
            if stage == COPYFILE_ERR {
                context.failure = code
                return COPYFILE_QUIT
            }
            if context.cancelFlag?.isCancelled == true { return COPYFILE_QUIT }
            var copied: off_t = 0
            copyfile_state_get(state, UInt32(COPYFILE_STATE_COPIED), &copied)
            context.meter?.advance(to: context.start + Int64(copied), name: context.name)
            return COPYFILE_CONTINUE
        }
        copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CB), unsafeBitCast(callback, to: UnsafeRawPointer.self))
        copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CTX), Unmanaged.passUnretained(context).toOpaque())
        // Sparse: an empty stretch of a disk image must not fill the other drive.
        let flags = copyfile_flags_t(COPYFILE_CLONE) | copyfile_flags_t(COPYFILE_ACL) | copyfile_flags_t(COPYFILE_DATA_SPARSE)
        let result = withExtendedLifetime(context) { copyfile(source, dest, state, flags) }
        let code = context.failure ?? errno
        guard result == 0 else {
            // The name was free a moment ago, so whatever is there is our own partial copy.
            if code != EEXIST { Self.discard([Entry(source: source, copy: dest, isFolder: false)]) }
            if context.failure == nil, cancelFlag?.isCancelled == true { throw FileOpsError.cancelled }
            throw Self.error(code, source, dest, variant: variant)
        }
        meter?.advance(to: context.start + size, name: context.name)
    }

    /// Removes copies made here, also locked and read-only ones, and nothing else.
    private static func discard(_ made: [Entry]) {
        for entry in made {
            lchflags(entry.copy, 0)
            if entry.isFolder { chmod(entry.copy, 0o700) }
        }
        for entry in made.reversed() { _ = entry.isFolder ? rmdir(entry.copy) : unlink(entry.copy) }
    }

    /// Throws if some item could be copied but then not removed.
    private func checkRemovable(_ source: String, to dest: String) throws {
        let locked = UInt32(UF_IMMUTABLE | UF_APPEND) | UInt32(SF_IMMUTABLE | SF_APPEND | SF_RESTRICTED)
        func refuse(_ path: String) -> Error { Self.error(EPERM, path, dest, variant: "Move") }
        guard access((source as NSString).deletingLastPathComponent, W_OK) == 0 else { throw refuse(source) }
        try Self.walk(source, cancelFlag: cancelFlag) { path, info, names in
            if info.st_flags & locked != 0 { throw refuse(path) }
            if !names.isEmpty, access(path, W_OK | X_OK) != 0 { throw refuse(path) }
        }
    }

    /// Visits an item and everything in it, with the names inside each folder.
    private static func walk(_ root: String, cancelFlag: CancellationFlag?, visit: (String, stat, [String]) throws -> Void) throws {
        var waiting = [root]
        while let path = waiting.popLast() {
            if cancelFlag?.isCancelled == true { throw FileOpsError.cancelled }
            var info = stat()
            // Copying reports what is missing or unreadable.
            guard lstat(path, &info) == 0 else { continue }
            let isFolder = info.st_mode & S_IFMT == S_IFDIR
            let names = isFolder ? (try? FileManager.default.contentsOfDirectory(atPath: path)) ?? [] : []
            try visit(path, info, names)
            waiting += names.map { path + "/" + $0 }
        }
    }

    /// The same error, with the same wording, that `FileManager` gives.
    private static func error(_ code: Int32, _ source: String, _ dest: String, variant: String) -> Error {
        let kind: CocoaError.Code
        switch code {
        case ENOENT: kind = .fileNoSuchFile
        case EACCES, EPERM: kind = access(source, R_OK) == 0 ? .fileWriteNoPermission : .fileReadNoPermission
        case EEXIST: kind = .fileWriteFileExists
        case ENOSPC, EDQUOT: kind = .fileWriteOutOfSpace
        case EROFS: kind = .fileWriteVolumeReadOnly
        case ENAMETOOLONG, EILSEQ: kind = .fileWriteInvalidFileName
        default: kind = .fileWriteUnknown
        }
        return NSError(domain: NSCocoaErrorDomain, code: kind.rawValue, userInfo: [
            NSFilePathErrorKey: source, "NSDestinationFilePath": dest, "NSUserStringVariant": [variant],
            NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(code)),
        ])
    }
}
