import SwiftUI
import AppKit

// MARK: - Model

struct SpaceEntry: Identifiable, Hashable {
    let url: URL
    let name: String
    let size: Int64
    /// A browsable folder (not a package such as an .app) that can be drilled into.
    let isDirectory: Bool
    let itemCount: Int
    /// Not measured on purpose (e.g. Photos libraries, to avoid a Photos permission prompt).
    let skipped: Bool
    /// The largest things inside, a few levels deep, for the sunburst chart.
    var children: [SpaceEntry] = []

    var id: String { url.path }
}

enum SpaceScanner {
    private static let skippedRoots: Set<String> = [
        "/Volumes", "/System/Volumes", "/dev", "/net", "/home", "/private/var/vm",
    ]

    static func children(of dir: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: [])) ?? []
    }

    static func isPhotosLibrary(_ url: URL) -> Bool {
        url.pathExtension.lowercased() == "photoslibrary"
    }

    static func entry(for url: URL, atRoot: Bool) -> SpaceEntry {
        let keys: Set<URLResourceKey> = [
            .isDirectoryKey, .isPackageKey, .isSymbolicLinkKey,
            .totalFileAllocatedSizeKey, .fileSizeKey,
        ]
        let rv = try? url.resourceValues(forKeys: keys)
        let name = url.displayName
        if rv?.isSymbolicLink == true {
            return SpaceEntry(url: url, name: name, size: 0, isDirectory: false, itemCount: 1, skipped: false)
        }
        // Mount points and system volumes are skipped at any depth: /System/Volumes
        // holds the whole Data volume, which would be counted a second time.
        if isPhotosLibrary(url) || skippedRoots.contains(url.path) {
            return SpaceEntry(url: url, name: name, size: 0, isDirectory: false, itemCount: 0, skipped: true)
        }
        if rv?.isDirectory == true {
            let measured = measure(url)
            let browsable = rv?.isPackage != true
            return SpaceEntry(url: url, name: name, size: measured.size, isDirectory: browsable,
                              itemCount: measured.count, skipped: false,
                              children: browsable ? measured.children : [])
        }
        let size = Int64(rv?.totalFileAllocatedSize ?? rv?.fileSize ?? 0)
        return SpaceEntry(url: url, name: name, size: size, isDirectory: false, itemCount: 1, skipped: false)
    }

    /// How many levels below an entry are remembered for the sunburst chart.
    static let detailLevels = 3
    /// The most items kept per folder; smaller ones are too thin to draw.
    private static let detailItems = 16

    /// A folder being added up while the enumerator is inside it.
    private final class Detail {
        let url: URL
        let isFolder: Bool
        var size: Int64 = 0
        var children: [Detail] = []

        init(url: URL, isFolder: Bool) {
            self.url = url
            self.isFolder = isFolder
        }

        /// Earlier siblings are complete by now, so the small ones can go.
        func append(_ child: Detail) {
            if children.count >= SpaceScanner.detailItems * 4 { trim() }
            children.append(child)
        }

        func trim() {
            children.sort { $0.size > $1.size }
            children.removeLast(max(0, children.count - SpaceScanner.detailItems))
        }

        var entries: [SpaceEntry] {
            trim()
            return children.filter { $0.size > 0 }.map {
                SpaceEntry(url: $0.url, name: $0.url.displayName, size: $0.size, isDirectory: $0.isFolder,
                           itemCount: 0, skipped: false, children: $0.entries)
            }
        }
    }

    /// Recursive allocated size. Honours task cancellation and never opens Photos libraries.
    static func measure(_ dir: URL) -> (size: Int64, count: Int, children: [SpaceEntry]) {
        let keys: [URLResourceKey] = [
            .totalFileAllocatedSizeKey, .fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey, .linkCountKey,
        ]
        guard let enumerator = FileManager.default.enumerator(
            at: dir, includingPropertiesForKeys: keys, options: [], errorHandler: { _, _ in true }
        ) else { return (0, 0, []) }
        // A file with several names (hard links, as package stores and local git
        // clones use them) takes its space once, whatever the number of names.
        var linked: Set<String> = []
        // The folders the enumerator is currently inside, outermost first.
        var open = [Detail(url: dir, isFolder: true)]
        var total: Int64 = 0
        var count = 0
        var seen = 0
        while let next = enumerator.nextObject() as? URL {
            seen += 1
            if seen % 512 == 0, Task.isCancelled { break }
            if isPhotosLibrary(next) || skippedRoots.contains(next.path) {
                enumerator.skipDescendants()
                continue
            }
            guard let rv = try? next.resourceValues(forKeys: Set(keys)) else { continue }
            if rv.isSymbolicLink == true { continue }
            let level = enumerator.level
            if open.count > level { open.removeLast(open.count - level) }
            if rv.isRegularFile == true {
                var size = Int64(rv.totalFileAllocatedSize ?? rv.fileSize ?? 0)
                if (rv.linkCount ?? 1) > 1 {
                    var info = stat()
                    if lstat(next.path, &info) == 0, !linked.insert("\(info.st_dev):\(info.st_ino)").inserted { size = 0 }
                }
                total += size
                count += 1
                for folder in open { folder.size += size }
                if level == open.count, level <= detailLevels, let parent = open.last, parent.isFolder {
                    let file = Detail(url: next, isFolder: false)
                    file.size = size
                    parent.append(file)
                }
            } else if level == open.count, level <= detailLevels, let parent = open.last, parent.isFolder {
                let isPackage = (try? next.resourceValues(forKeys: [.isPackageKey]))?.isPackage == true
                let folder = Detail(url: next, isFolder: !isPackage)
                parent.append(folder)
                open.append(folder)
            }
        }
        return (total, count, open[0].entries)
    }
}

