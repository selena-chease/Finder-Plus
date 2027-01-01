import SwiftUI
import AppKit
import PDFKit
import UniformTypeIdentifiers

enum SearchScope: String, CaseIterable, Hashable {
    case currentFolder, all, addedThisWeek, largeFiles, screenshots, pdfs, images, videos, trashed

    var title: String {
        switch self {
        case .currentFolder: return L("Current folder")
        case .all: return L("All files")
        case .addedThisWeek: return L("This week")
        case .largeFiles: return L("Large files")
        case .screenshots: return L("Screenshots")
        case .pdfs: return L("PDFs")
        case .images: return L("Images")
        case .videos: return L("Videos")
        case .trashed: return L("Trashed")
        }
    }

    func title(for folderName: String?) -> String {
        if self == .currentFolder, let folderName, !folderName.isEmpty {
            return L("In “\(folderName)”")
        }
        return title
    }
}

enum SearchActionKind { case next, previous, open, reveal, copy }
struct SearchAction: Equatable {
    let id = UUID()
    let kind: SearchActionKind
}

struct FilesFocusRequest: Equatable {
    let id = UUID()
    /// Selects the first file if none is selected, for the arrow keys to go on from.
    let selectsFirst: Bool
}

struct SearchResult: Identifiable, Hashable {
    /// In the order the results are shown.
    enum Kind: String, CaseIterable {
        case application = "Applications"
        case bookmark = "Favorites"
        case workspace = "Workspaces"
        case folder = "Folders"
        case tag = "Tags"
        case document = "Documents"
        case music = "Music"
        case video = "Videos"
        case image = "Images"
        case source = "Sources"
        case other = "Other"

        /// How results of this kind are shown until another view is chosen.
        var defaultView: SearchViewMode {
            switch self {
            case .folder: return .icons
            case .image, .video: return .gallery
            default: return .list
            }
        }

        private static let documents: Set<String> = [
            "html", "htm", "xhtml", "webarchive", "epub", "rtfd", "tex", "tsv",
            "odt", "ods", "odp", "dotx", "docm", "xlsm", "xltx", "ppsx", "potx", "eml",
        ]
        private static let sources: Set<String> = [
            "java", "kt", "kts", "cpp", "cc", "cxx", "hpp", "mm", "cs", "php", "sql", "vue", "svelte", "lua", "pl", "r",
            "dart", "scala", "ex", "exs", "hs", "clj", "groovy", "gradle", "zsh", "bash", "fish", "ps1", "bat",
            "scss", "sass", "less", "mjs", "cjs", "xml", "plist", "strings", "ini", "conf", "env", "ipynb", "graphql", "proto",
        ]

        /// The kind of a file, from its extension. HTML is a page to read here,
        /// unlike in folders, where it is grouped with code.
        static func of(_ url: URL) -> Kind {
            let ext = url.pathExtension.lowercased()
            if ext == "app" { return .application }
            if documents.contains(ext) { return .document }
            if sources.contains(ext) { return .source }
            let item = FileItem(url: url, name: url.lastPathComponent, isDirectory: false, isPackage: false, isHidden: false,
                                size: 0, modified: nil, created: nil, kind: "", tags: [])
            switch FileKindGroup.of(item) {
            case .images: return .image
            case .videos: return .video
            case .music: return .music
            case .documents, .pdfs: return .document
            case .code: return .source
            case .folders, .archives, .installers: return .other
            case .other: break
            }
            // Less common formats, such as camera raw files: ask macOS.
            guard !ext.isEmpty, let type = UTType(filenameExtension: ext) else { return .other }
            if type.conforms(to: .image) { return .image }
            if type.conforms(to: .audio) { return .music }
            if type.conforms(to: .audiovisualContent) { return .video }
            if type.conforms(to: .sourceCode) { return .source }
            if type.conforms(to: .text) || type.conforms(to: .presentation) || type.conforms(to: .spreadsheet) { return .document }
            return .other
        }
    }

    let id: String
    let kind: Kind
    let url: URL?
    let title: String
    let subtitle: String
    var modified: Date?
    var size: Int64 = 0
    var workspaceID: UUID?
    var bookmarkID: UUID?
    var tagName: String?

    static func == (lhs: SearchResult, rhs: SearchResult) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

@MainActor
final class SearchModel: NSObject, ObservableObject {
    @Published var results: [SearchResult] = []
    @Published var isSearching = false
    /// There are more matches than are shown.
    @Published private(set) var isCut = false
    /// Reading the Trash needs Full Disk Access.
    @Published private(set) var trashUnreadable = false
    @Published var counts: [SearchResult.Kind: Int] = [:]
    private var query: NSMetadataQuery?
    private var observers: [NSObjectProtocol] = []
    private var localMatches: [SearchResult] = []
    private var term = ""
    private var includeContents = false
    private var worker: Task<Void, Never>?
    private var generation = UUID()
    private var gatheringFinished = false
    private var applications: Task<[String], Never>?

