import Foundation
import os
import UniformTypeIdentifiers

struct FileItem: Identifiable, Hashable {
    let url: URL
    let name: String
    let isDirectory: Bool
    let isPackage: Bool
    let isHidden: Bool
    let size: Int64
    let modified: Date?
    let created: Date?
    let kind: String
    let tags: [String]
    var tagColorIndices: [String: Int] = [:]
    /// When the item was put into its folder.
    var added: Date? = nil
    var isAlias: Bool = false
    /// Set for a drive on the Computer page, and for Network there.
    var drive: ComputerVolumeItem? = nil
    /// Read only when a column or the sorting asks for them: see `DirectoryLoader.details`.
    var opened: Date? = nil
    var version: String? = nil
    var comments: String? = nil

    var id: URL { url }

    /// Without regard to case or accents, as in a search. The name on disk counts
    /// too: the one shown can lack the extension.
    func matches(filter term: String) -> Bool {
        name.localizedStandardContains(term) || url.lastPathComponent.localizedStandardContains(term)
    }

    func with(tags: [String], colors: [String: Int]) -> FileItem {
        FileItem(url: url, name: name, isDirectory: isDirectory, isPackage: isPackage, isHidden: isHidden,
                 size: size, modified: modified, created: created, kind: kind, tags: tags, tagColorIndices: colors,
                 added: added, isAlias: isAlias, drive: drive, opened: opened, version: version, comments: comments)
    }
    /// Network on the Computer page: not something on a disk, but a way to connect to a server.
    var isNetwork: Bool { drive?.category == .network }
    var isBrowsable: Bool { isDirectory && !isPackage }
    var ext: String { url.pathExtension.lowercased() }
    var group: FileKindGroup { FileKindGroup.of(self) }
}

enum ViewMode: String, CaseIterable, Identifiable {
    case icons, list, tree, columns, gallery
    var id: String { rawValue }
    var label: String {
        switch self {
        case .icons: return "Icons"
        case .list: return "List"
        case .tree: return "Tree"
        case .columns: return "Columns"
        case .gallery: return "Gallery"
        }
    }
    var symbol: String {
        switch self {
        case .icons: return "square.grid.2x2"
        case .list: return "list.bullet"
        case .tree: return "list.bullet.indent"
        case .columns: return "rectangle.split.3x1"
        case .gallery: return "rectangle.split.1x2"
        }
    }
}

enum SortKey: String, CaseIterable, Identifiable {
    /// `date` is the modification date.
    /// `location` is the folder an item is in, for pages that list items of several.
    case name, location, kind, date, created, opened, added, size, ext, version, comments, tags
    var id: String { rawValue }
    var label: String {
        switch self {
        case .name: return "Name"
        case .location: return "Location"
        case .kind: return "Kind"
        case .date: return "Date Modified"
        case .created: return "Date Created"
        case .opened: return "Date Last Opened"
        case .added: return "Date Added"
        case .size: return "Size"
        case .ext: return "Extension"
        case .version: return "Version"
        case .comments: return "Comments"
        case .tags: return "Tags"
        }
    }
}

extension SortKey {
    /// The Computer page: drives have no extension, tags or date they were added.
    static let forDrives: [SortKey] = [.name, .kind, .date, .created, .size]
    /// Everything in a folder has the same location.
    static let forFolders: [SortKey] = allCases.filter { $0 != .location }
}

extension Grouping {
    static let forDrives: [Grouping] = [.none, .name, .kind, .modified, .date, .size]
}

enum Grouping: String, CaseIterable, Identifiable {
    case none = "None"
    case folders = "Folders and Files"
    case name = "Name"
    case kind = "Kind"
    case modified = "Date Modified"
    case date = "Date Created"
    case added = "Date Added"
    case size = "Size"
    case ext = "Extension"
    case tags = "Tags"
    var id: String { rawValue }
}

/// Localized kind names per type identifier; a folder has few distinct types.
enum KindNames {
    private static let lock = NSLock()
    private static var names: [String: String?] = [:]

    static func description(for typeIdentifier: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        if let known = names[typeIdentifier] { return known }
        let resolved = UTType(typeIdentifier)?.localizedDescription
        names[typeIdentifier] = resolved
        return resolved
    }
}

/// Apps that are on the disk but turned off on this Mac: macOS hides them by
/// language, account or a feature that is off, or they are made for other regions.
/// Finder leaves them out, though their files are not marked hidden.
enum UnavailableApps {
    /// Not in the SDK. Where macOS doesn't know a key it returns no value, and
    /// the app is listed as before.
    private static let hiddenBySystem = URLResourceKey("_NSURLIsHiddenBySystemKey")
    private static let supportedRegions = URLResourceKey("_NSURLApplicationSupportedRegionsKey")

