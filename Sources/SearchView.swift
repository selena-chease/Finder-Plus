import SwiftUI
import AppKit
import PDFKit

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

enum SearchActionKind { case next, previous, open, reveal }
struct SearchAction: Equatable {
    let id = UUID()
    let kind: SearchActionKind
}

struct SearchResult: Identifiable, Hashable {
    enum Kind: String, CaseIterable {
        case workspace = "Workspaces"
        case folder = "Folders"
        case image = "Images"
        case video = "Videos"
        case music = "Music"
        case document = "Documents"
        case bookmark = "Favorites"
    }

    let id: String
    let kind: Kind
    let url: URL?
    let title: String
    let subtitle: String
    var modified: Date?
    var snippet: String?
    var workspaceID: UUID?
    var bookmarkID: UUID?

    static func == (lhs: SearchResult, rhs: SearchResult) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

@MainActor
final class SearchModel: NSObject, ObservableObject {
    @Published var results: [SearchResult] = []
    @Published var isSearching = false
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

    func search(_ text: String, includeContents: Bool, workspaces: [Workspace], bookmarks: [FolderBookmark], scope: SearchScope, currentFolder: URL? = nil, volumes: [URL] = []) {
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
                publish(hits)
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
                        subtitle: resource.map { "Matches: \($0.title)" } ?? "\(ws.paths.count + ws.content.count) items",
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
        let kind: SearchResult.Kind
        if isDir { kind = .folder }
        else {
            switch FileKindGroup.of(FileItem(url: url, name: url.lastPathComponent, isDirectory: false,
                isPackage: false, isHidden: false, size: 0, modified: nil, created: nil, kind: "", tags: [])) {
            case .images: kind = .image
            case .videos: kind = .video
            case .music: kind = .music
            default: kind = .document
            }
        }
        return SearchResult(
            id: url.path,
            kind: kind,
            url: url,
            title: url.displayName,
            subtitle: url.deletingLastPathComponent().shortPath,
            modified: rv?.contentModificationDate
        )
    }

    /// Name and, on request, text matches anywhere below a folder.
    nonisolated private static func scan(_ folder: URL, for needle: String, contents: Bool) -> [SearchResult] {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .contentModificationDateKey]
        let rootStd = folder.standardizedFileURL.path
        var matches: [SearchResult] = []
        var visited = 0
        let maxVisited = 50_000
        let maxMatches = 300
        let textExts: Set<String> = [
            "txt", "md", "markdown", "swift", "py", "js", "ts", "json", "xml",
            "yml", "yaml", "sh", "c", "h", "m", "csv", "log", "toml", "html", "css",
        ]

        if let enumerator = fm.enumerator(
            at: folder,
            includingPropertiesForKeys: keys,
            options: [.skipsPackageDescendants, .skipsHiddenFiles]
        ) {
            for case let url as URL in enumerator {
                if Task.isCancelled || visited >= maxVisited || matches.count >= maxMatches { break }
                visited += 1
                if url.pathExtension.lowercased() == "photoslibrary" {
                    enumerator.skipDescendants()
                    continue
                }
                let std = url.standardizedFileURL
                let rv = try? std.resourceValues(forKeys: Set(keys))
                let nameMatched = std.displayName.localizedCaseInsensitiveContains(needle)
                    || std.lastPathComponent.localizedCaseInsensitiveContains(needle)
                var contentMatched = false
                if !nameMatched && contents && rv?.isDirectory != true && textExts.contains(std.pathExtension.lowercased()) {
                    if let handle = try? FileHandle(forReadingFrom: std) {
                        defer { try? handle.close() }
                        if let data = try? handle.read(upToCount: 100_000),
                           let text = String(data: data, encoding: .utf8),
                           text.localizedCaseInsensitiveContains(needle) {
                            contentMatched = true
                        }
                    }
                }
                if nameMatched || contentMatched {
                    matches.append(makeResult(std, rv: rv))
                }
            }
        }

