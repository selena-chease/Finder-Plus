import SwiftUI
import AppKit
import PDFKit

enum SearchScope: String {
    case all, addedThisWeek, largeFiles, screenshots, pdfs
}

struct SearchResult: Identifiable, Hashable {
    enum Kind: String, CaseIterable {
        case workspace = "Workspaces"
        case folder = "Folders"
        case image = "Images"
        case video = "Videos"
        case music = "Music"
        case document = "Documents"
        case bookmark = "Bookmarks"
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
    @Published var counts: [SearchResult.Kind: Int] = [:]
    private var query: NSMetadataQuery?
    private var observers: [NSObjectProtocol] = []
    private var localMatches: [SearchResult] = []
    private var term = ""
    private var includeContents = false
    private var fileURLs: [URL] = []

    func search(_ text: String, includeContents: Bool, workspaces: [Workspace], bookmarks: [WebBookmark], scope: SearchScope) {
        stop()
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        term = trimmed
        self.includeContents = includeContents
        localMatches = []
        fileURLs = []
        if !trimmed.isEmpty {
            for ws in workspaces where ws.name.localizedCaseInsensitiveContains(trimmed) {
                localMatches.append(SearchResult(
                    id: "ws-\(ws.id)", kind: .workspace, url: nil,
                    title: ws.name, subtitle: "\(ws.paths.count) folders", workspaceID: ws.id
                ))
            }
            for bm in bookmarks where bm.title.localizedCaseInsensitiveContains(trimmed)
                || bm.urlString.localizedCaseInsensitiveContains(trimmed) {
                localMatches.append(SearchResult(
                    id: "bm-\(bm.id)", kind: .bookmark, url: URL(string: bm.urlString),
                    title: bm.title, subtitle: URL(string: bm.urlString)?.host ?? bm.urlString, bookmarkID: bm.id
                ))
            }
        }
        guard !trimmed.isEmpty || scope != .all else {
            results = []
            counts = [:]
            return
        }
        let q = NSMetadataQuery()
        var textPred: NSPredicate?
        if !trimmed.isEmpty {
            let namePred = NSPredicate(format: "kMDItemDisplayName LIKE[c] %@", "*\(trimmed)*")
            if includeContents {
                textPred = NSCompoundPredicate(orPredicateWithSubpredicates: [
                    namePred,
                    NSPredicate(format: "kMDItemTextContent LIKE[c] %@", "*\(trimmed)*"),
                ])
            } else {
                textPred = namePred
            }
        }
        var scopePreds: [NSPredicate] = []
        switch scope {
        case .all:
            break
        case .addedThisWeek:
            scopePreds.append(NSPredicate(format: "kMDItemFSContentChangeDate >= %@", Date().addingTimeInterval(-7 * 86400) as NSDate))
        case .largeFiles:
            scopePreds.append(NSPredicate(format: "kMDItemFSSize > 500000000"))
        case .screenshots:
            scopePreds.append(NSPredicate(format: "kMDItemDisplayName LIKE[c] 'Screenshot*'"))
        case .pdfs:
            scopePreds.append(NSPredicate(format: "kMDItemContentType == 'com.adobe.pdf'"))
        }
        var all: [NSPredicate] = []
        if let textPred { all.append(textPred) }
        all.append(contentsOf: scopePreds)
        q.predicate = all.isEmpty ? NSPredicate(value: true) : NSCompoundPredicate(andPredicateWithSubpredicates: all)
        q.searchScopes = [NSMetadataQueryLocalComputerScope]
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
        isSearching = true
        if !q.start() { isSearching = false }
        query = q
        rebuild()
    }

    func stop() {
        if let q = query {
            q.stop()
            for obs in observers { NotificationCenter.default.removeObserver(obs) }
            observers = []
            query = nil
        }
        isSearching = false
    }

    private func gather(query q: NSMetadataQuery?, finished: Bool) {
        guard let q else { return }
        q.disableUpdates()
        var urls: [URL] = []
        for i in 0..<min(q.resultCount, 400) {
            if let item = q.result(at: i) as? NSMetadataItem,
               let path = item.value(forAttribute: NSMetadataItemPathKey) as? String {
                urls.append(URL(fileURLWithPath: path))
            }
        }
        q.enableUpdates()
        fileURLs = urls
        rebuild()
        if finished {
            isSearching = false
        }
    }

