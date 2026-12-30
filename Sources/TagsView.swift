import SwiftUI
import AppKit
import Darwin

// Finder stores each tag as a name followed by a newline and color index in
// the com.apple.metadata:_kMDItemUserTags binary property list. That index is
// kept as found when a file is rewritten, but never shown: the colour of a tag
// is chosen in Finder Plus and kept in its own settings.
struct FinderTagDefinition: Identifiable, Hashable, Codable {
    let name: String
    let colorIndex: Int?
    var id: String { name }
    @MainActor var color: Color { FinderTag.color(for: name) ?? Theme.tertiary.opacity(0.55) }
}

enum FinderTag {
    static let attribute = "com.apple.metadata:_kMDItemUserTags"

    /// Colours offered for a tag, as 0xRRGGBB. Any other colour can be picked too.
    static let palette: [(name: String, hex: Int)] = [
        ("Red", 0xFF5A54), ("Orange", 0xFF9F0A), ("Yellow", 0xFFD60A), ("Green", 0x30D158), ("Teal", 0x40C8E0),
        ("Blue", 0x0A84FF), ("Purple", 0xBF5AF2), ("Pink", 0xFF6FB5), ("Brown", 0xAC8E68), ("Gray", 0x8E8E93),
    ]

    /// The colour chosen for a tag in Finder Plus; nil until one is chosen.
    @MainActor
    static func color(for tagName: String) -> Color? {
        FinderTagCatalog.shared.customColors[tagName].map { Color(hex: UInt32($0 & 0xFFFFFF)) }
    }

    static func hex(of color: Color) -> Int? {
        guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        func part(_ value: CGFloat) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
        return part(rgb.redComponent) << 16 | part(rgb.greenComponent) << 8 | part(rgb.blueComponent)
    }

    static func isValidName(_ name: String) -> Bool {
        !name.isEmpty && !name.contains("\n") && !name.contains("\r") && name == name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // Only strip a final newline followed by a valid Finder color index.
    static func decode(_ value: String) -> FinderTagDefinition {
        if let newline = value.lastIndex(of: "\n"),
           let index = Int(value[value.index(after: newline)...]), (0...7).contains(index) {
            return FinderTagDefinition(name: String(value[..<newline]), colorIndex: index)
        }
        return FinderTagDefinition(name: value, colorIndex: nil)
    }

    static func rawTags(on url: URL) throws -> [String] {
        let path = url.path
        let size = getxattr(path, attribute, nil, 0, 0, 0)
        if size < 0 {
            if errno == ENOATTR { return [] }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        guard size > 0 else { return [] }
        var data = Data(count: size)
        let count = data.withUnsafeMutableBytes { bytes in
            getxattr(path, attribute, bytes.baseAddress, bytes.count, 0, 0)
        }
        guard count >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        data.count = count
        guard let tags = try PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return tags
    }

    static func definitions(on url: URL) -> [FinderTagDefinition] {
        ((try? rawTags(on: url)) ?? []).map(decode)
    }

    static func names(on url: URL) -> [String] {
        let native = definitions(on: url)
        if !native.isEmpty { return native.map(\.name) }
        return (try? url.resourceValues(forKeys: [.tagNamesKey]))?.tagNames ?? []
    }

    static func colorIndices(on url: URL) -> [String: Int] {
        Dictionary(definitions(on: url).compactMap { tag in
            tag.colorIndex.map { (tag.name, $0) }
        }, uniquingKeysWith: { first, _ in first })
    }

    // Preserve every unrelated tag's original encoded value (including its
    // color). Write the native Finder xattr, not a separate app-local label.
    static func set(_ tag: FinderTagDefinition, enabled: Bool, on url: URL) throws {
        var values = try rawTags(on: url)
        let existing = values.contains { decode($0).name == tag.name }
        guard enabled != existing else { return }
        if enabled {
            values.append("\(tag.name)\n\(tag.colorIndex ?? 0)")
        } else {
            values.removeAll { decode($0).name == tag.name }
        }
        try write(values, to: url)
    }

    /// Renames a tag on one item, or removes it when `newName` is nil. Other
    /// tags and their stored values are left as they are. Returns whether the
    /// item had the tag.
    @discardableResult
    static func replace(_ name: String, with newName: String?, on url: URL) throws -> Bool {
        let values = try rawTags(on: url)
        guard values.contains(where: { decode($0).name == name }) else { return false }
        let alreadyThere = newName.map { new in values.contains { decode($0).name == new } } ?? false
        var next: [String] = []
        for value in values {
            let tag = decode(value)
            guard tag.name == name else { next.append(value); continue }
            if let newName, !alreadyThere { next.append(tag.colorIndex.map { "\(newName)\n\($0)" } ?? newName) }
        }
        try write(next, to: url)
        return true
    }

    /// Items that carry the tag: what Spotlight knows plus `known`, each checked on disk.
    static func items(tagged name: String, known: [URL]) -> [URL] {
        let escaped = name.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let output = Shell.run("/usr/bin/mdfind", ["-0", "kMDItemUserTags == \"\(escaped)\""], timeout: 30, requireSuccess: false) ?? ""
        let found = output.split(separator: "\0").map { URL(fileURLWithPath: String($0)) }
        var seen = Set<String>()
        return (found + known).map(\.standardizedFileURL).filter { url in
            seen.insert(url.path).inserted && definitions(on: url).contains { $0.name == name }
        }
    }

    static func removeAll(on url: URL) throws {
        try write([], to: url)
    }

    private static func write(_ values: [String], to url: URL) throws {
        let data = try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0)
        let result = data.withUnsafeBytes { bytes in
            setxattr(url.path, attribute, bytes.baseAddress, bytes.count, 0, 0)
        }
        guard result == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }
}

@MainActor
final class FinderTagCatalog: NSObject, ObservableObject {
    static let shared = FinderTagCatalog()
    @Published private(set) var tags: [FinderTagDefinition] = []
    private var preferredNames: [String] = []
    private var preferencesTask: Task<Void, Never>?
    private var synchronizedTags: [FinderTagDefinition] = []
    /// Colours chosen in Finder Plus, by tag name, as 0xRRGGBB.
    @Published private(set) var customColors: [String: Int] = [:]
    /// Tags deleted here. Finder may still list their names; they stay out of
    /// sight unless a file turns up that carries one again.
    private var deletedNames: Set<String> = []
    /// Tags made in Finder Plus, listed whether or not a file carries them.
    private var createdNames: Set<String> = []
    /// Called when a deleted tag is found on a file again.
    var onTagFound: ((String) -> Void)?

