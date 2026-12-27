import Foundation
import AppKit

@MainActor
final class BrowserModel: ObservableObject {
    @Published var directory: URL {
        didSet {
            if directory != oldValue {
                loadToken = UUID()
                scan?.cancel()
                preparation?.cancel()
                listing = Listing()
                rawItems = []
                onDirectoryChanged?(self)
            }
        }
    }
    var onDirectoryChanged: ((BrowserModel) -> Void)?
    @Published private var listing = Listing()
    var items: [FileItem] { listing.items }
    var alternateRows: Set<URL> { listing.alternateRows }
    private var scan: Task<[FileItem], Never>?
    private var preparation: Task<Listing?, Never>?
    private var revision = UUID()
    @Published var selection: Set<URL> = [] { didSet { shareCache = nil } }
    @Published var viewMode: ViewMode = .icons {
        didSet {
            if viewMode != .icons && grouping != .none {
                grouping = .none
                kindFilter = nil
            }
        }
    }
    @Published var sortKey: SortKey = .name { didSet { resort() } }
    @Published var sortAscending = true { didSet { resort() } }
    @Published var grouping: Grouping = .none
    @Published var kindFilter: FileKindGroup?
    @Published var filter = "" { didSet { resort() } }
    @Published var showHidden = false { didSet { Task { await reload() } } }
    @Published var isLoading = false

    private var backStack: [URL] = []
    private var forwardStack: [URL] = []
    private var rawItems: [FileItem] = []
    private var loadToken = UUID()
    private var watchToken = UUID()
    private var watchSource: DispatchSourceFileSystemObject?
    private var refreshTask: Task<Void, Never>?
    private var hasLoadedOnce = false
    weak var store: AppStore?

    init(directory: URL, autoLoad: Bool = true) {
        self.directory = directory
        if autoLoad {
            hasLoadedOnce = true
            Task { await reload() }
            startWatching()
        }
    }

    deinit {
        watchSource?.cancel()
    }

    func ensureLoaded() {
        guard !hasLoadedOnce else { return }
        hasLoadedOnce = true
        Task { await reload() }
        startWatching()
    }

    var title: String {
        directory.locationName ?? directory.lastPathComponent
    }

    /// Redraws titles and rereads item names after the app's language changed.
    func languageChanged() {
        objectWillChange.send()
        if hasLoadedOnce { Task { await reload() } }
    }
    var canGoBack: Bool { !backStack.isEmpty }
    var canGoForward: Bool { !forwardStack.isEmpty }
    var canGoUp: Bool { directory.path != "/" }

    /// The selected items, in the order they are listed.
    var selectedItems: [FileItem] {
        guard !selection.isEmpty else { return [] }
        return selection.compactMap { listing.index[$0] }.sorted().map { items[$0] }
    }

    /// What is already known about a listed item, without asking the disk.
    func item(for url: URL) -> FileItem? { listing.index[url].map { items[$0] } }

    /// The folder last clicked in column view, which can be deeper than the listing.
    var columnFolder: URL?

    /// The folder Open in Terminal and Open in Editor act on.
    var toolFolder: URL {
        // Everything in one listing shares its parent, so a large selection
        // needs no closer look.
        if selection.count > 1, let first = selection.first, listing.index[first] != nil { return directory }
        return WindowState.toolFolder(selection: selection, directory: directory) { url in
            item(for: url)?.isBrowsable ?? (columnFolder == url)
        }
    }

    /// The selection as files to share, worked out once per selection.
    var shareTargets: [URL] {
        if let shareCache { return shareCache }
        let targets = FileShareTargets.files(Array(selection))
        shareCache = targets
        return targets
    }
    private var shareCache: [URL]?

    var folders: [FileItem] { listing.folders }
    var files: [FileItem] { listing.files }
    var kindGroups: [(kind: FileKindGroup, items: [FileItem])] { listing.kindGroups }
    var dateGroups: [(label: String, items: [FileItem])] { listing.dateGroups }
    var tagGroups: [TagGroup] { listing.tagGroups }

    private struct Listing {
        var items: [FileItem] = []
        var index: [URL: Int] = [:]
        var folders: [FileItem] = []
        var files: [FileItem] = []
        var alternateRows: Set<URL> = []
        var kindGroups: [(kind: FileKindGroup, items: [FileItem])] = []
        var dateGroups: [(label: String, items: [FileItem])] = []
        var tagGroups: [TagGroup] = []
    }

