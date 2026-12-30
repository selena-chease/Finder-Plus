import Foundation

struct SyncResult: Codable, Hashable {
    var date: Date
    var copied: Int
    /// Items whose tags were brought up to date; nil when tags are not copied.
    var tagged: Int?
    /// Nil when the run succeeded.
    var error: String?
}

/// A saved one-way copy from a source folder to a target folder.
struct SyncAutomation: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var source: String
    var target: String
    /// rsync exclude patterns, matched at any depth.
    var excludes: [String] = [".git"]
    /// False copies the source folder itself into the target (Target/Source/…).
    var contentsOnly = false
    /// Leaves a file in the target alone when it is newer than the source.
    var keepNewer = false
    /// Gives every copy the Finder tags of its original. rsync leaves them out.
    var copyTags = false
    var lastResult: SyncResult?

    var sourceURL: URL { URL(fileURLWithPath: source, isDirectory: true) }
    var targetURL: URL { URL(fileURLWithPath: target, isDirectory: true) }
    /// The folder that receives the files.
    var destinationURL: URL {
        // Under the name rsync is given: that of the folder a link leads to.
        contentsOnly ? targetURL : targetURL.appendingPathComponent(sourceURL.resolvingSymlinksInPath().lastPathComponent, isDirectory: true)
    }

    static func parseExcludes(_ text: String) -> [String] {
        text.split(whereSeparator: { $0 == "," || $0.isNewline })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }
}

extension SyncAutomation {
    /// Syncs saved by earlier versions have no `copyTags`.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        source = try values.decode(String.self, forKey: .source)
        target = try values.decode(String.self, forKey: .target)
        excludes = try values.decode([String].self, forKey: .excludes)
        contentsOnly = try values.decode(Bool.self, forKey: .contentsOnly)
        keepNewer = try values.decode(Bool.self, forKey: .keepNewer)
        copyTags = try values.decodeIfPresent(Bool.self, forKey: .copyTags) ?? false
        lastResult = try values.decodeIfPresent(SyncResult.self, forKey: .lastResult)
    }
}

struct SyncError: LocalizedError, Equatable {
    let message: String
    var errorDescription: String? { message }
}