    func configure(colors: [String: Int], deleted: Set<String>, created: Set<String>) {
        if colors != customColors { customColors = colors }
        if deleted != deletedNames || created != createdNames {
            deletedNames = deleted
            createdNames = created
            publish()
        }
    }

    /// Drops what is known about a tag that was renamed or deleted.
    func forget(_ name: String) {
        for url in knownSources[name] ?? [] {
            tagsBySource[url]?.remove(name)
            if tagsBySource[url]?.isEmpty == true { tagsBySource[url] = nil }
        }
        knownSources[name] = nil
        indexedNames.remove(name)
        publish()
    }

    private func found(_ name: String) {
        if deletedNames.contains(name) { onTagFound?(name) }
    }
    private var indexedNames: Set<String> = []
    private var knownSources: [String: Set<URL>] = [:]
    private var tagsBySource: [URL: Set<String>] = [:]

    private func replaceSource(_ url: URL, names: Set<String>) {
        let previous = tagsBySource[url] ?? []
        guard previous != names else { return }
        for name in previous.subtracting(names) { knownSources[name]?.remove(url) }
        for name in names.subtracting(previous) { knownSources[name, default: []].insert(url) }
        tagsBySource[url] = names.isEmpty ? nil : names
    }
    private var query: NSMetadataQuery?
    private var samplingTask: Task<Void, Never>?
    private var progressTask: Task<Void, Never>?

    override init() {
        super.init()
        refreshPreferences()
    }

    func refreshPreferences() {
        preferencesTask?.cancel()
        preferencesTask = Task { [weak self] in
            let (prefs, synced) = await Task.detached(priority: .userInitiated) { Self.readPreferences() }.value
            guard let self, !Task.isCancelled else { return }
            let ordered = self.applyFinderPreferences(prefs, synced)
            let tags = await Task.detached(priority: .utility) { FinderTagPreferences.synchronizedTags() }.value
            guard !Task.isCancelled else { return }
            self.synchronizedTags = tags
            self.applyPreferences(ordered)
        }
    }

    nonisolated private static func readPreferences() -> (finder: [String: Any], synced: [String: Any]) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let finderURL = home.appendingPathComponent("Library/Preferences/com.apple.finder.plist")
        let filePrefs = (try? Data(contentsOf: finderURL)).flatMap { try? PropertyListSerialization.propertyList(from: $0, options: [], format: nil) as? [String: Any] } ?? [:]
        let prefs = filePrefs.merging(UserDefaults.standard.persistentDomain(forName: "com.apple.finder") ?? [:]) { _, current in current }
        let syncedURL = home.appendingPathComponent("Library/SyncedPreferences/com.apple.finder.plist")
        let synced: [String: Any] = (try? Data(contentsOf: syncedURL))
            .flatMap { try? PropertyListSerialization.propertyList(from: $0, options: [], format: nil) as? [String: Any] } ?? [:]
        return (prefs, synced)
    }

    /// Finder's list supplies tag names and their order only, never colours.
    private func applyFinderPreferences(_ prefs: [String: Any], _ synced: [String: Any]) -> [String] {
        let favorites = (prefs["FavoriteTagNames"] as? [String] ?? []).map(FinderTag.decode)
        var ordered = favorites.map(\.name).filter { !$0.isEmpty }
        for source in [synced, prefs] {
            for tag in FinderTagPreferences.definitions(source) where !ordered.contains(tag.name) {
                ordered.append(tag.name)
            }
        }
        // Finder always offers its seven standard tags, whether or not they are
        // among its favourites; list them after the user's own, in Finder's order.
        let labels = NSWorkspace.shared.fileLabels
        for index in [6, 7, 5, 2, 4, 3, 1] where labels.indices.contains(index) {
            let name = labels[index]
            if !name.isEmpty, !ordered.contains(name) { ordered.append(name) }
        }
        applyPreferences(ordered)
        return ordered
    }