@MainActor
final class SpaceLensModel: ObservableObject {
    @Published private(set) var current: URL
    @Published private(set) var entries: [SpaceEntry] = []
    @Published private(set) var isScanning = false
    @Published private(set) var scanned = 0
    @Published private(set) var totalChildren = 0
    @Published var selection: Set<String> = []
    @Published private(set) var volumeName = ""
    @Published private(set) var volumeUsed: Int64 = 0
    @Published private(set) var volumeTotal: Int64 = 0
    @Published private(set) var backStack: [URL] = []
    @Published private(set) var forwardStack: [URL] = []

    private var cache: [String: [SpaceEntry]] = [:]
    private var task: Task<Void, Never>?
    /// Moved to the Trash while the folder was still being measured. The scan
    /// holds a list of its own, which would bring them back with its next update.
    private var removed: Set<String> = []

    init(start: URL) {
        current = start
        refreshVolume()
        scan(start)
    }

    deinit { task?.cancel() }

    var selectedEntries: [SpaceEntry] { entries.filter { selection.contains($0.id) } }
    var selectedSize: Int64 { selectedEntries.reduce(0) { $0 + $1.size } }
    var totalSize: Int64 { entries.reduce(0) { $0 + $1.size } }
    var canGoBack: Bool { !backStack.isEmpty }
    var canGoForward: Bool { !forwardStack.isEmpty }
    var canGoUp: Bool { current.path != "/" }

    func open(_ url: URL, record: Bool = true) {
        let target = url.standardizedFileURL
        guard target != current.standardizedFileURL else { return }
        if record {
            backStack.append(current)
            forwardStack = []
        }
        current = target
        refreshVolume()
        scan(target)
    }

    func goBack() {
        guard let previous = backStack.popLast() else { return }
        forwardStack.append(current)
        current = previous
        refreshVolume()
        scan(previous)
    }

    func goForward() {
        guard let next = forwardStack.popLast() else { return }
        backStack.append(current)
        current = next
        refreshVolume()
        scan(next)
    }

    func goUp() {
        guard canGoUp else { return }
        open(current.deletingLastPathComponent())
    }

    func rescan() {
        cache.removeAll()
        scan(current, force: true)
    }

    func toggle(_ entry: SpaceEntry) {
        if selection.contains(entry.id) { selection.remove(entry.id) } else { selection.insert(entry.id) }
    }

    func selectAll() { selection = Set(entries.filter { !$0.skipped }.map(\.id)) }
    func selectNone() { selection = [] }
    func selectFolders() { selection = Set(entries.filter { $0.isDirectory }.map(\.id)) }
    func selectFiles() { selection = Set(entries.filter { !$0.isDirectory && !$0.skipped }.map(\.id)) }

    func removeEntries(_ urls: [URL]) {
        let paths = Set(urls.map { $0.standardizedFileURL.path })
        entries.removeAll { paths.contains($0.url.standardizedFileURL.path) }
        selection.formIntersection(entries.map(\.id))
        if isScanning {
            // What is listed so far is not the whole folder, and must not be kept as if it were.
            removed.formUnion(paths)
            cache = [:]
        } else {
            cache = [current.path: entries]
        }
        refreshVolume()
    }

    private func refreshVolume() {
        let folder = current
        Task { [weak self] in
            let disk = await DiskSpace.read(folder)
            guard let self, self.current == folder else { return }
            self.volumeName = disk?.name ?? URL.startupDiskName
            self.volumeTotal = disk?.total ?? 0
            self.volumeUsed = max(0, self.volumeTotal - (disk?.free ?? 0))
        }
    }