/// One rsync process. Files are only added or updated; nothing is deleted
/// from the target.
final class SyncJob: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var cancelled = false
    /// Items whose tags the last run changed in the target.
    private(set) var tagsUpdated = 0

    func cancel() {
        lock.lock()
        defer { lock.unlock() }
        cancelled = true
        if let process, process.isRunning { process.terminate() }
    }

    private var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    static func arguments(for automation: SyncAutomation) -> [String] {
        // `-K`: a folder that is a link to another place in the target is filled
        // there. Without it rsync puts a real folder where the link was.
        var args = ["-a", "-K", "-i"]
        // Twice: also lists what is already up to date, whose tags may have changed.
        if automation.copyTags { args.append("-i") }
        if automation.keepNewer { args.append("--update") }
        // FAT drives keep times to two seconds, so nearly every file looked
        // changed there and was copied again on each run.
        if keepsCoarseTimes(automation.targetURL) || keepsCoarseTimes(automation.sourceURL) { args.append("--modify-window=1") }
        args += automation.excludes.map { "--exclude=\($0)" }
        // Without the trailing slash rsync creates the source folder inside the target.
        let source = automation.sourceURL.resolvingSymlinksInPath().path
        args.append(automation.contentsOnly ? source + "/" : source)
        args.append(automation.targetURL.resolvingSymlinksInPath().path + "/")
        return args
    }

    private static func keepsCoarseTimes(_ url: URL) -> Bool {
        var info = statfs()
        guard statfs(url.resolvingSymlinksInPath().path, &info) == 0 else { return false }
        let type = withUnsafeBytes(of: info.f_fstypename) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return ["msdos", "exfat"].contains(type)
    }

    /// A folder of the source whose place in the target is taken by a file.
    /// rsync deletes that file to make the folder, and a sync is not to delete
    /// anything from the target. Only folders that both sides have are looked
    /// into, so this costs little next to the copying.
    static func clash(in automation: SyncAutomation) -> String? {
        let fm = FileManager.default
        let source = automation.sourceURL.resolvingSymlinksInPath()
        let target = automation.contentsOnly ? automation.targetURL.resolvingSymlinksInPath()
            : automation.targetURL.resolvingSymlinksInPath().appendingPathComponent(source.lastPathComponent, isDirectory: true)
        func excluded(_ name: String, _ path: String) -> Bool {
            automation.excludes.contains { pattern in
                let plain = pattern.hasSuffix("/") ? String(pattern.dropLast()) : pattern
                return plain.contains("/")
                    ? fnmatch(plain.hasPrefix("/") ? String(plain.dropFirst()) : plain, path, 0) == 0
                    : fnmatch(plain, name, 0) == 0
            }
        }
        var info = stat()
        // The folder itself, when it is copied into the target under its name.
        if !automation.contentsOnly, lstat(target.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG { return target.lastPathComponent }
        var open: [(URL, URL, String)] = [(source, target, "")]
        while let (from, to, path) = open.popLast() {
            guard let children = try? fm.contentsOfDirectory(at: from, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey]) else { continue }
            for child in children {
                let values = try? child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                guard values?.isDirectory == true, values?.isSymbolicLink != true else { continue }
                let name = child.lastPathComponent, inside = path.isEmpty ? name : path + "/" + name
                if excluded(name, inside) { continue }
                let place = to.appendingPathComponent(name)
                // Not there yet: nothing below it can be in the way.
                guard lstat(place.path, &info) == 0 else { continue }
                switch info.st_mode & S_IFMT {
                case S_IFDIR: open.append((child, place, inside))
                case S_IFLNK:
                    if isDirectory(place.resolvingSymlinksInPath()) { open.append((child, place, inside)) } else { return inside }
                default: return inside
                }
            }
        }
        return nil
    }

    /// Explains why an automation can't run, or returns nil if it can.
    static func problem(with automation: SyncAutomation) -> String? {
        guard automation.source.hasPrefix("/"), automation.target.hasPrefix("/") else {
            return L("Choose a source and a target folder.")
        }
        let source = automation.sourceURL.resolvingSymlinksInPath()
        let target = automation.targetURL.resolvingSymlinksInPath()
        guard isDirectory(source) else {
            return L("The source folder “\(source.labelName)” isn’t available.")
        }
        // An unplugged drive must not be mistaken for a leftover folder in
        // /Volumes, which would fill the startup disk.
        guard isDirectory(target), !isUnmountedVolumePath(target) else {
            return L("The target folder “\(target.labelName)” isn’t available. Check that its drive is connected.")
        }
        let sourceID = fileID(source)
        if !automation.contentsOnly, fileID(source.deletingLastPathComponent()) == fileID(target) {
            return L("The source folder is already in the target folder.")
        }
        var ancestor = target
        while true {
            if fileID(ancestor) == sourceID {
                return L("The target can’t be the source folder or a folder inside it.")
            }
            if ancestor.path == "/" { return nil }
            ancestor.deleteLastPathComponent()
        }
    }

    /// Blocks until rsync exits and returns the number of files copied.
    func run(_ automation: SyncAutomation) throws -> Int {
        if let problem = Self.problem(with: automation) { throw SyncError(message: problem) }
        if let name = Self.clash(in: automation) {
            throw SyncError(message: L("“\(name)” is a folder in the source and a file in the target. A sync deletes nothing from the target: rename or move one of the two."))
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/rsync")
        process.arguments = Self.arguments(for: automation)
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = FileHandle.nullDevice

        lock.lock()
        if cancelled {
            lock.unlock()
            throw CancellationError()
        }
        do { try process.run() } catch {
            lock.unlock()
            throw error
        }
        self.process = process
        lock.unlock()

        // Both pipes are drained at once so neither can fill up and stall rsync.
        var errorData = Data()
        let group = DispatchGroup()
        DispatchQueue.global(qos: .userInitiated).async(group: group) {
            errorData = err.fileHandleForReading.readDataToEndOfFile()
        }
        var copied = 0
        var listed: [String] = []
        var pending = Data()
        while true {
            let chunk = out.fileHandleForReading.availableData
            if chunk.isEmpty { break }
            pending.append(chunk)
            while let newline = pending.firstIndex(of: 0x0A) {
                let line = pending[pending.startIndex..<newline]
                // Itemized lines for transferred files start with ">f".
                if line.starts(with: [0x3E, 0x66]) { copied += 1 }
                if automation.copyTags, let path = Self.listedPath(line) { listed.append(path) }
                pending = Data(pending[(newline + 1)...])
            }
        }
        group.wait()
        process.waitUntilExit()

        if isCancelled { throw CancellationError() }
        let finished = [0, 23, 24].contains(process.terminationStatus)
        let untagged = finished ? try copyTags(of: listed, for: automation) : []
        guard process.terminationStatus == 0 else {
            throw SyncError(message: Self.failureMessage(String(decoding: errorData, as: UTF8.self),
                                                         status: process.terminationStatus))
        }
        if let first = untagged.first {
            let more = untagged.count > 1 ? " " + L("(and \(untagged.count - 1) more)") : ""
            throw SyncError(message: L("Some tags were not copied: ") + first + more)
        }
        return copied
    }

    // MARK: Tags

    /// The path in an itemized line such as `>f+++++++ folder/file.txt`. Only
    /// files and folders are of interest; rsync writes odd bytes as `\#012`.
    static func listedPath(_ line: Data) -> String? {
        let line = Array(line)
        guard line.count > 10, line[9] == 0x20, [0x66, 0x64].contains(line[1]),
              [0x2E, 0x3C, 0x3E, 0x63, 0x68].contains(line[0]) else { return nil }
        var path: [UInt8] = []
        var index = 10
        while index < line.count {
            if line[index] == 0x5C, index + 4 < line.count, line[index + 1] == 0x23,
               let byte = UInt8(String(decoding: line[(index + 2)...(index + 4)], as: UTF8.self), radix: 8) {
                path.append(byte)
                index += 5
            } else {
                path.append(line[index])
                index += 1
            }
        }
        return String(decoding: path, as: UTF8.self)
    }

    /// Copies the tags of everything rsync looked at. Excluded items and those kept
    /// because they are newer in the target are not in its list. Returns the
    /// names of items whose tags could not be written.
    private func copyTags(of listed: [String], for automation: SyncAutomation) throws -> [String] {
        guard automation.copyTags else { return [] }
        let source = automation.sourceURL.resolvingSymlinksInPath()
        let from = (automation.contentsOnly ? source : source.deletingLastPathComponent()).path
        let to = automation.targetURL.resolvingSymlinksInPath().path
        var failed: [String] = []
        // The target folder itself keeps its own tags.
        for path in listed where path != "./" {
            if isCancelled { throw CancellationError() }
            do {
                if try Self.copyTags(from: from + "/" + path, to: to + "/" + path) { tagsUpdated += 1 }
            } catch { failed.append((path as NSString).lastPathComponent) }
        }
        return failed
    }

    /// Returns whether the copy's tags had to change.
    private static func copyTags(from source: String, to copy: String) throws -> Bool {
        var info = stat()
        // Gone since, or not copied: rsync has reported that.
        guard lstat(source, &info) == 0, lstat(copy, &info) == 0 else { return false }
        let wanted = try tags(at: source)
        guard try wanted != tags(at: copy) else { return false }
        func write() -> Bool {
            guard let wanted else { return removexattr(copy, FinderTag.attribute, XATTR_NOFOLLOW) == 0 }
            return wanted.withUnsafeBytes { setxattr(copy, FinderTag.attribute, $0.baseAddress, $0.count, 0, XATTR_NOFOLLOW) } == 0
        }
        if write() { return true }
        // A read-only copy opens up for a moment.
        guard errno == EACCES, chmod(copy, info.st_mode | S_IWUSR) == 0 else { throw POSIXError(.EIO) }
        defer { chmod(copy, info.st_mode) }
        guard write() else { throw POSIXError(.EIO) }
        return true
    }

    /// The stored tags with their colours, or nil if there are none.
    private static func tags(at path: String) throws -> Data? {
        let size = getxattr(path, FinderTag.attribute, nil, 0, 0, XATTR_NOFOLLOW)
        if size < 0 {
            if errno == ENOATTR || errno == ENOTSUP { return nil }
            throw POSIXError(.EIO)
        }
        var data = Data(count: size)
        let read = data.withUnsafeMutableBytes { getxattr(path, FinderTag.attribute, $0.baseAddress, $0.count, 0, XATTR_NOFOLLOW) }
        guard read == size else { throw POSIXError(.EIO) }
        // Removing the last tag can leave an empty list behind.
        let list = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String]
        return list?.isEmpty == true || data.isEmpty ? nil : data
    }

    private static func failureMessage(_ output: String, status: Int32) -> String {
        let lines = output.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
        guard let first = lines.first else { return L("rsync stopped with code \(status).") }
        let detail = first.replacingOccurrences(of: #"^rsync(\(\d+\))?: (error: )?"#, with: "", options: .regularExpression)
        let more = lines.count > 1 ? " " + L("(and \(lines.count - 1) more)") : ""
        // 23 and 24: rsync finished but had to leave some files out.
        let prefix = status == 23 || status == 24 ? L("Some files were not copied: ") : L("Sync failed: ")
        return prefix + String(detail.prefix(300)) + more
    }

    private static func isDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }

    private static func isUnmountedVolumePath(_ url: URL) -> Bool {
        guard url.path.hasPrefix("/Volumes/") else { return false }
        var volume = stat(), parent = stat()
        let root = "/Volumes/" + url.pathComponents[2]
        guard stat(root, &volume) == 0, stat("/Volumes", &parent) == 0 else { return true }
        return volume.st_dev == parent.st_dev
    }

    /// Device and inode, so differently spelled paths to one folder match.
    private static func fileID(_ url: URL) -> String? {
        var info = stat()
        guard stat(url.path, &info) == 0 else { return nil }
        return "\(info.st_dev):\(info.st_ino)"
    }
}

