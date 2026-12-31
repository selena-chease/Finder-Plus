import SwiftUI
import AppKit
import PDFKit

struct PreviewPane: View {
    @ObservedObject var browser: BrowserModel

    private var item: FileItem? {
        // Selection changes belong to BrowserModel, not WindowState.
        browser.selectedItems.first
    }

    var body: some View {
        Group {
            if let item {
                if item.isBrowsable, item.drive == nil {
                    FolderGlanceView(folder: item)
                        .id(item.url)
                } else {
                    PreviewContent(item: item)
                        .id(item.url)
                }
            } else if browser.listsDrives {
                ComputerInspector(browser: browser)
            } else {
                CurrentFolderInspector(browser: browser)
                    .id(browser.tagName ?? browser.directory.path)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.sidebarBG.opacity(0.45))
    }
}

/// How wide the inspector is, remembered for new windows and the next start.
enum InspectorWidth {
    static let standard: CGFloat = 268
    static let minimum: CGFloat = 240
    static let maximum: CGFloat = 560
    /// What the files keep when the inspector is made wider than usual.
    static let minFiles: CGFloat = 360
    private static let key = "inspectorWidth"

    /// The widest it can be with `total` for the files and the inspector together.
    static func limit(in total: CGFloat) -> CGFloat { min(maximum, max(standard, total - minFiles)) }

    static func clamp(_ width: CGFloat, limit: CGFloat = maximum) -> CGFloat { min(limit, max(minimum, width)) }

    static var saved: CGFloat {
        get { (UserDefaults.standard.object(forKey: key) as? Double).map { clamp($0) } ?? standard }
        set { UserDefaults.standard.set(Double(newValue), forKey: key) }
    }
}

/// The line left of the inspector. Dragging it sets the width, and a double-click
/// restores the usual one, as at the sidebar.
struct InspectorDivider: View {
    @Binding var width: CGFloat
    let limit: CGFloat
    @State private var dragStart: CGFloat?

    var body: some View {
        Rectangle()
            .fill(Theme.stroke)
            .frame(width: 1)
            .overlay {
                Color.clear
                    .frame(width: 8)
                    .contentShape(Rectangle())
                    .columnResizePointer()
                    // In the window's coordinates: the divider moves along with the pointer.
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                        .onChanged { value in
                            // From the width shown, which a narrow window can make smaller than the one saved.
                            let start = dragStart ?? InspectorWidth.clamp(width, limit: limit)
                            dragStart = start
                            width = InspectorWidth.clamp(start - value.translation.width, limit: limit)
                        }
                        .onEnded { _ in
                            dragStart = nil
                            InspectorWidth.saved = width
                        })
                    .simultaneousGesture(TapGesture(count: 2).onEnded { set(InspectorWidth.standard) })
            }
            .accessibilityElement()
            .accessibilityLabel(Text("Inspector"))
            .accessibilityValue(Text(verbatim: "\(Int(InspectorWidth.clamp(width, limit: limit)))"))
            .accessibilityAdjustableAction { direction in
                let shown = InspectorWidth.clamp(width, limit: limit)
                set(InspectorWidth.clamp(shown + (direction == .increment ? 40 : -40), limit: limit))
            }
    }

    private func set(_ new: CGFloat) {
        width = new
        InspectorWidth.saved = new
    }
}

// MARK: - The Computer page with nothing selected

