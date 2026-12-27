import SwiftUI
import AppKit
import Darwin

// Finder stores each tag as a name followed by a newline and color index in
// the com.apple.metadata:_kMDItemUserTags binary property list.
struct FinderTagDefinition: Identifiable, Hashable, Codable {
    let name: String
    let colorIndex: Int?
    var id: String { name }
    @MainActor var color: Color { FinderTag.color(index: colorIndex) ?? Theme.tertiary.opacity(0.55) }
}

enum FinderTag {
    static let attribute = "com.apple.metadata:_kMDItemUserTags"

    @MainActor
    static func nativeColor(index: Int?) -> NSColor? {
        guard let index, (1...7).contains(index) else { return nil }
        // Finder sidebar dot samples, indexed by the filesystem label number.
        // Gray and orange were absent from the sample. Use macOS for those.
        if let rgb = sidebarColors[index] { return rgb }
        let palette = NSWorkspace.shared.fileLabelColors
        return palette.indices.contains(index) ? palette[index] : nil
    }

    private static let sidebarColors: [Int: NSColor] = [
        2: NSColor(srgbRed: 0, green: 1, blue: 87/255, alpha: 1),
        3: NSColor(srgbRed: 243/255, green: 116/255, blue: 1, alpha: 1),
        4: NSColor(srgbRed: 0, green: 168/255, blue: 1, alpha: 1),
        5: NSColor(srgbRed: 1, green: 248/255, blue: 3/255, alpha: 1),
        6: NSColor(srgbRed: 1, green: 90/255, blue: 84/255, alpha: 1)
    ]

    static func resolvedIndex(configured: Int?, file: Int?, fallback: Int?) -> Int? {
        // Explicit zero means Finder removed the color, even on older files.
        configured ?? file ?? fallback
    }

    @MainActor
    static func color(index: Int?) -> Color? {
        nativeColor(index: index).map { Color(nsColor: $0) }
    }

    // Display in Finder's familiar red-to-gray order, while preserving the
    // actual indices when reading and writing the filesystem metadata.
    static let pickerIndices = [0, 6, 7, 5, 2, 4, 3, 1]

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