    private func applyPreferences(_ names: [String]) {
        preferredNames = names
        for tag in synchronizedTags where !preferredNames.contains(tag.name) {
            preferredNames.append(tag.name)
        }
        publish()
    }

    func start() {
        refreshPreferences()
        guard query == nil else { return }
        let q = NSMetadataQuery()
        q.predicate = NSPredicate(format: "kMDItemUserTags LIKE %@", "*")
        // The default scope includes all indexed locations. Setting the local-computer
        // scope explicitly can raise an Objective-C exception on some macOS systems.
        q.valueListAttributes = ["kMDItemUserTags"]
        q.notificationBatchingInterval = 1
        // Spotlight can deliver every result and still never report that it
        // finished, so tags are also read while it is gathering.
        for name in [Notification.Name.NSMetadataQueryDidFinishGathering, .NSMetadataQueryDidUpdate, .NSMetadataQueryGatheringProgress] {
            NotificationCenter.default.addObserver(self, selector: #selector(gather(_:)), name: name, object: q)
        }
        query = q
        if !q.start() {
            NotificationCenter.default.removeObserver(self, name: .NSMetadataQueryDidFinishGathering, object: q)
            NotificationCenter.default.removeObserver(self, name: .NSMetadataQueryDidUpdate, object: q)
            NotificationCenter.default.removeObserver(self, name: .NSMetadataQueryGatheringProgress, object: q)
            query = nil
        }
    }

    // Also register real tags from opened folders, including those outside
    // Spotlight's indexed locations.
    func registeredURLs(for name: String) -> [URL] {
        Array(knownSources[name, default: []])
    }

    func registerURLs(_ urls: [URL]) async {
        let entries = await Task.detached(priority: .utility) {
            urls.map { ($0, FinderTag.definitions(on: $0)) }
        }.value
        guard !Task.isCancelled else { return }
        for (url, tags) in entries { registerNative(tags, on: url) }
        publish()
    }

    private func registerNative(_ tags: [FinderTagDefinition], on url: URL) {
        let url = url.standardizedFileURL
        replaceSource(url, names: Set(tags.map(\.name)))
        for tag in tags {
            indexedNames.insert(tag.name)
            found(tag.name)
        }
    }

    func register(_ items: [FileItem], isCurrent: () -> Bool) async {
        var changed = false
        guard !knownSources.isEmpty || items.contains(where: { !$0.tags.isEmpty }) else { return }
        for (offset, item) in items.enumerated() {
            if offset.isMultiple(of: 128) {
                await Task.yield()
                guard isCurrent() else { break }
            }
            let url = item.url.standardizedFileURL
            replaceSource(url, names: Set(item.tags))
            for name in item.tags {
                found(name)
                if !indexedNames.contains(name) {
                    indexedNames.insert(name)
                    changed = true
                }
            }
        }
        if changed { publish() }
    }

    @objc private func gather(_ notification: Notification) {
        guard let q = notification.object as? NSMetadataQuery, q === query else { return }
        if notification.name == .NSMetadataQueryGatheringProgress {
            // Progress arrives in bursts: read once the burst has settled.
            progressTask?.cancel()
            progressTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard !Task.isCancelled, let self, q === self.query else { return }
                self.collect(from: q)
            }
            return
        }
        collect(from: q)
    }

    private func collect(from q: NSMetadataQuery) {
        q.disableUpdates()
        var names: Set<String> = []
        for tuple in q.valueLists["kMDItemUserTags"] ?? [] {
            if let name = tuple.value as? String { names.insert(FinderTag.decode(name).name) }
            else if let values = tuple.value as? [String] { names.formUnion(values.map { FinderTag.decode($0).name }) }
        }
        q.enableUpdates()
        indexedNames.formUnion(names)
        publish()
    }

    private func publish() {
        let otherNames = indexedNames.union(createdNames).subtracting(preferredNames)
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        var seen = Set<String>()
        let next = (preferredNames + otherNames)
            .filter { !$0.isEmpty && !deletedNames.contains($0) && seen.insert($0).inserted }
            .map { FinderTagDefinition(name: $0, colorIndex: nil) }
        if next != tags { tags = next }
    }
}

@MainActor
final class TagQueryModel: NSObject, ObservableObject {
    @Published var results: [URL] = []
    @Published var isSearching = false
    private var query: NSMetadataQuery?
    private var currentTag = ""
    private var sorting: Task<Void, Never>?

