import Foundation

struct SyncResult: Codable, Hashable {
    var date: Date
    var copied: Int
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
    var lastResult: SyncResult?

    var sourceURL: URL { URL(fileURLWithPath: source, isDirectory: true) }
    var targetURL: URL { URL(fileURLWithPath: target, isDirectory: true) }
    /// The folder that receives the files.
    var destinationURL: URL {
        contentsOnly ? targetURL : targetURL.appendingPathComponent(sourceURL.lastPathComponent, isDirectory: true)
    }

    static func parseExcludes(_ text: String) -> [String] {
        text.split(whereSeparator: { $0 == "," || $0.isNewline })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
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
        var args = ["-a", "-i"]
        if automation.keepNewer { args.append("--update") }
        args += automation.excludes.map { "--exclude=\($0)" }
        // Without the trailing slash rsync creates the source folder inside the target.
        let source = automation.sourceURL.resolvingSymlinksInPath().path
        args.append(automation.contentsOnly ? source + "/" : source)
        args.append(automation.targetURL.resolvingSymlinksInPath().path + "/")
        return args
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
        var pending = Data()
        while true {
            let chunk = out.fileHandleForReading.availableData
            if chunk.isEmpty { break }
            pending.append(chunk)
            while let newline = pending.firstIndex(of: 0x0A) {
                // Itemized lines for transferred files start with ">f".
                if pending[pending.startIndex..<newline].starts(with: [0x3E, 0x66]) { copied += 1 }
                pending = Data(pending[(newline + 1)...])
            }
        }
        group.wait()
        process.waitUntilExit()

        if isCancelled { throw CancellationError() }
        guard process.terminationStatus == 0 else {
            throw SyncError(message: Self.failureMessage(String(decoding: errorData, as: UTF8.self),
                                                         status: process.terminationStatus))
        }
        return copied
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
                store.syncAutomations[index].lastResult = SyncResult(date: .now, copied: copied)
            case .failure(let error):
                let message = error is CancellationError ? L("Stopped before finishing.") : error.localizedDescription
                store.syncAutomations[index].lastResult = SyncResult(date: .now, copied: 0, error: message)
            }
        }
    }

    func cancel(_ id: UUID) { jobs[id]?.cancel() }
    func cancelAll() { jobs.values.forEach { $0.cancel() } }
}