    static func contains(_ url: URL, region: String? = Locale.current.region?.identifier) -> Bool {
        guard url.pathExtension.lowercased() == "app",
              let values = try? (url as NSURL).resourceValues(forKeys: [hiddenBySystem, supportedRegions]) else { return false }
        if (values[hiddenBySystem] as? NSNumber)?.boolValue == true { return true }
        guard let region, let regions = values[supportedRegions] as? [String], !regions.isEmpty else { return false }
        return !regions.contains { $0.caseInsensitiveCompare(region) == .orderedSame }
    }
}

/// macOS keeps its own apps on the sealed system volume. Like Finder, the app
/// lists them in Applications and Utilities, together with the installed ones.
enum SystemApplications {
    /// The system folders shown as part of a folder. Safari is updated apart
    /// from macOS and has a place of its own.
    private static let additions: [String: [URL]] = [
        "/Applications": ["/System/Cryptexes/App/System/Applications", "/System/Applications"],
        "/Applications/Utilities": ["/System/Applications/Utilities"],
    ].mapValues { $0.map { URL(fileURLWithPath: $0, isDirectory: true) } }

    /// The folders whose contents are listed in `folder`, itself first.
    static func sources(of folder: URL) -> [URL] {
        [folder] + (additions[folder.standardizedFileURL.path] ?? [])
    }

    /// Whether `url` is listed in `folder`, wherever it is on disk.
    static func isListed(_ url: URL, in folder: URL) -> Bool {
        let parent = url.deletingLastPathComponent().standardizedFileURL.path
        return sources(of: folder).contains { $0.standardizedFileURL.path == parent }
            || CloudDrive.linkedFolders(in: folder).contains { $0.path == url.standardizedFileURL.path }
    }

    /// What `folder` holds as the app lists it, with what belongs to it but is elsewhere on disk.
    /// Without `appFolders`, no two of the items have the same name on disk.
    static func contents(listedIn folder: URL, keys: [URLResourceKey]? = nil,
                         options: FileManager.DirectoryEnumerationOptions = [], appFolders: Bool = true) throws -> [URL] {
        var urls = try contents(of: sources(of: folder), keys: keys, options: options)
        guard CloudDrive.isDrive(folder) else { return urls }
        add(CloudDrive.homeFolders(), to: &urls)
        return appFolders ? urls + CloudDrive.appFolders() : urls
    }

    /// What `sources` hold together, each name once. The first folder wins, except
    /// that a link there gives way to the app itself: Safari has a hidden one.
    /// Skipping hidden files skips the apps that are off on this Mac too.
    static func contents(of sources: [URL], keys: [URLResourceKey]? = nil,
                         options: FileManager.DirectoryEnumerationOptions = []) throws -> [URL] {
        guard let folder = sources.first else { return [] }
        let fm = FileManager.default
        var urls = try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: options)
        for source in sources.dropFirst() {
            let added = (try? fm.contentsOfDirectory(at: source, includingPropertiesForKeys: keys, options: options)) ?? []
            add(added, to: &urls)
        }
        return options.contains(.skipsHiddenFiles) ? urls.filter { !UnavailableApps.contains($0) } : urls
    }

    private static func add(_ added: [URL], to urls: inout [URL]) {
        guard !added.isEmpty else { return }
        let names = Set(added.map { $0.lastPathComponent.lowercased() })
        urls.removeAll { url in
            names.contains(url.lastPathComponent.lowercased())
                && (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true
        }
        let taken = Set(urls.map { $0.lastPathComponent.lowercased() })
        urls += added.filter { !taken.contains($0.lastPathComponent.lowercased()) }
    }
}

/// iCloud Drive as Finder shows it. Its folder on disk holds only the user's own
/// items: every app has a folder beside it, and with “Desktop & Documents Folders”
/// on, those two stay in the home folder.
enum CloudDrive {
    private static let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL
    private static let containers = home.appendingPathComponent("Library/Mobile Documents", isDirectory: true)
    static let folder = containers.appendingPathComponent("com~apple~CloudDocs", isDirectory: true)

    static func isDrive(_ url: URL) -> Bool {
        url.lastPathComponent == folder.lastPathComponent && url.standardizedFileURL.path == folder.path
    }

    /// The folders listed in `url` that are elsewhere on disk; none unless it is iCloud Drive.
    static func linkedFolders(in url: URL) -> [URL] { isDrive(url) ? homeFolders() + appFolders() : [] }

    /// Desktop and Documents, when they are kept in iCloud. The drive then has at
    /// most a link to them, or something hidden, and no folder of its own.
    static func homeFolders() -> [URL] {
        ["Desktop", "Documents"].compactMap { name in
            let original = home.appendingPathComponent(name, isDirectory: true)
            let entry = folder.appendingPathComponent(name)
            let found = try? entry.resourceValues(forKeys: [.isSymbolicLinkKey, .isHiddenKey])
            if let found, found.isSymbolicLink != true, found.isHidden != true { return nil }
            let isLinked = found?.isSymbolicLink == true
                && entry.resolvingSymlinksInPath().path == original.resolvingSymlinksInPath().path
            let isInCloud = (try? original.resourceValues(forKeys: [.isUbiquitousItemKey]))?.isUbiquitousItem == true
            return isLinked || isInCloud ? original : nil
        }
    }

