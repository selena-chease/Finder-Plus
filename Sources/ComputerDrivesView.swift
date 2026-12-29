import SwiftUI
import AppKit
import Darwin

enum ComputerInfo {
    static let displayName: String = Host.current().localizedName ?? "Mac"

    static let symbol: String = {
        var size: Int = 0
        guard sysctlbyname("hw.model", nil, &size, nil, 0) == 0, size > 0 else { return "desktopcomputer" }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname("hw.model", &buffer, &size, nil, 0) == 0 else { return "desktopcomputer" }
        let model = String(cString: buffer)
        return model.localizedCaseInsensitiveContains("Book") ? "laptopcomputer" : "desktopcomputer"
    }()

    static let networkGlobeIcon: NSImage? = NSImage(
        contentsOfFile: "/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/GenericNetworkIcon.icns"
    )
}

struct ComputerVolumeItem: Identifiable, Equatable {
    enum Category: Equatable {
        case startup
        case removable
        case remote
    }

    let url: URL
    let name: String
    let total: Int64
    let free: Int64
    let category: Category
    let canEject: Bool

    var id: String { url.path }

    nonisolated static func scan(volumes: [URL]) -> [ComputerVolumeItem] {
        let root = URL(fileURLWithPath: "/", isDirectory: true)
        let candidates = volumes.contains(where: { $0.path == "/" }) ? volumes : [root] + volumes
        var seen = Set<String>()
        var items: [ComputerVolumeItem] = []

        let keys: Set<URLResourceKey> = [
            .volumeNameKey,
            .volumeIsRootFileSystemKey,
            .volumeIsLocalKey,
            .volumeIsRemovableKey,
            .volumeIsEjectableKey,
            .volumeIsInternalKey,
        ]

        for url in candidates {
            let path = url.standardizedFileURL.path
            guard seen.insert(path).inserted else { continue }
            let rv = try? url.resourceValues(forKeys: keys)
            let disk = DiskSpace.measure(url)
            let isRoot = (rv?.volumeIsRootFileSystem ?? false) || path == "/"
            let isLocal = rv?.volumeIsLocal ?? true
            let category: Category = isRoot ? .startup : (isLocal ? .removable : .remote)
            let canEject = !isRoot && ((rv?.volumeIsEjectable ?? false) || (rv?.volumeIsRemovable ?? false) || !isLocal || !(rv?.volumeIsInternal ?? true))
            let name = disk?.name ?? rv?.volumeName ?? url.displayName
            items.append(ComputerVolumeItem(
                url: url,
                name: name,
                total: disk?.total ?? 0,
                free: disk?.free ?? 0,
                category: category,
                canEject: canEject
            ))
        }
        return items
    }
}

struct ComputerDrivesView: View {
    /// The pane showing the page; `nil` when it fills the window.
    var paneIndex: Int?
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var window: WindowState
    @State private var volumes: [ComputerVolumeItem] = []
    @State private var selectedID: String?
    @State private var contentWidth: CGFloat = 0
    @State private var typing = TypeSelect()
    @FocusState private var hasKeyboard: Bool

    private static let networkTileID = "__network__"
    private static let tileSpacing: CGFloat = 18
    private static let contentPadding: CGFloat = 24

    private var startupVolumes: [ComputerVolumeItem] { volumes.filter { $0.category == .startup } }
    private var removableVolumes: [ComputerVolumeItem] { volumes.filter { $0.category == .removable } }
    private var remoteVolumes: [ComputerVolumeItem] { volumes.filter { $0.category == .remote } }

    private var iconSize: CGFloat {
        min(max(store.iconPx * 0.72, 76), 132)
    }

    private var tileMinWidth: CGFloat {
        max(168, iconSize + 56)
    }

    /// The drives in the order shown.
    private var shownVolumes: [ComputerVolumeItem] { startupVolumes + removableVolumes + remoteVolumes }
    private var selectedVolume: ComputerVolumeItem? { volumes.first { $0.id == selectedID } }

