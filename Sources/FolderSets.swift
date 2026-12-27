import SwiftUI
import Darwin

/// Set operations on the contents of folders. The result goes to the clipboard.
enum FolderSetOperation: Equatable, Sendable {
    case union
    /// What every folder contains.
    case intersection
    /// What the first of two folders contains and the second doesn't.
    case difference
    /// Every file at any depth, without folders.
    case flat
}

/// Compares folders by relative path (ignoring case, as macOS drives do) and by
/// content: files of the same name that differ are different items. Union keeps
/// both versions. Packages such as apps and links count as single files.
enum FolderSets {
    struct Item: Equatable {
        var name: String
        /// The item itself or, for a combined folder, the folder it is based on.
        var url: URL
        /// Set for a folder that holds only some of its items, or more.
        var children: [Item]?
    }

    /// Reports how many items were looked at, and stops when cancelled.
    final class Progress {
        private let cancelFlag: CancellationFlag?
        private let report: ((Int, String) -> Void)?
        private var count = 0

        init(cancelFlag: CancellationFlag? = nil, report: ((Int, String) -> Void)? = nil) {
            self.cancelFlag = cancelFlag
            self.report = report
        }
        func check() throws { if cancelFlag?.isCancelled == true { throw FileOpsError.cancelled } }
        func step(_ url: URL) throws {
            try check()
            count += 1
            report?(count, url.lastPathComponent)
        }
    }

    // MARK: Finding the items

    static func items(_ operation: FolderSetOperation, of urls: [URL], progress: Progress = Progress()) throws -> [Item] {
        // A selected link to a folder stands for that folder.
        let sources = urls.map { FileOps.isPlainFolder($0) ? $0 : folderBehindLink($0) ?? $0 }
        switch operation {
        case .union: return try union(sources, progress)
        case .intersection: return try intersection(sources, progress)
        case .difference:
            guard sources.count == 2 else { return [] }
            return try difference(sources[0], sources[1], progress)
        case .flat:
            var files: [URL] = [], seen = Set<String>()
            for url in sources { try collectFiles(url, into: &files, seen: &seen, progress) }
            return named(files)
        }
    }

    private static func folderBehindLink(_ url: URL) -> URL? {
        let target = url.resolvingSymlinksInPath()
        return target != url && FileOps.isPlainFolder(target) ? target : nil
    }

    private static func key(_ name: String) -> String { name.precomposedStringWithCanonicalMapping.lowercased() }