    /// The folders of apps. macOS hides those of apps that show nothing in iCloud
    /// Drive. What the user sees of an app is in its Documents folder.
    static func appFolders() -> [URL] {
        let fm = FileManager.default
        let found = (try? fm.contentsOfDirectory(at: containers, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        return found.compactMap { container in
            guard container.lastPathComponent != folder.lastPathComponent else { return nil }
            let documents = containers.appendingPathComponent(container.lastPathComponent + "/Documents", isDirectory: true)
            var isFolder: ObjCBool = false
            return fm.fileExists(atPath: documents.path, isDirectory: &isFolder) && isFolder.boolValue ? documents : nil
        }
    }

    /// Whether this is what an app shows in iCloud Drive. Told by the path alone.
    static func isAppFolder(_ url: URL) -> Bool {
        guard url.lastPathComponent == "Documents" else { return false }
        let container = url.standardizedFileURL.deletingLastPathComponent()
        return container.lastPathComponent != folder.lastPathComponent
            && container.deletingLastPathComponent().path == containers.path
    }

    private static let appNames = OSAllocatedUnfairLock<[String: String]>(initialState: [:])

    /// The name of the app whose folder this is, as macOS gives it. Read once.
    static func appName(of url: URL) -> String? {
        guard isAppFolder(url) else { return nil }
        let path = url.standardizedFileURL.path
        if let known = appNames.withLock({ $0[path] }) { return known }
        let container = url.standardizedFileURL.deletingLastPathComponent().lastPathComponent
        let given = (try? url.resourceValues(forKeys: [.ubiquitousItemContainerDisplayNameKey]))?.ubiquitousItemContainerDisplayName
        let name = given.flatMap { $0.isEmpty ? nil : $0 }
            ?? URL.friendlySpecialName(for: container, parent: containers.lastPathComponent) ?? container
        appNames.withLock { $0[path] = name }
        return name
    }
}

enum DirectoryLoader {
    static let keys: Set<URLResourceKey> = [
        .isDirectoryKey, .isPackageKey, .fileSizeKey, .totalFileAllocatedSizeKey,
        .contentModificationDateKey, .creationDateKey, .addedToDirectoryDateKey, .isHiddenKey,
        .typeIdentifierKey, .isAliasFileKey, .isSymbolicLinkKey, .isRegularFileKey, .hasHiddenExtensionKey,
        .mayHaveExtendedAttributesKey,
    ]

    /// Folders macOS guards with a privacy prompt. Reading anything from them,
    /// even their Finder tags, can wait for seconds on the system's decision.
    private static let guardedFolders: Set<String> = {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return Set(["Desktop", "Documents", "Downloads", "Pictures", "Movies", "Music", "Library"].map { home + "/" + $0 })
    }()

    /// Whether `load` leaves this item's tags for `tags(for:)` to read later.
    static func defersTags(_ url: URL) -> Bool {
        let path = url.path
        return guardedFolders.contains(path) || (path.hasPrefix("/Volumes/") && path.split(separator: "/").count == 2)
    }

    /// The tags `load` skipped, read on their own so a slow answer for one
    /// guarded folder does not hold up the listing it appears in.
    static func tags(for item: FileItem) -> FileItem {
        let native = FinderTag.definitions(on: item.url)
        return item.with(tags: native.map(\.name),
                         colors: Dictionary(native.compactMap { tag in tag.colorIndex.map { (tag.name, $0) } },
                                            uniquingKeysWith: { first, _ in first }))
    }

    /// Why a folder can't be listed. `load` returns nothing then, like for an empty one.
    enum Obstacle { case noAccess, missing }

    static func obstacle(_ url: URL) -> Obstacle? {
        do {
            _ = try FileManager.default.contentsOfDirectory(atPath: url.path)
            return nil
        } catch let error as CocoaError where error.code == .fileReadNoPermission {
            return .noAccess
        } catch {
            return FileManager.default.fileExists(atPath: url.path) ? nil : .missing
        }
    }

    static func load(_ url: URL, showHidden: Bool, details: Set<SortKey> = []) -> [FileItem] {
        guard let urls = try? SystemApplications.contents(
            listedIn: url,
            keys: Array(keys),
            options: showHidden ? [] : [.skipsHiddenFiles]
        ) else { return [] }
        return add(details, to: read(urls))
    }

    /// The items at these addresses, in the same order and without those that are gone.
    /// Each is mostly a wait for the file system, so a large folder is read by several
    /// cores at once.
    static func read(_ urls: [URL]) -> [FileItem] {
        guard urls.count >= parallelThreshold else { return urls.compactMap { Task.isCancelled ? nil : item($0) } }
        return concurrently(ranges(of: urls.count)) { range, isCancelled in
            urls[range].compactMap { isCancelled() ? nil : item($0) }
        }.flatMap { $0 }
    }

    /// Fewer items are done sooner than they are handed out.
    private static let parallelThreshold = 64

    /// More parts than cores, so that one slow file doesn't leave the others idle.
    private static func ranges(of count: Int) -> [Range<Int>] {
        let parts = min(max(1, count / 32), ProcessInfo.processInfo.activeProcessorCount * 4)
        return (0..<parts).map { count * $0 / parts..<count * ($0 + 1) / parts }
    }

    /// Works on all of these at once and returns the results in the same order.
    private static func concurrently<Input, Output>(_ inputs: [Input], _ work: (Input, _ isCancelled: () -> Bool) -> Output) -> [Output] {
        var results = [Output?](repeating: nil, count: inputs.count)
        results.withUnsafeMutableBufferPointer { buffer in withUnsafeCurrentTask { task in
            // Each round writes only its own result.
            nonisolated(unsafe) let (buffer, task, inputs, work) = (buffer, task, inputs, work)
            DispatchQueue.concurrentPerform(iterations: inputs.count) { index in
                buffer[index] = work(inputs[index]) { task?.isCancelled == true }
            }
        } }
        return results.compactMap { $0 }
    }

    /// What takes a look at every item apart, around 2 ms with Spotlight, and is
    /// therefore read only while it is shown or sorted by.
    static let details: Set<SortKey> = [.opened, .version, .comments]

    static func add(_ details: Set<SortKey>, to items: [FileItem]) -> [FileItem] {
        guard !details.isEmpty, !items.isEmpty else { return items }
        var items = items
        items.withUnsafeMutableBufferPointer { buffer in withUnsafeCurrentTask { task in
            // Each round writes only its own item.
            nonisolated(unsafe) let buffer = buffer
            nonisolated(unsafe) let task = task
            DispatchQueue.concurrentPerform(iterations: buffer.count) { index in
                // Another folder was opened: nobody waits for this one any more.
                guard task?.isCancelled != true else { return }
                let url = buffer[index].url
                if details.contains(.comments) { buffer[index].comments = comment(on: url) }
                guard details.contains(.opened) || details.contains(.version),
                      let known = MDItemCreate(nil, url.path as CFString) else { return }
                if details.contains(.opened) { buffer[index].opened = MDItemCopyAttribute(known, kMDItemLastUsedDate) as? Date }
                if details.contains(.version) { buffer[index].version = MDItemCopyAttribute(known, kMDItemVersion) as? String }
            }
        } }
        return items
    }

    /// The comment written in Finder's Get Info. Spotlight has it only after a while.
    private static func comment(on url: URL) -> String? {
        let name = "com.apple.metadata:kMDItemFinderComment"
        let size = getxattr(url.path, name, nil, 0, 0, 0)
        guard size > 0 else { return nil }
        var data = Data(count: size)
        let count = data.withUnsafeMutableBytes { getxattr(url.path, name, $0.baseAddress, $0.count, 0, 0) }
        guard count == size, let text = try? PropertyListSerialization.propertyList(from: data, format: nil) as? String,
              !text.isEmpty else { return nil }
        return text
    }

    /// Reads one item from the disk.
    static func item(_ u: URL) -> FileItem? {
        guard let rv = try? u.resourceValues(forKeys: keys) else { return nil }
        let isDir = rv.isDirectory ?? false
        let isPkg = rv.isPackage ?? false
        let kind: String
        if ProtectedArchive.isProtected(u) {
            kind = "Password Protected Item"
        } else if isDir && !isPkg {
            kind = "Folder"
        } else if let tid = rv.typeIdentifier, let desc = KindNames.description(for: tid) {
            kind = desc
        } else {
            kind = u.pathExtension.isEmpty ? "Document" : u.pathExtension.uppercased()
        }
        // Read native tag metadata directly; Launch Services may be unavailable
        // or the URL tag-name cache may lag behind a Finder tag edit.
        // Skip .photoslibrary packages so macOS never prompts for Photos permission.
        let isPhotosLibrary = u.pathExtension.lowercased() == "photoslibrary" || (isDir && defersTags(u))
        // A file known to have no extended attributes has no tags either.
        // Nil when the tags can't be read; a file without tags reads as none. Only
        // the first asks the system instead: asking for every untagged file took
        // about as long as listing the folder.
        let rawTags: [String]? = isPhotosLibrary || rv.mayHaveExtendedAttributes == false ? [] : try? FinderTag.rawTags(on: u)
        let nativeTags = (rawTags ?? []).map(FinderTag.decode)
        let tagNames = rawTags == nil
            ? (try? u.resourceValues(forKeys: [.tagNamesKey]))?.tagNames ?? []
            : nativeTags.map(\.name)
        // A plain file whose extension shows is called what it is called on disk.
        // Asking for the display name of each took over half the time of a first
        // listing; folders, apps and files with a hidden extension still do.
        let plainName = rv.isRegularFile == true && rv.hasHiddenExtension == false && rv.isAliasFile != true
        return FileItem(
            url: u,
            name: plainName ? u.locationName ?? u.lastPathComponent.replacingOccurrences(of: ":", with: "/") : u.displayName,
            isDirectory: isDir,
            isPackage: isPkg,
            isHidden: (rv.isHidden ?? false) || UnavailableApps.contains(u),
            size: Int64(rv.totalFileAllocatedSize ?? rv.fileSize ?? 0),
            modified: rv.contentModificationDate,
            created: rv.creationDate,
            kind: kind,
            tags: tagNames,
            tagColorIndices: Dictionary(nativeTags.compactMap { tag in
                tag.colorIndex.map { (tag.name, $0) }
            }, uniquingKeysWith: { first, _ in first }),
            added: rv.addedToDirectoryDate,
            isAlias: (rv.isAliasFile ?? false) || (rv.isSymbolicLink ?? false)
        )
    }

    static func sort(_ items: [FileItem], by key: SortKey, ascending: Bool, foldersFirst: Bool = true) -> [FileItem] {
        let isBefore = { (a: FileItem, b: FileItem) -> Bool in
            if foldersFirst, a.isBrowsable != b.isBrowsable { return a.isBrowsable }
            var result = ComparisonResult.orderedSame
            switch key {
            case .name: break
            case .location:
                result = (a.url.path as NSString).deletingLastPathComponent
                    .localizedStandardCompare((b.url.path as NSString).deletingLastPathComponent)
            case .kind:
                if let first = a.drive?.category.rawValue, let second = b.drive?.category.rawValue {
                    if first != second { result = first < second ? .orderedAscending : .orderedDescending }
                } else { result = a.kind.localizedStandardCompare(b.kind) }
            case .date: result = (a.modified ?? .distantPast).compare(b.modified ?? .distantPast)
            case .created: result = (a.created ?? .distantPast).compare(b.created ?? .distantPast)
            case .added: result = (a.added ?? .distantPast).compare(b.added ?? .distantPast)
            case .opened: result = (a.opened ?? .distantPast).compare(b.opened ?? .distantPast)
            case .version: result = (a.version ?? "").localizedStandardCompare(b.version ?? "")
            case .comments: result = (a.comments ?? "").localizedStandardCompare(b.comments ?? "")
            case .size:
                if a.size != b.size { result = a.size < b.size ? .orderedAscending : .orderedDescending }
            case .ext: result = a.ext.localizedStandardCompare(b.ext)
            case .tags:
                // Items without tags come after the tagged ones.
                if a.tags.isEmpty != b.tags.isEmpty { return b.tags.isEmpty }
                result = a.tags.joined(separator: ", ").localizedStandardCompare(b.tags.joined(separator: ", "))
            }
            if result == .orderedSame { result = a.name.localizedStandardCompare(b.name) }
            return result == .orderedAscending
        }
        // Comparing names the way Finder does is slow. A large folder is put roughly in
        // order first, and then only needs one comparison for each item.
        let sorted = items.count < 200 ? items.sorted(by: isBefore)
            : RoughOrder.positions(of: items, by: key, foldersFirst: foldersFirst)
                .sorted { isBefore(items[$0], items[$1]) }.map { items[$0] }
        return ascending ? sorted : sorted.reversed()
    }
}

/// Nearly the order `DirectoryLoader.sort` is after, found without comparing any names.
/// Where it is wrong, as with letters that an alphabet orders in its own way, the real
/// sorting puts it right.
private enum RoughOrder {
    private struct Key {
        let position: Int
        let isFile: Bool
        let value: Double
        let name: [UInt8]
    }

    static func positions(of items: [FileItem], by key: SortKey, foldersFirst: Bool) -> [Int] {
        let values = values(of: items, by: key)
        return items.indices.map { index in
            Key(position: index, isFile: foldersFirst && !items[index].isBrowsable, value: values?[index] ?? 0, name: spelling(items[index].name))
        }.sorted { a, b in
            if a.isFile != b.isFile { return b.isFile }
            if a.value != b.value { return a.value < b.value }
            return a.name.lexicographicallyPrecedes(b.name)
        }.map(\.position)
    }

    /// What is sorted by before the name; `nil` when that is the name itself.
    private static func values(of items: [FileItem], by key: SortKey) -> [Double]? {
        func dates(_ date: (FileItem) -> Date?) -> [Double] { items.map { (date($0) ?? .distantPast).timeIntervalSinceReferenceDate } }
        /// A folder has few kinds and extensions, so these are compared themselves.
        func ranks(_ text: (FileItem) -> String) -> [Double] {
            let texts = items.map(text)
            let order = Set(texts).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            let rank = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, Double($0)) })
            return texts.map { rank[$0] ?? 0 }
        }
        switch key {
        case .name: return nil
        case .date: return dates(\.modified)
        case .created: return dates(\.created)
        case .added: return dates(\.added)
        case .opened: return dates(\.opened)
        case .size: return items.map { Double($0.size) }
        case .kind: return ranks(\.kind)
        case .ext: return ranks(\.ext)
        case .location: return ranks { ($0.url.path as NSString).deletingLastPathComponent }
        // Mostly empty, or different for every item.
        case .version, .comments, .tags: return nil
        }
    }

    /// Space, then punctuation, digits and letters, as macOS orders them.
    private static let weights: [UInt8] = {
        var weights = [UInt8](repeating: 0, count: 128)
        for (index, character) in " _-,;:!?.'\"()[]{}@*/\\&#%`^+<=>|~$".utf8.enumerated() { weights[Int(character)] = UInt8(index + 1) }
        for digit in 0..<10 { weights[48 + digit] = UInt8(50 + digit) }
        for letter in 0..<26 {
            weights[65 + letter] = UInt8(70 + letter)
            weights[97 + letter] = UInt8(70 + letter)
        }
        return weights
    }()

    /// Bytes that compare like the name: without case and accents, and with the length
    /// of every number in front of it, so that 10 comes after 9.
    private static func spelling(_ name: String) -> [UInt8] {
        let plain = name.utf8.allSatisfy { $0 < 128 } ? name : name.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil)
        let bytes = Array(plain.utf8)
        var spelled: [UInt8] = []
        spelled.reserveCapacity(bytes.count + 4)
        var index = 0
        while index < bytes.count {
            guard (48...57).contains(bytes[index]) else {
                // Letters of other scripts come after the Latin ones.
                spelled.append(bytes[index] < 128 ? weights[Int(bytes[index])] : bytes[index])
                index += 1
                continue
            }
            var end = index
            while end < bytes.count, (48...57).contains(bytes[end]) { end += 1 }
            while index + 1 < end, bytes[index] == 48 { index += 1 }
            spelled.append(50 + UInt8(min(end - index, 19)))
            spelled += bytes[index..<end].map { $0 + 2 }
            index = end
        }
        return spelled
    }
}