    func start(tag: String) {
        stop()
        currentTag = tag
        results = FinderTagCatalog.shared.registeredURLs(for: tag)
        let q = NSMetadataQuery()
        q.predicate = NSPredicate(format: "kMDItemUserTags == %@", tag)
        // The default scope includes all indexed locations. Setting the local-computer
        // scope explicitly can raise an Objective-C exception on some macOS systems.
        NotificationCenter.default.addObserver(
            self, selector: #selector(gather(_:)),
            name: .NSMetadataQueryDidFinishGathering, object: q
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(gather(_:)),
            name: .NSMetadataQueryGatheringProgress, object: q
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(gather(_:)),
            name: .NSMetadataQueryDidUpdate, object: q
        )
        isSearching = true
        query = q
        if !q.start() {
            let local = results
            stop()
            results = local
            return
        }
        // Spotlight does not always report the end of gathering.
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if let self, self.query === q { self.isSearching = false }
        }
    }

    func stop() {
        if let q = query {
            query = nil
            NotificationCenter.default.removeObserver(self, name: .NSMetadataQueryDidFinishGathering, object: q)
            NotificationCenter.default.removeObserver(self, name: .NSMetadataQueryGatheringProgress, object: q)
            NotificationCenter.default.removeObserver(self, name: .NSMetadataQueryDidUpdate, object: q)
            if q.isStarted && !q.isStopped { q.stop() }
        }
        query = nil
        sorting?.cancel()
        isSearching = false
        results = []
    }

    @objc private func gather(_ note: Notification) {
        guard let q = note.object as? NSMetadataQuery, q === query else { return }
        q.disableUpdates()
        var urls: [URL] = []
        for i in 0..<min(q.resultCount, 5000) {
            if let item = q.result(at: i) as? NSMetadataItem,
               let path = item.value(forAttribute: NSMetadataItemPathKey) as? String {
                urls.append(URL(fileURLWithPath: path))
            }
        }
        q.enableUpdates()
        let found = Set(urls + FinderTagCatalog.shared.registeredURLs(for: currentTag))
        sorting?.cancel()
        sorting = Task { [weak self] in
            let sorted = await Task.detached(priority: .userInitiated) {
                found.map { ($0, $0.displayName) }
                    .sorted { $0.1.localizedStandardCompare($1.1) == .orderedAscending }.map(\.0)
            }.value
            if !Task.isCancelled { self?.results = sorted }
        }
        if note.name == .NSMetadataQueryDidFinishGathering { isSearching = false }
    }
}

enum TagViewMode: String, CaseIterable, Identifiable {
    case standardIcons
    case icons
    case list
    case detailedList
    case gallery

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .standardIcons: return "square.grid.3x3"
        case .icons: return "square.grid.2x2"
        case .list: return "list.bullet"
        case .detailedList: return "tablecells"
        case .gallery: return "rectangle.split.1x2"
        }
    }

    var label: String {
        switch self {
        case .standardIcons: return "Standard Icons"
        case .icons: return "Cards"
        case .list: return "List"
        case .detailedList: return "Detailed List"
        case .gallery: return "Gallery"
        }
    }
}

struct TagResultItem: Identifiable, Hashable {
    let url: URL
    let name: String
    let isDirectory: Bool
    let isPackage: Bool
    let size: Int64
    let modified: Date?
    let kind: String
    /// The file's own tag colours, read with the rest of its metadata.
    var tagColors: [String: Int] = [:]

    var id: String { url.path }
    var isBrowsable: Bool { isDirectory && !isPackage }

    static func build(from url: URL) -> TagResultItem {
        let rv = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .fileSizeKey, .totalFileAllocatedSizeKey, .contentModificationDateKey, .localizedTypeDescriptionKey])
        let isDir = rv?.isDirectory ?? false
        let isPkg = rv?.isPackage ?? false
        let kind: String
        if isDir && !isPkg { kind = "Folder" }
        else if let desc = rv?.localizedTypeDescription, !desc.isEmpty { kind = desc }
        else { kind = url.pathExtension.isEmpty ? "Document" : url.pathExtension.uppercased() }
        return TagResultItem(
            url: url,
            name: url.displayName,
            isDirectory: isDir,
            isPackage: isPkg,
            size: Int64(rv?.totalFileAllocatedSize ?? rv?.fileSize ?? 0),
            modified: rv?.contentModificationDate,
            kind: kind,
            tagColors: isDir && !isPkg ? FinderTag.colorIndices(on: url) : [:]
        )
    }

    var fileItem: FileItem {
        FileItem(
            url: url,
            name: name,
            isDirectory: isDirectory,
            isPackage: isPackage,
            isHidden: false,
            size: size,
            modified: modified,
            created: nil,
            kind: kind,
            tags: []
        )
    }
}

struct TagResultsView: View {
    let tagName: String
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore
    @StateObject private var model = TagQueryModel()
    @ObservedObject private var tagCatalog = FinderTagCatalog.shared
    @AppStorage("tagResultsViewMode") private var viewModeRaw = TagViewMode.list.rawValue
    @State private var sortKey: SortKey = .name
    @State private var sortAscending = true
    @State private var selectedURL: URL?
    /// Set by the keyboard, to scroll to the item it reached.
    @State private var reveal: RevealRequest?
    @State private var contentWidth: CGFloat = 0
    @FocusState private var hasKeyboard: Bool
    // File metadata for the results, read off the main thread when they change.
    @State private var builtItems: [TagResultItem] = []