    /// The tiles of each section on screen.
    private var tileIDs: [[String]] {
        [startupVolumes.map(\.id), removableVolumes.map(\.id),
         remoteVolumes.map(\.id) + (store.showNetwork ? [Self.networkTileID] : [])].filter { !$0.isEmpty }
    }

    private var isActive: Bool { paneIndex == nil || paneIndex == window.focusedPaneIndex }

    private struct ShownSelection: Equatable {
        let isActive: Bool
        let url: URL?
        let urls: [URL]
    }

    var body: some View {
        page
            .focusable()
            .focused($hasKeyboard)
            .focusEffectDisabled()
            .onAppear(perform: takeKeyboard)
            // Another tab at this page keeps the view but not the selection.
            .onChange(of: window.activeTabID) { _, _ in
                selectedID = nil
                takeKeyboard()
            }
            .onChange(of: isActive) { _, _ in if NSApp.currentEvent?.type == .keyDown { takeKeyboard() } }
            .onChange(of: window.peekState == nil) { _, closed in if closed, isActive { takeKeyboardBack() } }
            .onKeyPress(keys: [.tab]) { press in
                guard paneIndex != nil, press.modifiers.isDisjoint(with: [.control, .command]) else { return .ignored }
                window.cyclePaneFocus()
                return .handled
            }
            .onKeyPress(phases: [.down, .repeat], action: navigate)
            .onKeyPress(.space) {
                guard isActive, window.peekState == nil else { return .ignored }
                // A space can be part of a name being typed.
                if typing.isActive(), shownVolumes.contains(where: { TypeSelect.startsWith($0.name, typing.preview(" ")) }) {
                    typeSelect(" ")
                    return .handled
                }
                guard let item = selectedVolume else { return .ignored }
                window.quickPreview(url: item.url, among: shownVolumes.map(\.url))
                return .handled
            }
            .onKeyPress(.escape) {
                guard isActive, window.peekState == nil, selectedID != nil else { return .ignored }
                selectedID = nil
                return .handled
            }
            .onChange(of: ShownSelection(isActive: isActive, url: selectedVolume?.url, urls: shownVolumes.map(\.url)), initial: true) { _, shown in
                guard shown.isActive else { return }
                window.driveSelection = shown.url.map { PeekState(urls: shown.urls, index: shown.urls.firstIndex(of: $0) ?? 0) }
            }
            .onDisappear { if isActive { window.driveSelection = nil } }
            .overlay(alignment: .top) {
                if paneIndex != nil && isActive { Rectangle().fill(Theme.accent).frame(height: 2) }
            }
    }