/// Names of the folders macOS creates, in the language chosen in the app.
/// `FileManager.displayName` only knows the language the app was launched in.
enum SystemFolderNames {
    private static let home = FileManager.default.homeDirectoryForCurrentUser.path
    /// Path to the English name used as the key in macOS's own translations.
    private static let keys: [String: String] = {
        var keys = [
            "/Applications": "Applications", "/Applications/Utilities": "Utilities",
            "/System/Applications": "Applications", "/System/Applications/Utilities": "Utilities",
            "/Library": "Library", "/System": "System", "/System/Library": "Library",
            "/Users": "Users", "/Users/Shared": "Shared", "/Network": "Network",
            home + "/.Trash": "Trash",
        ]
        for name in ["Applications", "Desktop", "Documents", "Downloads", "Library", "Movies", "Music", "Pictures", "Public"] {
            keys[home + "/" + name] = name
        }
        for name in ["Desktop", "Documents"] {
            keys[home + "/Library/Mobile Documents/com~apple~CloudDocs/" + name] = name
        }
        return keys
    }()
    private static let lock = NSLock()
    private static var tables: [String: [String: String]] = [:]

    static func name(forPath path: String, code: String) -> String? {
        guard let key = keys[path] else { return nil }
        if key == "Trash" { return L10n.t("sidebar.trash", language: code) }
        return table(code)[key] ?? L10n.ui(key, Locale(identifier: code))
    }