    private var viewMode: TagViewMode {
        TagViewMode(rawValue: viewModeRaw) ?? .list
    }

    private var tagColor: Color {
        tagCatalog.tags.first { $0.name == tagName }?.color ?? Theme.accent
    }

    private static let sortKeys: [SortKey] = [.name, .kind, .date, .size, .ext]

    private var sortedItems: [TagResultItem] {
        let items = builtItems
        let sorted = items.sorted { a, b in
            if a.isBrowsable != b.isBrowsable { return a.isBrowsable }
            let result: ComparisonResult
            switch sortKey {
            case .name:
                result = a.name.localizedStandardCompare(b.name)
            case .kind:
                result = a.kind.localizedStandardCompare(b.kind)
                if result == .orderedSame { return a.name.localizedStandardCompare(b.name) == .orderedAscending }
            case .date:
                let da = a.modified ?? .distantPast
                let db = b.modified ?? .distantPast
                result = da.compare(db)
                if result == .orderedSame { return a.name.localizedStandardCompare(b.name) == .orderedAscending }
            case .size:
                if a.size == b.size { return a.name.localizedStandardCompare(b.name) == .orderedAscending }
                result = a.size < b.size ? .orderedAscending : .orderedDescending
            case .ext:
                result = a.url.pathExtension.localizedStandardCompare(b.url.pathExtension)
                if result == .orderedSame { return a.name.localizedStandardCompare(b.name) == .orderedAscending }
            case .created, .opened, .added, .version, .comments, .tags:
                return false // Not offered here: see `sortKeys`.
            }
            return result == .orderedAscending
        }
        return sortAscending ? sorted : sorted.reversed()
    }

    var body: some View {
        let items = sortedItems
        return VStack(spacing: 0) {
            headerBar
            Divider().overlay(Theme.stroke)
            if model.results.isEmpty && !model.isSearching {
                emptyState
            } else {
                contentBody(items)
            }
        }
        .background(Theme.windowBG)
        .focusable()
        .focused($hasKeyboard)
        .focusEffectDisabled()
        .onAppear(perform: takeKeyboard)
        .onChange(of: tagName) { _, _ in takeKeyboard() }
        // The table takes the keyboard with it when another view replaces it.
        .onChange(of: viewModeRaw) { _, _ in takeKeyboardBack() }
        .onChange(of: window.peekState == nil) { _, closed in if closed, !window.peekOpenedFromTable { takeKeyboardBack() } }
        .onKeyPress(phases: [.down, .repeat], action: navigate)
        .onKeyPress(.space) {
            let items = sortedItems
            guard window.peekState == nil, let item = current(in: items) else { return .ignored }
            window.quickPreview(url: item.url, among: items.map(\.url))
            return .handled
        }
        .onKeyPress(.escape) {
            guard window.peekState == nil, selectedURL != nil else { return .ignored }
            selectedURL = nil
            return .handled
        }
        .onChange(of: shownSelection(in: items), initial: true) { _, shown in
            window.tagSelection = shown.url.map { PeekState(urls: shown.urls, index: shown.urls.firstIndex(of: $0) ?? 0) }
        }
        .task(id: model.results) {
            let urls = model.results
            let built = await Task.detached(priority: .userInitiated) {
                urls.filter { FileManager.default.fileExists(atPath: $0.path) }.map(TagResultItem.build(from:))
             }.value
            if !Task.isCancelled { builtItems = built }
        }
        .task(id: tagName) {
            selectedURL = nil
            model.start(tag: tagName)
        }
        .onDisappear {
            model.stop()
            window.tagSelection = nil
        }
    }

    private struct ShownSelection: Equatable {
        let url: URL?
        let urls: [URL]
    }

    private func shownSelection(in items: [TagResultItem]) -> ShownSelection {
        let url = current(in: items)?.url
        return ShownSelection(url: url, urls: url == nil ? [] : items.map(\.url))
    }

    /// The selected item. The gallery always shows one, the first until another is chosen.
    private func current(in items: [TagResultItem]) -> TagResultItem? {
        items.first { $0.url == selectedURL } ?? (viewMode == .gallery ? items.first : nil)
    }

    /// Arrows, Home, End and `⌘↓`.
    private func navigate(_ press: KeyPress) -> KeyPress.Result {
        guard window.peekState == nil else { return .ignored }
        let modifiers = press.modifiers.intersection([.command, .option, .control])
        let items = sortedItems
        if press.key == .downArrow, modifiers == .command, let item = current(in: items) {
            openItem(item)
            return .handled
        }
        guard modifiers.isEmpty, let move = KeyMove(press.key), !items.isEmpty else { return .ignored }
        switch (viewMode, move) {
        case (.list, .left), (.list, .right), (.detailedList, .left), (.detailedList, .right),
             (.gallery, .up), (.gallery, .down): return .ignored
        default: break
        }
        let index: Int
        if let shown = current(in: items), let start = items.firstIndex(of: shown) {
            index = GridNavigation.target(from: GridPosition(section: 0, index: start), move, counts: [items.count], columns: columnCount).index
        } else {
            index = move.isBackward && move != .first || move == .last ? items.count - 1 : 0
        }
        selectedURL = items[index].url
        reveal = RevealRequest(url: items[index].url)
        return .handled
    }

