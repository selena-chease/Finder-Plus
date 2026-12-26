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

    // Finder tag metadata uses these indices, NOT rainbow ordering.
    // Use modern macOS semantic colors instead of NSWorkspace's legacy
    // file-label swatches (notably its yellow-green and pastel red).
    @MainActor
    static func nativeColor(index: Int?) -> NSColor? {
        switch index {
        case 1: return .systemGray
        case 2: return .systemGreen
        case 3: return .systemPurple
        case 4: return .systemBlue
        case 5: return .systemYellow
        case 6: return .systemRed
        case 7: return .systemOrange
        default: return nil
        }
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
        let index = indices[tagName] ?? url.flatMap { colorIndices(on: $0)[tagName] }
            ?? FinderTagCatalog.shared.tags.first { $0.name == tagName }?.colorIndex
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
    private var configuredColors: [String: Int] = [:]
    private var defaultColors: [String: Int] = [:]
    private var observedColors: [String: Int] = [:]
    private var indexedNames: Set<String> = []
    private var knownSources: [String: Set<URL>] = [:]
    private var query: NSMetadataQuery?
    private var samplingTask: Task<Void, Never>?

    override init() {
        super.init()
        refreshPreferences()
    }

    func refreshPreferences() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let finderURL = home.appendingPathComponent("Library/Preferences/com.apple.finder.plist")
        let filePrefs = (try? Data(contentsOf: finderURL)).flatMap { try? PropertyListSerialization.propertyList(from: $0, options: [], format: nil) as? [String: Any] } ?? [:]
        let prefs = filePrefs.merging(UserDefaults.standard.persistentDomain(forName: "com.apple.finder") ?? [:]) { _, current in current }
        let syncedURL = home.appendingPathComponent("Library/SyncedPreferences/com.apple.finder.plist")
        let synced: [String: Any] = (try? Data(contentsOf: syncedURL))
            .flatMap { try? PropertyListSerialization.propertyList(from: $0, options: [], format: nil) as? [String: Any] } ?? [:]

        var config: [String: Int] = [:]
        let favorites = (prefs["FavoriteTagNames"] as? [String] ?? []).map(FinderTag.decode)
        var ordered = favorites.map(\.name).filter { !$0.isEmpty }
        for favorite in favorites {
            if let index = favorite.colorIndex { config[favorite.name] = index }
        }
        let syncedValues = synced["values"] as? [String: Any]
        let syncedTagValue = (syncedValues?["FinderTagDict"] as? [String: Any])?["value"]
        for dictionary in [synced["FinderTagDict"], syncedTagValue, prefs["FinderTagDict"]] {
            guard let records = (dictionary as? [String: Any])?["FinderTags"] as? [[String: Any]] else { continue }
            for record in records {
                guard let name = record["n"] as? String, !name.isEmpty else { continue }
                if !ordered.contains(name) { ordered.append(name) }
                if let index = record["l"] as? Int, (0...7).contains(index) { config[name] = index }
            }
        }

        // Standard localized system labels are a fallback only when Finder
        // has no saved tag list. Real custom names take precedence.
        let labels = NSWorkspace.shared.fileLabels
        if prefs["FavoriteTagNames"] == nil && ordered.isEmpty {
            ordered = Array(labels.dropFirst()).filter { !$0.isEmpty }
        }
        defaultColors = Dictionary(labels.enumerated().filter { (1...7).contains($0.offset) }
            .map { ($0.element, $0.offset) }, uniquingKeysWith: { first, _ in first })
        preferredNames = ordered
        configuredColors = config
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
        for name in [Notification.Name.NSMetadataQueryDidFinishGathering, .NSMetadataQueryDidUpdate] {
            NotificationCenter.default.addObserver(self, selector: #selector(gather(_:)), name: name, object: q)
        }
        query = q
        if !q.start() {
            NotificationCenter.default.removeObserver(self, name: .NSMetadataQueryDidFinishGathering, object: q)
            NotificationCenter.default.removeObserver(self, name: .NSMetadataQueryDidUpdate, object: q)
            query = nil
        }
    }

    // Also register real tags from opened folders, including those outside
    // Spotlight's indexed locations.
    func registeredURLs(for name: String) -> [URL] {
        Array(knownSources[name, default: []]).filter { FileManager.default.fileExists(atPath: $0.path) }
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
        for name in Array(knownSources.keys) { knownSources[name]?.remove(url) }
        for tag in tags {
            knownSources[tag.name, default: []].insert(url)
            indexedNames.insert(tag.name)
            if let index = tag.colorIndex { observedColors[tag.name] = index }
        }
    }

    func register(_ items: [FileItem]) {
        var changed = false
        for item in items {
            let url = item.url.standardizedFileURL
            for name in Array(knownSources.keys) where !item.tags.contains(name) { knownSources[name]?.remove(url) }
            for name in item.tags {
                knownSources[name, default: []].insert(url)
                let index = item.tagColorIndices[name]
                if let index, observedColors[name] != index {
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
        q.disableUpdates()
        var names: Set<String> = []
        for tuple in q.valueLists["kMDItemUserTags"] ?? [] {
            if let name = tuple.value as? String { names.insert(FinderTag.decode(name).name) }
            else if let values = tuple.value as? [String] { names.formUnion(values.map { FinderTag.decode($0).name }) }
        }
        // Capture at most a few example paths per tag; xattr I/O runs off-main.
        let hasValueList = !names.isEmpty
        var samples: [String: [URL]] = [:]
        for i in 0..<min(q.resultCount, 5000) {
            guard let item = q.result(at: i) as? NSMetadataItem,
                  let path = item.value(forAttribute: NSMetadataItemPathKey) as? String,
                  let values = item.value(forAttribute: "kMDItemUserTags") as? [String] else { continue }
            for value in values {
                let decoded = FinderTag.decode(value)
                let name = decoded.name
                if let color = decoded.colorIndex { observedColors[name] = color }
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
                for url in paths {
                    for (name, index) in FinderTag.colorIndices(on: url) {
                        if colors[name] == nil || colors[name] == 0 { colors[name] = index }
                    }
                }
                return colors
            }.value
            guard !Task.isCancelled else { return }
            observedColors.merge(colors) { _, new in new }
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
        isSearching = false
        results = []
    }

    @objc private func gather(_ note: Notification) {
        guard let q = note.object as? NSMetadataQuery, q === query else { return }
        q.disableUpdates()
        var urls: [URL] = []
        for i in 0..<min(q.resultCount, 500) {
            if let item = q.result(at: i) as? NSMetadataItem,
               let path = item.value(forAttribute: NSMetadataItemPathKey) as? String {
                urls.append(URL(fileURLWithPath: path))
            }
        }
        q.enableUpdates()
        results = Array(Set(urls + FinderTagCatalog.shared.registeredURLs(for: currentTag))).sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
        if note.name == .NSMetadataQueryDidFinishGathering { isSearching = false }
    }
}

struct TagResultsView: View {
    let tagName: String
    @EnvironmentObject var window: WindowState
    @StateObject private var model = TagQueryModel()
    @ObservedObject private var tagCatalog = FinderTagCatalog.shared

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Circle()
                    .fill(tagCatalog.tags.first { $0.name == tagName }?.color ?? Theme.tertiary)
                    .frame(width: 14, height: 14)
                Text(tagName)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(Theme.text)
                Spacer()
                if model.isSearching { ProgressView().controlSize(.small) }
                Text("\(model.results.count) items")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondary)
            }
            .padding(20)
            Divider().overlay(Theme.stroke)
            if model.results.isEmpty && !model.isSearching {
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
            } else {
                ScrollView {
                    LazyVStack(spacing: 5) {
                        ForEach(model.results, id: \.path) { url in
                            HStack(spacing: 10) {
                                if url.isBrowsableDirectory {
                                    GlassFolderIcon(color: FinderTag.color(for: tagName, on: url) ?? Theme.tertiary, width: 28)
                                } else {
                                    FileThumbnail(url: url, size: 28, corner: 5)
                                }
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(url.displayName)
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundStyle(Theme.text)
                                        .lineLimit(1)
                                    Text(url.deletingLastPathComponent().shortPath)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(Theme.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Button("Show") {
                                    if url.isBrowsableDirectory {
                                        window.openFolder(url)
                                    } else {
                                        window.openFolder(url.deletingLastPathComponent())
                                        window.activeBrowser?.selection = [url]
                                    }
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Theme.accent)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .fileOSCard()
                            .contentShape(Rectangle())
                            .onTapGesture(count: 2) {
                                if url.isBrowsableDirectory {
                                    window.openFolder(url)
                                } else {
                                    window.open([url])
                                }
                            }
                            .contextMenu {
                                Button("Open") { window.open([url]) }
                                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                            }
                        }
                    }
                    .padding(18)
                }
            }
        }
        .background(Theme.windowBG)
        .task(id: tagName) { model.start(tag: tagName) }
        .onDisappear { model.stop() }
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
        guard !trimmed.isEmpty, !trimmed.contains("\n"), !trimmed.contains("\r") else { error = "Enter a valid tag name."; return }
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
                error = "Tagged \(successes.count) of \(targets.count) items. Check file permissions and retry."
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
