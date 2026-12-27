import SwiftUI
import AppKit

enum BookmarkLayout: String, CaseIterable, Identifiable {
    case grid = "Grid"
    case list = "List"
    case masonry = "Masonry"
    case headlines = "Headlines"

    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .grid: return "square.grid.2x2"
        case .list: return "list.bullet"
        case .masonry: return "rectangle.3.group"
        case .headlines: return "newspaper"
        }
    }
}

struct WebBookmarksView: View {
    var favouritesOnly = false
    @EnvironmentObject var store: AppStore
    @State private var collection = "All"
    @State private var layout: BookmarkLayout = .grid
    @State private var showAdd = false
    @State private var filter = ""

    private var base: [WebBookmark] {
        favouritesOnly ? store.webBookmarks.filter(\.favourite) : store.webBookmarks
    }

    private var collections: [String] {
        ["All"] + Array(Set(base.map(\.collection))).sorted()
    }

    private var shown: [WebBookmark] {
        base.filter { bookmark in
            (collection == "All" || bookmark.collection == collection)
            && (filter.isEmpty
                || bookmark.title.localizedCaseInsensitiveContains(filter)
                || bookmark.urlString.localizedCaseInsensitiveContains(filter)
                || bookmark.tags.contains { $0.localizedCaseInsensitiveContains(filter) })
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(favouritesOnly ? "Favourites" : "All Bookmarks")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(Theme.text)
                    Text("\(shown.count) link\(shown.count == 1 ? "" : "s") · \(layout.rawValue)")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.secondary)
                }
                Spacer()
                Text("Paste a link")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.tertiary)
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.tertiary)
                    TextField("Filter", text: $filter)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5))
                        .frame(width: 130)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(Theme.subtleFill))

                HStack(spacing: 1) {
                    ForEach(BookmarkLayout.allCases) { mode in
                        Button { layout = mode } label: {
                            Image(systemName: mode.symbol)
                                .font(.system(size: 11))
                                .foregroundStyle(layout == mode ? Theme.text : Theme.secondary)
                                .frame(width: 26, height: 22)
                                .background(RoundedRectangle(cornerRadius: 5).fill(layout == mode ? Theme.strongFill : Color.clear))
                        }
                        .buttonStyle(.plain)
                        .help(mode.rawValue)
                    }
                }
                .padding(2)
                .background(RoundedRectangle(cornerRadius: 7).fill(Theme.subtleFill))

                FileOSPillButton(title: "Add Link", symbol: "plus", prominent: true) {
                    showAdd = true
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 10)

            // Collection chips
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(collections, id: \.self) { col in
                        Chip(label: col, active: collection == col) {
                            collection = col
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 10)
            }

            Divider().overlay(Theme.stroke)

            ScrollView {
                switch layout {
                case .grid:
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 14)], spacing: 14) {
                        pasteLinkCard
                        ForEach(shown) { bookmark in
                            BookmarkCard(bookmark: bookmark)
                        }
                    }
                    .padding(20)
                case .masonry:
                    HStack(alignment: .top, spacing: 14) {
                        let left = shown.enumerated().filter { $0.offset % 2 == 0 }.map(\.element)
                        let right = shown.enumerated().filter { $0.offset % 2 == 1 }.map(\.element)
                        VStack(spacing: 14) {
                            pasteLinkCard
                            ForEach(left) { BookmarkCard(bookmark: $0, tall: true) }
                        }
                        VStack(spacing: 14) {
                            ForEach(right) { BookmarkCard(bookmark: $0, tall: false) }
                        }
                    }
                    .padding(20)
                case .list:
                    VStack(spacing: 4) {
                        ForEach(shown) { BookmarkRow(bookmark: $0) }
                    }
                    .padding(16)
                case .headlines:
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(shown) { bookmark in
                            BookmarkHeadlineRow(bookmark: bookmark)
                        }
                    }
                    .padding(20)
                }
            }
        }
        .background(Theme.windowBG)
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(keys: [.init("v")]) { press in
            if press.modifiers.contains(.command) {
                pasteFromClipboard()
                return .handled
            }
            return .ignored
        }
        .sheet(isPresented: $showAdd) {
            AddWebBookmarkSheet(defaultCollection: collection == "All" ? "General" : collection)
                .environmentObject(store)
        }
    }

    private var pasteLinkCard: some View {
        Button(action: pasteFromClipboard) {
            VStack(spacing: 8) {
                Image(systemName: "plus")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Theme.secondary)
                Text("Paste Link")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Text("Copy a link and paste it here")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.tertiary)
                    .multilineTextAlignment(.center)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 196)
            .background(RoundedRectangle(cornerRadius: Theme.cardRadius).fill(Theme.subtleFill.opacity(0.45)))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.cardRadius)
                    .strokeBorder(Theme.stroke, style: StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
            )
        }
        .buttonStyle(.plain)
    }

    private func pasteFromClipboard() {
        guard let raw = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            showAdd = true
            return
        }
        let targetCol = collection == "All" ? "General" : collection
        let bm = WebBookmark(title: url.host ?? raw, urlString: raw, collection: targetCol, favourite: favouritesOnly)
        store.webBookmarks.insert(bm, at: 0)
        BookmarkMetadataFetcher.fetch(for: bm, store: store)
    }
}

