import SwiftUI
import AppKit

/// One photo, video or personal file in a memories collection.
struct MemoryItem: Identifiable, Hashable {
    enum Kind { case photo, video, other }
    let url: URL
    let date: Date
    let kind: Kind
    /// The path that was added to the collection: the file itself, or a folder it is in.
    let source: String
    var id: URL { url }

    static let photoTypes: Set<String> = ["png", "jpg", "jpeg", "heic", "heif", "gif", "webp", "tiff", "tif", "bmp", "raw", "cr2", "cr3", "nef", "arw", "dng", "raf"]
    static let videoTypes: Set<String> = ["mp4", "mov", "mkv", "avi", "webm", "m4v", "mpg", "mpeg", "mts"]
    static let limit = 5000

    /// Reads the collection's files and the contents of its folders.
    nonisolated static func load(_ paths: [String]) -> (items: [MemoryItem], missing: Int) {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .isPackageKey, .creationDateKey, .contentModificationDateKey]
        var items: [MemoryItem] = []
        var seen = Set<String>()
        var missing = 0
        func add(_ url: URL, source: String) {
            // The same file can be reached by two spellings of its path (a link on the way).
            guard items.count < limit, seen.insert(url.resolvingSymlinksInPath().path).inserted,
                  let values = try? url.resourceValues(forKeys: Set(keys)) else { return }
            let ext = url.pathExtension.lowercased()
            let kind: Kind = photoTypes.contains(ext) ? .photo : videoTypes.contains(ext) ? .video : .other
            // A copy keeps the day a picture was taken as its modification date.
            let dates = [values.creationDate, values.contentModificationDate].compactMap { $0 }
            items.append(MemoryItem(url: url, date: dates.min() ?? .distantPast, kind: kind, source: source))
        }
        for path in paths {
            let url = URL(fileURLWithPath: path)
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else { missing += 1; continue }
            if values.isDirectory == true, values.isPackage != true {
                let walker = fm.enumerator(at: url, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants])
                while items.count < limit, let file = walker?.nextObject() as? URL {
                    if (try? file.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true { add(file, source: path) }
                }
            } else {
                add(url, source: path)
            }
        }
        return (items.sorted { $0.date > $1.date }, missing)
    }

    static func month(of date: Date) -> Date {
        let calendar = Calendar.current
        return calendar.date(from: calendar.dateComponents([.year, .month], from: date)) ?? .distantPast
    }

    /// Applies the order chosen by hand within each month. `items` are sorted by
    /// date; those never moved follow in that order.
    static func arrange(_ items: [MemoryItem], by order: [String]) -> [MemoryItem] {
        guard !order.isEmpty else { return items }
        let rank = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        var result: [MemoryItem] = [], group: [MemoryItem] = [], current: Date?
        func close() {
            let moved = group.compactMap { item in rank[item.url.path].map { ($0, item) } }.sorted { $0.0 < $1.0 }.map(\.1)
            result += moved + group.filter { rank[$0.url.path] == nil }
            group = []
        }
        for item in items {
            let month = month(of: item.date)
            if month != current { close(); current = month }
            group.append(item)
        }
        close()
        return result
    }

    /// The saved order after moving a file within its month; nil if nothing changes.
    static func moving(_ source: String, to target: SidebarInsertion, in items: [MemoryItem], order: [String]) -> [String]? {
        let arranged = arrange(items, by: order)
        guard let date = items.first(where: { $0.url.path == source })?.date else { return nil }
        let ids = arranged.filter { month(of: $0.date) == month(of: date) }.map(\.url.path)
        let next = SidebarOrdering.insert(ids, source: source, at: target)
        guard next != ids else { return nil }
        let moved = Set(ids)
        return order.filter { !moved.contains($0) } + next
    }
}

struct MemoriesView: View {
    let collectionID: UUID
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var window: WindowState
    @State private var items: [MemoryItem] = []
    @State private var missing = 0
    @State private var loading = true
    @State private var filter: MemoryItem.Kind?
    @State private var selected: URL?
    @State private var cover: NSImage?
    @State private var editing = false
    @State private var targeted = false
    @State private var drag = ReorderDrag()

    private var collection: FileCollection? { store.collections.first { $0.id == collectionID } }
    private var paths: [String] { collection?.paths ?? [] }
    private var visible: [MemoryItem] {
        let arranged = MemoryItem.arrange(items, by: collection?.itemOrder ?? [])
        return filter.map { kind in arranged.filter { $0.kind == kind } } ?? arranged
    }
    private var coverURL: URL? {
        if let path = collection?.coverPath { return URL(fileURLWithPath: path) }
        return items.first { $0.kind == .photo }?.url
    }