    private func rebuild() {
        var out: [SearchResult] = localMatches
        let sorted = fileURLs.sorted { a, b in
            let aDir = a.isBrowsableDirectory
            let bDir = b.isBrowsableDirectory
            if aDir != bDir { return aDir }
            return a.displayName.localizedStandardCompare(b.displayName) == .orderedAscending
        }
        for url in sorted {
            let isDir = url.isBrowsableDirectory
            let kind: SearchResult.Kind
            if isDir {
                kind = .folder
            } else {
                switch FileKindGroup.of(FileItem(url: url, name: url.displayName, isDirectory: false, isPackage: false, isHidden: false, size: 0, modified: nil, created: nil, kind: "", tags: [])) {
                case .images: kind = .image
                case .videos: kind = .video
                case .music: kind = .music
                default: kind = .document
                }
            }
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            out.append(SearchResult(
                id: url.path, kind: kind, url: url,
                title: url.displayName,
                subtitle: url.deletingLastPathComponent().shortPath,
                modified: modified
            ))
        }
        var newCounts: [SearchResult.Kind: Int] = [:]
        for r in out { newCounts[r.kind, default: 0] += 1 }
        counts = newCounts
        results = out
    }

    func snippet(for result: SearchResult) async -> String? {
        guard includeContents, !term.isEmpty, let url = result.url else { return nil }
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

struct SearchOverlay: View {
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore
    @StateObject private var model = SearchModel()
    @State private var term = ""
    @State private var includeContents = true
    @State private var kindFilter: SearchResult.Kind?
    @State private var scope: SearchScope = .all
    @State private var selected = 0
    @FocusState private var fieldFocused: Bool

    private var shown: [SearchResult] {
        guard let kindFilter else { return model.results }
        return model.results.filter { $0.kind == kindFilter }
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.5)
                .ignoresSafeArea()
                .onTapGesture { close() }
            VStack(spacing: 0) {
                HStack(spacing: 9) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.secondary)
                    TextField("Search folders, files and workspaces…", text: $term)
                        .textFieldStyle(.plain)
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.text)
                        .focused($fieldFocused)
                        .onSubmit { openSelected() }
                    if model.isSearching {
                        ProgressView().controlSize(.small)
                    }
                    Chip(label: "Contents", active: includeContents) {
                        includeContents.toggle()
                        runSearch()
                    }
                    Button { close() } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(Theme.tertiary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(14)

                Divider().overlay(Theme.stroke)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        Chip(label: "All", count: model.results.count, active: kindFilter == nil) {
                            kindFilter = nil
                            selected = 0
                        }
                        ForEach(SearchResult.Kind.allCases, id: \.self) { kind in
                            Chip(label: kind.rawValue, count: model.counts[kind] ?? 0, active: kindFilter == kind) {
                                kindFilter = kind
                                selected = 0
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                }

                Divider().overlay(Theme.stroke)

                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            if shown.isEmpty {
                                VStack(spacing: 6) {
                                    Text(term.isEmpty && scope == .all ? "Type to search your Mac" : "No results")
                                        .font(.system(size: 13.5, weight: .medium))
                                        .foregroundStyle(Theme.secondary)
                                    Text("Folders appear first, then media thumbnails, then documents with matching lines.")
                                        .font(.system(size: 11))
                                        .foregroundStyle(Theme.tertiary)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 48)
                            } else {
                                let workspaces = shown.filter { $0.kind == .workspace }
                                if !workspaces.isEmpty {
                                    sectionHeader("WORKSPACES")
                                    VStack(spacing: 3) {
                                        ForEach(workspaces) { item in
                                            let idx = shown.firstIndex(of: item) ?? 0
                                            SearchRowView(result: item, term: term, selected: idx == selected, model: model)
                                                .id(item.id)
                                                .onTapGesture { selected = idx }
                                                .onTapGesture(count: 2) { open(item) }
                                        }
                                    }
                                }

                                let folders = shown.filter { $0.kind == .folder }
                                if !folders.isEmpty {
                                    sectionHeader("FOLDERS")
                                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                                        ForEach(folders.prefix(12)) { item in
                                            let idx = shown.firstIndex(of: item) ?? 0
                                            SearchFolderCard(result: item, selected: idx == selected)
                                                .id(item.id)
                                                .onTapGesture { selected = idx }
                                                .onTapGesture(count: 2) { open(item) }
                                        }
                                    }
                                    .padding(.horizontal, 14)
                                }

                                let media = shown.filter { $0.kind == .image || $0.kind == .video }
                                if !media.isEmpty {
                                    sectionHeader("IMAGES AND VIDEOS")
                                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                                        ForEach(media.prefix(24)) { item in
                                            let idx = shown.firstIndex(of: item) ?? 0
                                            SearchMediaCard(result: item, selected: idx == selected)
                                                .id(item.id)
                                                .onTapGesture { selected = idx }
                                                .onTapGesture(count: 2) { open(item) }
                                        }
                                    }
                                    .padding(.horizontal, 14)
                                }

                                let docs = shown.filter { $0.kind == .document || $0.kind == .music || $0.kind == .bookmark }
                                if !docs.isEmpty {
                                    sectionHeader("DOCUMENTS AND MUSIC")
                                    VStack(spacing: 2) {
                                        ForEach(docs.prefix(40)) { item in
                                            let idx = shown.firstIndex(of: item) ?? 0
                                            SearchRowView(result: item, term: term, selected: idx == selected, model: model)
                                                .id(item.id)
                                                .onTapGesture { selected = idx }
                                                .onTapGesture(count: 2) { open(item) }
                                        }
                                    }
                                }
                            }
                        }
                        .padding(.vertical, 10)
                    }
                    .onChange(of: selected) { _, new in
                        if shown.indices.contains(new) {
                            proxy.scrollTo(shown[new].id, anchor: .center)
                        }
                    }
                }

                Divider().overlay(Theme.stroke)

                HStack(spacing: 12) {
                    Text("\(shown.count) results")
                        .font(.system(size: 10.5, weight: .medium))
                    keyHint("↑↓", "move")
                    keyHint("↩", "open")
                    keyHint("Space", "Peek")
                    keyHint("⌥↩", "show in folder")
                    keyHint("Esc", "closes")
                    Spacer()
                }
                .foregroundStyle(Theme.tertiary)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
            }
            .frame(width: 720, height: 560)
            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.stroke))
            .shadow(color: .black.opacity(0.4), radius: 30, y: 12)
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.upArrow) {
            selected = max(0, selected - 1)
            return .handled
        }
        .onKeyPress(.downArrow) {
            selected = min(max(0, shown.count - 1), selected + 1)
            return .handled
        }
        .onKeyPress(.escape) { close(); return .handled }
        .onKeyPress(.space) {
            guard !fieldFocused else { return .ignored }
            if shown.indices.contains(selected), let url = shown[selected].url, !url.isBrowsableDirectory {
                window.peekState = PeekState(urls: [url], index: 0)
            }
            return .handled
        }
        .onKeyPress(keys: [.return]) { press in
            if press.modifiers.contains(.option) {
                revealSelected()
            } else {
                openSelected()
            }
            return .handled
        }
        .onAppear {
            fieldFocused = true
            term = window.searchTerm
            scope = window.searchScope
            window.searchTerm = ""
            window.searchScope = .all
            runSearch()
        }
        .onDisappear { model.stop() }
        .onChange(of: term) { _, _ in
            selected = 0
            runSearch()
        }
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(Theme.tertiary)
            .padding(.horizontal, 14)
    }

    private func keyHint(_ key: String, _ label: String) -> some View {
        HStack(spacing: 3) {
            Text(key)
                .font(.system(size: 9.5, weight: .semibold))
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(RoundedRectangle(cornerRadius: 3).fill(Theme.strongFill))
            Text(label).font(.system(size: 10))
        }
    }

    private func runSearch() {
        model.search(term, includeContents: includeContents, workspaces: store.workspaces, bookmarks: store.webBookmarks, scope: scope)
    }

    private func close() {
        window.showSearch = false
    }

    private func openSelected() {
        guard shown.indices.contains(selected) else { return }
        open(shown[selected])
    }

    private func revealSelected() {
        guard shown.indices.contains(selected), let url = shown[selected].url else { return }
        close()
        if url.isBrowsableDirectory {
            window.openFolder(url)
        } else {
            window.openFolder(url.deletingLastPathComponent())
            window.activeBrowser?.selection = [url]
        }
    }

    private func open(_ result: SearchResult) {
        close()
        if let id = result.workspaceID {
            window.selection = .workspace(id)
        } else if let url = result.url {
            if url.isBrowsableDirectory {
                window.openFolder(url)
            } else if result.kind == .bookmark {
                NSWorkspace.shared.open(url)
            } else {
                window.open([url])
            }
        }
    }
}

