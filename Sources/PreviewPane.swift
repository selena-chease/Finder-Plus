import SwiftUI
import AppKit
import PDFKit
import CoreServices

struct PreviewPane: View {
    @ObservedObject var browser: BrowserModel

    private var item: FileItem? {
        // Selection changes belong to BrowserModel, not WindowState.
        browser.selectedItems.first
    }
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore

    var body: some View {
        Group {
            if let item {
                if item.isBrowsable {
                    FolderGlanceView(folder: item)
                        .id(item.url)
                } else {
                    PreviewContent(item: item)
                        .id(item.url)
                }
            } else {
                CurrentFolderInspector(browser: browser)
                    .id(browser.directory)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.sidebarBG.opacity(0.45))
    }
}

// MARK: - Mode A: File preview & metadata

struct PreviewContent: View {
    let item: FileItem
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore
    @State private var image: NSImage?
    @State private var text: String?
    @State private var pdf: PDFDocument?
    @State private var folderCount: Int?
    @State private var whereFrom: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                preview
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.name)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .textSelection(.enabled)
                    Text(item.kind)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.secondary)
                }

                HStack(spacing: 6) {
                    FileOSPillButton(title: "Open", prominent: true) {
                        window.open([item.url])
                    }
                    FileOSPillButton(title: "Peek", symbol: "eye") {
                        window.peek(url: item.url, in: window.focusedBrowser)
                    }
                    FileOSPillButton(title: "QL") {
                        window.quickLookURL = item.url
                    }
                }

                Divider().overlay(Theme.stroke)

                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
                    if item.isBrowsable {
                        if let count = folderCount {
                            row("Items", "\(count)")
                        }
                    } else {
                        row("Size", Formatters.size(item.size))
                    }
                    if let modified = item.modified {
                        row("Modified", RelativeDate.string(modified))
                    }
                    if let created = item.created {
                        row("Created", Formatters.date.string(from: created))
                    }
                    if let image {
                        row("Dimensions", "\(Int(image.size.width)) × \(Int(image.size.height))")
                    }
                    if let pdf {
                        row("Pages", "\(pdf.pageCount)")
                    }
                    if let whereFrom {
                        row("Where from", whereFrom)
                    }
                    row("Where", item.url.deletingLastPathComponent().breadcrumb)
                }
                .font(.system(size: 11))

                if !item.tags.isEmpty {
                    HStack(spacing: 4) {
                        ForEach(item.tags, id: \.self) { tag in
                            StatusPill(text: tag, color: FinderTag.color(for: tag, indices: item.tagColorIndices) ?? Theme.tertiary)
                        }
                    }
                }
            }
            .padding(14)
        }
        .task(id: item.url) {
            await load()
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label)
                .foregroundStyle(Theme.tertiary)
                .frame(width: 66, alignment: .leading)
            Text(value)
                .foregroundStyle(Theme.text)
                .textSelection(.enabled)
                .lineLimit(3)
        }
    }

    @ViewBuilder
    private var preview: some View {
        if let image {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: 220)
                .background(Theme.card)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.stroke))
        } else if let pdf, let page = pdf.page(at: 0) {
            let thumb = page.thumbnail(of: CGSize(width: 440, height: 280), for: .cropBox)
            Image(nsImage: thumb)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: 220)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.stroke))
        } else if ["md", "markdown"].contains(item.ext), let text {
            MarkdownRenderedView(text: text, baseURL: item.url.deletingLastPathComponent())
                .frame(maxWidth: .infinity, maxHeight: 260, alignment: .topLeading)
                .background(RoundedRectangle(cornerRadius: 10).fill(Theme.card))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.stroke))
                .clipShape(RoundedRectangle(cornerRadius: 10))
        } else if let text {
            ScrollView {
                Text(text.prefix(4000))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(Theme.text)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
            }
            .frame(maxHeight: 220)
            .background(RoundedRectangle(cornerRadius: 10).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.stroke))
        } else if item.isBrowsable {
            GlassFolderIcon(color: Theme.accent, width: 112)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(Theme.card)
                FileThumbnail(url: item.url, size: 110, corner: 8)
            }
            .frame(height: 150)
            .frame(maxWidth: .infinity)
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.stroke))
        }
    }

    private func load() async {
        image = nil
        text = nil
        pdf = nil
        folderCount = nil
        whereFrom = nil
        let url = item.url
        if item.isBrowsable {
            folderCount = (try? FileManager.default.contentsOfDirectory(atPath: url.path))?.count
            return
        }
        let ext = item.ext
        if ["png", "jpg", "jpeg", "gif", "heic", "tiff", "bmp", "webp"].contains(ext) {
            image = NSImage(contentsOf: url)
        } else if ext == "pdf" {
            pdf = PDFDocument(url: url)
        } else if ["md", "markdown", "txt", "text", "log", "json", "xml", "yml", "yaml", "swift", "py", "js", "ts", "sh", "c", "h", "m", "csv", "toml", "ini", "conf"].contains(ext) {
            text = await Task.detached(priority: .userInitiated) {
                try? String(contentsOf: url, encoding: .utf8)
            }.value
        }
        if let md = MDItemCreate(nil, url.path as CFString),
           let from = MDItemCopyAttribute(md, kMDItemWhereFroms) as? [String],
           let first = from.first {
            whereFrom = URL(string: first)?.host ?? first
        }
    }
}