    func search(_ text: String, includeContents: Bool, workspaces: [Workspace], bookmarks: [FolderBookmark], tags: [String] = [], scope: SearchScope, currentFolder: URL? = nil, volumes: [URL] = []) {
        stop()
        trashUnreadable = false
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        term = trimmed
        self.includeContents = includeContents
        localMatches = []

        // Selected-folder filter/search: fast local scan that works on all folders and external drives.
        if scope == .currentFolder, let folder = currentFolder {
            guard !trimmed.isEmpty else {
                results = []
                counts = [:]
                return
            }
            let token = generation
            let needle = trimmed
            let searchContents = includeContents
            isSearching = true
            worker = Task {
                // A detached task doesn't inherit cancellation: forward it, so a
                // superseded scan stops instead of walking the tree to the end.
                let scan = Task.detached(priority: .userInitiated) {
                    Self.scan(folder, for: needle, contents: searchContents)
                }
                let hits = await withTaskCancellationHandler { await scan.value } onCancel: { scan.cancel() }
                guard !Task.isCancelled, token == generation else { return }
                publish(hits, isCut: hits.count >= Self.maxMatches)
                isSearching = false
            }
            return
        }

        // Spotlight doesn't index the Trash, so read it directly.
        if scope == .trashed {
            let token = generation
            isSearching = true
            worker = Task {
                let scan = Task.detached(priority: .userInitiated) {
                    Self.scanTrash(Self.trashFolders(volumes: volumes), for: trimmed, contents: includeContents)
                }
                let hits = await withTaskCancellationHandler { await scan.value } onCancel: { scan.cancel() }
                guard !Task.isCancelled, token == generation else { return }
                publish(hits ?? [])
                trashUnreadable = hits == nil
                isSearching = false
            }
            return
        }

        let effectiveScope: SearchScope = (scope == .currentFolder) ? .all : scope
        if !trimmed.isEmpty && effectiveScope != .images && effectiveScope != .videos {
            for ws in workspaces {
                let resource = ws.content.first {
                    $0.title.localizedCaseInsensitiveContains(trimmed) ||
                    $0.value.localizedCaseInsensitiveContains(trimmed)
                }
                if ws.name.localizedCaseInsensitiveContains(trimmed) || ws.note.localizedCaseInsensitiveContains(trimmed) || resource != nil {
                    localMatches.append(SearchResult(
                        id: "ws-\(ws.id)", kind: .workspace, url: nil,
                        title: ws.name,
                        subtitle: resource.map { L("Matches: \($0.title)") } ?? L("\(ws.paths.count + ws.content.count) items"),
                        workspaceID: ws.id
                    ))
                }
            }
            for bm in bookmarks where bm.name.localizedCaseInsensitiveContains(trimmed)
                || bm.path.localizedCaseInsensitiveContains(trimmed) {
                let url = URL(fileURLWithPath: bm.path)
                localMatches.append(SearchResult(
                    id: "bm-\(bm.id)", kind: .bookmark, url: url,
                    title: bm.displayName, subtitle: url.deletingLastPathComponent().shortPath, bookmarkID: bm.id
                ))
            }
            for tag in tags where tag.localizedCaseInsensitiveContains(trimmed) {
                localMatches.append(SearchResult(id: "tag-\(tag)", kind: .tag, url: nil, title: tag, subtitle: L("Tag"), tagName: tag))
            }
        }
        publish(localMatches)
        guard !trimmed.isEmpty || effectiveScope != .all else {
            results = []
            counts = [:]
            return
        }
        let q = NSMetadataQuery()
        var textPred: NSPredicate?
        if !trimmed.isEmpty {
            let namePred = NSPredicate(format: "kMDItemDisplayName CONTAINS[cd] %@", trimmed)
            if includeContents {
                textPred = NSCompoundPredicate(orPredicateWithSubpredicates: [
                    namePred,
                    NSPredicate(format: "kMDItemTextContent CONTAINS[cd] %@", trimmed),
                ])
            } else {
                textPred = namePred
            }
        }
        var scopePreds: [NSPredicate] = []
        switch effectiveScope {
        case .currentFolder, .all, .trashed:
            break
        case .addedThisWeek:
            scopePreds.append(NSPredicate(format: "kMDItemFSContentChangeDate >= %@", Date().addingTimeInterval(-7 * 86400) as NSDate))
        case .largeFiles:
            scopePreds.append(NSPredicate(format: "kMDItemFSSize > 500000000"))
        case .screenshots:
            scopePreds.append(Self.screenshotPredicate)
        case .images:
            scopePreds.append(NSPredicate(format: "kMDItemContentTypeTree == 'public.image'"))
        case .videos:
            scopePreds.append(NSPredicate(format: "kMDItemContentTypeTree == 'public.movie'"))
        case .pdfs:
            scopePreds.append(NSPredicate(format: "kMDItemContentType == 'com.adobe.pdf'"))
        }
        var all: [NSPredicate] = []
        if let textPred { all.append(textPred) }
        all.append(contentsOf: scopePreds)
        // Spotlight rejects a compound AND predicate containing only one operand.
        // Supply a single predicate directly rather than wrapping it.
        q.predicate = all.count == 1 ? all[0] : NSCompoundPredicate(andPredicateWithSubpredicates: all)
        // The default scope includes all indexed locations. Setting the local-computer
        // scope explicitly can raise an Objective-C exception on some macOS systems.
        q.notificationBatchingInterval = 0.35
        for name in [Notification.Name.NSMetadataQueryGatheringProgress, .NSMetadataQueryDidFinishGathering] {
            let obs = NotificationCenter.default.addObserver(forName: name, object: q, queue: .main) { [weak self] note in
                let finished = note.name == .NSMetadataQueryDidFinishGathering
                let queryObj = note.object as? NSMetadataQuery
                Task { @MainActor [weak self] in
                    self?.gather(query: queryObj, finished: finished)
                }
            }
            observers.append(obs)
        }
        // Spotlight's first 500 results can miss an application among many files.
        if effectiveScope == .all {
            applications = Task.detached(priority: .userInitiated) { Self.applications(matching: trimmed) }
        }
        query = q
        gatheringFinished = false
        isSearching = true
        if !q.start() { stop() }
    }

