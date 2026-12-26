import Foundation
import AppKit

@MainActor
final class BrowserModel: ObservableObject {
    @Published var directory: URL
    @Published private(set) var items: [FileItem] = []
    @Published var selection: Set<URL> = []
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
    @Published var grouping: Grouping = .none { didSet { resort() } }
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
        if directory.path == "/" { return URL.startupDiskName }
        return directory.lastPathComponent.isEmpty ? directory.displayName : directory.lastPathComponent
    }
    var canGoBack: Bool { !backStack.isEmpty }
    var canGoForward: Bool { !forwardStack.isEmpty }
    var canGoUp: Bool { directory.path != "/" }

    var selectedItems: [FileItem] { items.filter { selection.contains($0.url) } }

    var folders: [FileItem] { items.filter(\.isBrowsable) }
    var files: [FileItem] { items.filter { !$0.isBrowsable } }

    var kindGroups: [(kind: FileKindGroup, items: [FileItem])] {
        let grouped = Dictionary(grouping: files, by: \.group)
        return FileKindGroup.allCases
            .filter { $0 != .folders }
            .compactMap { kind in
                guard let items = grouped[kind], !items.isEmpty else { return nil }
                return (kind, items)
            }
    }

    var dateGroups: [(label: String, items: [FileItem])] {
        let cal = Calendar.current
        var buckets: [String: [FileItem]] = [:]
        var order: [String] = []
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .none
        for item in items {
            let date = item.created ?? item.modified ?? .distantPast
            let label: String
            if cal.isDateInToday(date) { label = "Today" }
            else if cal.isDateInYesterday(date) { label = "Yesterday" }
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
        var label: String { tag ?? "Untagged" }
    }

    var tagGroups: [TagGroup] {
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
        store?.lastFolder = target.path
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
        isLoading = true
        let loaded = await Task.detached(priority: .userInitiated) {
            DirectoryLoader.load(url, showHidden: hidden)
        }.value
        guard token == loadToken else { return }
        rawItems = loaded
        FinderTagCatalog.shared.register(loaded)
        isLoading = false
        resort()
    }

    private func resort() {
        var sorted = DirectoryLoader.sort(rawItems, by: sortKey, ascending: sortAscending)
        let term = filter.trimmingCharacters(in: .whitespaces)
        if !term.isEmpty {
            sorted = sorted.filter { $0.name.localizedCaseInsensitiveContains(term) }
        }
        items = sorted
    }

    func reveal(_ url: URL) {
        let parent = url.deletingLastPathComponent()
        if parent.standardizedFileURL != directory.standardizedFileURL {
            navigate(to: parent)
        }
        selection = [url]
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