        return matches.sorted { a, b in
            let aDirect = a.url?.deletingLastPathComponent().standardizedFileURL.path == rootStd
            let bDirect = b.url?.deletingLastPathComponent().standardizedFileURL.path == rootStd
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
                    let rv = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .contentModificationDateKey, .addedToDirectoryDateKey])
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
        for i in 0..<min(q.resultCount, 500) {
            if let item = q.result(at: i) as? NSMetadataItem,
               let path = item.value(forAttribute: NSMetadataItemPathKey) as? String {
                paths.insert(path)
            }
        }
        q.enableUpdates()
        let token = generation
        let locals = localMatches
        worker?.cancel()
        worker = Task {
            let hits = await Task.detached(priority: .userInitiated) {
                let alreadyMatched = Set(locals.compactMap { $0.url?.standardizedFileURL.path })
                return paths.compactMap { path -> SearchResult? in
                    let url = URL(fileURLWithPath: path).standardizedFileURL
                    guard !alreadyMatched.contains(url.path) else { return nil }
                    let rv = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .contentModificationDateKey])
                    let isDir = rv?.isDirectory == true && rv?.isPackage != true
                    let kind: SearchResult.Kind
                    if isDir { kind = .folder }
                    else {
                        switch FileKindGroup.of(FileItem(url: url, name: url.lastPathComponent, isDirectory: false,
                            isPackage: false, isHidden: false, size: 0, modified: nil, created: nil, kind: "", tags: [])) {
                        case .images: kind = .image
                        case .videos: kind = .video
                        case .music: kind = .music
                        default: kind = .document
                        }
                    }
                    return SearchResult(id: url.path, kind: kind, url: url, title: url.displayName,
                        subtitle: url.deletingLastPathComponent().shortPath, modified: rv?.contentModificationDate)
                }.sorted { a, b in
                    if (a.kind == .folder) != (b.kind == .folder) { return a.kind == .folder }
                    return a.title.localizedStandardCompare(b.title) == .orderedAscending
                }
            }.value
            guard !Task.isCancelled, token == generation, q === query else { return }
            var seen = Set<String>()
            publish((locals + hits).filter { seen.insert($0.id).inserted })
            if gatheringFinished { isSearching = false }
        }
    }

    private func publish(_ results: [SearchResult]) {
        counts = Dictionary(grouping: results, by: \.kind).mapValues(\.count)
        self.results = results
    }

    func snippet(for result: SearchResult) async -> String? {
        guard includeContents, !term.isEmpty, let url = result.url, url.isFileURL, result.kind == .document else { return nil }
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

// The same query is edited in the permanent header and in Home.
struct UniversalSearchField: View {
    var compact = false
    var receivesShortcut = false
    var prefersInitialFocus = false
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var window: WindowState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focused: Bool

    private var expanded: Bool { focused }

    private var placeholderText: String {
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
            Image(systemName: "magnifyingglass")
                .font(.system(size: compact ? 13 : 17, weight: .medium))
                .foregroundStyle(expanded ? Theme.accent : Theme.tertiary)
            TextField(placeholderText, text: $window.searchTerm)
                .textFieldStyle(.plain)
                .font(.system(size: compact ? 12 : 15))
                .foregroundStyle(Theme.text)
                .focused($focused)
                .onSubmit {
                    if window.showSearch { window.searchAction = SearchAction(kind: .open) }
                    else { window.showSearch = true }
                }
                .onKeyPress(.downArrow) {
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
                .onExitCommand { window.closeSearch(); focused = false }

            if window.showSearch || !window.searchTerm.isEmpty {
                Button {
                    window.closeSearch()
                    focused = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Theme.secondary)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Close search")
                .transition(.opacity)
            } else {
                Color.clear.frame(width: 24, height: 24).accessibilityHidden(true)
            }
        }
        .padding(.horizontal, compact ? 9 : 14)
        .frame(height: compact ? 34 : 50)
        .frame(maxWidth: compact ? 300 : .infinity)
        .background(RoundedRectangle(cornerRadius: compact ? 8 : 11).fill(Theme.elevated))
        .overlay {
            RoundedRectangle(cornerRadius: compact ? 8 : 11)
                .strokeBorder(expanded ? Theme.accent.opacity(0.75) : Theme.stroke, lineWidth: expanded ? 1.5 : 1)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: expanded)
        }
        .background(SearchOutsideClickMonitor(active: focused) { focused = false })
        .onAppear {
            if prefersInitialFocus {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    focused = true
                }
            }
        }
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
            if !active { focused = false }
        }
    }
}