    private var columnCount: Int {
        let width = contentWidth - 2 * Self.contentPadding
        switch viewMode {
        case .standardIcons: return GridNavigation.columns(width: width, minimum: store.iconGridMin, spacing: store.iconGridSpacing)
        case .icons: return GridNavigation.columns(width: width, minimum: Self.cardMinimum, spacing: Self.cardSpacing)
        case .list, .detailedList, .gallery: return 1
        }
    }

    private static let contentPadding: CGFloat = 18
    private static let cardMinimum: CGFloat = 146
    private static let cardSpacing: CGFloat = 14

    /// Never takes the keyboard from a text field or from the table itself.
    private func takeKeyboard() {
        let responder = NSApp.keyWindow?.firstResponder
        guard window.peekState == nil, !(responder is NSText), !(responder is NSTableView) else { return }
        hasKeyboard = true
    }

    /// The view may still count as focused from before, and then `true` changes nothing.
    private func takeKeyboardBack() {
        hasKeyboard = false
        Task {
            await Task.yield()
            hasKeyboard = true
        }
    }

    private func select(_ item: TagResultItem) {
        selectedURL = item.url
        hasKeyboard = true
    }

    private var headerBar: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(tagColor)
                .frame(width: 14, height: 14)
            Text(tagName)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(Theme.text)
            if model.isSearching { ProgressView().controlSize(.small) }
            Text("\(model.results.count) items")
                .font(.system(size: 12))
                .foregroundStyle(Theme.secondary)
            Spacer()