/// Running syncs, shared by the tool page and the Home widget in all windows.
@MainActor
final class SyncRunner: ObservableObject {
    static let shared = SyncRunner()
    @Published private var jobs: [UUID: SyncJob] = [:]

    func isRunning(_ id: UUID) -> Bool { jobs[id] != nil }

    func run(_ automation: SyncAutomation, store: AppStore) {
        let id = automation.id
        guard jobs[id] == nil else { return }
        let job = SyncJob()
        jobs[id] = job
        Task {
            // A long copy gets its own thread instead of a concurrency pool one.
            let outcome: Result<Int, Error> = await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    continuation.resume(returning: Result { try job.run(automation) })
                }
            }
            jobs[id] = nil
            guard let index = store.syncAutomations.firstIndex(where: { $0.id == id }) else { return }
            switch outcome {
            case .success(let copied):
                store.syncAutomations[index].lastResult = SyncResult(date: .now, copied: copied,
                                                                             tagged: automation.copyTags ? job.tagsUpdated : nil)
            case .failure(let error):
                let message = error is CancellationError ? L("Stopped before finishing.") : error.localizedDescription
                store.syncAutomations[index].lastResult = SyncResult(date: .now, copied: 0, error: message)
            }
        }
    }

    func cancel(_ id: UUID) { jobs[id]?.cancel() }
    func cancelAll() { jobs.values.forEach { $0.cancel() } }
}