enum BookmarkMetadataFetcher {
    @MainActor
    static func fetch(for bookmark: WebBookmark, store: AppStore) {
        guard let url = URL(string: bookmark.urlString), Self.isWeb(url) else { return }
        let id = bookmark.id
        let coversDir = store.bookmarkCoversDir
        Task.detached(priority: .utility) {
            guard let data = await Self.fetch(url, limit: 2_000_000) else { return }
            let html = String(decoding: data, as: UTF8.self)
            var title: String?
            if let range = html.range(of: #"<title[^>]*>([^<]+)</title>"#, options: [.regularExpression, .caseInsensitive]) {
                let raw = String(html[range])
                title = raw.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            var coverPath: String?
            if let ogRange = html.range(of: #"property=["']og:image["'][^>]*content=["']([^"']+)["']"#, options: [.regularExpression, .caseInsensitive]),
               let contentRange = html[ogRange].range(of: #"content=["']([^"']+)["']"#, options: .regularExpression) {
                let imgStr = String(html[contentRange])
                    .replacingOccurrences(of: #"^content=["']"#, with: "", options: .regularExpression)
                    .replacingOccurrences(of: #"["']$"#, with: "", options: .regularExpression)
                // The image address comes from the remote page: web schemes only.
                if let imgURL = URL(string: imgStr, relativeTo: url)?.absoluteURL, Self.isWeb(imgURL),
                   let imgData = await Self.fetch(imgURL, limit: 8_000_000) {
                    let dest = coversDir.appendingPathComponent("\(id.uuidString).img")
                    if (try? imgData.write(to: dest, options: .atomic)) != nil { coverPath = dest.path }
                }
            }
            let finalTitle = title.map { String($0.prefix(300)) }
            let finalCover = coverPath
            await MainActor.run {
                guard let idx = store.webBookmarks.firstIndex(where: { $0.id == id }) else { return }
                if let finalTitle, !finalTitle.isEmpty {
                    store.webBookmarks[idx].title = finalTitle
                }
                if let finalCover {
                    store.webBookmarks[idx].coverPath = finalCover
                }
            }
        }
    }

    nonisolated private static func isWeb(_ url: URL) -> Bool {
        ["http", "https"].contains(url.scheme?.lowercased() ?? "")
    }

    /// Downloads at most `limit` bytes; larger responses are abandoned rather
    /// than buffered whole in memory.
    nonisolated private static func fetch(_ url: URL, limit: Int) async -> Data? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        guard let (bytes, response) = try? await URLSession.shared.bytes(for: request) else { return nil }
        if response.expectedContentLength > Int64(limit) { return nil }
        var data = Data()
        do {
            for try await byte in bytes {
                data.append(byte)
                if data.count > limit { return nil }
            }
        } catch { return nil }
        return data
    }
}

struct BookmarkCard: View {
    let bookmark: WebBookmark
    var tall = false
    @EnvironmentObject var store: AppStore

    private var domain: String {
        URL(string: bookmark.urlString)?.host ?? bookmark.urlString
    }

    private var gradientColors: [Color] {
        let palette: [[Color]] = [
            [Color(hex: 0x6C5CE7), Color(hex: 0x3D319B)],
            [Color(hex: 0xF97316), Color(hex: 0xB45309)],
            [Color(hex: 0x0EA5E9), Color(hex: 0x0369A1)],
            [Color(hex: 0x10B981), Color(hex: 0x047857)],
            [Color(hex: 0xEC4899), Color(hex: 0x9D174D)],
        ]
        let hash = abs(domain.hashValue)
        return palette[hash % palette.count]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topTrailing) {
                if let path = bookmark.coverPath, let img = ImageFileCache.image(atPath: path) {
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(height: tall ? 150 : 112)
                        .frame(maxWidth: .infinity)
                        .clipped()
                } else {
                    LinearGradient(colors: gradientColors, startPoint: .topLeading, endPoint: .bottomTrailing)
                        .frame(height: tall ? 150 : 112)
                        .overlay {
                            Image(systemName: "globe")
                                .font(.system(size: 32, weight: .light))
                                .foregroundStyle(.white.opacity(0.35))
                        }
                }
                Button {
                    if let idx = store.webBookmarks.firstIndex(where: { $0.id == bookmark.id }) {
                        store.webBookmarks[idx].favourite.toggle()
                    }
                } label: {
                    Image(systemName: bookmark.favourite ? "star.fill" : "star")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(bookmark.favourite ? Theme.yellow : .white.opacity(0.9))
                        .padding(6)
                        .background(Circle().fill(Color.black.opacity(0.45)))
                }
                .buttonStyle(.plain)
                .padding(8)
            }

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Circle().fill(gradientColors[0]).frame(width: 6, height: 6)
                    Text(domain)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                }
                Text(bookmark.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(2)
                HStack(spacing: 5) {
                    Text(bookmark.collection)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Theme.accentSoft))
                    ForEach(bookmark.tags.prefix(3), id: \.self) { tag in
                        Text("#\(tag)")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.tertiary)
                    }
                }
            }
            .padding(11)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: Theme.cardRadius).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(Theme.stroke))
        .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
        .contentShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
        .onTapGesture(count: 2) { open() }
        .contextMenu {
            Button("Open in Browser") { open() }
            Button(bookmark.favourite ? "Remove Favourite" : "Add to Favourites") {
                if let idx = store.webBookmarks.firstIndex(where: { $0.id == bookmark.id }) {
                    store.webBookmarks[idx].favourite.toggle()
                }
            }
            Button("Copy URL") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(bookmark.urlString, forType: .string)
            }
            Divider()
            Button("Delete", role: .destructive) {
                // Only covers this app downloaded live in its covers folder.
                if let cover = bookmark.coverPath,
                   URL(fileURLWithPath: cover).deletingLastPathComponent().standardizedFileURL == store.bookmarkCoversDir.standardizedFileURL {
                    try? FileManager.default.removeItem(atPath: cover)
                }
                store.webBookmarks.removeAll { $0.id == bookmark.id }
            }
        }
    }

    private func open() {
        if let url = URL(string: bookmark.urlString) {
            NSWorkspace.shared.open(url)
        }
    }
}

