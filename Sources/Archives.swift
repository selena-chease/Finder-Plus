import Foundation

/// Archive formats macOS can unpack with its own tools.
enum ArchiveFormat {
    case zip
    /// Everything the system's `tar` reads: tar in any compression, and 7z.
    case tar
    case gzip, bzip2

    private static let tarSuffixes = [".tar.gz", ".tar.bz2", ".tar.xz", ".tar.zst", ".tar", ".tgz", ".tbz", ".tbz2", ".txz", ".7z"]

    /// The last part of every ending above: what any archive's name ends with.
    private static let endings = [".zip", ".gz", ".bz2", ".xz", ".zst", ".tar", ".tgz", ".tbz", ".tbz2", ".txz", ".7z"]

    /// The format and the name without its archive ending, or nil for other files.
    static func detect(_ url: URL) -> (format: ArchiveFormat, base: String)? {
        let name = url.lastPathComponent
        // Asked for every file listed, so the name is lowered once and not per ending.
        let lowered = name.lowercased()
        guard endings.contains(where: lowered.hasSuffix) else { return nil }
        func base(_ suffix: String) -> String? {
            guard name.count > suffix.count, lowered.hasSuffix(suffix) else { return nil }
            return String(name.dropLast(suffix.count))
        }
        if let base = base(".zip") { return (.zip, base) }
        // `.tar.gz` has to be tried before `.gz`.
        for suffix in tarSuffixes { if let base = base(suffix) { return (.tar, base) } }
        if let base = base(".gz") { return (.gzip, base) }
        if let base = base(".bz2") { return (.bzip2, base) }
        return nil
    }

    static func isArchive(_ url: URL) -> Bool { detect(url) != nil }
}

private enum ArchiveTool {
    /// Without a UTF-8 locale `tar` refuses or garbles names with accents. The
    /// system's `tar` has no zstd of its own and runs the `zstd` program for
    /// `.tar.zst`, which is only there once installed, as with Homebrew.
    private static let environment = ["LC_ALL": "en_US.UTF-8", "PATH": "/usr/bin:/bin:/opt/homebrew/bin:/usr/local/bin"]

    /// Large archives take long, so there is no time limit.
    static func run(_ path: String, _ arguments: [String], output: FileHandle? = nil) -> Bool {
        let process = make(path, arguments)
        process.standardOutput = output ?? FileHandle.nullDevice
        do { try process.run() } catch { return false }
        Unfinished.running(process)
        defer { Unfinished.finished(process) }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }

    /// The first lines a tool prints; it is stopped once there are enough.
    static func lines(_ path: String, _ arguments: [String], limit: Int) -> [String]? {
        let process = make(path, arguments)
        let pipe = Pipe()
        process.standardOutput = pipe
        do { try process.run() } catch { return nil }
        var data = Data(), count = 0
        while count < limit {
            let chunk = pipe.fileHandleForReading.availableData
            if chunk.isEmpty { break }
            count += chunk.reduce(0) { $0 + ($1 == 10 ? 1 : 0) }
            data.append(chunk)
        }
        let stopped = count >= limit
        if stopped { process.terminate() }
        try? pipe.fileHandleForReading.close()
        process.waitUntilExit()
        guard stopped || process.terminationStatus == 0 else { return nil }
        return String(decoding: data, as: UTF8.self).split(separator: "\n").prefix(limit).map(String.init)
    }

    private static func make(_ path: String, _ arguments: [String]) -> Process {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        return process
    }
}