    private func scan(_ dir: URL, force: Bool = false) {
        task?.cancel()
        selection = []
        if !force, let cached = cache[dir.path] {
            entries = cached
            isScanning = false
            return
        }
        entries = []
        removed = []
        scanned = 0
        totalChildren = 0
        isScanning = true
        let atRoot = dir.path == "/"
        task = Task { [weak self] in
            let urls = await Task.detached(priority: .userInitiated) { SpaceScanner.children(of: dir) }.value
            guard !Task.isCancelled else { return }
            self?.setTotal(urls.count)
            var collected: [SpaceEntry] = []
            var lastPublish = Date.distantPast
            await withTaskGroup(of: SpaceEntry.self) { group in
                var iterator = urls.makeIterator()
                for _ in 0..<6 {
                    guard let url = iterator.next() else { break }
                    group.addTask(priority: .userInitiated) { SpaceScanner.entry(for: url, atRoot: atRoot) }
                }
                while let entry = await group.next() {
                    if Task.isCancelled { group.cancelAll(); break }
                    collected.append(entry)
                    if let url = iterator.next() {
                        group.addTask(priority: .userInitiated) { SpaceScanner.entry(for: url, atRoot: atRoot) }
                    }
                    if Date().timeIntervalSince(lastPublish) > 0.25 {
                        lastPublish = Date()
                        self?.publish(collected, done: false, dir: dir, count: collected.count)
                    }
                }
            }
            guard !Task.isCancelled else { return }
            self?.publish(collected, done: true, dir: dir, count: collected.count)
        }
    }

    private func setTotal(_ count: Int) { totalChildren = count }

    private func publish(_ list: [SpaceEntry], done: Bool, dir: URL, count: Int) {
        guard dir == current else { return }
        let left = removed.isEmpty ? list : list.filter { !removed.contains($0.url.standardizedFileURL.path) }
        let sorted = left.sorted { a, b in
            if a.size != b.size { return a.size > b.size }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
        entries = sorted
        scanned = count
        if done {
            cache[dir.path] = sorted
            isScanning = false
        }
    }
}

// MARK: - Bubble packing

enum BubblePacker {
    /// Greedy circle packing: every new circle touches two placed circles and sits closest to the cluster centre.
    static func pack(radii: [CGFloat], padding: CGFloat) -> [CGPoint] {
        guard !radii.isEmpty else { return [] }
        var centers: [CGPoint] = [.zero]
        if radii.count == 1 { return centers }
        centers.append(CGPoint(x: radii[0] + radii[1] + padding, y: 0))
        if radii.count == 2 { return centers }

        for i in 2..<radii.count {
            let r = radii[i]
            var weight: CGFloat = 0
            var cx: CGFloat = 0
            var cy: CGFloat = 0
            for j in 0..<i {
                let w = radii[j] * radii[j]
                weight += w
                cx += centers[j].x * w
                cy += centers[j].y * w
            }
            let centroid = CGPoint(x: cx / weight, y: cy / weight)

            var best: CGPoint?
            var bestDistance = CGFloat.greatestFiniteMagnitude
            for a in 0..<i {
                for b in (a + 1)..<i {
                    let candidates = tangentPoints(centers[a], radii[a] + r + padding, centers[b], radii[b] + r + padding)
                    for p in candidates {
                        var free = true
                        for j in 0..<i {
                            let d = hypot(p.x - centers[j].x, p.y - centers[j].y)
                            if d < radii[j] + r + padding - 0.0001 { free = false; break }
                        }
                        guard free else { continue }
                        let distance = hypot(p.x - centroid.x, p.y - centroid.y)
                        if distance < bestDistance {
                            bestDistance = distance
                            best = p
                        }
                    }
                }
            }
            if let best {
                centers.append(best)
            } else {
                let maxX = (0..<i).map { centers[$0].x + radii[$0] }.max() ?? 0
                centers.append(CGPoint(x: maxX + r + padding, y: 0))
            }
        }
        return centers
    }