    /// Whether `name` is what this folder is called in any of the app's languages,
    /// so a name saved in one language can follow a change to another.
    static func isStandardName(_ name: String, forPath path: String) -> Bool {
        guard let key = keys[path] else { return false }
        return name == key || AppLanguage.explicitLanguages.contains { self.name(forPath: path, code: $0.rawValue) == name }
    }

    private static func table(_ code: String) -> [String: String] {
        lock.lock()
        defer { lock.unlock() }
        if let known = tables[code] { return known }
        let folder = code == "zh" ? "zh_CN" : code
        let file = URL(fileURLWithPath: "/System/Library/CoreServices/SystemFolderLocalizations/\(folder).lproj/SystemFolderLocalizations.strings")
        let data = try? Data(contentsOf: file)
        let table = data.flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: String] } ?? [:]
        tables[code] = table
        return table
    }
}

enum Formatters {
    static let bytes: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.countStyle = .file
        f.allowsNonnumericFormatting = false
        return f
    }()

    static func date(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: L10n.locale))
    }

    /// The size of a file; empty for one without content.
    static func size(_ bytes: Int64) -> String {
        bytes == 0 ? "" : bytes.string
    }

    /// A size that may be only the counted part of a larger one: "≥ 2.1 GB".
    static func atLeast(_ bytes: Int64, exact: Bool) -> String {
        let text = size(bytes)
        return exact || text.isEmpty ? text : "≥ " + text
    }

    private static let threeDigits: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.countStyle = .file
        f.allowsNonnumericFormatting = false
        f.isAdaptive = false
        f.zeroPadsFractionDigits = true
        return f
    }()

    /// The size under an icon, always with three digits: "1.23 GB", "12.3 GB", "123 GB".
    /// Empty for zero; below 1 KB it is the number of bytes.
    static func short(_ bytes: Int64) -> String {
        guard bytes > 0 else { return "" }
        // Rounded first: the formatter picks the decimals before it rounds, and
        // would write 999.96 MB as "1.000 GB".
        var unit: Int64 = 1
        while bytes / unit >= 1000 { unit *= 10 }
        let rest = bytes % unit
        return threeDigits.string(fromByteCount: bytes - rest + (rest * 2 >= unit && unit > 1 ? unit : 0))
    }

    /// An amount within a sentence that needs a number, such as "0 bytes of 5 MB".
    /// A size on its own goes through `size`, which leaves out a zero.
    static func amount(_ bytes: Int64) -> String { bytes.string }

    /// With every byte, such as "354 KB (354,123 bytes)".
    static func exact(_ bytes: Int64) -> String {
        let f = ByteCountFormatter()
        f.countStyle = .file
        f.allowsNonnumericFormatting = false
        f.includesActualByteCount = true
        return f.string(fromByteCount: bytes)
    }
}