extension FileOps {
    /// One item becomes “Name.zip”; several go into one “Archive.zip” together.
    static func compress(_ urls: [URL]) throws -> [URL] {
        guard let first = urls.first else { return [] }
        let parent = first.enclosingFolder
        let single = urls.count == 1
        // A folder's name may contain dots that are not an extension.
        let stem = isPlainFolder(first) ? first.listedFileName : first.deletingPathExtension().lastPathComponent
        let name = single ? stem : L("Archive")
        let dest = uniqueDestination(for: parent.appendingPathComponent(name + ".zip"), in: parent, isFolder: false)
        var arguments = ["-c", "-k", "--sequesterRsrc"]
        var stage: URL?
        defer { if let stage { Unfinished.discard(stage) } }
        if single {
            arguments += ["--keepParent", first.path]
        } else {
            // `ditto` takes one source, so the items are gathered first. On the
            // same drive these are clones, which take no extra space on APFS.
            let folder = try makeStage("compress", in: parent)
            stage = folder
            for url in urls { try FileManager.default.copyItem(at: url, to: uniqueDestination(for: url, in: folder)) }
            arguments.append(folder.path)
        }
        guard ArchiveTool.run("/usr/bin/ditto", arguments + [dest.path]) else {
            try? FileManager.default.removeItem(at: dest)
            throw FileOpsError.archiveFailed(single ? first.lastPathComponent : dest.lastPathComponent)
        }
        return [dest]
    }

    /// Unpacks an archive beside itself: into a folder, or for a single
    /// compressed file into that file. Existing items are never overwritten.
    @discardableResult
    static func extract(_ url: URL) throws -> URL {
        guard let (format, base) = ArchiveFormat.detect(url) else { throw FileOpsError.archiveFailed(url.lastPathComponent) }
        let parent = url.deletingLastPathComponent()
        let source = url.resolvingSymlinksInPath()
        let quarantine = try ArchiveQuarantine.read(from: url) ?? ArchiveQuarantine.read(from: source)
        let fm = FileManager.default
        // Do not publish the extracted tree until quarantine propagation has
        // succeeded. The private stage is removed on success or failure.
        let stage = try makeStage("extract", in: parent)
        defer { Unfinished.discard(stage) }
        let output = stage.appendingPathComponent("contents")
        let done: Bool
        switch format {
        case .zip, .tar:
            try fm.createDirectory(at: output, withIntermediateDirectories: false)
            // `tar` itself refuses “..” parts, absolute paths and writing through links.
            done = format == .zip
                ? ArchiveTool.run("/usr/bin/ditto", ["-x", "-k", source.path, output.path])
                : ArchiveTool.run("/usr/bin/tar", ["-x", "-f", source.path, "-C", output.path])
        case .gzip, .bzip2:
            guard fm.createFile(atPath: output.path, contents: nil) else { throw FileOpsError.archiveFailed(url.lastPathComponent) }
            let handle = try FileHandle(forWritingTo: output)
            defer { try? handle.close() }
            done = ArchiveTool.run(format == .gzip ? "/usr/bin/gunzip" : "/usr/bin/bunzip2", ["-c", source.path], output: handle)
        }
        guard done else { throw FileOpsError.archiveFailed(url.lastPathComponent) }
        if let quarantine { try ArchiveQuarantine.propagate(quarantine, to: output) }
        let dest = uniqueDestination(for: parent.appendingPathComponent(base), in: parent, isFolder: isPlainFolder(output))
        try fm.moveItem(at: output, to: dest)
        return dest
    }

    /// The paths inside an archive, without unpacking it.
    static func archiveContents(_ url: URL, limit: Int = 20_000) throws -> [String] {
        switch ArchiveFormat.detect(url) {
        case (.zip, _)?, (.tar, _)?:
            guard let lines = ArchiveTool.lines("/usr/bin/tar", ["-t", "-f", url.resolvingSymlinksInPath().path], limit: limit) else {
                throw FileOpsError.archiveFailed(url.lastPathComponent)
            }
            // macOS keeps metadata in companion entries nobody needs to see.
            return lines.filter { !$0.hasPrefix("__MACOSX/") && !$0.split(separator: "/").contains { $0.hasPrefix("._") } }
        case (_, let base)?: return [base]
        case nil: throw FileOpsError.archiveFailed(url.lastPathComponent)
        }
    }

    private static func makeStage(_ purpose: String, in parent: URL) throws -> URL {
        let stage = parent.appendingPathComponent(".finderplus-\(purpose)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        Unfinished.began(stage)
        return stage
    }
}