struct InlineSearchView: View {
    var embedded: Bool
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore
    @StateObject private var model = SearchModel()
    @State private var includeContents = false
    @State private var kindFilter: SearchResult.Kind?
    @State private var selectedID: String?
    @State private var scrollID: String?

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
        let filtered = model.results.filter { kindFilter == nil || $0.kind == kindFilter }
        let order: [SearchResult.Kind] = [.workspace, .bookmark, .folder, .image, .video, .document, .music]
        return order.flatMap { kind in filtered.filter { $0.kind == kind } }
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
                        Text(scope == .images ? store.t("home.images") : scope == .videos ? store.t("home.videos") : scope == .trashed ? store.t("Trashed") : scope.title(for: window.isBrowsingFolder ? window.focusedBrowser.title : nil)).tag(scope)
                    }
                }
                .labelsHidden()
                .frame(width: 155)
                Chip(label: "File contents", active: includeContents) { includeContents.toggle() }
                Button { window.closeSearch() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Close search")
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
                Text("\(shown.count) results")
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
            kindFilter = nil
            // Typing quickly no longer creates dozens of overlapping queries.
            do { try await Task.sleep(nanoseconds: 240_000_000) } catch { return }
            guard !Task.isCancelled else { return }
            let folderURL = current.folderPath.map { URL(fileURLWithPath: $0) }
            model.search(current.term, includeContents: current.includeContents,
                         workspaces: store.workspaces, bookmarks: store.folderBookmarks,
                         scope: current.scope, currentFolder: folderURL, volumes: store.volumes)
        }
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
                ForEach([SearchResult.Kind.workspace, .bookmark, .folder, .image, .video, .document, .music], id: \.self) { kind in
                    let items = shown.filter { $0.kind == kind }
                    if !items.isEmpty {
                        Text(L10n.ui(kind.rawValue).uppercased())
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Theme.tertiary)
                            .padding(.horizontal, 14)
                        if kind == .folder || kind == .image || kind == .video {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: kind == .folder ? 220 : 155), spacing: 10)], spacing: 10) {
                                ForEach(items) { item in
                                    Group {
                                        if kind == .folder { SearchFolderCard(result: item, selected: item.id == selectedID) }
                                        else { SearchMediaCard(result: item, selected: item.id == selectedID) }
                                    }
                                    .id(item.id)
                                    .onTapGesture(count: 2) { open(item) }
                                    .onTapGesture { selectedID = item.id }
                                    .contextMenu { resultMenu(item) }
                                }
                            }
                            .padding(.horizontal, 14)
                        } else {
                            ForEach(items) { item in
                                SearchRowView(result: item, term: request.term, selected: item.id == selectedID, model: model)
                                    .id(item.id)
                                    .onTapGesture(count: 2) { open(item) }
                                    .onTapGesture { selectedID = item.id }
                                    .contextMenu { resultMenu(item) }
                            }
                        }
                    }
                }
            }
            .padding(.vertical, 12)
        }
    }

    @ViewBuilder private func resultMenu(_ item: SearchResult) -> some View {
        Button("Open") { open(item) }
        if let url = item.url, url.isFileURL {
            FileShareMenuItem(urls: [url], title: store.t("browser.share"))
            Button("Show in Folder") { reveal(item) }
            Button(store.isBookmarked(url) ? store.t("sidebar.removeFromBookmarks") : store.t("sidebar.addToBookmarks")) {
                store.toggleBookmark(url)
            }
            if !store.workspaces.isEmpty {
                Menu("Add to Workspace") {
                    ForEach(store.workspaces) { ws in
                        Button(ws.name) { store.addWorkspaceURL(url, to: ws.id) }
                    }
                }
            }
        }
    }

    private func reveal(_ result: SearchResult) {
        guard let url = result.url, url.isFileURL else { return }
        window.closeSearch()
        window.openFolder(url.deletingLastPathComponent())
        window.focusedBrowser.selection = [url]
    }

    private func open(_ result: SearchResult) {
        // macOS refuses to open documents that are in the Trash.
        if request.scope == .trashed, result.kind != .folder { reveal(result); return }
        window.closeSearch()
        if let id = result.workspaceID { window.selection = .workspace(id) }
        else if let url = result.url, url.isFileURL { window.open([url]) }
    }
}

struct SearchFolderCard: View {
    let result: SearchResult
    let selected: Bool
    @State private var itemCount: Int?

    var body: some View {
        HStack(spacing: 10) {
            FolderIcon(url: result.url, color: Theme.accent, width: 38)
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
            guard let url = result.url else { return }
            itemCount = await Task.detached(priority: .utility) {
                (try? FileManager.default.contentsOfDirectory(atPath: url.path))?.filter { !$0.hasPrefix(".") }.count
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
                if let url = result.url {
                    FileThumbnail(url: url, size: 152, corner: 8)
                        .frame(height: 92)
                        .clipped()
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
    @State private var snippet: String?

    var body: some View {
        HStack(spacing: 10) {
            thumbnail
            VStack(alignment: .leading, spacing: 2) {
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
            Spacer()
            if let modified = result.modified {
                Text(RelativeDate.string(modified))
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.tertiary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(selected ? Theme.accentSoft : Theme.subtleFill.opacity(0.6))
                .padding(.horizontal, 8)
        )
        .contentShape(Rectangle())
        .task(id: result.id + "|" + term) {
            snippet = nil
            let loaded = await model.snippet(for: result)
            guard !Task.isCancelled else { return }
            snippet = loaded
        }
    }

    @ViewBuilder
    private var thumbnail: some View {
        if result.kind == .workspace {
            Image(systemName: "square.stack.3d.up.fill")
                .font(.system(size: 16))
                .foregroundStyle(Theme.accent)
                .frame(width: 30, height: 30)
        } else if result.kind == .bookmark {
            Image(systemName: "bookmark.fill")
                .font(.system(size: 15))
                .foregroundStyle(Theme.blue)
                .frame(width: 30, height: 30)
        } else if let url = result.url {
            AsyncFileIcon(url: url)
                .frame(width: 26, height: 26)
                .frame(width: 30, height: 30)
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
    let dismissFocus: () -> Void
    final class Coordinator {
        var monitor: Any?
        var active = false
        var dismissFocus: (() -> Void)?
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let coordinator = context.coordinator
        coordinator.monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak view, weak coordinator] event in
            guard let view, let coordinator, coordinator.active, let window = view.window,
                  event.window === window,
                  !view.bounds.contains(view.convert(event.locationInWindow, from: nil)) else { return event }
            // Return the click unchanged; the clicked control still receives it.
            coordinator.dismissFocus?()
            return event
        }
        return view
    }
    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.active = active
        context.coordinator.dismissFocus = dismissFocus
    }
    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        if let monitor = coordinator.monitor { NSEvent.removeMonitor(monitor) }
        coordinator.monitor = nil
    }
}
