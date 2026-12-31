import Foundation

struct SyncResult: Codable, Hashable {
    var date: Date
    var copied: Int
    /// Items whose tags were brought up to date; nil when tags are not copied.
    var tagged: Int?
    /// Files the filters let through; nil when the sync has none.
    var matched: Int?
    /// Nil when the run succeeded.
    var error: String?
}

/// Narrows a sync down to some of the files. A file has to meet every filter
/// that is set. A package, such as an app, is judged and copied as one file.
struct SyncFilter: Codable, Hashable {
    /// A regular expression to be found in the file name, whatever its case.
    var name = ""
    /// The file, or a folder it is in, has at least one of these.
    var tags: [String] = []
    /// Changed within this many days.
    var days: Int?
    var maxBytes: Int64?

    var hasName: Bool { !name.allSatisfy(\.isWhitespace) }
    var isActive: Bool { hasName || !tags.isEmpty || days != nil || maxBytes != nil }

    /// Nil when names are not filtered. Throws when the expression is not valid.
    func expression() throws -> NSRegularExpression? {
        guard hasName else { return nil }
        return try NSRegularExpression(pattern: name.precomposedStringWithCanonicalMapping, options: .caseInsensitive)
    }
}

/// When a sync runs by itself, in the time zone the Mac is in.
struct SyncSchedule: Codable, Hashable {
    enum Interval: String, Codable, CaseIterable { case daily, weekly, monthly }

    var interval = Interval.daily
    var hour = 9
    var minute = 0
    /// 1 is Sunday, as in `Calendar`. For weekly syncs.
    var weekday = 2
    /// For monthly syncs. In a shorter month its last day stands in.
    var day = 1
    /// When this was set up. Times before it don't count as missed.
    var since = Date.now

    /// The same times, whenever they were set up.
    func matches(_ other: SyncSchedule) -> Bool {
        var other = other
        other.since = since
        return self == other
    }

    /// The last time at or before `date`, and the first one after it.
    func times(around date: Date, calendar: Calendar = .current) -> (last: Date, next: Date) {
        let today = calendar.startOfDay(for: date)
        // The one of this day, week or month, with those around it.
        let times = (-1...1).compactMap { offset -> Date? in
            var start: Date?
            switch interval {
            case .daily: start = calendar.date(byAdding: .day, value: offset, to: today)
            case .weekly: start = calendar.date(byAdding: .day, value: weekday - calendar.component(.weekday, from: today) + 7 * offset, to: today)
            case .monthly:
                guard let first = calendar.dateInterval(of: .month, for: today)?.start,
                      let month = calendar.date(byAdding: .month, value: offset, to: first),
                      let days = calendar.range(of: .day, in: .month, for: month)?.count else { return nil }
                start = calendar.date(byAdding: .day, value: min(max(day, 1), days) - 1, to: month)
            }
            // An hour left out when the clocks change moves to the next one there is.
            return start.flatMap { calendar.date(bySettingHour: hour, minute: minute, second: 0, of: $0) }
        }
        return (times.last { $0 <= date } ?? .distantPast, times.first { $0 > date } ?? .distantFuture)
    }