    nonisolated private static func kinds(_ files: [FileItem]) -> [(kind: FileKindGroup, items: [FileItem])] {
        let grouped = Dictionary(grouping: files, by: \.group)
        return FileKindGroup.allCases
            .filter { $0 != .folders }
            .compactMap { kind in
                guard let items = grouped[kind], !items.isEmpty else { return nil }
                return (kind, items)
            }
    }

    nonisolated private static func dates(_ items: [FileItem]) -> [(label: String, items: [FileItem])] {
        let cal = Calendar.current
        var buckets: [String: [FileItem]] = [:]
        var order: [String] = []
        let f = DateFormatter()
        f.locale = L10n.locale
        f.dateStyle = .medium
        f.timeStyle = .none
        let today = cal.startOfDay(for: Date())
        let tomorrow = cal.date(byAdding: .day, value: 1, to: today) ?? today
        let yesterday = cal.date(byAdding: .day, value: -1, to: today) ?? today
        for item in items {
            if Task.isCancelled { return [] }
            let date = item.created ?? item.modified ?? .distantPast
            let label: String
            if date >= today && date < tomorrow { label = "Today" }
            else if date >= yesterday && date < today { label = "Yesterday" }
            else { label = f.string(from: date) }
            if buckets[label] == nil { order.append(label) }
            buckets[label, default: []].append(item)
        }
        return order.map { ($0, buckets[$0] ?? []) }
    }

    struct TagGroup: Identifiable {
        let tag: String?
        let items: [FileItem]
        var id: String { tag.map { "tag:" + $0 } ?? "untagged" }
        var label: String { tag ?? L("Untagged") }
    }

    nonisolated private static func tags(_ items: [FileItem]) -> [TagGroup] {
        var groups: [String: [FileItem]] = [:]
        var untagged: [FileItem] = []
        for item in items {
            let names = Set(item.tags.filter { !$0.isEmpty })
            if names.isEmpty { untagged.append(item) }
            else {
                for name in names { groups[name, default: []].append(item) }
            }
        }
        var result = groups.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .map { TagGroup(tag: $0, items: groups[$0] ?? []) }
        if !untagged.isEmpty { result.append(TagGroup(tag: nil, items: untagged)) }
        return result
    }

    func navigate(to url: URL, recordHistory: Bool = true) {
        let target = url.standardizedFileURL
        let changed = target != directory.standardizedFileURL
        guard changed || !hasLoadedOnce else { return }
        hasLoadedOnce = true
        if changed && recordHistory {
            backStack.append(directory)
            forwardStack.removeAll()
        }
        directory = target
        selection = []
        filter = ""
        kindFilter = nil
        store?.addRecent(target)
        startWatching()
        Task { await reload() }
    }

    func goBack() {
        guard let url = backStack.popLast() else { return }
        forwardStack.append(directory)
        directory = url
        selection = []
        kindFilter = nil
        startWatching()
        Task { await reload() }
    }

    func goForward() {
        guard let url = forwardStack.popLast() else { return }
        backStack.append(directory)
        directory = url
        selection = []
        kindFilter = nil
        startWatching()
        Task { await reload() }
    }

    func goUp() {
        guard canGoUp else { return }
        navigate(to: directory.deletingLastPathComponent())
    }

    func reload() async {
        let token = UUID()
        loadToken = token
        let url = directory
        let hidden = showHidden
        // The spinner only shows over an empty pane; a refresh of a listed
        // folder must not publish a change and redraw it twice for nothing.
        if rawItems.isEmpty, !isLoading { isLoading = true }
        scan?.cancel()
        // A sort already under way is left alone: `resort` replaces it if the
        // listing turns out to have changed.
        let task = Task.detached(priority: .userInitiated) {
            DirectoryLoader.load(url, showHidden: hidden)
        }
        scan = task
        var fresh = await task.value
        guard token == loadToken else { return }
        scan = nil
        // Tags of privacy-guarded folders arrive separately (see below); until
        // they are read again, the ones already known stay on screen.
        let known = Dictionary(rawItems.filter { !$0.tags.isEmpty && $0.isBrowsable && DirectoryLoader.defersTags($0.url) }
            .map { ($0.url, $0) }, uniquingKeysWith: { first, _ in first })
        if !known.isEmpty {
            fresh = fresh.map { item in
                known[item.url].map { item.with(tags: $0.tags, colors: $0.tagColorIndices) } ?? item
            }
        }
        let loaded = fresh
        // Coming back to the app and most folder events change nothing here.
        // Publishing an identical listing would still redraw every item.
        // With a filter or sort still under way, `resort` finishes the job.
        let previous = rawItems
        var unchanged = false
        if preparation == nil, !previous.isEmpty, previous.count == loaded.count {
            unchanged = await Task.detached(priority: .userInitiated) { previous == loaded }.value
            guard token == loadToken else { return }
        }
        if !unchanged {
            rawItems = loaded
            await resort().value
            guard token == loadToken else { return }
        }
        // Items that left the folder (trashed, moved, renamed) must not stay
        // selected, or the next action would target paths that no longer exist.
        if !selection.isEmpty {
            let present = Set(loaded.map(\.url))
            let kept = selection.filter { present.contains($0) }
            if kept.count != selection.count { selection = kept }
        }
        if isLoading { isLoading = false }
        if !unchanged {
            await FinderTagCatalog.shared.register(loaded) { self.loadToken == token }
        }
        await readDeferredTags(of: loaded, token: token)
    }