    private struct Month: Identifiable {
        let id: Date
        let items: [MemoryItem]
    }

    private var months: [Month] {
        var order: [Date] = []
        var groups: [Date: [MemoryItem]] = [:]
        for item in visible {
            let key = MemoryItem.month(of: item.date)
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(item)
        }
        return order.map { Month(id: $0, items: groups[$0] ?? []) }
    }

    var body: some View {
        Group {
            if let collection {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        hero(collection)
                        if let story = collection.story, !story.isEmpty {
                            Text(story)
                                .font(.system(size: 13)).foregroundStyle(Theme.text)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(14).fileOSCard()
                        }
                        if items.isEmpty {
                            if loading { ProgressView().frame(maxWidth: .infinity).padding(40) } else { emptyState }
                        } else {
                            filters
                            if missing > 0 {
                                Label("\(missing) added items are no longer available.", systemImage: "exclamationmark.triangle")
                                    .font(.system(size: 11)).foregroundStyle(Theme.orangeText)
                            }
                            ForEach(months) { month in
                                VStack(alignment: .leading, spacing: 10) {
                                    SectionHeader(title: month.id == .distantPast ? "Undated" : month.id.formatted(.dateTime.month(.wide).year().locale(L10n.locale)),
                                                  count: month.items.count)
                                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], alignment: .leading, spacing: 10) {
                                        let ids = month.items.map(\.url.path)
                                        ForEach(month.items) { item in
                                            tile(item).reorderable(item.url.path, in: ids, spacing: 10, drag: $drag, onMove: move)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(20)
                }
                .sheet(isPresented: $editing) { MemoriesDetailsForm(collection: collection) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.windowBG)
        .overlay {
            if targeted {
                RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.accent, style: StrokeStyle(lineWidth: 2, dash: [7])).padding(8)
                    .allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            store.addToCollection(urls, id: collectionID) > 0
        } isTargeted: { targeted = $0 }
        .task(id: paths) {
            let current = paths
            let result = await Task.detached(priority: .userInitiated) { MemoryItem.load(current) }.value
            guard !Task.isCancelled else { return }
            items = result.items
            missing = result.missing
            loading = false
            if let selected, !items.contains(where: { $0.url == selected }) { self.selected = nil }
        }
        .task(id: coverURL) {
            guard let url = coverURL else { cover = nil; return }
            var image = await ThumbnailCache.shared.load(url, size: 1100)
            // The chosen cover may have been moved or deleted.
            if image == nil, let first = items.first(where: { $0.kind == .photo })?.url, first != url {
                image = await ThumbnailCache.shared.load(first, size: 1100)
            }
            if !Task.isCancelled { cover = image }
        }
    }

    // MARK: Header

    private func summary(_ collection: FileCollection) -> String {
        var parts: [String] = []
        if let place = collection.place, !place.isEmpty { parts.append(place) }
        let dated = items.filter { $0.date != .distantPast }
        if let last = dated.first?.date, let first = dated.last?.date {
            let from = first.formatted(.dateTime.month(.abbreviated).year())
            let to = last.formatted(.dateTime.month(.abbreviated).year())
            parts.append(from == to ? from : "\(from) – \(to)")
        }
        let photos = items.filter { $0.kind == .photo }.count
        let videos = items.filter { $0.kind == .video }.count
        let others = items.count - photos - videos
        if photos > 0 { parts.append(L("\(photos) photos")) }
        if videos > 0 { parts.append(L("\(videos) videos")) }
        if others > 0 { parts.append(L("\(others) other files")) }
        return parts.isEmpty ? L("Photos, videos and personal files") : parts.joined(separator: " · ")
    }

    private func hero(_ collection: FileCollection) -> some View {
        ZStack(alignment: .bottomLeading) {
            Group {
                if let cover {
                    Image(nsImage: cover).resizable().aspectRatio(contentMode: .fill)
                } else {
                    LinearGradient(colors: [Theme.pink.opacity(0.85), Theme.accent.opacity(0.85)], startPoint: .topLeading, endPoint: .bottomTrailing)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 210, maxHeight: 210)
            .clipped()
            LinearGradient(colors: [.clear, .black.opacity(0.72)], startPoint: .center, endPoint: .bottom)
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(collection.name).font(.system(size: 27, weight: .bold)).foregroundStyle(.white).lineLimit(1)
                    Text(summary(collection)).font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.88)).lineLimit(1)
                }
                Spacer(minLength: 8)
                if !visible.isEmpty {
                    Button { preview(visible[0]) } label: { Label("Play", systemImage: "play.fill") }
                }
                Button { editing = true } label: { Label("Details", systemImage: "pencil") }
                Button(action: choose) { Label("Add", systemImage: "plus") }
            }
            .controlSize(.large)
            .padding(16)
        }
        .frame(height: 210)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private var filters: some View {
        HStack(spacing: 8) {
            Chip(label: "All", count: items.count, active: filter == nil) { filter = nil }
            Chip(label: "Photos", count: items.filter { $0.kind == .photo }.count, active: filter == .photo, symbol: "photo") { filter = .photo }
            Chip(label: "Videos", count: items.filter { $0.kind == .video }.count, active: filter == .video, symbol: "film") { filter = .video }
            Chip(label: "Other", count: items.filter { $0.kind == .other }.count, active: filter == .other, symbol: "doc") { filter = .other }
            Spacer()
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "photo.on.rectangle.angled").font(.system(size: 40)).foregroundStyle(Theme.tertiary)
            Text("Start this collection").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.text)
            Text("Drop photos, videos, folders or personal files here. They stay where they are on disk.")
                .font(.system(size: 12)).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
            Button(action: choose) { Label("Add Photos, Videos or Folders…", systemImage: "plus") }
                .buttonStyle(.borderedProminent).controlSize(.large)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 50)
    }