    /// Whether a run is owed: a time has come since this was set up and since the last run, by hand or not.
    func isDue(lastRun: Date?, now: Date = .now, calendar: Calendar = .current) -> Bool {
        let last = times(around: now, calendar: calendar).last
        return last > since && last > (lastRun ?? .distantPast)
    }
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
    var filter = SyncFilter()
    /// Nil when the sync runs only by hand.
    var schedule: SyncSchedule?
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
    /// Syncs saved by earlier versions have no `copyTags`, `filter` or `schedule`.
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
        filter = try values.decodeIfPresent(SyncFilter.self, forKey: .filter) ?? SyncFilter()
        schedule = try values.decodeIfPresent(SyncSchedule.self, forKey: .schedule)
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
    /// Files the filters of the last run let through; nil without filters.
    private(set) var matched: Int?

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
        // Without the trailing slash rsync creates the source folder inside the target.
        let source = automation.sourceURL.resolvingSymlinksInPath().path
        return options(for: automation) + automation.excludes.map { "--exclude=\($0)" }
            + [automation.contentsOnly ? source + "/" : source, automation.targetURL.resolvingSymlinksInPath().path + "/"]
    }

    private static func options(for automation: SyncAutomation) -> [String] {
        // `-K`: a folder that is a link to another place in the target is filled
        // there. Without it rsync puts a real folder where the link was.
        var args = ["-a", "-K", "-i"]
        // Twice: also lists what is already up to date, whose tags may have changed.
        if automation.copyTags { args.append("-i") }
        if automation.keepNewer { args.append("--update") }
        // FAT drives keep times to two seconds, so nearly every file looked
        // changed there and was copied again on each run.
        if keepsCoarseTimes(automation.targetURL) || keepsCoarseTimes(automation.sourceURL) { args.append("--modify-window=1") }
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
    /// into, so this costs little next to the copying. With filters, `folders`
    /// are the ones that will be made, by their paths in the source.
    static func clash(in automation: SyncAutomation, folders: Set<String>? = nil) -> String? {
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
                if folders.map({ !$0.contains(inside) }) ?? excluded(name, inside) { continue }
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

    /// Whether both folders are there. One may be on a drive that is not connected now.
    static func isAvailable(_ automation: SyncAutomation) -> Bool {
        let target = automation.targetURL.resolvingSymlinksInPath()
        return isDirectory(automation.sourceURL.resolvingSymlinksInPath()) && isDirectory(target) && !isUnmountedVolumePath(target)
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
        if (try? automation.filter.expression()) == nil, automation.filter.hasName {
            return L("The name filter is not a valid regular expression.")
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
        let chosen = automation.filter.isActive ? try choose(for: automation) : nil
        matched = chosen?.paths.count
        if chosen?.paths.isEmpty != true, let name = Self.clash(in: automation, folders: chosen?.folders) {
            throw SyncError(message: L("“\(name)” is a folder in the source and a file in the target. A sync deletes nothing from the target: rename or move one of the two."))
        }
        var copied = 0
        var listed: [String] = []
        func read(_ line: Data) {
            // Itemized lines for transferred files start with ">f".
            if line.starts(with: [0x3E, 0x66]) { copied += 1 }
            if automation.copyTags, let path = Self.listedPath(line) { listed.append(path) }
        }
        var status: Int32 = 0
        var errors = ""
        if let chosen {
            // `-R` keeps the folders of each path. A list of names in a file would do
            // for any number, but rsync leaves out all that follows a broken link in it.
            let options = Self.options(for: automation) + ["-R"]
            let target = automation.targetURL.resolvingSymlinksInPath().path + "/"
            for paths in Self.batches(chosen.paths) {
                let part = try rsync(options + paths.map { "./" + $0 } + [target], in: Self.base(of: automation), line: read)
                errors += part.errors
                if status == 0 || ![0, 23, 24].contains(part.status) { status = part.status }
                guard [0, 23, 24].contains(part.status) else { break }
            }
            if !chosen.unreadable.isEmpty {
                if status == 0 { status = 23 }
                errors += chosen.unreadable.map { $0 + ": Permission denied\n" }.joined()
            }
        } else {
            (status, errors) = try rsync(Self.arguments(for: automation), line: read)
        }

        let finished = [0, 23, 24].contains(status)
        let untagged = finished ? try copyTags(of: listed, for: automation) : []
        guard status == 0 else { throw SyncError(message: Self.failureMessage(errors, status: status)) }
        if let first = untagged.first {
            let more = untagged.count > 1 ? " " + L("(and \(untagged.count - 1) more)") : ""
            throw SyncError(message: L("Some tags were not copied: ") + first + more)
        }
        return copied
    }

    /// Runs rsync to its end and passes on each line it writes.
    private func rsync(_ arguments: [String], in folder: URL? = nil, line read: (Data) -> Void) throws -> (status: Int32, errors: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/rsync")
        process.arguments = arguments
        if let folder { process.currentDirectoryURL = folder }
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
        var pending = Data()
        while true {
            let chunk = out.fileHandleForReading.availableData
            if chunk.isEmpty { break }
            pending.append(chunk)
            var start = pending.startIndex
            while let newline = pending[start...].firstIndex(of: 0x0A) {
                read(pending[start..<newline])
                start = newline + 1
            }
            pending = Data(pending[start...])
        }
        group.wait()
        process.waitUntilExit()
        if isCancelled { throw CancellationError() }
        return (process.terminationStatus, String(decoding: errorData, as: UTF8.self))
    }

    // MARK: Filters

    /// What the filters let through.
    private struct Choice {
        /// Files and links, relative to `base(of:)`.
        var paths: [String] = []
        /// The folders they are in, relative to the source.
        var folders: Set<String> = []
        /// Folders that could not be looked into.
        var unreadable: [String] = []
    }

    /// The folder the paths rsync lists start from.
    private static func base(of automation: SyncAutomation) -> URL {
        let source = automation.sourceURL.resolvingSymlinksInPath()
        return automation.contentsOnly ? source : source.deletingLastPathComponent()
    }

    /// The arguments of a program have to stay below 1 MB.
    static func batches(_ paths: [String], bytes: Int = 250_000) -> [[String]] {
        var batches: [[String]] = [], size = 0
        for path in paths {
            // Each argument also takes a pointer, and gets "./" and an end mark.
            let length = path.utf8.count + 11
            if batches.isEmpty || size + length > bytes {
                batches.append([])
                size = 0
            }
            batches[batches.count - 1].append(path)
            size += length
        }
        return batches
    }

    private func choose(for automation: SyncAutomation) throws -> Choice {
        let filter = automation.filter, wanted = Set(filter.tags)
        let expression = try filter.expression()
        let oldest = filter.days.map { Date().addingTimeInterval(-Double($0) * 86_400).timeIntervalSince1970 }
        let base = Self.base(of: automation).path + "/"
        // The source folder itself is not judged, only what is in it.
        let root = automation.contentsOnly ? "" : automation.sourceURL.resolvingSymlinksInPath().lastPathComponent

        // rsync lists the source, so that the skipped items are the same as without
        // filters. Next to an empty folder everything is new, and `-n` copies nothing.
        let empty = FileManager.default.temporaryDirectory.appendingPathComponent("finder-plus-sync-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: empty) }
        let source = automation.sourceURL.resolvingSymlinksInPath().path
        var files: [String] = [], folders: [String] = []
        let listing = try rsync(["-a", "-n", "--out-format=%i %n"] + automation.excludes.map { "--exclude=\($0)" }
                                + [automation.contentsOnly ? source + "/" : source, empty.path + "/"]) { line in
            guard let path = Self.listedPath(line, links: true) else { return }
            if path.hasSuffix("/") { folders.append(String(path.dropLast())) } else { files.append(path) }
        }
        // 23: some items can't be read. Those that are to be copied are reported then.
        guard [0, 23, 24].contains(listing.status) else {
            throw SyncError(message: Self.failureMessage(listing.errors, status: listing.status))
        }

        var choice = Choice()
        func tagged(_ path: String) -> Bool {
            guard !wanted.isEmpty, let data = try? Self.tags(at: base + path),
                  let names = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String] else { return false }
            return names.contains { wanted.contains(FinderTag.decode($0).name) }
        }
        var packages: Set<String> = [], taggedFolders: Set<String> = []
        for folder in folders {
            if isCancelled { throw CancellationError() }
            if access(base + folder, R_OK | X_OK) != 0 { choice.unreadable.append(folder) }
            guard folder != root, folder != "." else { continue }
            if tagged(folder) { taggedFolders.insert(folder) }
            if !(folder as NSString).pathExtension.isEmpty,
               (try? URL(fileURLWithPath: base + folder, isDirectory: true).resourceValues(forKeys: [.isPackageKey]))?.isPackage == true {
                packages.insert(folder)
            }
        }
        // For each folder, the outermost package it is in, and whether a tag on it or above it counts.
        var known: [String: (package: String?, tagged: Bool)] = ["": (nil, false)]
        func place(_ folder: String) -> (package: String?, tagged: Bool) {
            if let place = known[folder] { return place }
            var result = place((folder as NSString).deletingLastPathComponent)
            if result.package == nil {
                if taggedFolders.contains(folder) { result.tagged = true }
                if packages.contains(folder) { result.package = folder }
            }
            known[folder] = result
            return result
        }
        func passes(_ item: String, tagged inherited: Bool, bytes: Int64, changed: Double) -> Bool {
            if let expression {
                let name = (item as NSString).lastPathComponent.precomposedStringWithCanonicalMapping
                guard expression.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)) != nil else { return false }
            }
            if let maxBytes = filter.maxBytes, bytes > maxBytes { return false }
            if let oldest, changed < oldest { return false }
            return wanted.isEmpty || inherited || tagged(item)
        }
        func measure(_ path: String) -> (bytes: Int64, changed: Double) {
            var info = stat()
            guard filter.maxBytes != nil || oldest != nil, lstat(base + path, &info) == 0 else { return (0, 0) }
            return (Int64(info.st_size), Double(info.st_mtimespec.tv_sec))
        }
        var inside: [String: [String]] = [:]
        for file in files {
            if isCancelled { throw CancellationError() }
            let folder = place((file as NSString).deletingLastPathComponent)
            if let package = folder.package {
                inside[package, default: []].append(file)
            } else {
                let size = measure(file)
                if passes(file, tagged: folder.tagged, bytes: size.bytes, changed: size.changed) { choice.paths.append(file) }
            }
        }
        for (package, files) in inside {
            if isCancelled { throw CancellationError() }
            let sizes = files.map(measure)
            if passes(package, tagged: place(package).tagged, bytes: sizes.reduce(0) { $0 + $1.bytes }, changed: sizes.map(\.changed).max() ?? 0) {
                choice.paths += files
            }
        }
        for path in choice.paths {
            var folder = (path as NSString).deletingLastPathComponent
            while !folder.isEmpty, folder != root {
                let relative = root.isEmpty ? folder : String(folder.dropFirst(root.count + 1))
                guard choice.folders.insert(relative).inserted else { break }
                folder = (folder as NSString).deletingLastPathComponent
            }
        }
        return choice
    }

    // MARK: Tags

    /// The path in an itemized line such as `>f+++++++ folder/file.txt`. Only
    /// files and folders are of interest, and links if the line doesn't also say
    /// where they lead; rsync writes odd bytes as `\#012`.
    static func listedPath(_ line: Data, links: Bool = false) -> String? {
        let line = Array(line)
        guard line.count > 10, line[9] == 0x20, [0x66, 0x64].contains(line[1]) || links && line[1] == 0x4C,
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

    /// Syncs whose time has come while one of their folders is away. They run when it is back.
    @Published private(set) var waiting: Set<UUID> = []
    private var timer: DispatchSourceTimer?
    private var checking = false

    func isRunning(_ id: UUID) -> Bool { jobs[id] != nil }

    /// Looks every half minute for syncs to run, from the first window on. What was
    /// missed while the Mac slept or the app was closed is found the same way.
    func startSchedule(store: AppStore) {
        guard timer == nil else { return }
        // Strict: macOS may otherwise put off the timers of an app in the background for long.
        let timer = DispatchSource.makeTimerSource(flags: .strict, queue: .main)
        timer.schedule(deadline: .now() + 5, repeating: 30, leeway: .seconds(5))
        timer.setEventHandler { [weak self, weak store] in
            MainActor.assumeIsolated {
                guard let self, let store else { return }
                Task { await self.runDue(store: store) }
            }
        }
        self.timer = timer
        timer.resume()
    }

    func runDue(store: AppStore, now: Date = .now) async {
        // A server that does not answer can hold up the check for long.
        guard !checking else { return }
        checking = true
        defer { checking = false }
        func due() -> [SyncAutomation] {
            store.syncAutomations.filter { $0.schedule?.isDue(lastRun: $0.lastResult?.date, now: now) == true && !isRunning($0.id) }
        }
        let candidates = due()
        let ready = candidates.isEmpty ? [] : await Task.detached(priority: .utility) {
            Set(candidates.filter(SyncJob.isAvailable).map(\.id))
        }.value
        // Looked up again: it may have been changed, deleted or run by hand meanwhile.
        let owed = due()
        let away = Set(owed.map(\.id)).subtracting(ready).intersection(candidates.map(\.id))
        if waiting != away { waiting = away }
        for sync in owed where ready.contains(sync.id) { run(sync, store: store) }
    }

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
                                                                             tagged: automation.copyTags ? job.tagsUpdated : nil,
                                                                             matched: job.matched)
            case .failure(let error):
                let message = error is CancellationError ? L("Stopped before finishing.") : error.localizedDescription
                store.syncAutomations[index].lastResult = SyncResult(date: .now, copied: 0, error: message)
            }
        }
    }

    func cancel(_ id: UUID) { jobs[id]?.cancel() }
    func cancelAll() { jobs.values.forEach { $0.cancel() } }
}