extension Sequence {
    /// The largest first. Those of the same size keep one order, by name.
    func largestFirst(_ key: (Element) -> (size: Int64, name: String)) -> [Element] {
        sorted {
            let (a, b) = (key($0), key($1))
            return a.size == b.size ? a.name.localizedStandardCompare(b.name) == .orderedAscending : a.size > b.size
        }
    }
}

private extension Int64 {
    var string: String { Formatters.bytes.string(fromByteCount: self) }
}

extension URL {
    static var startupDiskName: String {
        diskName.withLock { known in
            if let known { return known }
            let name = readStartupDiskName()
            known = name
            return name
        }
    }

    private static let diskName = OSAllocatedUnfairLock<String?>(initialState: nil)

    /// Any drive, also the startup disk, can get another name while the app runs.
    static func forgetDriveNames() {
        diskName.withLock { $0 = nil }
        displayNames.removeAllObjects()
        labelNames.removeAllObjects()
    }

    private static func readStartupDiskName() -> String {
        let root = URL(fileURLWithPath: "/")
        if let name = (try? root.resourceValues(forKeys: [.volumeNameKey]))?.volumeName,
           !name.isEmpty, name != "/" {
            return name
        }
        let fmName = FileManager.default.displayName(atPath: "/")
        return (fmName.isEmpty || fmName == "/") ? "Macintosh HD" : fmName
    }