    /// What macOS calls a screenshot in the languages the app speaks.
    private static let screenshotNames = [
        "Screenshot", "Screen Shot", "Képernyőfotó", "Bildschirmfoto", "Captura de pantalla", "Capture d’écran",
        "Captura de tela", "Captura de ecrã", "Zrzut ekranu", "スクリーンショット", "截屏", "截圖", "螢幕截圖",
    ]

    /// macOS marks the screenshots it takes, whatever they are called. Copies
    /// can lose the mark, so pictures with a screenshot's name count as well.
    static var screenshotPredicate: NSPredicate {
        let named = screenshotNames.map { NSPredicate(format: "kMDItemDisplayName LIKE[cd] %@", $0 + "*") }
        return NSCompoundPredicate(orPredicateWithSubpredicates: [
            NSPredicate(format: "kMDItemIsScreenCapture == 1"),
            NSCompoundPredicate(andPredicateWithSubpredicates: [
                NSPredicate(format: "kMDItemContentTypeTree == 'public.image'"),
                NSCompoundPredicate(orPredicateWithSubpredicates: named),
            ]),
        ])
    }

    nonisolated private static func makeResult(_ url: URL, rv: URLResourceValues?) -> SearchResult {
        let isDir = rv?.isDirectory == true && rv?.isPackage != true
        return SearchResult(
            id: url.path,
            kind: isDir ? .folder : .of(url),
            url: url,
            title: url.displayName,
            subtitle: url.deletingLastPathComponent().shortPath,
            modified: rv?.contentModificationDate,
            size: isDir ? 0 : Int64(rv?.fileSize ?? 0)
        )
    }

    /// Installed applications whose name, in the user's language or on disk, contains the text.
    nonisolated static func applications(matching needle: String, in folders: [URL] = applicationFolders) -> [String] {
        folders.flatMap { folder in
            ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? [])
                .filter { $0.pathExtension.lowercased() == "app" }
                .filter { $0.displayName.localizedCaseInsensitiveContains(needle)
                    || $0.deletingPathExtension().lastPathComponent.localizedCaseInsensitiveContains(needle) }
                .filter { !UnavailableApps.contains($0) }
                .map(\.path)
        }
    }

    nonisolated static var applicationFolders: [URL] {
        ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities"].map { URL(fileURLWithPath: $0) }
            + [FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications")]
    }

    nonisolated static let maxMatches = 300
    nonisolated static let maxIndexed = 500

    /// Name and, on request, text matches anywhere below a folder.
    nonisolated static func scan(_ folder: URL, for needle: String, contents: Bool) -> [SearchResult] {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .fileSizeKey, .contentModificationDateKey]
        let sources = SystemApplications.sources(of: folder)
        /// Paths inside the sources: Utilities is in two of them but shown once.
        var seen: Set<String> = []
        var matches: [SearchResult] = []
        var visited = 0
        let maxVisited = 50_000
        let textExts: Set<String> = [
            "txt", "md", "markdown", "swift", "py", "js", "ts", "json", "xml",
            "yml", "yaml", "sh", "c", "h", "m", "csv", "log", "toml", "html", "css",
        ]

        // The folders of iCloud Drive that are elsewhere on disk are found themselves too.
        let linked = CloudDrive.linkedFolders(in: folder)
        for url in linked where url.displayName.localizedCaseInsensitiveContains(needle) {
            matches.append(makeResult(url, rv: try? url.resourceValues(forKeys: Set(keys))))
        }

        for source in sources + linked {
            guard let enumerator = fm.enumerator(
                at: source,
                includingPropertiesForKeys: keys,
                options: [.skipsPackageDescendants, .skipsHiddenFiles]
            ) else { continue }
            for case let url as URL in enumerator {
                if Task.isCancelled || visited >= maxVisited || matches.count >= maxMatches { break }
                visited += 1
                if url.pathExtension.lowercased() == "photoslibrary" {
                    enumerator.skipDescendants()
                    continue
                }
                let std = url.standardizedFileURL
                let rv = try? std.resourceValues(forKeys: Set(keys))
                // Without regard to case or accents, as the Spotlight half of the
                // search matches: "resume" finds "Résumé.pdf" in both.
                let nameMatched = std.displayName.localizedStandardContains(needle)
                    || std.lastPathComponent.localizedStandardContains(needle)
                var contentMatched = false
                if !nameMatched && contents && rv?.isDirectory != true && textExts.contains(std.pathExtension.lowercased()) {
                    if let handle = try? FileHandle(forReadingFrom: std) {
                        defer { try? handle.close() }
                        if let data = try? handle.read(upToCount: 100_000),
                           let text = String(data: data, encoding: .utf8),
                           text.localizedStandardContains(needle) {
                            contentMatched = true
                        }
                    }
                }
                if nameMatched || contentMatched {
                    if UnavailableApps.contains(std) { continue }
                    if sources.count > 1,
                       !seen.insert(std.pathComponents.suffix(enumerator.level).joined(separator: "/")).inserted { continue }
                    matches.append(makeResult(std, rv: rv))
                }
            }
        }

        return matches.sorted { a, b in
            let aDirect = a.url.map { SystemApplications.isListed($0, in: folder) } ?? false
            let bDirect = b.url.map { SystemApplications.isListed($0, in: folder) } ?? false
            if aDirect != bDirect { return aDirect }
            if (a.kind == .folder) != (b.kind == .folder) { return a.kind == .folder }
            return a.title.localizedStandardCompare(b.title) == .orderedAscending
        }
    }