    /// Tags of the privacy-guarded folders in this listing, filled in once the
    /// system answers; the listing itself is already on screen.
    private func readDeferredTags(of loaded: [FileItem], token: UUID) async {
        let guarded = loaded.filter { $0.isBrowsable && DirectoryLoader.defersTags($0.url) }
        guard !guarded.isEmpty, token == loadToken else { return }
        let read = await Task.detached(priority: .utility) { guarded.map(DirectoryLoader.tags(for:)) }.value
        let changed = zip(guarded, read).filter { $0.0 != $0.1 }.map(\.1)
        guard token == loadToken, !changed.isEmpty else { return }
        let byURL = Dictionary(changed.map { ($0.url, $0) }, uniquingKeysWith: { first, _ in first })
        rawItems = rawItems.map { byURL[$0.url] ?? $0 }
        await resort().value
    }

    // Publish one consistent snapshot, including the indexes used on every redraw.
    @discardableResult
    private func resort() -> Task<Void, Never> {
        preparation?.cancel()
        let id = UUID()
        revision = id
        let source = rawItems, key = sortKey, ascending = sortAscending
        let term = filter.trimmingCharacters(in: .whitespaces)
        let task = Task.detached(priority: .userInitiated) { () -> Listing? in
            guard !Task.isCancelled else { return nil }
            let matches = term.isEmpty ? source : source.filter { $0.name.localizedCaseInsensitiveContains(term) }
            let sorted = DirectoryLoader.sort(matches, by: key, ascending: ascending)
            guard !Task.isCancelled else { return nil }
            let files = sorted.filter { !$0.isBrowsable }
            let rows = Set(stride(from: 1, to: sorted.count, by: 2).map { sorted[$0].id })
            let index = Dictionary(sorted.enumerated().map { ($0.element.url, $0.offset) }, uniquingKeysWith: { first, _ in first })
            return Listing(items: sorted, index: index, folders: sorted.filter(\.isBrowsable), files: files,
                           alternateRows: rows, kindGroups: Self.kinds(files),
                           dateGroups: Self.dates(sorted), tagGroups: Self.tags(sorted))
        }
        preparation = task
        return Task { [weak self] in
            guard let result = await task.value, !task.isCancelled, self?.revision == id else { return }
            self?.listing = result
            self?.preparation = nil
        }
    }

    // MARK: - Live refresh (always opens fd off the main thread to avoid TCC/I/O freezes)

    private func startWatching() {
        watchSource?.cancel()
        watchSource = nil
        let token = UUID()
        watchToken = token
        let path = directory.path

        Task.detached(priority: .utility) { [weak self] in
            let fd = open(path, O_EVTONLY)
            guard fd >= 0 else { return }
            await MainActor.run { [weak self] in
                guard let self, self.watchToken == token else {
                    close(fd)
                    return
                }
                let source = DispatchSource.makeFileSystemObjectSource(
                    fileDescriptor: fd,
                    eventMask: [.write, .attrib, .delete, .rename, .revoke],
                    queue: .main
                )
                source.setEventHandler { [weak self] in
                    guard let self else { return }
                    self.refreshTask?.cancel()
                    self.refreshTask = Task {
                        try? await Task.sleep(nanoseconds: 300_000_000)
                        guard !Task.isCancelled else { return }
                        await self.reload()
                    }
                }
                source.setCancelHandler {
                    close(fd)
                }
                source.resume()
                self.watchSource = source
            }
        }
    }
}