    /// The name the app gives a location itself, in its own language and without
    /// asking the disk: the startup disk, macOS's own folders and cloud drives.
    /// The folder of an app in iCloud Drive has the name macOS gives it.
    /// Nil for the user's own files and folders.
    var locationName: String? {
        if path == "/" { return URL.startupDiskName }
        return SystemFolderNames.name(forPath: path, code: L10n.active)
            ?? CloudDrive.appName(of: self)
            ?? URL.friendlySpecialName(for: lastPathComponent, parent: deletingLastPathComponent().lastPathComponent)
    }

    /// Remembered per language and path: views ask for it on every redraw, and
    /// `FileManager.displayName` reads the disk each time.
    var displayName: String {
        let key = (L10n.active + "|" + path) as NSString
        if let known = URL.displayNames.object(forKey: key) { return known as String }
        let name = uncachedDisplayName
        URL.displayNames.setObject(name as NSString, forKey: key)
        return name
    }

    private static let displayNames: NSCache<NSString, NSString> = {
        let cache = NSCache<NSString, NSString>()
        cache.countLimit = 20_000
        return cache
    }()

    private var uncachedDisplayName: String {
        if let locationName { return locationName }
        let fmName = FileManager.default.displayName(atPath: path)
        if let friendly = URL.friendlySpecialName(for: fmName, parent: deletingLastPathComponent().lastPathComponent) {
            return friendly
        }
        return fmName
    }

    private static let labelNames: NSCache<NSString, NSString> = {
        let cache = NSCache<NSString, NSString>()
        cache.countLimit = 2000
        return cache
    }()

    /// `displayName` for text drawn on screen. It asks the disk once at most and
    /// never a mounted drive, which may have stopped responding.
    var labelName: String {
        // Names depend on the app's language, which can change while it runs.
        let key = (L10n.active + ":" + path) as NSString
        if let known = URL.labelNames.object(forKey: key) { return known as String }
        let name = path.hasPrefix("/Volumes/") ? locationName ?? lastPathComponent : displayName
        URL.labelNames.setObject(name as NSString, forKey: key)
        return name
    }