    /// The Trash folders of the user's own disk, iCloud Drive and other drives.
    nonisolated static func trashFolders(home: URL = FileManager.default.homeDirectoryForCurrentUser, volumes: [URL] = []) -> [URL] {
        let others = [home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs/.Trash")]
            + volumes.map { $0.appendingPathComponent(".Trashes/\(getuid())") }
        return [home.appendingPathComponent(".Trash")] + others.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Everything in the Trash, or what matches inside it, newest first. Nil if
    /// nothing was found and macOS doesn't let the app look into the Trash.
    nonisolated static func scanTrash(_ folders: [URL], for needle: String, contents: Bool) -> [SearchResult]? {
        var found: [SearchResult] = []
        var blocked = false
        for folder in folders {
            guard let items = try? FileManager.default.contentsOfDirectory(at: folder,
                includingPropertiesForKeys: [.addedToDirectoryDateKey], options: .skipsHiddenFiles) else {
                blocked = blocked || FileManager.default.fileExists(atPath: folder.path)
                continue
            }
            if needle.isEmpty {
                found += items.map { url in
                    let rv = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .fileSizeKey, .contentModificationDateKey, .addedToDirectoryDateKey])
                    var result = makeResult(url, rv: rv)
                    result.modified = rv?.addedToDirectoryDate ?? result.modified
                    return result
                }
            } else {
                found += scan(folder, for: needle, contents: contents)
            }
        }
        if blocked && found.isEmpty { return nil }
        return found.sorted { ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast) }
    }

    func stop() {
        // Detach observers and invalidate identity before stopping: a queued
        // gathering callback must never touch a stopped or replaced query.
        generation = UUID()
        worker?.cancel()
        worker = nil
        applications = nil
        let previous = query
        query = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        if let previous, previous.isStarted && !previous.isStopped { previous.stop() }
        isSearching = false
    }

    func prepareForSearch(pending: Bool) {
        stop()
        trashUnreadable = false
        publish([])
        isSearching = pending
    }

    private func gather(query q: NSMetadataQuery?, finished: Bool) {
        guard let q, q === query, !q.isStopped else { return }
        gatheringFinished = gatheringFinished || finished
        q.disableUpdates()
        var paths = Set<String>()
        let isCut = q.resultCount > Self.maxIndexed
        for i in 0..<min(q.resultCount, Self.maxIndexed) {
            if let item = q.result(at: i) as? NSMetadataItem,
               let path = item.value(forAttribute: NSMetadataItemPathKey) as? String {
                paths.insert(path)
            }
        }
        q.enableUpdates()
        let token = generation
        let locals = localMatches
        let applications = applications
        worker?.cancel()
        worker = Task {
            if let applications { paths.formUnion(await applications.value) }
            let found = paths
            let hits = await Task.detached(priority: .userInitiated) {
                let alreadyMatched = Set(locals.compactMap { $0.url?.standardizedFileURL.path })
                return found.compactMap { path -> SearchResult? in
                    let url = URL(fileURLWithPath: path).standardizedFileURL
                    guard !alreadyMatched.contains(url.path), !UnavailableApps.contains(url) else { return nil }
                    let rv = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .fileSizeKey, .contentModificationDateKey])
                    return Self.makeResult(url, rv: rv)
                }.sorted { a, b in
                    if (a.kind == .folder) != (b.kind == .folder) { return a.kind == .folder }
                    return a.title.localizedStandardCompare(b.title) == .orderedAscending
                }
            }.value
            guard !Task.isCancelled, token == generation, q === query else { return }
            var seen = Set<String>()
            publish((locals + hits).filter { seen.insert($0.id).inserted }, isCut: isCut)
            if gatheringFinished { isSearching = false }
        }
    }

    private func publish(_ results: [SearchResult], isCut: Bool = false) {
        if self.isCut != isCut { self.isCut = isCut }
        counts = Dictionary(grouping: results, by: \.kind).mapValues(\.count)
        self.results = results
    }

    func snippet(for result: SearchResult) async -> String? {
        guard includeContents, !term.isEmpty, let url = result.url, url.isFileURL, [.document, .source, .other].contains(result.kind) else { return nil }
        let needle = term
        if url.pathExtension.lowercased() == "pdf" {
            return await Task.detached(priority: .utility) {
                guard let doc = PDFDocument(url: url) else { return nil }
                for i in 0..<min(doc.pageCount, 30) {
                    if let text = doc.page(at: i)?.string,
                       let line = text.split(separator: "\n").first(where: { $0.localizedCaseInsensitiveContains(needle) }) {
                        return line.trimmingCharacters(in: .whitespaces)
                    }
                }
                return nil
            }.value
        }
        let textExtensions: Set<String> = [
            "txt", "md", "markdown", "swift", "py", "js", "ts", "json", "xml",
            "yml", "yaml", "sh", "c", "h", "m", "csv", "log", "toml", "html", "css",
        ]
        guard textExtensions.contains(url.pathExtension.lowercased()) else { return nil }
        return await Task.detached(priority: .utility) {
            guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
            defer { try? handle.close() }
            guard let data = try? handle.read(upToCount: 200_000),
                  let text = String(data: data, encoding: .utf8) else { return nil }
            return text.split(separator: "\n")
                .first { $0.localizedCaseInsensitiveContains(needle) }
                .map { $0.trimmingCharacters(in: .whitespaces) }
        }.value
    }
}