    /// Hidden items count too; only Finder's own bookkeeping files don't.
    private static func contents(_ folder: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey])
            .filter { ![".DS_Store", ".localized"].contains($0.lastPathComponent) }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    private struct Listing {
        var keys: [String] = []
        var folders: [String: [URL]] = [:]
        var files: [String: [URL]] = [:]

        init(_ folder: URL, _ progress: Progress) throws {
            for url in try FolderSets.contents(folder) {
                try progress.step(url)
                let key = FolderSets.key(url.lastPathComponent)
                if folders[key] == nil, files[key] == nil { keys.append(key) }
                if FileOps.isPlainFolder(url) { folders[key, default: []].append(url) }
                else { files[key, default: []].append(url) }
            }
        }
    }

    private static func union(_ sources: [URL], _ progress: Progress) throws -> [Item] {
        let listings = try sources.map { try Listing($0, progress) }
        var seen = Set<String>(), found: [Item] = []
        for key in listings.flatMap(\.keys) where seen.insert(key).inserted {
            let folders = listings.flatMap { $0.folders[key] ?? [] }
            if folders.count == 1 { found.append(whole(folders[0])) }
            else if folders.count > 1 { found.append(try combined(folders[0], union(folders, progress))) }
            var versions: [URL] = []
            for file in listings.flatMap({ $0.files[key] ?? [] }) where try !versions.contains(where: { try same($0, file, progress) }) {
                versions.append(file)
            }
            found += versions.map(whole)
        }
        return withUniqueNames(found)
    }

    private static func intersection(_ sources: [URL], _ progress: Progress) throws -> [Item] {
        guard sources.count > 1 else { return [] }
        let first = try Listing(sources[0], progress)
        let others = try sources.dropFirst().map { try Listing($0, progress) }
        var found: [Item] = []
        for key in first.keys {
            for folder in first.folders[key] ?? [] {
                let matches = others.compactMap { $0.folders[key]?.first }
                guard matches.count == others.count else { continue }
                let children = try intersection([folder] + matches, progress)
                // Folders that share only their name have nothing in common.
                if children.isEmpty, try !([folder] + matches).allSatisfy({ try contents($0).isEmpty }) { continue }
                found.append(try combined(folder, children))
            }
            for file in first.files[key] ?? []
            where try others.allSatisfy({ try ($0.files[key] ?? []).contains { try same(file, $0, progress) } }) {
                found.append(whole(file))
            }
        }
        return found
    }

    private static func difference(_ source: URL, _ other: URL, _ progress: Progress) throws -> [Item] {
        let mine = try Listing(source, progress), theirs = try Listing(other, progress)
        var found: [Item] = []
        for key in mine.keys {
            for folder in mine.folders[key] ?? [] {
                guard let match = theirs.folders[key]?.first else { found.append(whole(folder)); continue }
                let children = try difference(folder, match, progress)
                if !children.isEmpty { found.append(try combined(folder, children)) }
            }
            for file in mine.files[key] ?? [] where try !(theirs.files[key] ?? []).contains(where: { try same(file, $0, progress) }) {
                found.append(whole(file))
            }
        }
        return found
    }

    private static func collectFiles(_ url: URL, into files: inout [URL], seen: inout Set<String>, _ progress: Progress) throws {
        // A folder and something inside it can both be selected.
        guard seen.insert(url.standardizedFileURL.path).inserted else { return }
        try progress.step(url)
        guard FileOps.isPlainFolder(url) else { files.append(url); return }
        for child in try contents(url) { try collectFiles(child, into: &files, seen: &seen, progress) }
    }

    private static func whole(_ url: URL) -> Item { Item(name: url.lastPathComponent, url: url) }

    /// The folder itself when the result is exactly what it already holds.
    private static func combined(_ folder: URL, _ children: [Item]) throws -> Item {
        let own = Set(try contents(folder).map(\.standardizedFileURL.path))
        let unchanged = own.count == children.count && children.allSatisfy {
            $0.children == nil && $0.name == $0.url.lastPathComponent && own.contains($0.url.standardizedFileURL.path)
        }
        return Item(name: folder.lastPathComponent, url: folder, children: unchanged ? nil : children)
    }

    private static func named(_ files: [URL]) -> [Item] { withUniqueNames(files.map(whole)) }

    /// “photo.jpg” from a second folder becomes “photo 2.jpg”.
    private static func withUniqueNames(_ items: [Item]) -> [Item] {
        let originals = Set(items.map { key($0.name) })
        var used = Set<String>(), next: [String: Int] = [:]
        return items.map { item in
            let original = key(item.name)
            if used.insert(original).inserted { return item }
            let name = item.name as NSString
            let isFolder = item.children != nil || FileOps.isPlainFolder(item.url)
            let ext = isFolder ? "" : name.pathExtension
            let base = ext.isEmpty ? item.name : name.deletingPathExtension
            var number = next[original] ?? 2, renamed = item
            repeat {
                renamed.name = ext.isEmpty ? "\(base) \(number)" : "\(base) \(number).\(ext)"
                number += 1
            } while originals.contains(key(renamed.name)) || used.contains(key(renamed.name))
            next[original] = number
            used.insert(key(renamed.name))
            return renamed
        }
    }

    // MARK: Comparing files

    private static func same(_ a: URL, _ b: URL, _ progress: Progress) throws -> Bool {
        try progress.check()
        var first = stat(), second = stat()
        guard lstat(a.path, &first) == 0, lstat(b.path, &second) == 0 else { throw CocoaError(.fileReadNoSuchFile, userInfo: [NSFilePathErrorKey: a.path]) }
        guard first.st_mode & S_IFMT == second.st_mode & S_IFMT else { return false }
        if first.st_dev == second.st_dev, first.st_ino == second.st_ino { return true }
        switch first.st_mode & S_IFMT {
        case S_IFLNK:
            let fm = FileManager.default
            return try fm.destinationOfSymbolicLink(atPath: a.path) == fm.destinationOfSymbolicLink(atPath: b.path)
        case S_IFDIR:
            // A package: the same names all the way down, with the same content.
            let mine = try contents(a), theirs = try contents(b)
            guard mine.map(\.lastPathComponent) == theirs.map(\.lastPathComponent) else { return false }
            return try zip(mine, theirs).allSatisfy { try same($0, $1, progress) }
        case S_IFREG:
            guard first.st_size == second.st_size else { return false }
            let left = try FileHandle(forReadingFrom: a), right = try FileHandle(forReadingFrom: b)
            defer { try? left.close(); try? right.close() }
            while true {
                try progress.check()
                let (more, equal) = try autoreleasepool { () -> (Bool, Bool) in
                    let one = try left.read(upToCount: 1 << 20) ?? Data(), two = try right.read(upToCount: 1 << 20) ?? Data()
                    return (!one.isEmpty, one == two)
                }
                if !equal { return false }
                if !more { return true }
            }
        default: return false
        }
    }

    // MARK: Handing the result to the clipboard

    /// Combined folders and renamed files exist only here until they are pasted.
    /// On the startup drive these copies share their data with the originals.
    static var stageRoot: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Finder Plus/Set Operations", isDirectory: true)
    }

    /// The files to put on the clipboard, each under the name it is pasted with.
    static func materialize(_ items: [Item], progress: Progress = Progress(), in root: URL = stageRoot) throws -> [URL] {
        guard items.contains(where: { $0.children != nil || $0.name != $0.url.lastPathComponent }) else { return items.map(\.url) }
        let stage = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        do {
            return try items.map { item in
                item.children == nil && item.name == item.url.lastPathComponent ? item.url : try build(item, in: stage, progress)
            }
        } catch {
            remove(stage)
            throw error
        }
    }

    private static func build(_ item: Item, in parent: URL, _ progress: Progress) throws -> URL {
        try progress.step(item.url)
        let dest = parent.appendingPathComponent(item.name)
        guard let children = item.children else {
            try FileManager.default.copyItem(at: item.url, to: dest)
            return dest
        }
        try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: false)
        for child in children { _ = try build(child, in: dest, progress) }
        // Dates, tags and permissions last: a read-only folder can't be filled.
        copyfile(item.url.path, dest.path, nil, copyfile_flags_t(COPYFILE_STAT | COPYFILE_XATTR))
        return dest
    }

    /// Deletes copies left from earlier operations. Recent ones may still be
    /// on the clipboard or being pasted by another app.
    static func removeStages(olderThan age: TimeInterval, in root: URL = stageRoot) {
        let stages = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.creationDateKey])) ?? []
        for stage in stages where UUID(uuidString: stage.lastPathComponent) != nil {
            guard let made = try? stage.resourceValues(forKeys: [.creationDateKey]).creationDate, -made.timeIntervalSinceNow >= age else { continue }
            remove(stage)
        }
    }

    private static func remove(_ stage: URL) {
        let fm = FileManager.default
        if (try? fm.removeItem(at: stage)) != nil { return }
        // Copies of locked items and read-only folders are locked and read-only too.
        func unlock(_ folder: URL) {
            chmod(folder.path, 0o700)
            for name in (try? fm.contentsOfDirectory(atPath: folder.path)) ?? [] {
                let url = folder.appendingPathComponent(name)
                lchflags(url.path, 0)
                var info = stat()
                if lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR { unlock(url) }
            }
        }
        unlock(stage)
        try? fm.removeItem(at: stage)
    }
}