    private static func tangentPoints(_ a: CGPoint, _ ra: CGFloat, _ b: CGPoint, _ rb: CGFloat) -> [CGPoint] {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let d = hypot(dx, dy)
        guard d > 0.0001, d <= ra + rb, d >= abs(ra - rb) else { return [] }
        let along = (ra * ra - rb * rb + d * d) / (2 * d)
        let h = sqrt(max(0, ra * ra - along * along))
        let mx = a.x + along * dx / d
        let my = a.y + along * dy / d
        return [
            CGPoint(x: mx + h * dy / d, y: my - h * dx / d),
            CGPoint(x: mx - h * dy / d, y: my + h * dx / d),
        ]
    }
}

struct BubbleItem: Identifiable {
    let id: String
    let entry: SpaceEntry?
    let title: String
    let size: Int64
    let unitRadius: CGFloat
}

struct BubblePlacement {
    var centers: [CGPoint]
    var radii: [CGFloat]
}

enum BubbleLayout {
    static func items(from entries: [SpaceEntry], maxBubbles: Int = 14) -> [BubbleItem] {
        let sized = entries.filter { $0.size > 0 && !$0.skipped }
        guard let largest = sized.first?.size, largest > 0 else { return [] }
        func radius(_ size: Int64, cap: CGFloat) -> CGFloat {
            min(cap, max(0.2, CGFloat(sqrt(Double(size) / Double(largest)))))
        }
        var result = sized.prefix(maxBubbles).map { entry in
            BubbleItem(id: entry.id, entry: entry, title: entry.name, size: entry.size,
                       unitRadius: radius(entry.size, cap: 1))
        }
        let rest = sized.dropFirst(maxBubbles)
        if !rest.isEmpty {
            let otherSize = rest.reduce(Int64(0)) { $0 + $1.size }
            result.append(BubbleItem(id: "__other__", entry: nil, title: L("Other items"), size: otherSize,
                                     unitRadius: radius(otherSize, cap: 0.55)))
        }
        return result
    }

    static func place(_ items: [BubbleItem], in size: CGSize) -> BubblePlacement {
        let unit = items.map(\.unitRadius)
        let packed = BubblePacker.pack(radii: unit, padding: 0.05)
        guard !packed.isEmpty, size.width > 0, size.height > 0 else {
            return BubblePlacement(centers: [], radii: [])
        }
        var minX = CGFloat.greatestFiniteMagnitude, minY = CGFloat.greatestFiniteMagnitude
        var maxX = -CGFloat.greatestFiniteMagnitude, maxY = -CGFloat.greatestFiniteMagnitude
        for (index, c) in packed.enumerated() {
            minX = min(minX, c.x - unit[index]); maxX = max(maxX, c.x + unit[index])
            minY = min(minY, c.y - unit[index]); maxY = max(maxY, c.y + unit[index])
        }
        let margin: CGFloat = 16
        let boundsW = max(0.001, maxX - minX)
        let boundsH = max(0.001, maxY - minY)
        var scale = min((size.width - margin * 2) / boundsW, (size.height - margin * 2) / boundsH)
        let largestUnit = unit.max() ?? 1
        scale = min(scale, min(size.width, size.height) * 0.42 / largestUnit)
        let midX = (minX + maxX) / 2
        let midY = (minY + maxY) / 2
        let centers = packed.map { c in
            CGPoint(x: (c.x - midX) * scale + size.width / 2, y: (c.y - midY) * scale + size.height / 2)
        }
        return BubblePlacement(centers: centers, radii: unit.map { $0 * scale })
    }
}

// MARK: - Helpers

/// Empty for zero, like the size of a file.
func spaceSizeText(_ bytes: Int64) -> String {
    Formatters.size(max(0, bytes))
}

/// Marks what is selected in either chart.
let lensSelection = Color(hex: 0xFF4FB8)

let lensFolderTint = LinearGradient(
    colors: [Color(hex: 0x7FD6FF), Color(hex: 0x3AA3F2)], startPoint: .top, endPoint: .bottom
)

// MARK: - Bubble views

struct SpaceBubbleView: View {
    let item: BubbleItem
    let diameter: CGFloat
    let selected: Bool
    @State private var hovering = false

    private var iconSize: CGFloat { min(diameter * 0.42, 76) }

    var body: some View {
        ZStack {
            glass
            labels
        }
        .frame(width: diameter, height: diameter)
        .scaleEffect(hovering ? 1.025 : 1)
        .animation(Theme.motion(.easeOut(duration: 0.12)), value: hovering)
        .onHover { hovering = $0 }
        .contentShape(Circle())
        .help("\(item.title) · \(spaceSizeText(item.size))")
    }

    private var glass: some View {
        ZStack {
            Circle().fill(
                RadialGradient(
                    colors: [Color.white.opacity(0.28), Color(hex: 0x9366FF).opacity(0.30), Color(hex: 0x4A2AB8).opacity(0.42)],
                    center: .topLeading, startRadius: 2, endRadius: diameter
                )
            )
            Circle().strokeBorder(
                LinearGradient(colors: [Color.white.opacity(0.6), Color.white.opacity(0.08)],
                               startPoint: .topLeading, endPoint: .bottomTrailing),
                lineWidth: 1.2
            )
            if selected {
                Circle().strokeBorder(lensSelection, lineWidth: 3.5)
                Circle().fill(lensSelection.opacity(0.12))
            }
        }
    }