// The same query is edited in the permanent header and in Home. In a folder the
// field can filter instead: then it edits the filter of the active pane.
struct UniversalSearchField: View {
    @ObservedObject var browser: BrowserModel
    var compact = false
    var receivesShortcut = false
    var prefersInitialFocus = false
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var window: WindowState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focused: Bool
    @State private var id = UUID()

    private var expanded: Bool { focused }

    private var filtering: Bool { window.isFiltering }

    private var text: Binding<String> {
        guard filtering else { return $window.searchTerm }
        return Binding(get: { browser.filter }, set: { if browser.isFiltering, $0 != browser.filter { browser.filter = $0 } })
    }

    private var placeholderText: String {
        if filtering { return L("Filter \(browser.filterTitle)") }
        if compact {
            if window.isBrowsingFolder && window.searchScope == .currentFolder {
                return L("Search \(window.focusedBrowser.title)")
            }
            return L("Search this Mac")
        }
        return store.t("home.searchPlaceholder")
    }

    var body: some View {
        HStack(spacing: compact ? 7 : 10) {
            if compact && window.isBrowsingFolder {
                SearchModeButton(filtering: filtering, highlighted: expanded) { window.switchSearchField() }
                    .padding(.leading, -5)
                    .padding(.trailing, -3)
            } else {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: compact ? 13 : 17, weight: .medium))
                    .foregroundStyle(expanded ? Theme.accentText : Theme.tertiary)
            }
            TextField(placeholderText, text: text)
                .textFieldStyle(.plain)
                .font(.system(size: compact ? 12 : 15))
                .foregroundStyle(Theme.text)
                .focused($focused)
                .onSubmit {
                    if filtering { window.filesFocusRequest = FilesFocusRequest(selectsFirst: true) }
                    else if window.showSearch { window.searchAction = SearchAction(kind: .open) }
                    else { window.showSearch = true }
                }
                .onKeyPress(.downArrow) {
                    if filtering {
                        window.filesFocusRequest = FilesFocusRequest(selectsFirst: true)
                        return .handled
                    }
                    guard window.showSearch else { return .ignored }
                    window.searchAction = SearchAction(kind: .next)
                    return .handled
                }
                .onKeyPress(.upArrow) {
                    guard window.showSearch else { return .ignored }
                    window.searchAction = SearchAction(kind: .previous)
                    return .handled
                }
                .onKeyPress(keys: [.return]) { press in
                    guard press.modifiers.contains(.option), window.showSearch else { return .ignored }
                    window.searchAction = SearchAction(kind: .reveal)
                    return .handled
                }
                .onExitCommand(perform: close)

            if filtering || window.showSearch || !window.searchTerm.isEmpty {
                Button(action: close) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Theme.secondary)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(filtering ? "Close filter" : "Close search")
                .accessibilityLabel(filtering ? "Close filter" : "Close search")
                .transition(.opacity)
            } else {
                Color.clear.frame(width: 24, height: 24).accessibilityHidden(true)
            }
        }
        .padding(.horizontal, compact ? 9 : 14)
        .frame(height: compact ? 34 : 50)
        .frame(maxWidth: compact ? 300 : .infinity)
        .modifier(SearchFieldBackground(floats: compact))
        .overlay {
            Capsule()
                .strokeBorder(expanded ? Theme.accent.opacity(0.75) : Color.clear, lineWidth: 1.5)
                .animation(Theme.motion(.easeInOut(duration: 0.2), reduce: reduceMotion), value: expanded)
        }
        .background(SearchOutsideClickMonitor(active: focused))
        .onAppear {
            if prefersInitialFocus {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    focused = true
                }
            }
        }
        .onChange(of: focused) { _, focused in
            if focused { window.focusedSearchField = id }
            else if window.focusedSearchField == id { window.focusedSearchField = nil }
        }
        .onDisappear { if window.focusedSearchField == id { window.focusedSearchField = nil } }
        .onChange(of: window.searchTerm) { _, value in
            if !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { window.showSearch = true }
        }
        .onChange(of: window.searchFocusRequest) { _, _ in
            if !compact && window.selection == .home {
                focused = true
            } else if compact && receivesShortcut && window.selection != .home {
                focused = true
            }
        }
        .onChange(of: window.showSearch) { _, active in
            // The filter took over, and typing goes on.
            if !active, !window.isFiltering { focused = false }
        }
    }

    private func close() {
        if filtering { window.closeFilter() } else { window.closeSearch() }
        focused = false
    }
}

/// Shows whether the search field searches or filters, and changes it.
private struct SearchModeButton: View {
    let filtering: Bool
    let highlighted: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: filtering ? "line.3.horizontal.decrease" : "magnifyingglass")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(filtering || highlighted ? Theme.accentText : hovering ? Theme.secondary : Theme.tertiary)
                .frame(width: 24, height: 24)
                .background(Circle().fill(hovering ? Theme.strongFill : filtering ? Theme.accentSoft : Color.clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(filtering ? "Search instead (⌘F)" : "Filter this folder instead (⌘K)")
        .accessibilityLabel(filtering ? "Search instead (⌘F)" : "Filter this folder instead (⌘K)")
    }
}

/// Glass in the toolbar. On Home the field lies in a card, where glass has nothing to show.
private struct SearchFieldBackground: ViewModifier {
    let floats: Bool

    func body(content: Content) -> some View {
        if floats { content.liquidGlass() }
        else { content.background(Capsule().fill(Theme.elevated)).overlay(Capsule().strokeBorder(Theme.stroke)) }
    }
}

struct InlineSearchView: View {
    var embedded: Bool
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore
    @StateObject private var model = SearchModel()
    @State private var selectedID: String?
    @State private var scrollID: String?