/// The Mac itself: how full its drives are, and what it is.
struct ComputerInspector: View {
    @ObservedObject var browser: BrowserModel
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore
    @State private var status: MacStatus?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(spacing: 6) {
                    Image(systemName: ComputerInfo.symbol)
                        .font(.system(size: 52, weight: .light))
                        .foregroundStyle(Theme.secondary)
                        .frame(height: 72)
                        .accessibilityHidden(true)
                    Text(verbatim: browser.title)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Theme.text)
                        .multilineTextAlignment(.center)
                        .textSelection(.enabled)
                    Text(verbatim: "macOS \(Self.systemVersion)")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.secondary)
                }
                .frame(maxWidth: .infinity)

                let drives = browser.items.compactMap(\.drive).filter { $0.total > 0 }
                if !drives.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        InspectorSectionTitle("Storage")
                        ForEach(drives) { storage($0) }
                    }
                    Divider().overlay(Theme.stroke)
                }

                InspectorRows(rows: Self.rows(status))

                FileOSPillButton(title: store.t("sidebar.aboutMac"), symbol: "info.circle") { window.selection = .aboutMac }
            }
            .padding(14)
        }
        // Memory and battery change while the page is open.
        .task {
            while !Task.isCancelled {
                status = await Task.detached(priority: .utility) { MacStatus.read() }.value
                try? await Task.sleep(for: .seconds(10))
            }
        }
    }

    private func storage(_ drive: ComputerVolumeItem) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(verbatim: drive.name)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .truncationMode(.middle)
            SegmentedStorageBar(segments: [StorageSegment(label: "Used", value: Double(max(0, drive.total - drive.free)), color: Theme.accent)],
                                total: Double(drive.total), height: 8, showLegend: false)
                .accessibilityHidden(true)
            DriveSpaceText(drive: drive)
        }
        .accessibilityElement(children: .combine)
    }

    private static var systemVersion: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return "\(version.majorVersion).\(version.minorVersion)" + (version.patchVersion > 0 ? ".\(version.patchVersion)" : "")
    }

    /// Without `status`, only what doesn't have to be read first.
    static func rows(_ status: MacStatus?) -> [InspectorRow] {
        func memory(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .memory) }
        var rows = [
            InspectorRow(label: "Chip", value: ComputerInfo.systemValue("machdep.cpu.brand_string") ?? ""),
            InspectorRow(label: "Memory", value: memory(Int64(ProcessInfo.processInfo.physicalMemory))),
        ]
        if let status {
            rows.append(InspectorRow(label: "Memory in use", value: status.memoryUsed > 0 ? memory(status.memoryUsed) : ""))
            if let battery = status.battery {
                let power = L10n.ui(status.charging ? "Charging" : status.pluggedIn ? "Plugged in" : "On battery")
                rows.append(InspectorRow(label: "Battery", value: "\(battery)% · \(power)"))
            }
            let hours = Int(status.uptime / 3600)
            rows.append(InspectorRow(label: "Uptime", value: L("\(hours / 24) d \(hours % 24) h")))
        }
        rows.append(InspectorRow(label: "Displays", value: NSScreen.screens.map(\.localizedName).joined(separator: "\n")))
        rows.append(InspectorRow(label: "Model identifier", value: ComputerInfo.systemValue("hw.model") ?? ""))
        return rows.filter { !$0.value.isEmpty }
    }
}

// MARK: - Mode A: File preview & metadata

struct PreviewContent: View {
    let item: FileItem
    /// In the gallery: the preview fills its share of the height, set by dragging
    /// the bar under it, and only the details scroll.
    var resizable = false
    @EnvironmentObject var window: WindowState
    @State private var payload: FilePreviewPayload?
    /// The file `payload` was made from.
    @State private var shown: URL?
    @AppStorage(GalleryPreviewSize.key) private var share = GalleryPreviewSize.defaultShare

    var body: some View {
        Group {
            if resizable {
                GeometryReader { geo in
                    if let height = GalleryPreviewSize.height(share: share, in: geo.size.height) {
                        divided(previewHeight: height, total: geo.size.height)
                    } else {
                        scrolling
                    }
                }
            } else {
                scrolling
            }
        }
        // Also when the file is written over while it is shown: its size or date
        // changes with it.
        .task(id: PreviewVersion(url: item.url, size: item.size, modified: item.modified)) {
            await load()
        }
    }