            // View mode switcher: Icons, List, Gallery
            HStack(spacing: 2) {
                ForEach(TagViewMode.allCases) { mode in
                    HeaderButton(symbol: mode.symbol, title: mode.label, active: viewMode == mode) {
                        viewModeRaw = mode.rawValue
                    }
                }
            }
            .padding(2)
            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.subtleFill))

            // Sort menu + direction
            Menu {
                ForEach(Self.sortKeys) { key in
                    Button {
                        sortKey = key
                    } label: {
                        if sortKey == key { Label(L10n.ui(key.label), systemImage: "checkmark") }
                        else { Text(L10n.ui(key.label)) }
                    }
                }
            } label: {
                Label(L10n.ui(sortKey.label), systemImage: "arrow.up.arrow.down")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.secondary)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Sort by")

            HeaderButton(symbol: sortAscending ? "arrow.up" : "arrow.down",
                         title: sortAscending ? "Sort Descending" : "Sort Ascending") {
                sortAscending.toggle()
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "tag")
                .font(.system(size: 36))
                .foregroundStyle(Theme.tertiary)
            Text("No tagged items")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.text)
            Text("Tag files from the context menu in any folder.")
                .font(.system(size: 12))
                .foregroundStyle(Theme.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func contentBody(_ items: [TagResultItem]) -> some View {
        ScrollViewReader { proxy in
            content(items)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { contentWidth = $0 }
                .onChange(of: reveal) { _, request in if let request { proxy.scrollTo(request.url.path) } }
        }
    }

    @ViewBuilder
    private func content(_ items: [TagResultItem]) -> some View {
        switch viewMode {
        case .standardIcons:
            standardIconsView(items)
        case .icons:
            iconsView(items)
        case .list:
            listView(items)
        case .detailedList:
            detailedListView(items)
        case .gallery:
            galleryView(items)
        }
    }

    private func standardIconsView(_ items: [TagResultItem]) -> some View {
        let px = store.iconPx
        let spacing = store.iconGridSpacing
        return ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: store.iconGridMin), spacing: spacing)], spacing: spacing) {
                ForEach(items) { item in
                    let isSelected = selectedURL == item.url
                    VStack(spacing: 8) {
                        Group {
                            if item.isBrowsable {
                                FolderIcon(url: item.url, width: px)
                            } else {
                                FileThumbnail(url: item.url, size: px, corner: 8)
                            }
                        }
                        .finderIconPlate(selected: isSelected)
                        Text(item.name)
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                            .selectedNameHighlight(isSelected && (FinderSelection.isOn || !store.showItemCards))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(10)
                    .fileOSCard(selected: isSelected && !FinderSelection.isOn, chrome: store.showItemCards)
                    .contentShape(Rectangle())
                    .onClick(select: { select(item) }, open: { openItem(item) })
                    .contextMenu { itemContextMenu(item) }
                }
            }
            .padding(Self.contentPadding)
        }
    }

    private func detailedListView(_ items: [TagResultItem]) -> some View {
        let tableSelection = Binding<Set<TagResultItem.ID>>(
            get: { selectedURL.map { [$0.path] } ?? [] },
            set: { ids in selectedURL = items.first { ids.contains($0.id) }?.url }
        )
        return Table(items, selection: tableSelection) {
            TableColumn(store.t("browser.name")) { item in
                NameCell(item: item.fileItem)
            }
            .width(min: 180, ideal: 260)
            TableColumn(L("Location")) { item in
                Text(item.url.deletingLastPathComponent().shortPath)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .width(min: 140, ideal: 220)
            TableColumn(store.t("browser.kind")) { item in
                Text(L10n.ui(item.kind))
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
            }
            .width(min: 90, ideal: 120)
            TableColumn(store.t("browser.dateModified")) { item in
                Text(item.modified.map(Formatters.date) ?? "—")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
            }
            .width(min: 110, ideal: 140)
            TableColumn(store.t("browser.size")) { item in
                Text(item.isBrowsable ? "—" : Formatters.size(item.size))
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 64, ideal: 84)
        }
        .tableStyle(.inset)
        .scrollContentBackground(.hidden)
        .background(Theme.windowBG)
        .contextMenu(forSelectionType: TagResultItem.ID.self) { ids in
            if let id = ids.first, let item = items.first(where: { $0.id == id }) {
                itemContextMenu(item)
            }
        } primaryAction: { ids in
            if let id = ids.first, let item = items.first(where: { $0.id == id }) {
                openItem(item)
            }
        }
    }

    /// As wide as a file with Finder's icons, so both have the same plate when selected.
    private var folderWidth: CGFloat { FinderSelection.isOn ? 68 : 76 }

    private func iconsView(_ items: [TagResultItem]) -> some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: Self.cardMinimum), spacing: Self.cardSpacing)], spacing: Self.cardSpacing) {
                ForEach(items) { item in
                    let isSelected = selectedURL == item.url
                    let highlightsCard = isSelected && !FinderSelection.isOn
                    VStack(spacing: 8) {
                        Group {
                            if item.isBrowsable {
                                FolderIcon(url: item.url, color: tagColor, width: folderWidth)
                                    .frame(height: 68)
                            } else {
                                FileThumbnail(url: item.url, size: 68, corner: 9)
                            }
                        }
                        .finderIconPlate(selected: isSelected)
                        VStack(spacing: 2) {
                            Text(item.name)
                                .font(.system(size: 12, weight: .medium))
                                .lineLimit(2)
                                .multilineTextAlignment(.center)
                                .selectedNameHighlight(isSelected && FinderSelection.isOn)
                            Text(item.url.deletingLastPathComponent().displayName)
                                .font(.system(size: 10))
                                .foregroundStyle(Theme.secondary)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 132)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 11)
                            .fill(highlightsCard ? Theme.accentSoft : Theme.card)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 11)
                            .strokeBorder(highlightsCard ? Theme.accent : Theme.stroke, lineWidth: highlightsCard ? 1.5 : 1)
                    )
                    .contentShape(Rectangle())
                    .onClick(select: { select(item) }, open: { openItem(item) })
                    .contextMenu { itemContextMenu(item) }
                }
            }
            .padding(Self.contentPadding)
        }
    }

    private func listView(_ items: [TagResultItem]) -> some View {
        ScrollView {
            LazyVStack(spacing: 5) {
                ForEach(items) { item in
                    let isSelected = selectedURL == item.url
                    HStack(spacing: 10) {
                        if item.isBrowsable {
                            FolderIcon(url: item.url, color: tagColor, width: 28)
                        } else {
                            FileThumbnail(url: item.url, size: 28, corner: 5)
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.name)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(Theme.text)
                                .lineLimit(1)
                            Text(item.url.deletingLastPathComponent().shortPath)
                                .font(.system(size: 10.5))
                                .foregroundStyle(Theme.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        if !item.isBrowsable {
                            Text(Formatters.size(item.size))
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.tertiary)
                                .frame(width: 64, alignment: .trailing)
                        }
                        if let mod = item.modified {
                            Text(RelativeDate.string(mod))
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.tertiary)
                                .frame(width: 96, alignment: .trailing)
                        }
                        Button("Show") { showInFolder(item) }
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Theme.accentText)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                            .fill(isSelected ? Theme.accentSoft : Theme.card)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(isSelected ? Theme.accent : Theme.stroke, lineWidth: isSelected ? 1.5 : 1)
                    )
                    .contentShape(Rectangle())
                    .onClick(select: { select(item) }, open: { openItem(item) })
                    .contextMenu { itemContextMenu(item) }
                }
            }
            .padding(Self.contentPadding)
        }
    }

    private func galleryView(_ items: [TagResultItem]) -> some View {
        let current = current(in: items)
        return VStack(spacing: 0) {
            if let current {
                VStack(spacing: 0) {
                    PreviewContent(item: current.fileItem, resizable: true)
                        .id(current.url)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Theme.windowBG)
                    Divider().overlay(Theme.hairline)
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(current.name)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Theme.text)
                                .lineLimit(1)
                            Text([L10n.ui(current.kind), current.isBrowsable ? "" : Formatters.size(current.size), current.url.deletingLastPathComponent().shortPath]
                                .filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Button("Quick Look") { window.quickLook(current.url, among: items.map(\.url)) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        Button("Show in Folder") { showInFolder(current) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        Button("Open") { openItem(current) }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Theme.sidebarBG.opacity(0.45))
                }
            } else {
                Spacer()
            }
            Divider().overlay(Theme.stroke)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    ForEach(items) { item in
                        let isSelected = current?.url == item.url
                        VStack(spacing: 5) {
                            if item.isBrowsable {
                                FolderIcon(url: item.url, color: tagColor, width: 58)
                                    .frame(width: 64, height: 50)
                            } else {
                                FileThumbnail(url: item.url, size: 54, corner: 7)
                            }
                            Text(item.name)
                                .font(.system(size: 10.5, weight: isSelected ? .semibold : .regular))
                                .foregroundStyle(isSelected ? Theme.text : Theme.secondary)
                                .lineLimit(1)
                                .frame(width: 78)
                        }
                        .padding(6)
                        .background(
                            RoundedRectangle(cornerRadius: 9)
                                .fill(isSelected ? Theme.accentSoft : Color.clear)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 9)
                                .strokeBorder(isSelected ? Theme.accent.opacity(0.8) : Color.clear, lineWidth: 1.5)
                        )
                        .contentShape(Rectangle())
                        .onClick(select: { select(item) }, open: { openItem(item) })
                        .contextMenu { itemContextMenu(item) }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
            }
            .frame(height: 106)
            .background(Theme.sidebarBG.opacity(0.75))
        }
    }

    private func openItem(_ item: TagResultItem) {
        if item.isBrowsable {
            window.openFolder(item.url)
        } else {
            window.open([item.url])
        }
    }

    private func showInFolder(_ item: TagResultItem) {
        if item.isBrowsable {
            window.openFolder(item.url)
        } else {
            window.openFolder(item.url.deletingLastPathComponent())
            window.focusedBrowser.selection = [item.url]
        }
    }

    @ViewBuilder
    private func itemContextMenu(_ item: TagResultItem) -> some View {
        Button("Open") { openItem(item) }
        Button("Quick Look") { window.quickLook(item.url, among: sortedItems.map(\.url)) }
        FileShareMenuItem(urls: [item.url], title: store.t("browser.share"))
        Button("Show in Folder") { showInFolder(item) }
        Divider()
        Button("Remove “\(tagName)” Tag") {
            let def = tagCatalog.tags.first { $0.name == tagName } ?? FinderTagDefinition(name: tagName, colorIndex: nil)
            let url = item.url, itemName = item.name
            window.perform {
                try FinderTag.set(def, enabled: false, on: url)
                // Refresh only after the tag is really gone, and drop the item
                // from the catalog's own record so it leaves the list.
                await FinderTagCatalog.shared.registerURLs([url])
                await MainActor.run { model.start(tag: tagName) }
                return L("Removed “\(tagName)” from \(itemName)")
            }
        }
        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
    }
}