    private var labels: some View {
        VStack(spacing: 4) {
            if item.entry != nil { icon }
            if diameter > 92 {
                Text(item.title)
                    .font(.system(size: min(13, max(9.5, diameter * 0.075)), weight: .semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            if diameter > 60 || item.entry == nil {
                Text(spaceSizeText(item.size))
                    .font(.system(size: min(13, max(9.5, diameter * 0.08)), weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
            }
        }
        .foregroundStyle(.white)
        .padding(diameter * 0.12)
    }

    @ViewBuilder private var icon: some View {
        if let entry = item.entry {
            if entry.isDirectory {
                FolderGlyph(url: entry.url, size: iconSize * 0.92, color: lensFolderTint)
            } else if diameter > 120 {
                FileThumbnail(url: entry.url, size: iconSize, corner: 7)
            } else {
                AsyncFileIcon(url: entry.url)
                    .frame(width: iconSize, height: iconSize)
            }
        }
    }
}

struct SpaceBubbleField: View {
    @ObservedObject var model: SpaceLensModel
    let onReview: ([SpaceEntry]) -> Void
    @EnvironmentObject var window: WindowState

    var body: some View {
        GeometryReader { geo in
            let items = BubbleLayout.items(from: model.entries)
            let placement = BubbleLayout.place(items, in: geo.size)
            ZStack {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    if index < placement.centers.count {
                        bubble(item, diameter: placement.radii[index] * 2)
                            .position(placement.centers[index])
                    }
                }
                if items.isEmpty { SpaceEmptyState(scanning: model.isScanning) }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .animation(Theme.motion(.spring(response: 0.55, dampingFraction: 0.82)), value: items.map(\.id))
        }
    }

    private func bubble(_ item: BubbleItem, diameter: CGFloat) -> some View {
        let selected = item.entry.map { model.selection.contains($0.id) } ?? false
        return SpaceBubbleView(item: item, diameter: diameter, selected: selected)
            .onTapGesture { tap(item) }
            .contextMenu {
                if let entry = item.entry { SpaceEntryMenu(entry: entry, isListed: true, model: model, onReview: onReview) }
            }
    }

    private func tap(_ item: BubbleItem) {
        guard let entry = item.entry else { return }
        if entry.isDirectory { model.open(entry.url) } else { model.toggle(entry) }
    }
}

struct SpaceEmptyState: View {
    let scanning: Bool

    var body: some View {
        VStack(spacing: 10) {
            if scanning {
                ProgressView().controlSize(.regular)
                Text("Scanning…").font(.system(size: 14, weight: .medium))
            } else {
                Image(systemName: "tray").font(.system(size: 34, weight: .light))
                Text("Nothing to show here").font(.system(size: 14, weight: .medium))
            }
        }
        .foregroundStyle(.white.opacity(0.75))
    }
}

/// The menu of a bubble or a sunburst segment.
struct SpaceEntryMenu: View {
    let entry: SpaceEntry
    /// Part of the folder's own list, so it can be selected and removed.
    let isListed: Bool
    let model: SpaceLensModel
    let onReview: ([SpaceEntry]) -> Void
    @EnvironmentObject var window: WindowState

    var body: some View {
        if isListed {
            Button(model.selection.contains(entry.id) ? "Deselect" : "Select") { model.toggle(entry) }
        }
        if entry.isDirectory {
            Button("Explore in Space Lens") { model.open(entry.url) }
        } else {
            Button("Open") { NSWorkspace.shared.openInBackground(entry.url) }
        }
        Button("Show in Finder Plus") { showInBrowser() }
        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([entry.url]) }
        if isListed {
            Divider()
            Button("Move to Trash…") { onReview([entry]) }
        }
    }

    private func showInBrowser() {
        if entry.isDirectory {
            window.openFolder(entry.url)
        } else {
            window.openFolder(entry.url.deletingLastPathComponent())
            window.focusedBrowser.selection = [entry.url]
        }
    }
}

// MARK: - Main view

struct SpaceLensView: View {
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore
    /// Kept by the window: measuring the home folder takes minutes, and leaving
    /// the page for a moment used to throw the result away.
    @ObservedObject var model: SpaceLensModel
    @State private var reviewTargets: [SpaceEntry]?
    @State private var removedItems = false
    @AppStorage("spaceLensSunburst") private var sunburst = false

    var body: some View {
        ZStack {
            background
            // Side by side while both fit. In a narrower window the chart is above
            // the list, and the two scroll together between the bars.
            WideWhileItFits {
                HStack(spacing: 0) {
                    leftPanel(scrolls: true)
                        .frame(width: 330)
                    rightPanel
                }
            } otherwise: {
                VStack(spacing: 0) {
                    topBar
                    ScrollView {
                        VStack(spacing: 0) {
                            chart.frame(height: 320)
                            leftPanel(scrolls: false)
                        }
                    }
                    bottomBar
                }
            }
        }
        .environment(\.colorScheme, .dark)
        .sheet(isPresented: Binding(get: { reviewTargets != nil }, set: { if !$0 { reviewTargets = nil } })) {
            SpaceLensReviewSheet(entries: reviewTargets ?? [],
                                 onCancel: { reviewTargets = nil },
                                 onConfirm: { trash($0) })
        }
        // Scanning can take long, so only when the undo can concern this list.
        .onChange(of: window.replays) { if removedItems { model.rescan() } }
    }

    private var background: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x2B0F72), Color(hex: 0x1A0A48), Color(hex: 0x120733)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [Color(hex: 0x8A4DFF).opacity(0.32), .clear],
                           center: .topTrailing, startRadius: 20, endRadius: 560)
        }
        .ignoresSafeArea()
    }