struct SearchFolderCard: View {
    let result: SearchResult
    let selected: Bool
    @State private var itemCount: Int?

    var body: some View {
        HStack(spacing: 10) {
            GlassFolderIcon(color: Theme.accent, width: 38)
            VStack(alignment: .leading, spacing: 2) {
                Text(result.title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                Text(itemCount.map { "\(result.subtitle) · \($0) items" } ?? result.subtitle)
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
        .task(id: result.id) {
            snippet = await model.snippet(for: result)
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
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable()
                .frame(width: 26, height: 26)
                .frame(width: 30, height: 30)
        }
    }

    private func snippetView(_ line: String) -> Text {
        let lowered = line.lowercased()
        let needle = term.lowercased()
        guard !needle.isEmpty, let range = lowered.range(of: needle) else {
            return Text(line).foregroundStyle(Theme.secondary)
        }
        let start = line.index(line.startIndex, offsetBy: lowered.distance(from: lowered.startIndex, to: range.lowerBound))
        let end = line.index(start, offsetBy: needle.count)
        return Text(line[line.startIndex..<start]).foregroundStyle(Theme.secondary)
            + Text(line[start..<end]).bold().foregroundStyle(Theme.text)
            + Text(line[end...]).foregroundStyle(Theme.secondary)
    }
}