    private var includeContents: Bool { window.search.includesContents }
    private var kindFilter: SearchResult.Kind? {
        get { window.search.kind }
        nonmutating set { window.search.kind = newValue }
    }

    private struct Request: Hashable {
        let term: String
        let scope: SearchScope
        let includeContents: Bool
        let folderPath: String?
    }
    private var request: Request {
        Request(
            term: window.searchTerm,
            scope: window.searchScope,
            includeContents: includeContents,
            folderPath: window.isBrowsingFolder ? window.focusedBrowser.directory.path : nil
        )
    }

    private var shown: [SearchResult] {
        let kinds = Dictionary(grouping: model.results, by: \.kind)
        return SearchResult.Kind.allCases.filter { kindFilter == nil || $0 == kindFilter }.flatMap { kinds[$0] ?? [] }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text("Search results")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(Theme.text)
                if model.isSearching { ProgressView().controlSize(.small) }
                Spacer()
                Picker("Scope", selection: $window.searchScope) {
                    ForEach(SearchScope.allCases, id: \.self) { scope in
                        Text(scope.title(for: window.isBrowsingFolder ? window.focusedBrowser.title : nil)).tag(scope)
                    }
                }
                .labelsHidden()
                .frame(width: 155)
                Chip(label: "File contents", active: includeContents) { window.search.includesContents.toggle() }
                Button { window.closeSearch() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Close search")
                .accessibilityLabel("Close search")
            }
            .padding(14)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    Chip(label: "All", count: model.results.count, active: kindFilter == nil) { kindFilter = nil }
                    ForEach(SearchResult.Kind.allCases, id: \.self) { kind in
                        Chip(label: kind.rawValue, count: model.counts[kind] ?? 0, active: kindFilter == kind) { kindFilter = kind }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 10)
            }
            Divider().overlay(Theme.hairline)
            ScrollViewReader { proxy in
                Group {
                    if embedded { resultContent }
                    else { ScrollView { resultContent } }
                }
                .onChange(of: scrollID) { _, id in
                    if let id { proxy.scrollTo(id, anchor: .center) }
                }
            }
            Divider().overlay(Theme.hairline)
            HStack {
                if model.isCut {
                    Text("Only \(shown.count) results are shown. Type more to narrow them down.")
                } else {
                    Text("\(shown.count) results")
                }
                Spacer()
            }
            .font(.system(size: 11))
            .foregroundStyle(Theme.secondary)
            .padding(12)
        }
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: embedded ? 12 : 0))
        .task(id: request) {
            let current = request
            let trimmed = current.term.trimmingCharacters(in: .whitespacesAndNewlines)
            model.prepareForSearch(pending: !trimmed.isEmpty || (current.scope != .all && current.scope != .currentFolder))
            selectedID = nil
            scrollID = nil
            // Typing quickly no longer creates dozens of overlapping queries.
            do { try await Task.sleep(nanoseconds: 240_000_000) } catch { return }
            guard !Task.isCancelled else { return }
            let folderURL = current.folderPath.map { URL(fileURLWithPath: $0) }
            model.search(current.term, includeContents: current.includeContents,
                         workspaces: store.workspaces, bookmarks: store.folderBookmarks,
                         tags: FinderTagCatalog.shared.tags.map(\.name), scope: current.scope, currentFolder: folderURL, volumes: store.volumes)
        }
        // Not when the search is brought back with its tab.
        .onChange(of: request) { _, _ in kindFilter = nil }
        .onDisappear { model.stop() }
        .onChange(of: shown.map(\.id)) { _, ids in
            if let selectedID, ids.contains(selectedID) { return }
            selectedID = ids.first
        }
        .onChange(of: window.searchAction) { _, action in
            guard let action else { return }
            switch action.kind {
            case .next: moveSelection(1)
            case .previous: moveSelection(-1)
            case .open: if let item = selectedResult { open(item) }
            case .reveal: if let item = selectedResult { reveal(item) }
            case .copy: if let item = selectedResult { copy(item) }
            }
        }
        .onExitCommand { window.closeSearch() }
    }

    private var selectedResult: SearchResult? {
        shown.first { $0.id == selectedID } ?? shown.first
    }

    private func moveSelection(_ delta: Int) {
        let items = shown
        guard !items.isEmpty else { return }
        let i = items.firstIndex { $0.id == selectedID } ?? (delta > 0 ? -1 : items.count)
        selectedID = items[min(max(i + delta, 0), items.count - 1)].id
        scrollID = selectedID
    }

    @ViewBuilder private var resultContent: some View {
        if shown.isEmpty {
            VStack(spacing: 9) {
                Image(systemName: model.isSearching ? "magnifyingglass" : "doc.text.magnifyingglass")
                    .font(.system(size: 30))
                    .foregroundStyle(Theme.tertiary)
                Text(model.isSearching ? "Searching…" :
                    request.term.isEmpty && request.scope == .currentFolder && window.isBrowsingFolder
                        ? "Type to search in “\(window.focusedBrowser.title)”"
                        : (request.term.isEmpty && request.scope == .all ? "Type to search your Mac" : "No results"))
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.secondary)
                if model.trashUnreadable {
                    Text(store.t("macOS only lets Finder Plus read the Trash with Full Disk Access."))
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.secondary)
                    FileOSPillButton(title: store.t("settings.openSystemSettings"), symbol: "lock.open") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                            NSWorkspace.shared.openInBackground(url)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 200)
        } else {
            LazyVStack(alignment: .leading, spacing: 12) {
                let kinds = Dictionary(grouping: shown, by: \.kind)
                ForEach(SearchResult.Kind.allCases, id: \.self) { kind in
                    if let items = kinds[kind] {
                        let view = store.searchView(for: kind)
                        HStack {
                            Text(L10n.ui(kind.rawValue).uppercased())
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(Theme.tertiary)
                            Spacer()
                            SearchViewSwitch(kind: kind, view: view)
                        }
                        .padding(.horizontal, 14)
                        if view == .list {
                            LazyVStack(spacing: 5) {
                                ForEach(items) { item in
                                    interactive(SearchRowView(result: item, term: request.term, selected: item.id == selectedID, model: model) { reveal(item) }
                                        .outlinedOnContextClick(cornerRadius: Theme.cardRadius) { item.id == selectedID }, item)
                                }
                            }
                            .padding(.horizontal, 14)
                        } else {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: view == .icons ? 220 : 155), spacing: 10)], spacing: 10) {
                                ForEach(items) { item in
                                    Group {
                                        if view == .icons { interactive(SearchCard(result: item, selected: item.id == selectedID), item) }
                                        else { interactive(SearchMediaCard(result: item, selected: item.id == selectedID), item) }
                                    }
                                    .selectsOnContextClick(isSelected: { item.id == selectedID }) { selectedID = item.id }
                                }
                            }
                            .padding(.horizontal, 14)
                        }
                    }
                }
            }
            .padding(.vertical, 12)
        }
    }

    private func interactive(_ view: some View, _ item: SearchResult) -> some View {
        view
            .id(item.id)
            .onClick(select: { selectedID = item.id }, open: { open(item) })
            .contextMenu { resultMenu(item) }
    }

    @ViewBuilder private func resultMenu(_ item: SearchResult) -> some View {
        Button("Open") { open(item) }
        if let url = item.url, url.isFileURL {
            Button("Copy") { copy(item) }
            FileShareMenuItem(urls: [url], title: store.t("browser.share"))
            Button("Show in Folder") { reveal(item) }
            if store.showFavorites {
                Button(store.isBookmarked(url) ? store.t("sidebar.removeFromBookmarks") : store.t("sidebar.addToBookmarks")) {
                    store.toggleBookmark(url)
                }
            }
            if store.showWorkspaces, !store.workspaces.isEmpty {
                Menu("Add to Workspace") {
                    ForEach(store.workspaces) { ws in
                        Button(ws.name) { store.addWorkspaceURL(url, to: ws.id) }
                    }
                }
            }
        }
    }

    /// Workspaces and tags are not files, and leave the clipboard as it is.
    private func copy(_ result: SearchResult) {
        guard let url = result.url, url.isFileURL else { return }
        window.copyToClipboard(urls: [url], cut: false)
    }

    private func reveal(_ result: SearchResult) {
        guard let url = result.url, url.isFileURL else { return }
        window.closeSearch()
        window.showInFolder(url, isFolder: false)
    }

    private func open(_ result: SearchResult) {
        // macOS refuses to open documents that are in the Trash.
        if request.scope == .trashed, result.kind != .folder { reveal(result); return }
        window.closeSearch()
        if let id = result.workspaceID { window.selection = .workspace(id) }
        else if let tag = result.tagName { window.selection = .tag(tag) }
        else if let url = result.url, url.isFileURL { window.open([url]) }
    }
}