    /// Never takes the keyboard from a text field.
    private func takeKeyboard() {
        guard isActive, window.peekState == nil, !(NSApp.keyWindow?.firstResponder is NSText) else { return }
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

    private func select(_ id: String) {
        selectedID = id
        hasKeyboard = true
    }

    private func typeSelect(_ characters: String) {
        let typed = typing.add(characters)
        if let index = TypeSelect.match(typed, in: shownVolumes.map(\.name)) { selectedID = shownVolumes[index].id }
    }

    /// Arrows, Home, End, `⌘↓` and typing a name.
    private func navigate(_ press: KeyPress) -> KeyPress.Result {
        guard isActive, window.peekState == nil else { return .ignored }
        let modifiers = press.modifiers.intersection([.command, .option, .control])
        if press.key == .downArrow, modifiers == .command {
            if let item = selectedVolume { window.openFolder(item.url) }
            else if selectedID == Self.networkTileID { window.showConnectServer = true }
            else { return .ignored }
            return .handled
        }
        guard modifiers.isEmpty else { return .ignored }
        guard let move = KeyMove(press.key) else {
            // Space, Return, Tab and function keys have their own meaning.
            let typable = CharacterSet.alphanumerics.union(.punctuationCharacters).union(.symbols)
            guard !press.characters.isEmpty, press.characters.unicodeScalars.allSatisfy(typable.contains) else { return .ignored }
            typeSelect(press.characters)
            return .handled
        }
        let ids = tileIDs
        guard let last = ids.last?.last else { return .ignored }
        for (section, tiles) in ids.enumerated() {
            guard let index = tiles.firstIndex(where: { $0 == selectedID }) else { continue }
            let columns = GridNavigation.columns(width: contentWidth - 2 * Self.contentPadding, minimum: tileMinWidth, spacing: Self.tileSpacing)
            let target = GridNavigation.target(from: GridPosition(section: section, index: index), move,
                                               counts: ids.map(\.count), columns: columns)
            selectedID = ids[target.section][target.index]
            return .handled
        }
        selectedID = move.isBackward && move != .first || move == .last ? last : ids[0][0]
        return .handled
    }

    private var page: some View {
        VStack(spacing: 0) {
            if paneIndex == nil, store.tabBarPosition != "side" {
                BrowserTabBar()
                Divider().overlay(Theme.stroke)
            }

            ScrollViewReader { scroller in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if !startupVolumes.isEmpty {
                            volumeSection(title: L10n.ui("Startup Disk"), showTopDivider: false) {
                                volumeGrid(startupVolumes)
                            }
                        }

                        if !removableVolumes.isEmpty {
                            volumeSection(title: L10n.ui("Removable Volumes"), showTopDivider: !startupVolumes.isEmpty) {
                                volumeGrid(removableVolumes)
                            }
                        }

                        if !remoteVolumes.isEmpty || store.showNetwork {
                            volumeSection(title: L10n.ui("Remote Volumes"), showTopDivider: !startupVolumes.isEmpty || !removableVolumes.isEmpty) {
                                LazyVGrid(columns: gridColumns, alignment: .leading, spacing: Self.tileSpacing) {
                                    ForEach(remoteVolumes) { item in
                                        volumeTile(item)
                                    }
                                    if store.showNetwork {
                                        networkTile.id(Self.networkTileID)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.bottom, 24)
                }
                .contentShape(Rectangle())
                .onTapGesture { selectedID = nil; hasKeyboard = true }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { contentWidth = $0 }
                .onChange(of: selectedID) { _, id in if let id { scroller.scrollTo(id) } }
            }

            if paneIndex == nil {
                Divider().overlay(Theme.stroke)
                ComputerStatusBar(count: volumes.count + (store.showNetwork ? 1 : 0))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.windowBG)
        .task(id: store.volumeScans) {
            await reloadVolumes()
        }
    }

    private func reloadVolumes() async {
        let current = store.volumes
        let scanned = await Task.detached(priority: .userInitiated) {
            ComputerVolumeItem.scan(volumes: current)
        }.value
        if !Task.isCancelled {
            volumes = scanned
        }
    }

    private func volumeSection<Content: View>(title: String, showTopDivider: Bool, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if showTopDivider {
                Divider().overlay(Theme.stroke)
            }
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.secondary)
                .padding(.horizontal, 22)
                .padding(.vertical, 10)
            Divider().overlay(Theme.hairline)
            content()
                .padding(.horizontal, Self.contentPadding)
                .padding(.vertical, 20)
        }
    }

    private var gridColumns: [GridItem] { [GridItem(.adaptive(minimum: tileMinWidth), spacing: Self.tileSpacing)] }

    private func volumeGrid(_ items: [ComputerVolumeItem]) -> some View {
        LazyVGrid(columns: gridColumns, alignment: .leading, spacing: Self.tileSpacing) {
            ForEach(items) { item in
                volumeTile(item)
            }
        }
    }

    private func volumeTile(_ item: ComputerVolumeItem) -> some View {
        let isSelected = selectedID == item.id
        return VStack(spacing: 8) {
            AsyncFileIcon(url: item.url, size: iconSize)
                .aspectRatio(contentMode: .fit)
                .frame(width: iconSize, height: iconSize)
                .padding(6)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(isSelected && !store.showItemCards ? Theme.strongFill : Color.clear)
                )

            VStack(spacing: 3) {
                Text(item.name)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(isSelected && !store.showItemCards ? Color.white : Theme.text)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(
                        RoundedRectangle(cornerRadius: 5)
                            .fill(isSelected && !store.showItemCards ? Theme.accent : Color.clear)
                    )

                if item.total > 0 {
                    Text(L("\(Formatters.amount(item.total)), \(Formatters.amount(item.free)) free"))
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.blue)
                        .lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .padding(.horizontal, 8)
        .fileOSCard(selected: isSelected, chrome: store.showItemCards)
        .contentShape(Rectangle())
        .onClick(
            select: { select(item.id) },
            open: { window.openFolder(item.url) }
        )
        .contextMenu {
            Button(store.t("sidebar.open")) { window.openFolder(item.url) }
            Button("Open in New Tab") { window.openInNewTab(item.url) }
            Divider()
            Button("Quick Look") { window.quickLook(item.url, among: shownVolumes.map(\.url)) }
            Button("Get Info") { window.sheet = .info([item.url]) }
            if store.showFavorites {
                Button(store.isBookmarked(item.url) ? store.t("sidebar.removeFromBookmarks") : store.t("sidebar.addToBookmarks")) {
                    store.toggleBookmark(item.url)
                }
            }
            Divider()
            Button("Open in Terminal") { window.openInTerminal(directory: item.url) }
            Button("Open in Editor") { window.openInEditor(directory: item.url) }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
            if item.canEject {
                Divider()
                Button("Eject") { eject(item) }
            }
        }
    }

    private var networkTile: some View {
        let isSelected = selectedID == Self.networkTileID
        return VStack(spacing: 8) {
            Group {
                if let globe = ComputerInfo.networkGlobeIcon, let copy = globe.copy() as? NSImage {
                    let _ = (copy.size = NSSize(width: iconSize, height: iconSize))
                    Image(nsImage: copy)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                } else {
                    Image(systemName: "network")
                        .font(.system(size: iconSize * 0.68, weight: .regular))
                        .foregroundStyle(Theme.teal)
                }
            }
            .frame(width: iconSize, height: iconSize)
            .padding(6)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(isSelected && !store.showItemCards ? Theme.strongFill : Color.clear)
            )

            VStack(spacing: 3) {
                Text(store.t("sidebar.network"))
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(isSelected && !store.showItemCards ? Color.white : Theme.text)
                    .lineLimit(1)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(
                        RoundedRectangle(cornerRadius: 5)
                            .fill(isSelected && !store.showItemCards ? Theme.accent : Color.clear)
                    )
                Text(" ")
                    .font(.system(size: 11))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .padding(.horizontal, 8)
        .fileOSCard(selected: isSelected, chrome: store.showItemCards)
        .contentShape(Rectangle())
        .onClick(
            select: { select(Self.networkTileID) },
            open: { window.showConnectServer = true }
        )
        .contextMenu {
            Button("Connect to Server…") { window.showConnectServer = true }
        }
    }

    private func eject(_ item: ComputerVolumeItem) {
        let url = item.url
        let name = item.name
        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    try NSWorkspace.shared.unmountAndEjectDevice(at: url)
                }.value
                store.refreshSystemLocations()
                window.statusMessage = L("Ejected “\(name)”")
            } catch {
                window.errorMessage = error.localizedDescription
            }
        }
    }
}

struct ComputerStatusBar: View {
    var count: Int?
    @EnvironmentObject var store: AppStore

    var body: some View {
        HStack {
            Text(store.sidebarLabel("drives", "computer", default: ComputerInfo.displayName))
            Spacer()
            if let count { Text("\(count) items") }
        }
        .font(.system(size: 11))
        .foregroundStyle(Theme.secondary)
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(Theme.sidebarBG.opacity(0.55))
    }
}
