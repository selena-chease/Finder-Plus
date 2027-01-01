import Foundation
import AppKit
import Combine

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
                treeChildren = [:]
                if !marks.isEmpty { marks = [:] }
                matches = []
                listingChanges.send()
                onDirectoryChanged?(self)
            }
        }
    }
    var onDirectoryChanged: ((BrowserModel) -> Void)?
    /// Whether the pane is at the computer page, above the folder it showed last.
    @Published var showsComputer = false
    /// Whether this lists the Mac's drives rather than a folder.
    let listsDrives: Bool
    /// Whether this lists the items with a tag, wherever they are, rather than a folder.
    let listsTagged: Bool
    /// The tag whose items are listed.
    private(set) var tagName: String?
    /// Everything that had the tag since its page was opened. Each reload checks
    /// them, so that an item is back as soon as Undo restores it.
    private var tagCandidates: Set<URL> = []
    private var drivesModel: BrowserModel?
    /// The Computer page of this pane, with a view, order and selection of its own.
    var drives: BrowserModel {
        if let drivesModel { return drivesModel }
        let model = BrowserModel(directory: URL(fileURLWithPath: "/Volumes", isDirectory: true), autoLoad: false, listsDrives: true)
        model.store = store
        drivesModel = model
        return model
    }
    /// Tells a comparison that another folder is open or its items changed.
    let listingChanges = PassthroughSubject<Void, Never>()
    /// How the items compare with those of another pane; empty without a comparison.
    @Published private(set) var marks: [URL: FolderComparison.Status] = [:]
    /// Items left out of the listing because the other pane has the same.
    private var matches: Set<URL> = []
    var hidesMatches: Bool { !matches.isEmpty }
    /// Goes up after every reload in column view, whose deeper columns are read apart from the listing.
    @Published private(set) var columnReloads = 0
    @Published private var listing = Listing()
    /// How the folder on screen was reached, or anew for another view of it. It changes together with the listing, so
    /// a view that follows it moves the new items and never an empty pane.
    private(set) var arrival = Arrival()
    private var pendingArrival: Arrival.Direction?
    var items: [FileItem] { listing.items }
    private var scan: Task<[FileItem], Never>?
    private var preparation: Task<Listing?, Never>?
    private var revision = UUID()
    @Published var selection: Set<URL> = [] { didSet { shareCache = nil } }
    /// Where a range selected with `⇧` starts.
    var anchor: URL?
    /// The item last reached, with its section in the icon view.
    var cursor: (url: URL, section: Int)?
    var typing = TypeSelect()
    @Published var reveal: RevealRequest?
    /// The last of these requests that a view on screen has followed.
    var lastRevealed: UUID?
    /// An item whose name the view on screen should let the user edit in its place.
    @Published var renameRequest: URL?
    /// Width of the icon view's content.
    var gridWidth: CGFloat = 0
    @Published var viewMode: ViewMode = .icons {
        didSet {
            if viewMode != .icons && grouping != .none {
                grouping = .none
            } else if listsDrives, viewMode == .icons, oldValue != .icons {
                grouping = .kind
            }
            if viewMode == .tree {
                if oldValue != .tree { Task { await loadTree() } }
            } else if oldValue == .tree {
                treeChildren = [:]
            }
            if filteredColumn != nil, viewMode != .columns { endFilter() }
            if viewMode != oldValue, [.tree, .columns].contains(oldValue) {
                // Items inside expanded folders and deeper columns are not visible in the other views.
                let kept = selection.filter { listing.index[$0] != nil }
                if kept.count != selection.count { selection = kept }
            }
            if viewMode != oldValue { arrival = Arrival() }
            // Icons can mix folders with files; the other views keep them first.
            if [viewMode, oldValue].contains(.tree) || [viewMode, oldValue].contains(.icons) { resort() }
        }
    }
    @Published var sortKey: SortKey = .name { didSet { resort(); loadDetails() } }
    @Published var sortAscending = true { didSet { resort() } }
    @Published var grouping: Grouping = .none { didSet { if grouping != oldValue { resort() } } }
    /// Only items with this in their name are listed. Typed in the search field.
    @Published var filter = "" { didSet { resort() } }
    /// Whether the search field filters this pane instead of searching.
    @Published private(set) var isFiltering = false
    /// The deeper column the filter is for; `nil` when it is for the listing itself.
    @Published private(set) var filteredColumn: URL?
    /// The latest sorting and filtering, to wait for.
    private var sorting: Task<Void, Never>?
    @Published var showHidden = false { didSet { Task { await reload() } } }
    @Published var isLoading = false
    /// Why the open folder shows nothing, when it isn't just empty.
    @Published private(set) var obstacle: DirectoryLoader.Obstacle?

    private(set) var backStack: [URL] = []
    private(set) var forwardStack: [URL] = []
    private var rawItems: [FileItem] = []
    /// Folders open in tree view, remembered while moving between folders.
    private var expandedFolders: Set<URL> = []
    private var treeChildren: [URL: [FileItem]] = [:]
    /// The details the listing was last read with; `nil` before the first read.
    private var loadedDetails: Set<SortKey>?
    private var loadToken = UUID()
    private var watchToken = UUID()
    private var watchSource: DispatchSourceFileSystemObject?
    private var refreshTask: Task<Void, Never>?
    /// The item to select when `folder` has been listed: see `goUp`.
    private var selectOnceListed: (folder: URL, path: String)?
    /// The folder is being opened for watching; see `startWatching`.
    private var watchPending = false
    /// When the folder last changed, as read before the listing and after watching began.
    private var listedChange: FolderChange?, watchedChange: FolderChange?
    /// Waits before opening the folder for watching; set by the tests.
    static var watchDelay: Duration = .zero
    private var hasLoadedOnce = false
    /// The latest saved layout to choose this pane's folder: see `applySavedLayout`.
    var placement: UUID?
    weak var store: AppStore? { didSet { drivesModel?.store = store } }

    init(directory: URL, autoLoad: Bool = true, listsDrives: Bool = false, listsTagged: Bool = false) {
        self.directory = directory
        self.listsTagged = listsTagged
        self.listsDrives = listsDrives
        if listsDrives { grouping = .kind }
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
        openDirectory()
    }

    /// Shows what the folder held when it was listed last, and reads it again.
    private func openDirectory(_ direction: Arrival.Direction? = nil) {
        pendingArrival = direction
        showRemembered()
        startWatching()
        Task { await reload() }
    }

    func copyViewOptions(from other: BrowserModel) {
        viewMode = other.viewMode
        grouping = other.grouping
        sortKey = other.sortKey
        sortAscending = other.sortAscending
        // Setting this rereads the folder, so leave it alone when it is the same.
        if showHidden != other.showHidden { showHidden = other.showHidden }
        if let model = other.drivesModel { drives.copyViewOptions(from: model) }
    }

    var title: String {
        if let tagName { return tagName }
        if showsComputer || listsDrives { return store?.sidebarLabel("drives", "computer", default: ComputerInfo.displayName) ?? ComputerInfo.displayName }
        return directory.locationName ?? directory.lastPathComponent
    }

    /// Redraws titles and rereads item names after the app's language changed.
    func languageChanged() {
        objectWillChange.send()
        RecentListings.shared.removeAll()
        if hasLoadedOnce { Task { await reload() } }
    }
    var canGoBack: Bool { !backStack.isEmpty }
    var canGoForward: Bool { !forwardStack.isEmpty }
    var canGoUp: Bool { directory.path != "/" }

    /// The selected items, in the order they are listed.
    var selectedItems: [FileItem] {
        let found = listed(selection)
        return found.isEmpty && viewMode == .columns ? deeperSelection.filter { selection.contains($0.url) } : found
    }

    /// The file the column view shows a preview of: the only one selected, and no folder.
    var previewedInColumns: FileItem? {
        guard selection.count == 1, let item = selectedItems.first, !item.isBrowsable, !item.isNetwork else { return nil }
        return item
    }

    /// What is selected in a deeper column, which the listing doesn't have.
    var deeperSelection: [FileItem] = []

    private func listed(_ urls: Set<URL>) -> [FileItem] {
        guard !urls.isEmpty else { return [] }
        if viewMode == .tree {
            return urls.compactMap { listing.treeIndex[$0] }.sorted().map { treeRows[$0].item }
        }
        return urls.compactMap { listing.index[$0] }.sorted().map { items[$0] }
    }

    /// The items in the order they are listed. A set has no order of its own, so
    /// menus made from one would change between two openings.
    func inOrder(_ urls: Set<URL>) -> [URL] {
        let known = listed(urls).map(\.url)
        return known.count == urls.count ? known : urls.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    /// What is already known about a listed item, without asking the disk.
    func item(for url: URL) -> FileItem? {
        listing.index[url].map { items[$0] } ?? listing.treeIndex[url].map { treeRows[$0].item }
    }

    /// Whether this is one of the items listed, and not only inside a folder opened among them.
    func lists(_ url: URL) -> Bool { listing.index[url] != nil }

    /// The lines of the tree view; empty in the other views.
    var treeRows: [TreeRow] { listing.treeRows }

    /// The items on screen, top to bottom.
    var visibleItems: [FileItem] {
        if viewMode == .tree { return treeRows.map(\.item) }
        switch grouping {
        // Under Tags an item can be in several sections.
        case .none, .tags: return items
        default:
            let shown = (grouping == .date ? dateGroups : itemGroups).flatMap(\.items)
            return shown.isEmpty ? items : shown
        }
    }

    /// The folder last clicked in column view, which can be deeper than the listing.
    var columnFolder: URL?

    /// The folder Open in Terminal and Open in Editor act on.
    var toolFolder: URL {
        // Everything in one listing shares its parent, so a large selection
        // needs no closer look.
        if viewMode != .tree, selection.count > 1, let first = selection.first, listing.index[first] != nil { return directory }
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

    /// What Peek and Quick Look can step through.
    static func previewable(_ items: [FileItem]) -> [URL] { items.filter { !$0.isNetwork }.map(\.url) }

    /// The open columns, set by the column view while it shows this listing.
    weak var columns: ColumnChain?

    /// What a preview of this item can step through: in the column view, its own column.
    func previewURLs(around url: URL) -> [URL] {
        let column = viewMode == .columns ? columns?.items(beside: url, in: self) : nil
        return Self.previewable(column ?? visibleItems)
    }

    var folders: [FileItem] { listing.folders }
    var files: [FileItem] { listing.files }
    var dateGroups: [(label: String, items: [FileItem])] { listing.dateGroups }
    /// Ready in the listing while it is grouped by tags.
    var tagGroups: [TagGroup] { listing.tagGroups ?? Self.tags(items) }
    /// The sections of every other grouping.
    var itemGroups: [(label: String, items: [FileItem])] { listing.itemGroups }

    fileprivate struct Listing {
        var items: [FileItem] = []
        /// How many there are without the filter.
        var total = 0
        var index: [URL: Int] = [:]
        var folders: [FileItem] = []
        var files: [FileItem] = []
        var dateGroups: [(label: String, items: [FileItem])] = []
        var tagGroups: [TagGroup]?
        var itemGroups: [(label: String, items: [FileItem])] = []
        var treeRows: [TreeRow] = []
        var treeIndex: [URL: Int] = [:]
    }

    /// Labels are English keys, translated where they are shown.
    nonisolated static func sections(_ items: [FileItem], by grouping: Grouping) -> [(label: String, items: [FileItem])] {
        if items.contains(where: { $0.drive != nil }), let sections = driveSections(items, by: grouping) { return sections }
        switch grouping {
        case .none, .date, .tags: return []
        case .folders:
            let files = items.filter { !$0.isBrowsable }
            return folderSection(items) + (files.isEmpty ? [] : [("Files", files)])
        case .kind:
            let groups = Dictionary(grouping: items.filter { !$0.isBrowsable }, by: \.group)
            return folderSection(items) + FileKindGroup.allCases.compactMap { kind in groups[kind].map { (kind.rawValue, $0) } }
        case .modified: return dates(items) { $0.modified }
        case .added: return dates(items) { $0.added }
        case .name:
            let groups = Dictionary(grouping: items) { item -> String in
                guard let first = item.name.first, first.isLetter else { return "#" }
                return String(first).folding(options: .diacriticInsensitive, locale: nil).uppercased()
            }
            return groups.sorted {
                if ($0.key == "#") != ($1.key == "#") { return $1.key == "#" }
                return $0.key.localizedStandardCompare($1.key) == .orderedAscending
            }.map { ($0.key, $0.value) }
        case .size:
            let steps: [(label: String, least: Int64)] = [
                ("Over 1 GB", 1_000_000_000), ("100 MB – 1 GB", 100_000_000), ("10 – 100 MB", 10_000_000),
                ("1 – 10 MB", 1_000_000), ("Under 1 MB", 0),
            ]
            let groups = Dictionary(grouping: items.filter { !$0.isBrowsable }) { item in
                steps.first { item.size >= $0.least }?.label ?? "Under 1 MB"
            }
            return folderSection(items) + steps.compactMap { step in groups[step.label].map { (step.label, $0) } }
        case .ext:
            let groups = Dictionary(grouping: items.filter { !$0.isBrowsable }) { $0.ext.uppercased() }
            let named = groups.filter { !$0.key.isEmpty }
                .sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
                .map { (label: $0.key, items: $0.value) }
            return folderSection(items) + named + (groups[""].map { [("No extension", $0)] } ?? [])
        }
    }

    /// Drives have kinds and sizes of their own; `nil` for a grouping that needs neither.
    nonisolated private static func driveSections(_ items: [FileItem], by grouping: Grouping) -> [(label: String, items: [FileItem])]? {
        func group(_ labels: [String], _ label: (ComputerVolumeItem) -> String) -> [(label: String, items: [FileItem])] {
            let groups = Dictionary(grouping: items) { $0.drive.map(label) ?? "" }
            return labels.compactMap { name in groups[name].map { (name, $0) } }
        }
        switch grouping {
        case .kind:
            return group(["Startup Disk", "Removable Volumes", "Remote Volumes"]) { drive in
                switch drive.category {
                case .startup: return "Startup Disk"
                case .removable: return "Removable Volumes"
                case .remote, .network: return "Remote Volumes"
                }
            }
        case .size:
            let steps: [(label: String, least: Int64)] = [
                ("Over 1 TB", 1_000_000_000_000), ("100 GB – 1 TB", 100_000_000_000),
                ("10 – 100 GB", 10_000_000_000), ("Under 10 GB", 1),
            ]
            return group(steps.map(\.label) + ["Unknown size"]) { drive in
                steps.first { drive.total >= $0.least }?.label ?? "Unknown size"
            }
        default: return nil
        }
    }

    nonisolated private static func folderSection(_ items: [FileItem]) -> [(label: String, items: [FileItem])] {
        let folders = items.filter(\.isBrowsable)
        return folders.isEmpty ? [] : [("Folders", folders)]
    }

    /// One section per day, the latest first; items without a date come last.
    nonisolated private static func dates(_ items: [FileItem], by date: (FileItem) -> Date?) -> [(label: String, items: [FileItem])] {
        let cal = Calendar.current
        var buckets: [Date: [FileItem]] = [:]
        for item in items {
            if Task.isCancelled { return [] }
            buckets[date(item).map(cal.startOfDay) ?? .distantPast, default: []].append(item)
        }
        let f = DateFormatter()
        f.locale = L10n.locale
        f.dateStyle = .medium
        f.timeStyle = .none
        let today = cal.startOfDay(for: Date())
        let yesterday = cal.date(byAdding: .day, value: -1, to: today) ?? today
        return buckets.sorted { $0.key > $1.key }.map { day, items in
            let label: String
            if day == .distantPast { label = "No date" }
            else if day == today { label = "Today" }
            else if day == yesterday { label = "Yesterday" }
            else { label = f.string(from: day) }
            return (label, items)
        }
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

    /// Places a pane that is about to be shown. Nobody opened the folder, so it is
    /// not added to the recents, and the pane has nothing to go back to.
    func start(at url: URL, showsComputer: Bool = false) {
        self.showsComputer = showsComputer
        backStack = []
        forwardStack = []
        selection = []
        endFilter()
        let target = url.standardizedFileURL
        guard target != directory.standardizedFileURL else { return }
        hasLoadedOnce = false
        directory = target
    }

    func navigate(to url: URL, recordHistory: Bool = true) {
        if showsComputer { showsComputer = false }
        let target = url.standardizedFileURL
        let changed = target != directory.standardizedFileURL
        guard changed || !hasLoadedOnce else { return }
        hasLoadedOnce = true
        if changed && recordHistory {
            backStack.append(directory)
            forwardStack.removeAll()
        }
        let direction = Arrival.Direction(from: directory, to: target)
        directory = target
        selection = []
        endFilter()
        store?.addRecent(target)
        openDirectory(direction)
    }

    /// The drive this folder is on got another path.
    func followDrive(from old: String, to new: String) {
        func moved(_ url: URL) -> URL { url.moved(from: old, to: new) }
        backStack = backStack.map(moved)
        forwardStack = forwardStack.map(moved)
        expandedFolders = Set(expandedFolders.map(moved))
        let picked = Set(selection.map(moved))
        if picked != selection { selection = picked }
        drivesModel?.followDrive(from: old, to: new)
        guard moved(directory) != directory else { return }
        directory = moved(directory)
        guard hasLoadedOnce else { return }
        openDirectory()
    }

    func goBack() {
        guard let url = backStack.popLast() else { return }
        forwardStack.append(directory)
        directory = url
        selection = []
        endFilter()
        openDirectory(.back)
    }

    func goForward() {
        guard let url = forwardStack.popLast() else { return }
        backStack.append(directory)
        directory = url
        selection = []
        endFilter()
        openDirectory(.forward)
    }

    func goUp() {
        guard canGoUp else { return }
        // As in Finder, the folder just left is selected in its parent, so ⌘↓
        // goes back in and the arrow keys continue from it.
        let parent = directory.enclosingFolder
        selectOnceListed = (parent.standardizedFileURL, directory.standardizedFileURL.path)
        navigate(to: parent)
    }

    /// Selects an item of this folder and scrolls to it: now, or once the folder
    /// has been listed.
    func selectWhenListed(_ url: URL) {
        // By path: the address of a folder can end in a slash or not.
        let path = url.standardizedFileURL.path
        if let item = item(for: url) ?? items.first(where: { $0.url.standardizedFileURL.path == path }) {
            selectFromKeyboard(item.url)
            return
        }
        selection = [url]
        // The quick filter of a folder that is already open can hide it.
        endFilter()
        if !rawItems.isEmpty { Task { await reload() } }
        selectOnceListed = (directory.standardizedFileURL, url.standardizedFileURL.path)
    }

    /// Lists what was found for a tag; more can be added for the same one later.
    func showTagged(_ tag: String, _ urls: [URL]) {
        if tagName != tag {
            tagName = tag
            tagCandidates = []
            rawItems = []
            treeChildren = [:]
            preparation?.cancel()
            listing = Listing()
            selection = []
            anchor = nil
            cursor = nil
        }
        tagCandidates.formUnion(urls)
        Task { await reload() }
    }

    /// Files that were just made or moved can have the tag too; the search takes a while to find them.
    func noteTagged(_ journal: [FileJournalEntry]) {
        guard tagName != nil else { return }
        // Where each moved or copied item went. Looked up once per known file
        // below: searching all of them for every entry took seconds on the main
        // thread after a few thousand files were copied.
        var moves: [String: URL] = [:]
        let known = tagCandidates
        for entry in journal {
            tagCandidates.insert(entry.from)
            guard entry.kind != .trashed, entry.kind != .staged else { continue }
            tagCandidates.insert(entry.to)
            moves[entry.from.path] = entry.to
        }
        guard !moves.isEmpty else { return }
        // What is inside a folder goes with it.
        for url in known {
            var folder = (url.path as NSString).deletingLastPathComponent
            while folder.count > 1 {
                if let to = moves[folder] {
                    tagCandidates.insert(to.appendingPathComponent(String(url.path.dropFirst(folder.count + 1))))
                    break
                }
                folder = (folder as NSString).deletingLastPathComponent
            }
        }
    }

    /// Those of the items that exist and have the tag, each once.
    nonisolated private static func tagged(_ tag: String, among urls: Set<URL>) -> [FileItem] {
        var seen = Set<String>()
        return urls.compactMap { url in
            guard !Task.isCancelled else { return nil }
            let path = url.standardizedFileURL.path
            guard seen.insert(path).inserted, let item = DirectoryLoader.item(URL(fileURLWithPath: path)) else { return nil }
            // Spotlight can still list an item that has lost the tag. For a Photos library
            // its answer counts, since reading that makes macOS ask for permission.
            if item.url.pathExtension.lowercased() != "photoslibrary", let raw = try? FinderTag.rawTags(on: item.url), !raw.contains(where: { FinderTag.decode($0).name == tag }) { return nil }
            return item
        }
    }

    /// The columns of the tree here.
    var listColumns: ListColumns { listsDrives ? .drives : listsTagged ? .tagged : .files }

    func sort(by key: SortKey, ascending: Bool) {
        if sortKey != key { sortKey = key }
        if sortAscending != ascending { sortAscending = ascending }
    }

    /// What has to be read apart for the columns on screen and the sorting.
    private var neededDetails: Set<SortKey> {
        guard !listsDrives else { return [] }
        let columns = viewMode == .tree ? listColumns.shown : []
        return columns.union([sortKey]).intersection(DirectoryLoader.details)
    }

    /// Reads the listing again if it lacks something now shown or sorted by.
    func loadDetails() {
        guard let loadedDetails, !neededDetails.isSubset(of: loadedDetails) else { return }
        Task { await reload() }
    }

    func reload() async {
        let token = UUID()
        loadToken = token
        let url = directory
        let hidden = showHidden
        let details = neededDetails
        loadedDetails = details
        // The spinner only shows over an empty pane; a refresh of a listed
        // folder must not publish a change and redraw it twice for nothing.
        if rawItems.isEmpty, !isLoading { isLoading = true }
        scan?.cancel()
        // A sort already under way is left alone: `resort` replaces it if the
        // listing turns out to have changed.
        let volumes = listsDrives ? store?.volumes ?? [] : nil, network = store?.showNetwork ?? true
        let tag = listsTagged ? tagName ?? "" : nil, candidates = tagCandidates
        let change = Task.detached(priority: .userInitiated) { volumes == nil && tag == nil ? FolderChange(of: url) : nil }
        let task = Task.detached(priority: .userInitiated) {
            if let tag { return DirectoryLoader.add(details, to: Self.tagged(tag, among: candidates)) }
            _ = await change.value
            return volumes.map { ComputerVolumeItem.listing(volumes: $0, network: network) }
                ?? DirectoryLoader.load(url, showHidden: hidden, details: details)
        }
        scan = task
        var fresh = await task.value
        let changed = await change.value
        guard token == loadToken else { return }
        scan = nil
        listedChange = changed
        refreshIfMissed()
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
        let found = loaded.isEmpty && !listsTagged ? await Task.detached(priority: .userInitiated) { DirectoryLoader.obstacle(url) }.value : nil
        guard token == loadToken else { return }
        if obstacle != found { obstacle = found }
        // The folder was made anew, its drive came back, or it could not be opened
        // before: without this, later changes in it would never show.
        if found == nil, hasLoadedOnce, watchSource == nil, !watchPending, !listsDrives, !listsTagged { startWatching() }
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
            listingChanges.send()
            await resort().value
            guard token == loadToken else { return }
        }
        if viewMode == .tree {
            await loadTree()
            guard token == loadToken else { return }
        }
        selectWanted(among: loaded)
        selectOnceListed = nil
        // Items that left the folder (trashed, moved, renamed) must not stay
        // selected, or the next action would target paths that no longer exist.
        if !selection.isEmpty {
            var present = Set(loaded.map(\.url))
            for items in treeChildren.values { present.formUnion(items.map(\.url)) }
            // Nor does this listing have what is selected in a deeper column.
            let deeper = viewMode == .columns ? deeperSelection.map(\.url).filter(selection.contains) : []
            if !deeper.isEmpty {
                present.formUnion(await Task.detached(priority: .userInitiated) { deeper.filter { FileOps.itemExists($0) } }.value)
                guard token == loadToken else { return }
            }
            let kept = selection.filter { present.contains($0) }
            if kept.count != selection.count { selection = kept }
        }
        if isLoading { isLoading = false }
        if viewMode == .columns { columnReloads += 1 }
        guard !listsDrives else { return }
        if !unchanged {
            await FinderTagCatalog.shared.register(loaded) { self.loadToken == token }
        }
        if listsTagged {
            // The catalog still names those that lost the tag or are gone.
            let present = Set(loaded.map(\.url.path))
            let gone = candidates.filter { !present.contains($0.standardizedFileURL.path) }
            if !gone.isEmpty { await FinderTagCatalog.shared.registerURLs(Array(gone)) }
            guard token == loadToken else { return }
        }
        await readDeferredTags(of: loaded, token: token)
    }

    /// Selects what `goUp` or `selectWhenListed` asked for, if these items have it.
    private func selectWanted(among items: [FileItem]) {
        guard let wanted = selectOnceListed, wanted.folder == directory.standardizedFileURL,
              selection.allSatisfy({ $0.standardizedFileURL.path == wanted.path }),
              let item = items.first(where: { $0.url.standardizedFileURL.path == wanted.path }) else { return }
        selectOnceListed = nil
        selectFromKeyboard(item.url)
    }

    // MARK: - Folders listed before

    /// What the order and the sections of a listing depend on, besides its items.
    fileprivate struct Arrangement: Equatable {
        let key: SortKey, ascending: Bool, grouping: Grouping, mixed: Bool
    }

    /// The arrangement now; `nil` where the listing also depends on something else: the
    /// open folders of a tree, a filter, a comparison, or today's date.
    private var arrangement: Arrangement? {
        guard viewMode != .tree, matches.isEmpty, filter.isEmpty,
              ![.date, .modified, .added].contains(grouping) else { return nil }
        return Arrangement(key: sortKey, ascending: sortAscending, grouping: grouping, mixed: grouping == .none && viewMode == .icons)
    }

    /// Fills the pane with the items the folder had last time, while `reload` looks for
    /// changes. Going back, or between two folders, then needs no wait at all.
    private func showRemembered() {
        guard !listsDrives, !listsTagged, rawItems.isEmpty,
              let known = RecentListings.shared.listing(of: directory, showHidden: showHidden),
              neededDetails.isSubset(of: known.details) else { return }
        rawItems = known.items
        loadedDetails = known.details
        listingChanges.send()
        if let arranged = known.arranged, known.arrangement == arrangement {
            // One still on its way, such as for a filter just cleared, knows no items yet.
            preparation?.cancel()
            preparation = nil
            arrive()
            listing = arranged
            selectWanted(among: known.items)
        } else { resort() }
    }

    private func remember() {
        // With a filter on, what was kept before it is still the better thing to come back to.
        guard !listsDrives, !listsTagged, hasLoadedOnce, filter.isEmpty else { return }
        let arrangement = arrangement
        RecentListings.shared.note(.init(items: rawItems, details: loadedDetails ?? [], arrangement: arrangement,
                                         arranged: arrangement == nil ? nil : listing), of: directory, showHidden: showHidden)
    }

    /// The listing about to be shown is the first one of the folder just opened.
    private func arrive() {
        guard let direction = pendingArrival else { return }
        pendingArrival = nil
        arrival = Arrival(direction: direction)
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

    // MARK: - Comparison

    func showComparison(_ marks: [URL: FolderComparison.Status], hidingSame: Bool) {
        if self.marks != marks { self.marks = marks }
        let same = hidingSame ? Set(marks.filter { $0.value == .same }.keys) : []
        guard same != matches else { return }
        matches = same
        // Nothing may stay selected out of sight.
        var unseen = selection.intersection(same)
        if viewMode == .tree {
            // The rows of a folder leave with it.
            unseen.formUnion(selection.filter { url in same.contains { url.path.hasPrefix($0.path + "/") } })
        }
        if !unseen.isEmpty { selection.subtract(unseen) }
        resort()
    }

    func mark(for url: URL) -> FolderComparison.Status? {
        guard !marks.isEmpty else { return nil }
        if let mark = marks[url] { return mark }
        // The tree and the columns reach deeper: all of a folder only here is only here.
        let top = directory.path.count
        var folder = url.deletingLastPathComponent()
        while folder.path.count > top {
            if let mark = marks[folder] { return mark == .onlyHere ? mark : nil }
            folder.deleteLastPathComponent()
        }
        return nil
    }

    // MARK: - Tree view

    func setExpanded(_ url: URL, _ expand: Bool) {
        if expand {
            guard expandedFolders.insert(url).inserted else { return }
            Task { await loadTree(from: url) }
        } else {
            guard expandedFolders.remove(url) != nil else { return }
            treeChildren[url] = nil
            // Nothing may stay selected out of sight; the folder takes over.
            let prefix = url.path + "/"
            let hidden = selection.filter { $0.path.hasPrefix(prefix) }
            if !hidden.isEmpty { selection = selection.subtracting(hidden).union([url]) }
        }
        resort()
    }

    /// Right arrow: opens the selected folder, or steps into an open one.
    func expandSelection() -> Bool {
        guard selection.count == 1, let url = selection.first, let index = listing.treeIndex[url],
              treeRows[index].item.isBrowsable else { return false }
        if !treeRows[index].isExpanded {
            setExpanded(url, true)
        } else if index + 1 < treeRows.count, treeRows[index + 1].depth > treeRows[index].depth {
            selectFromKeyboard(treeRows[index + 1].id)
        }
        return true
    }

    /// Left arrow: closes the selected folder, or steps out to the one around it.
    func collapseSelection() -> Bool {
        guard selection.count == 1, let url = selection.first, let index = listing.treeIndex[url] else { return false }
        let row = treeRows[index]
        if row.isExpanded {
            setExpanded(url, false)
        } else if let parent = treeRows[..<index].last(where: { $0.depth < row.depth }) {
            selectFromKeyboard(parent.id)
        }
        return true
    }

    /// Reads one expanded folder, or all of them again, and shows any change.
    private func loadTree(from folder: URL? = nil) async {
        let root = directory, hidden = showHidden, open = expandedFolders, details = neededDetails
        let starts = folder.map { [$0] } ?? rawItems.filter { $0.isBrowsable && open.contains($0.url) }.map(\.url)
        let found = await Task.detached(priority: .userInitiated) {
            FileTree.load(starts, expanded: open, showHidden: hidden, details: details)
        }.value
        guard root == directory, hidden == showHidden, viewMode == .tree else { return }
        var next = treeChildren
        // A full read also forgets folders that are gone, but not those
        // expanded while it was running.
        if folder == nil { next = next.filter { !open.contains($0.key) || found[$0.key] != nil } }
        for (url, items) in found where expandedFolders.contains(url) { next[url] = items }
        guard next != treeChildren else { return }
        treeChildren = next
        await resort().value
        await FinderTagCatalog.shared.register(found.values.flatMap { $0 }) { self.directory == root }
    }

    // Publish one consistent snapshot, including the indexes used on every redraw.
    @discardableResult
    private func resort() -> Task<Void, Never> {
        preparation?.cancel()
        let id = UUID()
        revision = id
        let source = matches.isEmpty ? rawItems : rawItems.filter { !matches.contains($0.url) }, key = sortKey, ascending = sortAscending
        let term = filteredColumn == nil ? filterTerm : ""
        let group = grouping, isTree = viewMode == .tree
        let mixed = grouping == .none && viewMode == .icons && !listsTagged
        let children = treeChildren, expanded = expandedFolders, scattered = listsTagged
        let task = Task.detached(priority: .userInitiated) { () -> Listing? in
            guard !Task.isCancelled else { return nil }
            let matches = term.isEmpty ? source : source.filter { $0.matches(filter: term) }
            let sorted = DirectoryLoader.sort(matches, by: key, ascending: ascending, foldersFirst: !mixed)
            guard !Task.isCancelled else { return nil }
            let files = sorted.filter { !$0.isBrowsable }
            let index = Dictionary(sorted.enumerated().map { ($0.element.url, $0.offset) }, uniquingKeysWith: { first, _ in first })
            let rowsOfTree = isTree ? FileTree.rows(root: source, children: children, expanded: expanded,
                                                    filter: term, by: key, ascending: ascending, scattered: scattered) : []
            let treeIndex = Dictionary(rowsOfTree.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { first, _ in first })
            guard !Task.isCancelled else { return nil }
            return Listing(items: sorted, total: source.count, index: index, folders: sorted.filter(\.isBrowsable), files: files,
                           dateGroups: group == .date ? Self.dates(sorted) { $0.created ?? $0.modified } : [], tagGroups: group == .tags ? Self.tags(sorted) : nil,
                           itemGroups: Self.sections(sorted, by: group), treeRows: rowsOfTree, treeIndex: treeIndex)
        }
        preparation = task
        let done = Task { [weak self] in
            guard let result = await task.value, !task.isCancelled, self?.revision == id else { return }
            self?.arrive()
            self?.listing = result
            self?.preparation = nil
            self?.remember()
            self?.deselectFilteredOut()
        }
        sorting = done
        return done
    }

    // MARK: - Filter

    /// The filter as it is compared with the names.
    var filterTerm: String { filter.trimmingCharacters(in: .whitespaces) }

    /// The folder whose items the filter narrows down.
    var filterTitle: String { filteredColumn?.displayName ?? title }

    /// How many items the filter leaves, and of how many. In the tree and in a
    /// deeper column it is not the listing alone that is filtered.
    var filterCount: (shown: Int, total: Int)? {
        guard !filterTerm.isEmpty, filteredColumn == nil, viewMode != .tree else { return nil }
        return (items.count, listing.total)
    }

    /// Lets the search field filter this pane: in column view, the column with the selection.
    func startFilter(_ text: String = "") {
        isFiltering = true
        filteredColumn = viewMode == .columns ? columns?.deeperColumn(in: self) : nil
        if filter != text { filter = text }
    }

    func endFilter() {
        if isFiltering { isFiltering = false }
        let wasDeeper = filteredColumn != nil
        if wasDeeper { filteredColumn = nil }
        if !filter.isEmpty || wasDeeper { filter = "" }
    }

    /// Waits until the listing shows what was last asked for.
    func settled() async {
        while let task = sorting {
            await task.value
            if task == sorting { return }
        }
    }

    /// Ends the filter if it would hide one of these: something just made must be seen.
    func endFilter(hiding paths: Set<String>) async {
        let term = filterTerm
        guard !term.isEmpty, filteredColumn == nil, !paths.isEmpty,
              rawItems.contains(where: { !$0.matches(filter: term) && paths.contains($0.url.standardizedFileURL.path) }) else { return }
        endFilter()
        await settled()
    }

    /// Nothing may stay selected out of sight, where ⌘⌫ would still reach it.
    private func deselectFilteredOut() {
        guard !filterTerm.isEmpty, !selection.isEmpty else { return }
        if viewMode == .columns, let columns {
            columns.deselectFilteredOut(in: self)
            return
        }
        let kept = selection.filter { viewMode == .tree ? listing.treeIndex[$0] != nil : listing.index[$0] != nil }
        if kept.count != selection.count { selection = kept }
    }

    // MARK: - Live refresh (always opens fd off the main thread to avoid TCC/I/O freezes)

    private func startWatching() {
        watchSource?.cancel()
        watchSource = nil
        let token = UUID()
        watchToken = token
        watchPending = true
        watchedChange = nil
        let folder = directory, path = folder.path, delay = Self.watchDelay

        Task.detached(priority: .utility) { [weak self] in
            if delay > .zero { try? await Task.sleep(for: delay) }
            let fd = open(path, O_EVTONLY)
            await MainActor.run { [weak self] in
                guard let self, self.watchToken == token else {
                    if fd >= 0 { close(fd) }
                    return
                }
                self.watchPending = false
                // Not reachable now, such as a drive that isn't connected: the next
                // listing that succeeds starts watching.
                guard fd >= 0 else { return }
                let source = DispatchSource.makeFileSystemObjectSource(
                    fileDescriptor: fd,
                    eventMask: [.write, .attrib, .delete, .rename, .revoke],
                    queue: .main
                )
                source.setEventHandler { [weak self, weak source] in
                    guard let self else { return }
                    // The folder itself was removed, renamed or its drive taken away:
                    // this descriptor will never report anything again, also when a
                    // folder of the same name is made anew. `reload` watches again.
                    if let source, self.watchSource === source, !source.data.intersection([.delete, .rename, .revoke]).isEmpty {
                        source.cancel()
                        self.watchSource = nil
                    }
                    self.refreshSoon()
                }
                source.setCancelHandler {
                    close(fd)
                }
                source.resume()
                self.watchSource = source
                Task { [weak self] in
                    let change = await Task.detached(priority: .utility) { FolderChange(of: folder) }.value
                    guard let self, self.watchToken == token else { return }
                    self.watchedChange = change
                    self.refreshIfMissed()
                }
            }
        }
    }

    /// Changes that keep coming, such as files being copied in by another app,
    /// show every 0.3 s rather than once they stop.
    private func refreshSoon() {
        guard refreshTask == nil else { return }
        refreshTask = Task {
            try? await Task.sleep(nanoseconds: 300_000_000)
            refreshTask = nil
            guard !Task.isCancelled else { return }
            await reload()
        }
    }

    /// The folder is listed before it is watched, so a change in between is never
    /// reported. Checked once, when both are done.
    private func refreshIfMissed() {
        guard let listedChange, let watchedChange, listedChange.folder == watchedChange.folder else { return }
        self.watchedChange = nil
        if listedChange != watchedChange { refreshSoon() }
    }
}

/// When something was last added to, removed from or renamed in a folder.
private struct FolderChange: Equatable, Sendable {
    let folder: URL
    private let seconds: Int, nanoseconds: Int

    init?(of folder: URL) {
        var info = stat()
        guard stat(folder.path, &info) == 0 else { return nil }
        self.folder = folder
        seconds = info.st_mtimespec.tv_sec
        nanoseconds = info.st_mtimespec.tv_nsec
    }
}

/// How a pane got to the folder it shows.
struct Arrival: Equatable {
    enum Direction {
        /// Deeper into the folders or ahead in the history, and the way back.
        case forward, back
        /// To a folder somewhere else.
        case elsewhere

        init(from old: URL, to new: URL) {
            let (old, new) = (old.standardizedFileURL.path, new.standardizedFileURL.path)
            func holds(_ folder: String, _ item: String) -> Bool { item.hasPrefix(folder == "/" ? folder : folder + "/") }
            self = holds(old, new) ? .forward : holds(new, old) ? .back : .elsewhere
        }
    }

    let id = UUID()
    var direction = Direction.elsewhere
}

/// The folders listed last, in any window. They are only shown until the folder has
/// been read again, so what is kept here can be out of date but never stays so.
@MainActor
private final class RecentListings {
    static let shared = RecentListings()
    private static let maxFolders = 40, maxItems = 40_000

    struct Entry {
        let items: [FileItem]
        let details: Set<SortKey>
        let arrangement: BrowserModel.Arrangement?
        let arranged: BrowserModel.Listing?
    }
    private struct Key: Hashable { let path: String, showHidden: Bool }

    private var entries: [Key: Entry] = [:]
    /// The one used last at the end.
    private var order: [Key] = []
    private var count = 0

    func listing(of folder: URL, showHidden: Bool) -> Entry? {
        let key = Key(path: folder.path, showHidden: showHidden)
        guard let entry = entries[key] else { return nil }
        order.removeAll { $0 == key }
        order.append(key)
        return entry
    }

    func note(_ entry: Entry, of folder: URL, showHidden: Bool) {
        let key = Key(path: folder.path, showHidden: showHidden)
        forget(key)
        // An empty folder is read at once, and one that can't be read looks empty too.
        guard !entry.items.isEmpty, entry.items.count <= Self.maxItems else { return }
        entries[key] = entry
        order.append(key)
        count += entry.items.count
        while order.count > Self.maxFolders || count > Self.maxItems { forget(order[0]) }
    }

    func removeAll() {
        entries = [:]
        order = []
        count = 0
    }

    private func forget(_ key: Key) {
        guard let old = entries.removeValue(forKey: key) else { return }
        count -= old.items.count
        order.removeAll { $0 == key }
    }
}

extension URL {
    /// The same item after the folder at `old`, which it is or lies in, went to `new`.
    func moved(from old: String, to new: String) -> URL {
        let path = standardizedFileURL.path
        guard path == old || path.hasPrefix(old + "/") else { return self }
        // A listing names the items of /tmp and /var with /private in front, and a
        // selection without it would not be found there.
        let front = self.path.hasPrefix("/private" + old) ? "/private" : ""
        return URL(fileURLWithPath: front + new + String(path.dropFirst(old.count)), isDirectory: hasDirectoryPath)
    }
}