enum SearchViewMode: String, CaseIterable, Identifiable {
    case list, icons, gallery

    var id: String { rawValue }
    private var mode: ViewMode {
        switch self {
        case .list: return .list
        case .icons: return .icons
        case .gallery: return .gallery
        }
    }
    var symbol: String { mode.symbol }
    var label: String { mode.label }
}

/// List, icons or gallery for one kind of result, remembered in the settings.
private struct SearchViewSwitch: View {
    let kind: SearchResult.Kind
    let view: SearchViewMode
    @EnvironmentObject var store: AppStore

    var body: some View {
        HStack(spacing: 1) {
            ForEach(SearchViewMode.allCases) { mode in
                Button { store.setSearchView(mode, for: kind) } label: {
                    Image(systemName: mode.symbol)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(view == mode ? Theme.accentText : Theme.tertiary)
                        .frame(width: 24, height: 18)
                        .background(RoundedRectangle(cornerRadius: 4).fill(view == mode ? Theme.accentSoft : .clear))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L10n.ui(mode.label))
                .accessibilityLabel(L10n.ui(kind.rawValue) + ": " + L10n.ui(mode.label))
                .accessibilityAddTraits(view == mode ? .isSelected : [])
            }
        }
    }
}

/// The picture of a result: a symbol for what isn't a file, else its icon.
private struct SearchResultIcon: View {
    let result: SearchResult
    let size: CGFloat

    var body: some View {
        Group {
            switch result.kind {
            case .workspace:
                Image(systemName: "square.stack.3d.up.fill").font(.system(size: size * 0.6)).foregroundStyle(Theme.accentText)
            case .bookmark:
                Image(systemName: "bookmark.fill").font(.system(size: size * 0.56)).foregroundStyle(Theme.blue)
            case .tag:
                Image(systemName: "tag.fill").font(.system(size: size * 0.56))
                    .foregroundStyle(result.tagName.flatMap { FinderTag.color(for: $0) } ?? Theme.tertiary)
            default:
                if let url = result.url { AsyncFileIcon(url: url).aspectRatio(contentMode: .fit) }
            }
        }
        .frame(width: size, height: size)
    }
}

struct SearchCard: View {
    let result: SearchResult
    let selected: Bool
    @State private var itemCount: Int?