struct BookmarkRow: View {
    let bookmark: WebBookmark
    @EnvironmentObject var store: AppStore

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "globe")
                .foregroundStyle(Theme.accent)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(bookmark.title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                Text(bookmark.urlString)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
            }
            Spacer()
            StatusPill(text: bookmark.collection, color: Theme.accent)
            Button {
                if let idx = store.webBookmarks.firstIndex(where: { $0.id == bookmark.id }) {
                    store.webBookmarks[idx].favourite.toggle()
                }
            } label: {
                Image(systemName: bookmark.favourite ? "star.fill" : "star")
                    .foregroundStyle(bookmark.favourite ? Theme.yellow : Theme.tertiary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .fileOSCard()
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            if let url = URL(string: bookmark.urlString) { NSWorkspace.shared.open(url) }
        }
        .contextMenu {
            Button("Open in Browser") {
                if let url = URL(string: bookmark.urlString) { NSWorkspace.shared.open(url) }
            }
            Button("Delete", role: .destructive) {
                // Only covers this app downloaded live in its covers folder.
                if let cover = bookmark.coverPath,
                   URL(fileURLWithPath: cover).deletingLastPathComponent().standardizedFileURL == store.bookmarkCoversDir.standardizedFileURL {
                    try? FileManager.default.removeItem(atPath: cover)
                }
                store.webBookmarks.removeAll { $0.id == bookmark.id }
            }
        }
    }
}

struct BookmarkHeadlineRow: View {
    let bookmark: WebBookmark

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(bookmark.title)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                HStack(spacing: 8) {
                    Text(URL(string: bookmark.urlString)?.host ?? bookmark.urlString)
                    Text("·")
                    Text(bookmark.collection)
                    Text("·")
                    Text(RelativeDate.string(bookmark.added))
                }
                .font(.system(size: 11))
                .foregroundStyle(Theme.secondary)
            }
            Spacer()
            Image(systemName: "arrow.up.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.tertiary)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .fileOSCard()
        .contentShape(Rectangle())
        .onTapGesture {
            if let url = URL(string: bookmark.urlString) { NSWorkspace.shared.open(url) }
        }
    }
}

struct AddWebBookmarkSheet: View {
    let defaultCollection: String
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var urlString = ""
    @State private var title = ""
    @State private var collection = ""
    @State private var tagsText = ""
    @State private var favourite = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add Bookmark")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Theme.text)
            TextField("https://…", text: $urlString)
                .textFieldStyle(.roundedBorder)
                .frame(width: 400)
            TextField("Title (optional — fetched automatically)", text: $title)
                .textFieldStyle(.roundedBorder)
            TextField("Collection", text: $collection)
                .textFieldStyle(.roundedBorder)
            TextField("Tags (comma separated)", text: $tagsText)
                .textFieldStyle(.roundedBorder)
            Toggle("Favourite", isOn: $favourite)
                .toggleStyle(.checkbox)
                .font(.caption)
            HStack {
                Button("Paste URL") {
                    if let pasted = NSPasteboard.general.string(forType: .string) {
                        urlString = pasted
                        if title.isEmpty { title = URL(string: pasted)?.host ?? pasted }
                    }
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Add") {
                    let trimmedURL = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard URL(string: trimmedURL) != nil, !trimmedURL.isEmpty else { return }
                    let tags = tagsText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                    let bm = WebBookmark(
                        title: title.isEmpty ? (URL(string: trimmedURL)?.host ?? trimmedURL) : title,
                        urlString: trimmedURL,
                        collection: collection.isEmpty ? "General" : collection,
                        tags: tags,
                        favourite: favourite
                    )
                    store.webBookmarks.insert(bm, at: 0)
                    BookmarkMetadataFetcher.fetch(for: bm, store: store)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(urlString.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .background(Theme.card)
        .onAppear { collection = defaultCollection }
    }
}