    // MARK: Left panel

    /// With its own scrolling, or as tall as its rows inside a page that scrolls.
    private func leftPanel(scrolls: Bool) -> some View {
        VStack(spacing: 12) {
            volumeCard
            folderPanel(scrolls: scrolls)
        }
        .padding(14)
    }

    private var volumeCard: some View {
        let fraction = model.volumeTotal > 0 ? Double(model.volumeUsed) / Double(model.volumeTotal) : 0
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(model.volumeName).font(.system(size: 13, weight: .semibold))
                Spacer()
                if model.volumeTotal > 0 {
                    Text("\(Formatters.amount(model.volumeUsed)) of \(Formatters.amount(model.volumeTotal)) used")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.14))
                    Capsule().fill(Color.white.opacity(0.9)).frame(width: max(6, geo.size.width * fraction))
                }
            }
            .frame(height: 6)
        }
        .foregroundStyle(.white)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.09)))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.white.opacity(0.1)))
    }

    private func folderPanel(scrolls: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            folderHeader
            selectMenu
            Divider().overlay(Color.white.opacity(0.1))
            if scrolls { ScrollView { folderRows } } else { folderRows }
        }
        .padding(14)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.09)))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.white.opacity(0.1)))
    }

    private var folderRows: some View {
        LazyVStack(spacing: 2) {
            ForEach(model.entries) { entry in
                SpaceListRow(entry: entry, selected: model.selection.contains(entry.id),
                             onToggle: { model.toggle(entry) },
                             onTap: { rowTap(entry) })
                    .contextMenu { rowMenu(entry) }
            }
        }
    }

    private var folderHeader: some View {
        HStack(spacing: 10) {
            FolderGlyph(url: model.current, size: 30, color: lensFolderTint)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.current.displayName)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(model.totalSize > 0 ? "\(spaceSizeText(model.totalSize)) | \(model.entries.count) items" : "\(model.entries.count) items")
                    if model.isScanning {
                        ProgressView().controlSize(.mini)
                        Text("\(model.scanned)/\(model.totalChildren)")
                    }
                }
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.7))
            }
            Spacer()
        }
    }

    private var selectMenu: some View {
        HStack(spacing: 6) {
            Text("Select").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
            Menu {
                Button("None") { model.selectNone() }
                Button("All") { model.selectAll() }
                Button("Folders") { model.selectFolders() }
                Button("Files") { model.selectFiles() }
            } label: {
                Text(model.selection.isEmpty ? "None" : "\(model.selection.count) selected")
                    .font(.system(size: 11.5))
            }
            .menuStyle(.borderlessButton)
            .tint(.white.opacity(0.9))
            .fixedSize()
            Spacer()
        }
    }

    @ViewBuilder
    private func rowMenu(_ entry: SpaceEntry) -> some View {
        Button(model.selection.contains(entry.id) ? "Deselect" : "Select") { model.toggle(entry) }
            .disabled(entry.skipped)
        if entry.isDirectory { Button("Explore in Space Lens") { model.open(entry.url) } }
        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([entry.url]) }
        Divider()
        Button("Move to Trash…") { reviewTargets = [entry] }.disabled(entry.skipped)
    }

    private func rowTap(_ entry: SpaceEntry) {
        if entry.skipped { return }
        if entry.isDirectory { model.open(entry.url) } else { model.toggle(entry) }
    }

    // MARK: Right panel

    private var rightPanel: some View {
        VStack(spacing: 0) {
            topBar
            chart
            bottomBar
        }
    }

    private var chart: some View {
        Group {
            if sunburst { SpaceSunburstField(model: model, onReview: { reviewTargets = $0 }) }
            else { SpaceBubbleField(model: model, onReview: { reviewTargets = $0 }) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            navButton("chevron.left", title: "Back", enabled: model.canGoBack) { model.goBack() }
            navButton("chevron.right", title: "Forward", enabled: model.canGoForward) { model.goForward() }
            navButton("chevron.up", title: "Enclosing Folder", enabled: model.canGoUp) { model.goUp() }
            breadcrumbs
            Spacer(minLength: 8)
            HStack(spacing: 2) {
                chartButton("circle.grid.2x2.fill", title: "Bubbles", active: !sunburst) { sunburst = false }
                chartButton("chart.pie.fill", title: "Sunburst chart", active: sunburst) { sunburst = true }
            }
            .padding(2)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.08)))
            locationMenu
            navButton("arrow.clockwise", title: "Refresh", enabled: true) { model.rescan() }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func chartButton(_ symbol: String, title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.white.opacity(active ? 1 : 0.55))
                .frame(width: 28, height: 22)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(active ? 0.22 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(L10n.ui(title))
        .accessibilityLabel(L10n.ui(title))
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func navButton(_ symbol: String, title: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(enabled ? 0.95 : 0.35))
                .frame(width: 28, height: 26)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(enabled ? 0.14 : 0.06)))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .help(L10n.ui(title))
        .accessibilityLabel(L10n.ui(title))
    }

    private var crumbs: [URL] {
        var chain: [URL] = []
        var url = URL(fileURLWithPath: "/")
        for comp in model.current.standardizedFileURL.pathComponents where comp != "/" {
            if chain.isEmpty { chain.append(url) }
            url = url.appendingPathComponent(comp, isDirectory: true)
            chain.append(url)
        }
        if chain.isEmpty { chain = [URL(fileURLWithPath: "/")] }
        return chain
    }

    /// The last folders of the path: as many as fit with their whole names.
    private var breadcrumbs: some View {
        ViewThatFits(in: .horizontal) {
            trail(4)
            trail(3)
            trail(2)
            trail(1)
        }
    }

    private func trail(_ length: Int) -> some View {
        let chain = crumbs
        let visible = Array(chain.suffix(length))
        return HStack(spacing: 4) {
            if chain.count > visible.count {
                Text("…").foregroundStyle(.white.opacity(0.6))
            }
            ForEach(Array(visible.enumerated()), id: \.element.path) { index, url in
                if index > 0 || chain.count > visible.count {
                    Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold)).foregroundStyle(.white.opacity(0.45))
                }
                Button { model.open(url) } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "folder.fill").font(.system(size: 10)).foregroundStyle(lensFolderTint)
                        Text(url.displayName)
                            .font(.system(size: 11.5, weight: index == visible.count - 1 ? .semibold : .regular))
                            .lineLimit(1)
                    }
                    .foregroundStyle(.white.opacity(index == visible.count - 1 ? 1 : 0.8))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func locationButton(_ url: URL) -> some View {
        Button(url.labelName) { model.open(url) }
    }

    private var locationMenu: some View {
        Menu {
            Button("\(URL.startupDiskName)") { model.open(URL(fileURLWithPath: "/")) }
            locationButton(FileManager.default.homeDirectoryForCurrentUser)
            locationButton(home("Desktop"))
            locationButton(home("Documents"))
            locationButton(store.downloadsURL)
            locationButton(URL(fileURLWithPath: "/Applications"))
            let volumes = mountedVolumes()
            if !volumes.isEmpty {
                Divider()
                ForEach(volumes, id: \.path) { volume in
                    Button(volume.displayName) { model.open(volume) }
                }
            }
            Divider()
            Button("Choose Folder…") { chooseFolder() }
        } label: {
            Label("Scan", systemImage: "scope").font(.system(size: 11.5, weight: .medium))
        }
        .menuStyle(.borderlessButton)
        .tint(.white.opacity(0.9))
        .fixedSize()
    }

    private func home(_ name: String) -> URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(name)
    }

    private func mountedVolumes() -> [URL] {
        store.volumes.filter { $0.path != "/" && $0.path.hasPrefix("/Volumes/") }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = L("Scan")
        if panel.runModal() == .OK, let url = panel.url { model.open(url) }
    }

    private var bottomBar: some View {
        HStack(spacing: 12) {
            Spacer()
            let count = model.selection.count
            Text(count == 0 ? "No Items Selected" : "\(count) Item\(L10n.s(count)) Selected")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.9))
            if model.selectedSize > 0 {
                Text("|").foregroundStyle(.white.opacity(0.35))
                Text(spaceSizeText(model.selectedSize))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.9))
            }
            Button { reviewTargets = model.selectedEntries } label: {
                Text("Review and Remove")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 9)
                    .background(
                        Capsule().fill(LinearGradient(colors: [Color(hex: 0xFF4FB8), Color(hex: 0xD6288F)],
                                                      startPoint: .top, endPoint: .bottom))
                    )
                    .opacity(count == 0 ? 0.4 : 1)
            }
            .buttonStyle(.plain)
            .disabled(count == 0)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private func trash(_ entries: [SpaceEntry]) {
        let urls = entries.map(\.url)
        reviewTargets = nil
        guard !urls.isEmpty else { return }
        removedItems = true
        Task {
            do {
                let journal = try await Task.detached(priority: .userInitiated) { try FileOps.trash(urls) }.value
                window.recordUndo(journal)
                window.statusMessage = L("Moved \(journal.count) item\(L10n.s(journal.count)) to Trash")
                model.removeEntries(journal.map(\.from))
            } catch let partial as TrashBatchError {
                if !partial.journal.isEmpty {
                    window.recordUndo(partial.journal)
                    model.removeEntries(partial.journal.map(\.from))
                }
                window.errorMessage = partial.localizedDescription
            } catch {
                window.errorMessage = error.localizedDescription
            }
        }
    }
}