/// Makes a tag without putting it on a file. Finder Plus keeps its name; it
/// becomes a system tag once it is added to an item. Finder's private
/// preferences are never modified.
struct NewTagSheet: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var catalog = FinderTagCatalog.shared
    @State private var name = ""
    @State private var colorHex: Int?
    @State private var error: String?

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("New Tag").font(.title2.bold())
            TextField("Tag name", text: $name).textFieldStyle(.roundedBorder)
            VStack(alignment: .leading, spacing: 8) {
                Text("Color")
                TagColorChoices(selection: $colorHex)
            }
            Text("The tag appears in Finder once you add it to a file or folder.")
                .font(.caption).foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let error { Text(error).font(.caption).foregroundStyle(Theme.redText) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Create") { create() }
                    .disabled(trimmed.isEmpty)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22).frame(width: 420)
        .onChange(of: name) { error = nil }
    }

    private func create() {
        guard FinderTag.isValidName(trimmed) else { error = L("Enter a valid tag name."); return }
        guard !catalog.tags.contains(where: { $0.name == trimmed }) else {
            error = L("A tag with this name already exists.")
            return
        }
        store.createTag(trimmed, color: colorHex)
        dismiss()
    }
}

// One dot per tag, in the colour chosen for it here; a tag without a colour
// shows an outline.
struct NativeTagDots: View {
    @ObservedObject private var catalog = FinderTagCatalog.shared
    let item: FileItem
    var size: CGFloat = 7
    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(item.tags.prefix(4)), id: \.self) { tag in
                if let color = FinderTag.color(for: tag) {
                    Circle().fill(color).frame(width: size, height: size)
                } else {
                    Circle().strokeBorder(Theme.tertiary, lineWidth: 1).frame(width: size, height: size)
                }
            }
        }.help(item.tags.joined(separator: ", "))
    }
}