    private static let knownCloudContainerNames: [String: String] = [
        "com~apple~Pages": "Pages",
        "com~apple~Numbers": "Numbers",
        "com~apple~Keynote": "Keynote",
        "com~apple~Preview": "Preview",
        "com~apple~TextEdit": "TextEdit",
        "com~apple~ScriptEditor2": "Script Editor",
        "com~apple~QuickTimePlayerX": "QuickTime Player",
        "com~apple~Automator": "Automator",
        "com~apple~mail": "Mail",
        "com~apple~shoebox": "Wallet",
        "iCloud~is~workflow~my~workflows": "Shortcuts",
    ]

    static func friendlySpecialName(for component: String, parent: String) -> String? {
        if component == "com~apple~CloudDocs" { return L10n.t("sidebar.iCloudDrive", language: L10n.active) }
        if let exact = knownCloudContainerNames[component] {
            return exact
        }
        if component == "Mobile Documents" && parent == "Library" {
            return L10n.t("sidebar.iCloudDrive", language: L10n.active)
        }
        // Generic iCloud app containers like com~apple~Freeform or iCloud~md~obsidian
        if component.contains("~"),
           (component.hasPrefix("com~") || component.hasPrefix("iCloud~") || component.hasPrefix("org~") || component.hasPrefix("net~")) {
            let parts = component.split(separator: "~").map(String.init)
            if let tail = parts.last, !tail.isEmpty {
                let cleaned = tail.replacingOccurrences(of: "-", with: " ")
                    .replacingOccurrences(of: "_", with: " ")
                return cleaned.prefix(1).uppercased() + cleaned.dropFirst()
            }
        }
        // CloudStorage providers under ~/Library/CloudStorage/
        if parent == "CloudStorage" {
            if component.hasPrefix("GoogleDrive") { return L("Google Drive") }
            if component == "OneDrive-Personal" { return "OneDrive" }
            if component.hasPrefix("OneDrive-") {
                let suffix = String(component.dropFirst("OneDrive-".count))
                return suffix.isEmpty ? "OneDrive" : "OneDrive – \(suffix)"
            }
            if component.hasPrefix("Dropbox") { return "Dropbox" }
            if component.hasPrefix("Box-") { return "Box" }
            if component.hasPrefix("ProtonDrive") { return L("Proton Drive") }
        }
        return nil
    }

    var isBrowsableDirectory: Bool {
        let rv = try? resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
        return (rv?.isDirectory ?? false) && !(rv?.isPackage ?? false)
    }

    var shortPath: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        // With the slash, so a neighbour such as “annabel” isn't taken for “anna”.
        if path == home || path.hasPrefix(home + "/") {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }

    var breadcrumb: String {
        // Cloud drives start at the drive rather than inside ~/Library.
        let chain = folderHierarchy
        if let first = chain.first, first.path != "/" { return chain.map(\.labelName).joined(separator: " › ") }
        let home = FileManager.default.homeDirectoryForCurrentUser
        if path == home.path { return home.lastPathComponent }
        let inHome = path.hasPrefix(home.path + "/")
        var current = inHome ? home : URL(fileURLWithPath: "/")
        return path.dropFirst(inHome ? home.path.count + 1 : 0).split(separator: "/").map { component in
            current.appendPathComponent(String(component), isDirectory: true)
            return current.labelName
        }.joined(separator: " › ")
    }

    /// The folder this item is listed in.
    var enclosingFolder: URL { CloudDrive.isAppFolder(self) ? CloudDrive.folder : deletingLastPathComponent() }

    /// The name on disk, or that of the app for its folder in iCloud Drive: those are all called Documents.
    var listedFileName: String { CloudDrive.appName(of: self)?.replacingOccurrences(of: "/", with: ":") ?? lastPathComponent }

    /// This folder and the folders above it, outermost first.
    var folderHierarchy: [URL] {
        let std = standardizedFileURL
        let library = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path + "/Library"
        let cloudDocs = library + "/Mobile Documents/com~apple~CloudDocs"
        let mobileDocs = library + "/Mobile Documents"
        let cloudStorage = library + "/CloudStorage"

        var current = URL(fileURLWithPath: "/")
        var chain = [current]
        for component in std.pathComponents where component != "/" {
            current = current.appendingPathComponent(component, isDirectory: true)
            chain.append(current)
        }

        // The folder of an app is in iCloud Drive, though beside it on disk.
        if let index = chain.firstIndex(where: CloudDrive.isAppFolder) { return [CloudDrive.folder] + chain[index...] }
        // Cloud drives start at the drive rather than inside ~/Library.
        for root in [cloudDocs, mobileDocs] where std.path == root || std.path.hasPrefix(root + "/") {
            if let idx = chain.firstIndex(where: { $0.path == root }) { return Array(chain[idx...]) }
        }
        if std.path.hasPrefix(cloudStorage + "/"),
           let idx = chain.firstIndex(where: { $0.path == cloudStorage }), idx + 1 < chain.count {
            return Array(chain[(idx + 1)...])
        }
        return chain
    }
}