    // MARK: Items

    private func tile(_ item: MemoryItem) -> some View {
        VStack(spacing: 5) {
            FileThumbnail(url: item.url, size: 150, corner: 10)
                .overlay(alignment: .bottomLeading) {
                    if item.kind == .video {
                        Image(systemName: "play.circle.fill").font(.system(size: 22))
                            .foregroundStyle(.white).shadow(radius: 3).padding(7)
                    }
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(selected == item.url ? Theme.accent : Color.clear, lineWidth: 3)
                }
            if item.kind == .other {
                Text(item.url.lastPathComponent).font(.system(size: 11)).foregroundStyle(Theme.text)
                    .lineLimit(1).truncationMode(.middle).frame(maxWidth: 150)
            }
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onClick(select: { selected = item.url }, open: { selected = item.url; preview(item) })
        .help(item.url.lastPathComponent)
        .contextMenu {
            Button("Open") { window.open([item.url]) }
            Button("Quick Look") { preview(item) }
            Button("Show in Enclosing Folder") {
                window.openFolder(item.url.deletingLastPathComponent())
                window.focusedBrowser.selection = [item.url]
            }
            FileShareMenuItem(urls: [item.url], title: store.t("browser.share"))
            Divider()
            if item.kind == .photo {
                Button("Use as Cover") { store.updateCollection(collectionID) { $0.coverPath = item.url.path } }
            }
            Button(item.source == item.url.path ? "Remove from Collection" : "Remove Folder “\(URL(fileURLWithPath: item.source).lastPathComponent)” from Collection", role: .destructive) {
                store.updateCollection(collectionID) { $0.paths?.removeAll { $0 == item.source } }
            }
        }
    }

    private func move(_ source: String, to target: SidebarInsertion) {
        guard let order = MemoryItem.moving(source, to: target, in: items, order: collection?.itemOrder ?? []) else { return }
        store.updateCollection(collectionID) { $0.itemOrder = order }
    }

    private func preview(_ item: MemoryItem) {
        let urls = visible.map(\.url)
        if store.nativeQuickPreview {
            window.quickLookItems = urls
            window.quickLookURL = item.url
        } else if let index = urls.firstIndex(of: item.url) {
            window.peekState = PeekState(urls: urls, index: index)
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = L("Add")
        if panel.runModal() == .OK { store.addToCollection(panel.urls, id: collectionID) }
    }
}

private struct MemoriesDetailsForm: View {
    let collection: FileCollection
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var place = ""
    @State private var story = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(collection.name, systemImage: "photo.on.rectangle.angled").font(.title2.bold()).lineLimit(1)
            TextField("Place", text: $place).textFieldStyle(.roundedBorder).controlSize(.large)
            Text("Story").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.secondary)
            TextEditor(text: $story)
                .font(.system(size: 13))
                .frame(height: 150)
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.stroke))
            HStack {
                if collection.coverPath != nil {
                    Button("Reset Cover") { store.updateCollection(collection.id) { $0.coverPath = nil } }
                }
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Save") {
                    store.updateCollection(collection.id) {
                        $0.place = place.trimmingCharacters(in: .whitespacesAndNewlines)
                        $0.story = story.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                    dismiss()
                }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(24).frame(width: 440)
        .onAppear { place = collection.place ?? ""; story = collection.story ?? "" }
    }
}