// MARK: - Mode B: Folder at a glance (2-level tree)

struct FolderTreeNode: Identifiable {
    let url: URL
    let name: String
    let count: Int
    var children: [FolderTreeNode]
    var id: String { url.path }
}

struct FolderGlanceView: View {
    let folder: FileItem
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var folderStats: FolderStats
    @State private var nodes: [FolderTreeNode] = []
    @State private var looseFileCount = 0
    @State private var expanded: Set<String> = []
    @State private var loaded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(folder.url.breadcrumb)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.secondary)
                .lineLimit(2, reservesSpace: true)

            HStack(spacing: 12) {
                GlassFolderIcon(color: folderStats.stats[folder.url]?.dominant.color ?? Theme.accent, width: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text(folder.name)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    Text(folderStats.stats[folder.url].map {
                        "\($0.count) items · \(ByteCountFormatter.string(fromByteCount: $0.size, countStyle: .file))"
                    } ?? "Calculating…")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
                }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    if !loaded {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("Loading folder…")
                                .font(.system(size: 11.5))
                                .foregroundStyle(Theme.secondary)
                        }
                        .padding(.vertical, 8)
                    } else if nodes.isEmpty && looseFileCount == 0 {
                        Text("Empty folder")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.tertiary)
                            .padding(.vertical, 8)
                    } else {
                        ForEach(nodes) { node in
                            VStack(alignment: .leading, spacing: 2) {
                                Button {
                                    if !node.children.isEmpty {
                                        if expanded.contains(node.id) { expanded.remove(node.id) }
                                        else { expanded.insert(node.id) }
                                    } else {
                                        window.openFolder(node.url)
                                    }
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: node.children.isEmpty ? "circle" : (expanded.contains(node.id) ? "chevron.down" : "chevron.right"))
                                            .font(.system(size: node.children.isEmpty ? 4 : 8, weight: .bold))
                                            .foregroundStyle(Theme.tertiary)
                                            .frame(width: 10)
                                        Image(systemName: "folder.fill")
                                            .font(.system(size: 12))
                                            .foregroundStyle(Theme.accent)
                                        Text(node.name)
                                            .font(.system(size: 12, weight: .medium))
                                            .foregroundStyle(Theme.text)
                                            .lineLimit(1)
                                        Spacer()
                                        Text("\(node.count)")
                                            .font(.system(size: 11).monospacedDigit())
                                            .foregroundStyle(Theme.tertiary)
                                    }
                                    .padding(.vertical, 4)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                if expanded.contains(node.id) {
                                    ForEach(node.children) { child in
                                        Button {
                                            window.openFolder(child.url)
                                        } label: {
                                            HStack(spacing: 6) {
                                                Image(systemName: "folder.fill")
                                                    .font(.system(size: 10.5))
                                                    .foregroundStyle(Theme.accent.opacity(0.8))
                                                Text(child.name)
                                                    .font(.system(size: 11.5))
                                                    .foregroundStyle(Theme.secondary)
                                                    .lineLimit(1)
                                                Spacer()
                                                Text("\(child.count)")
                                                    .font(.system(size: 10.5).monospacedDigit())
                                                    .foregroundStyle(Theme.tertiary)
                                            }
                                            .padding(.leading, 24)
                                            .padding(.vertical, 2.5)
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }

                        if looseFileCount > 0 {
                            Text("and \(looseFileCount) file\(looseFileCount == 1 ? "" : "s")")
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.tertiary)
                                .padding(.top, 6)
                        }
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            // The tree occupies the same viewport while loading and after
            // loading. Long folders scroll internally instead of growing.
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.stroke))

            HStack(spacing: 6) {
                FileOSPillButton(title: "Open", prominent: true) {
                    window.openFolder(folder.url)
                }
                FileOSPillButton(title: "Tidy", symbol: "wand.and.stars") {
                    window.tidyFolder(folder.url)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task(id: folder.url) {
            loaded = false
            folderStats.request(folder.url)
            let url = folder.url
            let result = await Task.detached(priority: .userInitiated) { () -> ([FolderTreeNode], Int) in
                let fm = FileManager.default
                let children = DirectoryLoader.load(url, showHidden: false)
                let folders = children.filter(\.isBrowsable).prefix(18)
                let loose = children.filter { !$0.isBrowsable }.count
                var out: [FolderTreeNode] = []
                for f in folders {
                    let sub = DirectoryLoader.load(f.url, showHidden: false)
                    let subFolders = sub.filter(\.isBrowsable).prefix(12).map { sf in
                        let cnt = (try? fm.contentsOfDirectory(atPath: sf.url.path))?.filter { !$0.hasPrefix(".") }.count ?? 0
                        return FolderTreeNode(url: sf.url, name: sf.name, count: cnt, children: [])
                    }
                    out.append(FolderTreeNode(url: f.url, name: f.name, count: sub.count, children: Array(subFolders)))
                }
                return (out, loose)
            }.value
            guard !Task.isCancelled else { return }
            nodes = result.0
            looseFileCount = result.1
            expanded = Set(result.0.prefix(3).map(\.id))
            loaded = true
        }
    }
}

// MARK: - Mode C: Current folder inspector ("What takes the space" + Suggestions + Tidy CTA)

struct CurrentFolderInspector: View {
    @ObservedObject var browser: BrowserModel
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore
    @State private var totalSize: Int64 = 0
    @State private var breakdown: [(label: String, size: Int64, color: Color)] = []
    @State private var installedInstallers: [FileItem] = []
    @State private var staleFiles: [FileItem] = []

    private var isDownloads: Bool {
        browser.directory.standardizedFileURL == store.downloadsURL.standardizedFileURL
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(browser.title)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Theme.text)
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(ByteCountFormatter.string(fromByteCount: totalSize, countStyle: .file))
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.text)
                        Text("in all")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.secondary)
                    }
                    Text("\(browser.folders.count) folders · \(browser.files.count) loose files")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.secondary)
                }

                if !breakdown.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("WHAT TAKES THE SPACE")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(Theme.tertiary)
                        let maxVal = max(breakdown.first?.size ?? 1, 1)
                        ForEach(breakdown.prefix(5), id: \.label) { entry in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Circle()
                                        .fill(entry.color)
                                        .frame(width: 7, height: 7)
                                    Text(entry.label)
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundStyle(Theme.text)
                                        .lineLimit(1)
                                    Spacer()
                                    Text(ByteCountFormatter.string(fromByteCount: entry.size, countStyle: .file))
                                        .font(.system(size: 11).monospacedDigit())
                                        .foregroundStyle(Theme.secondary)
                                }
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(Theme.subtleFill)
                                        Capsule()
                                            .fill(entry.color)
                                            .frame(width: max(4, geo.size.width * CGFloat(Double(entry.size) / Double(maxVal))))
                                    }
                                }
                                .frame(height: 4)
                            }
                        }
                        if breakdown.count > 5 {
                            Text("and \(breakdown.count - 5) more")
                                .font(.system(size: 10.5))
                                .foregroundStyle(Theme.tertiary)
                        }
                    }
                }

                if !installedInstallers.isEmpty || !staleFiles.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("SUGGESTIONS")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(Theme.tertiary)

                        if !installedInstallers.isEmpty {
                            let installerSize = installedInstallers.reduce(Int64(0)) { $0 + $1.size }
                            VStack(alignment: .leading, spacing: 6) {
                                Text("\(installedInstallers.count) installer\(installedInstallers.count == 1 ? "" : "s") · \(ByteCountFormatter.string(fromByteCount: installerSize, countStyle: .file))")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Theme.text)
                                Text(installedInstallers.first?.name ?? "")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(Theme.secondary)
                                    .lineLimit(1)
                                Button("Move to Trash…") {
                                    window.trash(urls: installedInstallers.map(\.url))
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Theme.text)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(RoundedRectangle(cornerRadius: 6).fill(Theme.strongFill))
                            }
                            .padding(11)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 10).fill(Theme.card))
                            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.stroke))
                        }

                        if !staleFiles.isEmpty {
                            let staleSize = staleFiles.reduce(Int64(0)) { $0 + $1.size }
                            VStack(alignment: .leading, spacing: 6) {
                                Text("\(staleFiles.count) file\(staleFiles.count == 1 ? "" : "s") older than 90 days")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Theme.text)
                                Text("\(ByteCountFormatter.string(fromByteCount: staleSize, countStyle: .file)) you may not need")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(Theme.secondary)
                                Button("Review") {
                                    browser.selection = Set(staleFiles.map(\.url))
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Theme.text)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(RoundedRectangle(cornerRadius: 6).fill(Theme.strongFill))
                            }
                            .padding(11)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 10).fill(Theme.card))
                            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.stroke))
                        }
                    }
                }

                if !browser.files.isEmpty {
                    Button {
                        window.tidyFolder(browser.directory)
                    } label: {
                        Text(isDownloads ? "Tidy Downloads…" : "Tidy Folder…")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(RoundedRectangle(cornerRadius: 9).fill(Theme.accent))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(14)
        }
        .task(id: browser.items.count) {
            let items = browser.items
            let computed = await Task.detached(priority: .utility) { () -> (Int64, [(String, Int64, Color)], [FileItem], [FileItem]) in
                var buckets: [String: (Int64, Color)] = [:]
                var total: Int64 = 0
                for item in items {
                    if item.isBrowsable {
                        let sz = FileOps.directorySize(item.url, maxFiles: 4000)
                        total += sz
                        buckets[item.name] = (sz, Theme.accent)
                    } else {
                        total += item.size
                        let key = item.group.rawValue
                        let prev = buckets[key]?.0 ?? 0
                        buckets[key] = (prev + item.size, item.group.color)
                    }
                }
                let sorted = buckets.map { (label: $0.key, size: $0.value.0, color: $0.value.1) }
                    .filter { $0.size > 0 }
                    .sorted { $0.size > $1.size }
                let cutoff = Date().addingTimeInterval(-90 * 86400)
                let installers = items.filter { ["dmg", "pkg", "mpkg"].contains($0.ext) }
                let stale = items.filter { !$0.isBrowsable && ($0.modified ?? .now) < cutoff }
                return (total, sorted, installers, stale)
            }.value
            totalSize = computed.0
            breakdown = computed.1
            installedInstallers = computed.2
            staleFiles = computed.3
        }
    }
}