    var body: some View {
        HStack(spacing: 10) {
            if result.kind == .folder { FolderIcon(url: result.url, color: Theme.accent, width: 38) }
            else { SearchResultIcon(result: result, size: 28).frame(width: 38) }
            VStack(alignment: .leading, spacing: 2) {
                Text(result.title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                Text(itemCount.map { L("\(result.subtitle) · \($0) items") } ?? result.subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
            }
            Spacer()
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 10).fill(selected ? Theme.accentSoft : Theme.subtleFill))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(selected ? Theme.accent : Theme.stroke, lineWidth: selected ? 1.5 : 1))
        .contentShape(Rectangle())
        .task(id: result.id) {
            guard result.kind == .folder, let url = result.url else { return }
            itemCount = await Task.detached(priority: .utility) {
                (try? SystemApplications.contents(listedIn: url, options: .skipsHiddenFiles))?.count
            }.value
        }
    }
}

struct SearchMediaCard: View {
    let result: SearchResult
    let selected: Bool
    @State private var duration: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ZStack(alignment: .bottomLeading) {
                switch result.kind {
                case .folder:
                    FolderIcon(url: result.url, color: Theme.accent, width: 92)
                        .frame(maxWidth: .infinity).frame(height: 92)
                case .image, .video:
                    if let url = result.url {
                        FileThumbnail(url: url, size: 152, corner: 8)
                            .frame(height: 92)
                            .clipped()
                    }
                case .document, .music, .source, .other:
                    if let url = result.url {
                        FileThumbnail(url: url, size: 88, corner: 6)
                            .frame(maxWidth: .infinity).frame(height: 92)
                    }
                case .application, .bookmark, .workspace, .tag:
                    SearchResultIcon(result: result, size: 72)
                        .frame(maxWidth: .infinity).frame(height: 92)
                }
                if let duration {
                    HStack(spacing: 3) {
                        Image(systemName: "play.fill").font(.system(size: 7))
                        Text(duration).font(.system(size: 9.5, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.black.opacity(0.68)))
                    .padding(6)
                }
            }
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            Text(result.title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
            Text(result.subtitle)
                .font(.system(size: 9.5))
                .foregroundStyle(Theme.secondary)
                .lineLimit(1)
        }
        .padding(5)
        .background(RoundedRectangle(cornerRadius: 10).fill(selected ? Theme.accentSoft : Color.clear))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(selected ? Theme.accent : Color.clear, lineWidth: 1.5))
        .contentShape(Rectangle())
        .task(id: result.id) {
            if result.kind == .video, let url = result.url {
                duration = await ThumbnailCache.shared.duration(for: url)
            }
        }
    }
}

struct SearchRowView: View {
    let result: SearchResult
    let term: String
    let selected: Bool
    @ObservedObject var model: SearchModel
    let show: () -> Void
    @State private var snippet: String?

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if let url = result.url, url.isFileURL, ![.application, .bookmark, .folder].contains(result.kind) {
                    FileThumbnail(url: url, size: 28, corner: 5, modified: result.modified)
                } else { SearchResultIcon(result: result, size: 28) }
            }
            .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(result.title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                if let snippet {
                    snippetView(snippet)
                        .font(.system(size: 10.5))
                        .lineLimit(1)
                } else {
                    Text(result.subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                Text(Formatters.size(result.size)).frame(minWidth: 64, alignment: .trailing)
                if let modified = result.modified {
                    Text(RelativeDate.string(modified)).frame(minWidth: 96, alignment: .trailing)
                }
                if result.url?.isFileURL == true {
                    Button("Show", action: show)
                        .buttonStyle(.plain)
                        .fontWeight(.medium)
                        .foregroundStyle(Theme.accentText)
                }
            }
            .font(.system(size: 11))
            .foregroundStyle(Theme.tertiary)
            .fixedSize()
        }
        .padding(.horizontal, 12)
        .frame(height: 45)
        .fileOSCard(selected: selected)
        .contentShape(Rectangle())
        .task(id: result.id + "|" + term) {
            snippet = nil
            let loaded = await model.snippet(for: result)
            guard !Task.isCancelled else { return }
            snippet = loaded
        }
    }

    private func snippetView(_ line: String) -> Text {
        guard !term.isEmpty,
              let range = line.range(of: term, options: [.caseInsensitive, .diacriticInsensitive]) else {
            return Text(line).foregroundStyle(Theme.secondary)
        }
        return Text(line[..<range.lowerBound]).foregroundStyle(Theme.secondary)
            + Text(line[range]).bold().foregroundStyle(Theme.text)
            + Text(line[range.upperBound...]).foregroundStyle(Theme.secondary)
    }
}

// Observe clicks in this window without consuming them or installing a global
// event monitor. A click outside the exact search field releases its focus.
private struct SearchOutsideClickMonitor: NSViewRepresentable {
    let active: Bool
    final class Coordinator {
        var monitor: Any?
        var active = false
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let coordinator = context.coordinator
        coordinator.monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak view, weak coordinator] event in
            guard let view, let coordinator, coordinator.active, let window = view.window,
                  event.window === window,
                  !view.bounds.contains(view.convert(event.locationInWindow, from: nil)) else { return event }
            // Before the click arrives, so that a file list can take the keyboard.
            // The focus state would change only afterwards and take it away again.
            window.makeFirstResponder(nil)
            // Return the click unchanged; the clicked control still receives it.
            return event
        }
        return view
    }
    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.active = active
    }
    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        if let monitor = coordinator.monitor { NSEvent.removeMonitor(monitor) }
        coordinator.monitor = nil
    }
}