    @MainActor
    static func color(for tagName: String, on url: URL? = nil, indices: [String: Int] = [:]) -> Color? {
        let catalog = FinderTagCatalog.shared
        let index = resolvedIndex(configured: catalog.configuredColors[tagName],
                                  file: indices[tagName] ?? url.flatMap { colorIndices(on: $0)[tagName] },
                                  fallback: catalog.tags.first { $0.name == tagName }?.colorIndex)
        return color(index: index)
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
    fileprivate private(set) var configuredColors: [String: Int] = [:]
    private var defaultColors: [String: Int] = [:]
    private var observedColors: [String: Int] = [:]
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
            let (ordered, config) = self.applyFinderPreferences(prefs, synced)
            let tags = await Task.detached(priority: .utility) { FinderTagPreferences.synchronizedTags() }.value
            guard !Task.isCancelled else { return }
            self.synchronizedTags = tags
            self.applyPreferences(ordered, config)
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

    private func applyFinderPreferences(_ prefs: [String: Any], _ synced: [String: Any]) -> ([String], [String: Int]) {
        var config: [String: Int] = [:]
        let favorites = (prefs["FavoriteTagNames"] as? [String] ?? []).map(FinderTag.decode)
        var ordered = favorites.map(\.name).filter { !$0.isEmpty }
        for favorite in favorites {
            if let index = favorite.colorIndex { config[favorite.name] = index }
        }
        for source in [synced, prefs] {
            for tag in FinderTagPreferences.definitions(source) {
                if !ordered.contains(tag.name) { ordered.append(tag.name) }
                config[tag.name] = tag.colorIndex
            }
        }

        // Standard localized system labels are a fallback only when Finder
        // has no saved tag list. Real custom names take precedence.
        let labels = NSWorkspace.shared.fileLabels
        // Finder always offers the seven colour tags, whether or not they are
        // among its favourites; list them after the user's own, in Finder's order.
        for index in [6, 7, 5, 2, 4, 3, 1] where labels.indices.contains(index) {
            let name = labels[index]
            if !name.isEmpty, !ordered.contains(name) { ordered.append(name) }
        }
        defaultColors = Dictionary(labels.enumerated().filter { (1...7).contains($0.offset) }
            .map { ($0.element, $0.offset) }, uniquingKeysWith: { first, _ in first })
        applyPreferences(ordered, config)
        return (ordered, config)
    }

    private func applyPreferences(_ names: [String], _ colors: [String: Int]) {
        preferredNames = names
        configuredColors = colors
        for tag in synchronizedTags {
            if !preferredNames.contains(tag.name) { preferredNames.append(tag.name) }
            configuredColors[tag.name] = tag.colorIndex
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
            if let index = tag.colorIndex, observedColors[tag.name, default: 0] == 0 { observedColors[tag.name] = index }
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
                let index = item.tagColorIndices[name]
                if let index, observedColors[name] != index, observedColors[name, default: 0] == 0 {
                    observedColors[name] = index
                    changed = true
                }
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
        // Capture at most a few example paths per tag; xattr I/O runs off-main.
        let hasValueList = !names.isEmpty
        var samples: [String: [URL]] = [:]
        for i in 0..<min(q.resultCount, 30_000) {
            guard let item = q.result(at: i) as? NSMetadataItem,
                  let path = item.value(forAttribute: NSMetadataItemPathKey) as? String,
                  let values = item.value(forAttribute: "kMDItemUserTags") as? [String] else { continue }
            for value in values {
                let decoded = FinderTag.decode(value)
                let name = decoded.name
                if let color = decoded.colorIndex, observedColors[name, default: 0] == 0 { observedColors[name] = color }
                names.insert(name)
                if configuredColors[name] == nil, (samples[name]?.count ?? 0) < 3 {
                    samples[name, default: []].append(URL(fileURLWithPath: path))
                }
            }
            if hasValueList && names.allSatisfy({ configuredColors[$0] != nil || (samples[$0]?.count ?? 0) >= 1 }) { break }
        }
        q.enableUpdates()
        indexedNames.formUnion(names)
        publish()

        samplingTask?.cancel()
        let paths = Set(samples.values.flatMap { $0 })
        samplingTask = Task {
            let colors = await Task.detached(priority: .utility) {
                var colors: [String: Int] = [:]
                for url in paths.sorted(by: { $0.path < $1.path }) {
                    for (name, index) in FinderTag.colorIndices(on: url) {
                        if colors[name] == nil || colors[name] == 0 { colors[name] = index }
                    }
                }
                return colors
            }.value
            guard !Task.isCancelled else { return }
            observedColors.merge(colors) { old, new in old == 0 ? new : old }
            publish()
        }
    }

    private func publish() {
        let otherNames = indexedNames.union(observedColors.keys).subtracting(preferredNames)
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        var seen = Set<String>()
        let next = (preferredNames + otherNames).filter { !$0.isEmpty && seen.insert($0).inserted }.map {
            FinderTagDefinition(name: $0, colorIndex: configuredColors[$0] ?? observedColors[$0] ?? defaultColors[$0])
        }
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
    case icons
    case list
    case gallery

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .icons: return "square.grid.2x2"
        case .list: return "list.bullet"
        case .gallery: return "rectangle.split.1x2"
        }
    }

    var label: String {
        switch self {
        case .icons: return "Icons"
        case .list: return "List"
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
    // File metadata for the results, read off the main thread when they change.
    @State private var builtItems: [TagResultItem] = []

    private var viewMode: TagViewMode {
        TagViewMode(rawValue: viewModeRaw) ?? .list
    }

    private var tagColor: Color {
        tagCatalog.tags.first { $0.name == tagName }?.color ?? Theme.accent
    }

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
            }
            return result == .orderedAscending
        }
        return sortAscending ? sorted : sorted.reversed()
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider().overlay(Theme.stroke)
            if model.results.isEmpty && !model.isSearching {
                emptyState
            } else {
                contentBody
            }
        }
        .background(Theme.windowBG)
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
        .onDisappear { model.stop() }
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
                ForEach(SortKey.allCases) { key in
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

    @ViewBuilder
    private var contentBody: some View {
        let items = sortedItems
        switch viewMode {
        case .icons:
            iconsView(items)
        case .list:
            listView(items)
        case .gallery:
            galleryView(items)
        }
    }

    private func iconsView(_ items: [TagResultItem]) -> some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 146), spacing: 14)], spacing: 14) {
                ForEach(items) { item in
                    let isSelected = selectedURL == item.url
                    VStack(spacing: 8) {
                        if item.isBrowsable {
                            FolderIcon(url: item.url, color: FinderTag.color(for: tagName, indices: item.tagColors) ?? tagColor, width: 76)
                                .frame(height: 68)
                        } else {
                            FileThumbnail(url: item.url, size: 68, corner: 9)
                        }
                        VStack(spacing: 2) {
                            Text(item.name)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Theme.text)
                                .lineLimit(2)
                                .multilineTextAlignment(.center)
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
                            .fill(isSelected ? Theme.accentSoft : Theme.card)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 11)
                            .strokeBorder(isSelected ? Theme.accent : Theme.stroke, lineWidth: isSelected ? 1.5 : 1)
                    )
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { openItem(item) }
                    .onTapGesture { selectedURL = item.url }
                    .contextMenu { itemContextMenu(item) }
                }
            }
            .padding(18)
        }
    }

    private func listView(_ items: [TagResultItem]) -> some View {
        ScrollView {
            LazyVStack(spacing: 5) {
                ForEach(items) { item in
                    let isSelected = selectedURL == item.url
                    HStack(spacing: 10) {
                        if item.isBrowsable {
                            FolderIcon(url: item.url, color: FinderTag.color(for: tagName, indices: item.tagColors) ?? tagColor, width: 28)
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
                            .foregroundStyle(Theme.accent)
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
                    .onTapGesture(count: 2) { openItem(item) }
                    .onTapGesture { selectedURL = item.url }
                    .contextMenu { itemContextMenu(item) }
                }
            }
            .padding(18)
        }
    }

    private func galleryView(_ items: [TagResultItem]) -> some View {
        let current = items.first { $0.url == selectedURL } ?? items.first
        return VStack(spacing: 0) {
            if let current {
                VStack(spacing: 0) {
                    PreviewContent(item: current.fileItem)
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
                            Text("\(L10n.ui(current.kind)) · \(current.isBrowsable ? current.url.deletingLastPathComponent().shortPath : "\(Formatters.size(current.size)) · \(current.url.deletingLastPathComponent().shortPath)")")
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Button("Quick Look") { window.quickLook(current.url) }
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
                                FolderIcon(url: item.url, color: FinderTag.color(for: tagName, indices: item.tagColors) ?? tagColor, width: 58)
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
                        .onTapGesture(count: 2) { openItem(item) }
                        .onTapGesture { selectedURL = item.url }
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
        Button("Quick Look") { window.quickLook(item.url) }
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

// A Finder tag becomes a real system tag when it is applied to an item. Never
// create a detached app-local label or modify Finder's private preferences.
struct AddFinderTagSheet: View {
    let initialURLs: [URL]
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var window: WindowState
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var catalog = FinderTagCatalog.shared
    @State private var name = ""
    @State private var colorIndex = 6
    @State private var urls: [URL] = []
    @State private var loading = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Add Finder Tag").font(.title2.bold())
            TextField("Tag name", text: $name).textFieldStyle(.roundedBorder)
            HStack(spacing: 10) {
                Text("Color")
                ForEach(FinderTag.pickerIndices, id: \.self) { index in
                    Button { colorIndex = index } label: {
                        Group {
                            if let color = FinderTag.color(index: index) { Circle().fill(color) }
                            else { Circle().strokeBorder(Theme.tertiary, lineWidth: 1.5) }
                        }
                            .frame(width: 24, height: 24)
                            .overlay(Circle().strokeBorder(colorIndex == index ? Theme.text : .clear, lineWidth: 2))
                    }.buttonStyle(.plain)
                        .help(NSWorkspace.shared.fileLabels.indices.contains(index) ? NSWorkspace.shared.fileLabels[index] : "No color")
                }
            }
            HStack {
                Text("\(urls.count) selected files or folders").foregroundStyle(Theme.secondary)
                Spacer()
                Button("Choose…") {
                    let panel = NSOpenPanel()
                    panel.canChooseDirectories = true
                    panel.canChooseFiles = true
                    panel.allowsMultipleSelection = true
                    if panel.runModal() == .OK { urls = panel.urls }
                }
            }
            Text("Tags are saved on the selected items and are available in Finder.")
                .font(.caption).foregroundStyle(Theme.secondary)
            if let error { Text(error).font(.caption).foregroundStyle(Theme.red) }
            HStack {
                if loading { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel") { dismiss() }.disabled(loading)
                Button("Add Tag") { apply() }
                    .disabled(loading || urls.isEmpty || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22).frame(width: 420)
        .onAppear { urls = initialURLs }
    }

    private func apply() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("\n"), !trimmed.contains("\r") else { error = L("Enter a valid tag name."); return }
        let tag = catalog.tags.first { $0.name == trimmed } ?? FinderTagDefinition(name: trimmed, colorIndex: colorIndex)
        let targets = urls
        loading = true
        Task {
            let successes = await Task.detached(priority: .userInitiated) {
                targets.filter { url in
                    do { try FinderTag.set(tag, enabled: true, on: url); return true }
                    catch { return false }
                }
            }.value
            await catalog.registerURLs(successes)
            for url in successes where !store.tagSeedPaths.contains(url.standardizedFileURL.path) {
                store.tagSeedPaths.append(url.standardizedFileURL.path)
            }
            await window.reloadAllPanes()
            loading = false
            if successes.count == targets.count {
                window.selection = .tag(tag.name)
                dismiss()
            } else {
                error = L("Tagged \(successes.count) of \(targets.count) items. Check file permissions and retry.")
            }
        }
    }
}

// Match the native per-file color indices; uncolored tags show an outline so
// they are not confused with Finder's actual gray tag.
struct NativeTagDots: View {
    @ObservedObject private var catalog = FinderTagCatalog.shared
    let item: FileItem
    var size: CGFloat = 7
    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(item.tags.prefix(4)), id: \.self) { tag in
                if let color = FinderTag.color(for: tag, indices: item.tagColorIndices) {
                    Circle().fill(color).frame(width: size, height: size)
                } else {
                    Circle().strokeBorder(Theme.tertiary, lineWidth: 1).frame(width: size, height: size)
                }
            }
        }.help(item.tags.joined(separator: ", "))
    }
}