extension WindowState {
    func copyFolderSet(_ operation: FolderSetOperation, of urls: [URL]) {
        guard !urls.isEmpty else { return }
        let cancelFlag = CancellationFlag()
        let label = operation == .flat ? L("Collecting files…") : L("Comparing folders…")
        transferProgress = TransferProgress(label: label, current: 0, total: 0, fileName: "", cancelFlag: cancelFlag)
        let throttle = ProgressThrottle()
        Task {
            let result = await Task.detached(priority: .userInitiated) { () -> Result<[URL], Error> in
                let progress = FolderSets.Progress(cancelFlag: cancelFlag) { count, name in
                    guard throttle.shouldEmit(final: false) else { return }
                    Task { @MainActor in
                        guard self.transferProgress?.cancelFlag === cancelFlag else { return }
                        self.transferProgress?.current = count
                        self.transferProgress?.fileName = name
                    }
                }
                return Result { try FolderSets.materialize(FolderSets.items(operation, of: urls, progress: progress), progress: progress) }
            }.value
            if transferProgress?.cancelFlag === cancelFlag { transferProgress = nil }
            switch result {
            case .success(let files) where files.isEmpty:
                statusMessage = L("Nothing to copy. The clipboard is unchanged.")
            case .success(let files):
                copyToClipboard(urls: files, cut: false)
                Task.detached(priority: .background) { FolderSets.removeStages(olderThan: 3600) }
            case .failure(FileOpsError.cancelled):
                statusMessage = L("Cancelled. The clipboard is unchanged.")
            case .failure(let error):
                errorMessage = error.localizedDescription
            }
        }
    }
}

/// The context menu's set operations: all of them for several folders, only
/// Flat Copy when files or a single folder are selected.
struct FolderSetMenuItems: View {
    let urls: [URL]
    let isFolder: (URL) -> Bool
    @EnvironmentObject var window: WindowState

    var body: some View {
        let folders = urls.filter(isFolder)
        if folders.count > 1, folders.count == urls.count {
            Menu("Set Operations") {
                Button("Union") { window.copyFolderSet(.union, of: urls) }
                Button("Intersection") { window.copyFolderSet(.intersection, of: urls) }
                if urls.count == 2 {
                    let names = Self.names(urls)
                    Button("Difference: Only in “\(names[0])”") { window.copyFolderSet(.difference, of: urls) }
                    Button("Difference: Only in “\(names[1])”") { window.copyFolderSet(.difference, of: urls.reversed()) }
                }
                Divider()
                Button("Flat Copy (Files Only)") { window.copyFolderSet(.flat, of: urls) }
            }
        } else if !folders.isEmpty {
            Button("Flat Copy (Files Only)") { window.copyFolderSet(.flat, of: urls) }
        }
    }

    /// Search results can hold two folders of the same name.
    static func names(_ urls: [URL]) -> [String] {
        let names = urls.map(\.displayName)
        guard Set(names).count < names.count else { return names }
        return urls.map { "\($0.deletingLastPathComponent().displayName)/\($0.displayName)" }
    }
}