    private var scrolling: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Group {
                    if item.drive != nil { ItemIconPreview(item: item) }
                    else { CommonFilePreview(url: item.url, payload: payload, compact: true) }
                }
                    .frame(height: 232)
                    .clipped()
                details
            }
            .padding(14)
        }
    }

    private func divided(previewHeight: CGFloat, total: CGFloat) -> some View {
        VStack(spacing: 0) {
            Group {
                if ItemIconPreview.suits(item) { ItemIconPreview(item: item) }
                else { CommonFilePreview(url: item.url, payload: payload) }
            }
                .frame(height: previewHeight)
                .clipped()
            GalleryPreviewDivider(share: $share, total: total)
            ScrollView {
                details
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .coordinateSpace(name: GalleryPreviewDivider.space)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(item.name)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .textSelection(.enabled)
                Text(L10n.ui(item.kind))
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.secondary)
            }

            HStack(spacing: 6) {
                if let drive = item.drive {
                    FileOSPillButton(title: drive.category == .network ? "Connect to Server…" : "Open",
                                     symbol: drive.category == .network ? "network" : "arrow.up.forward.app", prominent: true, iconOnly: true) {
                        window.open([item.url], in: window.shownBrowser)
                    }
                    if drive.canEject {
                        FileOSPillButton(title: "Eject", symbol: "eject", iconOnly: true) { window.eject(drive) }
                    }
                } else if ProtectedArchive.isProtected(item.url) {
                    FileOSPillButton(title: "Unlock", symbol: "lock.open", prominent: true, iconOnly: true) { window.unlock([item.url]) }
                } else {
                    FileOSPillButton(title: "Open", symbol: "arrow.up.forward.app", prominent: true, iconOnly: true) { window.open([item.url], in: window.focusedBrowser) }
                    FileOSPillButton(title: "Peek", symbol: "eye", iconOnly: true) { window.peek(url: item.url, in: window.focusedBrowser) }
                    FileOSPillButton(title: "Quick Look", symbol: "doc.text.magnifyingglass", iconOnly: true) { window.quickLook(item.url) }
                }
            }

            Divider().overlay(Theme.stroke)

            if let drive = item.drive {
                if drive.category != .network { InspectorDriveSection(item: item, drive: drive) }
            } else {
                // The Photos library's tags are never read, so they can't be edited here.
                if item.ext != "photoslibrary" { InspectorTagsSection(item: item) }
                InspectorInfoSection(item: item, payload: payload)
            }
        }
    }

    private func load() async {
        // The same file read again after a change keeps its preview meanwhile.
        if shown != item.url { payload = nil }
        shown = item.url
        guard item.drive == nil else { return }
        let loaded = await FilePreviewPayload.load(item.url)
        guard !Task.isCancelled else { return }
        payload = loaded
    }

}

/// A folder, an app or a drive as one icon that fills the panel, as in Finder's gallery.
private struct ItemIconPreview: View {
    let item: FileItem

    /// Everything else has contents to show.
    static func suits(_ item: FileItem) -> Bool {
        item.drive != nil || item.isBrowsable
            || !ProtectedArchive.isProtected(item.url) && FileThumbnailStyle.forURL(item.url) == .nativeIcon
    }