struct SpaceListRow: View {
    let entry: SpaceEntry
    let selected: Bool
    let onToggle: () -> Void
    let onTap: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 9) {
            Button(action: onToggle) {
                Image(systemName: selected ? "checkmark.square.fill" : "square")
                    .font(.system(size: 14))
                    .foregroundStyle(selected ? Color(hex: 0xFF4FB8) : Color.white.opacity(0.55))
                    .padding(5)
                    .contentShape(Rectangle())
                    .padding(-5)
            }
            .buttonStyle(.plain)
            .disabled(entry.skipped)
            .help(selected ? "Deselect" : "Select")
            .accessibilityLabel(entry.name)
            .accessibilityAddTraits(selected ? .isSelected : [])

            icon.frame(width: 24, height: 24)

            Text(entry.name)
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(entry.skipped ? 0.5 : 0.95))
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(entry.skipped ? L("Skipped") : spaceSizeText(entry.size))
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.65))
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(hovering ? 0.08 : (selected ? 0.05 : 0))))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(count: 2) {
            if !entry.isDirectory && !entry.skipped { NSWorkspace.shared.openInBackground(entry.url) } else { onTap() }
        }
        .onTapGesture(perform: onTap)
        .help(entry.skipped ? L("Skipped to avoid a macOS Photos permission prompt") : entry.url.path)
    }

    @ViewBuilder private var icon: some View {
        if entry.isDirectory {
            FolderGlyph(url: entry.url, size: 18, color: lensFolderTint)
        } else {
            AsyncFileIcon(url: entry.url)
        }
    }
}

struct SpaceLensReviewSheet: View {
    let entries: [SpaceEntry]
    let onCancel: () -> Void
    let onConfirm: ([SpaceEntry]) -> Void

    private var total: Int64 { entries.reduce(0) { $0 + $1.size } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Move \(entries.count) item\(L10n.s(entries.count)) to Trash?")
                .font(.system(size: 17, weight: .bold))
            Text(total > 0 ? "\(spaceSizeText(total)) will be freed once you empty the Trash. You can undo right after." : "You can undo afterwards.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(entries) { entry in
                        HStack(spacing: 8) {
                            AsyncFileIcon(url: entry.url)
                                .frame(width: 20, height: 20)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(entry.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
                                Text(entry.url.deletingLastPathComponent().shortPath)
                                    .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            Text(spaceSizeText(entry.size)).font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .frame(height: min(260, CGFloat(entries.count) * 38 + 8))
            HStack {
                Spacer()
                Button("Cancel", action: onCancel).keyboardShortcut(.cancelAction)
                // Not the default button: Return must not move files to the Trash.
                Button("Move to Trash") { onConfirm(entries) }
                    .tint(Color(hex: 0xD6288F))
            }
        }
        .padding(22)
        .frame(width: 440)
    }
}