    var body: some View {
        GeometryReader { geo in
            let width = max(0, geo.size.width - 24), height = max(0, geo.size.height - 24)
            Group {
                if item.drive != nil {
                    DriveIcon(item: item, size: min(width, height))
                } else if item.isBrowsable {
                    // Finder's folder picture is square; the app's own is wider than high.
                    FolderIcon(url: item.url, width: FolderIconSettings.shared.style == .finder ? min(width, height) : min(width, height / 0.72))
                } else {
                    FileThumbnail(url: item.url, size: min(width, height), modified: item.modified)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .accessibilityHidden(true)
    }
}

/// How the gallery divides its height between the preview and the details under it.
enum GalleryPreviewSize {
    static let key = "galleryPreviewShare"
    static let defaultShare = 0.7
    static let minPreview: CGFloat = 180
    /// Room for the name, the kind and the buttons.
    static let minDetails: CGFloat = 120

    /// The preview's height, or nil when both parts don't fit, such as in a short pane.
    static func height(share: Double, in total: CGFloat) -> CGFloat? {
        let largest = total - minDetails - GalleryPreviewDivider.thickness
        guard largest >= minPreview else { return nil }
        return min(largest, max(minPreview, (total * share).rounded()))
    }

    /// What to remember for a preview dragged to `height`, within the limits.
    static func share(forHeight height: CGFloat, in total: CGFloat) -> Double? {
        guard total > 0 else { return nil }
        return self.height(share: height / total, in: total).map { $0 / total }
    }
}

private struct GalleryPreviewDivider: View {
    static let thickness: CGFloat = 11
    static let space = "galleryPreview"
    @Binding var share: Double
    let total: CGFloat
    @State private var isHovered = false

    var body: some View {
        ZStack {
            Rectangle().fill(Theme.stroke).frame(height: 1)
            Capsule()
                .fill(isHovered ? Theme.secondary : Theme.tertiary)
                .frame(width: 36, height: 4)
                .padding(.horizontal, 6)
                .background(Theme.windowBG)
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.thickness)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .rowResizePointer()
        .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named(Self.space))
            .onChanged { resize(to: $0.location.y - Self.thickness / 2) })
        .accessibilityElement()
        .accessibilityLabel(Text("Preview"))
        .accessibilityValue(Text(verbatim: share.formatted(.percent.precision(.fractionLength(0)))))
        .accessibilityAdjustableAction { direction in
            guard let height = GalleryPreviewSize.height(share: share, in: total) else { return }
            resize(to: height + (direction == .increment ? 40 : -40))
        }
    }

    private func resize(to height: CGFloat) {
        if let new = GalleryPreviewSize.share(forHeight: height, in: total) { share = new }
    }
}

private extension View {
    @ViewBuilder func rowResizePointer() -> some View {
        if #available(macOS 15.0, *) {
            pointerStyle(.rowResize)
        } else {
            onHover { ($0 ? NSCursor.resizeUpDown : .arrow).set() }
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
    @State private var files: [FileItem] = []
    @State private var expanded: Set<String> = []
    @State private var loaded = false

    var body: some View {
        ScrollView { content }
            .task(id: folder.url) { await load() }
            .task(id: FolderToMeasure(url: folder.url, sizes: folderStats.measuresSizes)) { await folderStats.measure(folder.url) }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(folder.url.breadcrumb)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.secondary)
                .lineLimit(2, reservesSpace: true)

            HStack(spacing: 12) {
                FolderIcon(url: folder.url, color: folderStats.stats[folder.url]?.dominant.color ?? Theme.accent, width: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text(folder.name)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    Text(folderStats.stats[folder.url]?.summary ?? L("Calculating…"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                }
            }

            HStack(spacing: 6) {
                FileOSPillButton(title: "Open", symbol: "arrow.up.forward.app", prominent: true, iconOnly: true) {
                    window.openFolder(folder.url)
                }
                FileOSPillButton(title: "Tidy", symbol: "wand.and.stars", iconOnly: true) {
                    window.tidyFolder(folder.url)
                }
            }

            ScrollView {
                // Lazy: a folder can hold thousands of files.
                LazyVStack(alignment: .leading, spacing: 4) {
                    if !loaded {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("Loading folder…")
                                .font(.system(size: 11.5))
                                .foregroundStyle(Theme.secondary)
                        }
                        .padding(.vertical, 8)
                    } else if nodes.isEmpty && files.isEmpty {
                        Text("Empty folder")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.tertiary)
                            .padding(.vertical, 8)
                    } else {
                        ForEach(nodes) { node in
                            VStack(alignment: .leading, spacing: 2) {
                                Button {
                                    if !node.children.isEmpty {
                                        withAnimation(Theme.motion(.easeInOut(duration: 0.18))) {
                                            expanded.formSymmetricDifference([node.id])
                                        }
                                    } else {
                                        window.openFolder(node.url)
                                    }
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: node.children.isEmpty ? "circle" : "chevron.right")
                                            .font(.system(size: node.children.isEmpty ? 4 : 8, weight: .bold))
                                            .foregroundStyle(Theme.tertiary)
                                            .rotationEffect(.degrees(expanded.contains(node.id) ? 90 : 0))
                                            .frame(width: 10)
                                        FolderGlyph(url: node.url, size: 12)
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
                                                FolderGlyph(url: child.url, size: 10.5, color: Theme.accent.opacity(0.8))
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

                        ForEach(files) { file in fileRow(file) }
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            // The tree occupies the same viewport while loading and after
            // loading. Long folders scroll internally instead of growing.
            .frame(maxWidth: .infinity)
            .frame(height: 300)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.stroke))

            Divider().overlay(Theme.stroke)

            InspectorTagsSection(item: folder)
            InspectorInfoSection(item: folder)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    /// A click shows the file in Peek; opening it could start an app or a script.
    private func fileRow(_ file: FileItem) -> some View {
        Button { window.peek(url: file.url, in: window.focusedBrowser) } label: {
            HStack(spacing: 6) {
                AsyncFileIcon(url: file.url)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 15, height: 15)
                    // In line with the folders' icons.
                    .padding(.leading, 16)
                Text(verbatim: file.name)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Text(verbatim: Formatters.size(file.size))
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(Theme.tertiary)
                    .fixedSize()
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(file.name)
    }

    private func load() async {
        loaded = false
        let url = folder.url
        let work = Task.detached(priority: .userInitiated) { () -> ([FolderTreeNode], [FileItem]) in
            let children = DirectoryLoader.sort(DirectoryLoader.load(url, showHidden: false), by: .name, ascending: true)
            let folders = children.filter(\.isBrowsable).prefix(18)
            var out: [FolderTreeNode] = []
            for f in folders {
                // Another folder was selected meanwhile: this one is not looked into further.
                if Task.isCancelled { break }
                let sub = DirectoryLoader.load(f.url, showHidden: false)
                let subFolders = sub.filter(\.isBrowsable).prefix(12).map { sf in
                    let cnt = (try? SystemApplications.contents(listedIn: sf.url, options: .skipsHiddenFiles))?.count ?? 0
                    return FolderTreeNode(url: sf.url, name: sf.name, count: cnt, children: [])
                }
                out.append(FolderTreeNode(url: f.url, name: f.name, count: sub.count, children: Array(subFolders)))
            }
            return (out, children.filter { !$0.isBrowsable })
        }
        let result = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
        guard !Task.isCancelled else { return }
        nodes = result.0
        files = result.1
        expanded = Set(result.0.prefix(3).map(\.id))
        loaded = true
    }
}

// MARK: - Mode C: Current folder inspector ("What takes the space" + Suggestions + Tidy CTA)

struct CurrentFolderInspector: View {
    @ObservedObject var browser: BrowserModel
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore
    @State private var totalSize: Int64 = 0
    @State private var breakdown: [SpaceShare] = []
    /// False when a folder here holds more than was counted.
    @State private var totalComplete = true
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
                    if totalSize > 0 {
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Text((totalComplete ? "" : "≥ ") + Formatters.amount(totalSize))
                                .font(.system(size: 24, weight: .bold, design: .rounded))
                                .foregroundStyle(Theme.text)
                            Text("in all")
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.secondary)
                        }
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
                        ForEach(breakdown.prefix(5)) { entry in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Circle()
                                        .fill(entry.color)
                                        .frame(width: 7, height: 7)
                                    // A kind of file is translated; a folder keeps its name.
                                    Text(entry.isFolder ? entry.label : L10n.ui(entry.label))
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundStyle(Theme.text)
                                        .lineLimit(1)
                                    Spacer()
                                    Text(Formatters.atLeast(entry.size, exact: entry.complete))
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
                                Text(installerSize > 0
                                     ? "\(installedInstallers.count) installer\(L10n.s(installedInstallers.count)) · \(Formatters.amount(installerSize))"
                                     : "\(installedInstallers.count) installer\(L10n.s(installedInstallers.count))")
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
                                Text("\(staleFiles.count) file\(L10n.s(staleFiles.count)) older than 90 days")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Theme.text)
                                if staleSize > 0 {
                                    Text("\(Formatters.amount(staleSize)) you may not need")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(Theme.secondary)
                                }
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

                // A tag is not a folder that could be tidied.
                if !browser.files.isEmpty, !browser.listsTagged {
                    Button {
                        window.tidyFolder(browser.directory)
                    } label: {
                        Text(isDownloads ? "Tidy Downloads…" : "Tidy Folder…")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(Theme.onAccent)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(RoundedRectangle(cornerRadius: 9).fill(Theme.accent))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(14)
        }
        .task(id: [browser.items.count, store.showFolderSizes ? 1 : 0]) {
            // A folder that is filling up or being filtered changes its count many
            // times a second; one measurement after it settles is enough.
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            let items = browser.items, sizes = store.showFolderSizes
            let work = Task.detached(priority: .utility) { () -> (Int64, Bool, [SpaceShare], [FileItem], [FileItem]) in
                var folders: [SpaceShare] = []
                var kinds: [String: (Int64, Color)] = [:]
                var total: Int64 = 0
                var complete = true
                for item in items {
                    if Task.isCancelled { break }
                    if item.isBrowsable {
                        guard sizes else { complete = false; continue }
                        let measured = FileOps.measure(item.url, maxFiles: 4000)
                        total += measured.size
                        if !measured.complete { complete = false }
                        // By its place, not its name: a folder called "Documents"
                        // is not the documents lying loose beside it.
                        folders.append(SpaceShare(id: "folder:" + item.url.path, label: item.name, size: measured.size,
                                                  color: Theme.accent, isFolder: true, complete: measured.complete))
                    } else {
                        total += item.size
                        let key = item.group.rawValue
                        kinds[key] = ((kinds[key]?.0 ?? 0) + item.size, item.group.color)
                    }
                }
                let shares = folders + kinds.map { SpaceShare(id: "kind:" + $0.key, label: $0.key, size: $0.value.0, color: $0.value.1, isFolder: false, complete: true) }
                let sorted = shares.filter { $0.size > 0 }.largestFirst { ($0.size, $0.label) }
                let cutoff = Date().addingTimeInterval(-90 * 86400)
                let installers = items.filter { ["dmg", "pkg", "mpkg"].contains($0.ext) }
                let stale = items.filter { !$0.isBrowsable && ($0.modified ?? .now) < cutoff }
                return (total, complete, sorted, installers, stale)
            }
            // Measuring stops with the view, or when the folder changes again.
            let computed = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            guard !Task.isCancelled else { return }
            totalSize = computed.0
            totalComplete = computed.1
            breakdown = computed.2
            installedInstallers = computed.3
            staleFiles = computed.4
        }
    }
}

/// One line of "What takes the space": a folder, or all loose files of a kind.
struct SpaceShare: Identifiable {
    let id: String
    let label: String
    let size: Int64
    let color: Color
    let isFolder: Bool
    /// False for a folder with more in it than was counted.
    let complete: Bool
}

/// What a preview was made from: the file, and the state it was in.
private struct PreviewVersion: Equatable {
    let url: URL
    let size: Int64
    let modified: Date?
}
