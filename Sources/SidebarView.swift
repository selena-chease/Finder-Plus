import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct SidebarView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var window: WindowState
    @ObservedObject private var iphone = IPhoneManager.shared
    @ObservedObject private var bonjour = BonjourBrowser.shared
    @ObservedObject private var tagCatalog = FinderTagCatalog.shared
    @State private var connectTarget: NetworkServer?
    @State private var creatingCollection = false
    @State private var renamingCollection: FileCollection?
    @State private var removingCollection: FileCollection?
    @State private var showAddTag = false
    @State private var reorderDrag = SidebarDragState()

    @State private var diskTotal: Int64 = 0
    @State private var diskFree: Int64 = 0
    // Resolved once: the default of a @State is re-evaluated on every init.
    private static let localHostName = Host.current().localizedName ?? "Mac"
    @State private var hostName = SidebarView.localHostName

    var body: some View {
        VStack(spacing: 0) {
            // Navigation is identity-driven, not AppKit List row-position selection.
            // Reordering a row cannot cause a different location to open.
            List {
                Section {
                    nav(.home) { SidebarLabel(store.t("sidebar.home"), symbol: "house") }
                }

                Section {
                    ForEach(locationIDs, id: \.self) { id in
                        locationRow(id).modifier(reorderRow(group: "locations", id: id, order: locationIDs))
                    }
                } header: {
                    sectionHeader(store.t("sidebar.locations"), help: store.t("sidebar.addLocation"), action: chooseLocations)
                        .modifier(leadingDrop(group: "locations", order: locationIDs))
                }

                Section {
                    if store.workspaces.isEmpty {
                        Text(store.t("sidebar.noWorkspaces")).font(.system(size: 11)).foregroundStyle(Theme.tertiary)
                    }
                    ForEach(workspaceIDs, id: \.self) { id in
                        if let ws = store.workspaces.first(where: { $0.id.uuidString == id }) {
                            nav(.workspace(ws.id)) { SidebarLabel(ws.name, symbol: "folder.fill", color: WorkspaceCover.color(ws.cover)) }
                                .dropDestination(for: URL.self) { urls, _ in
                                    urls.map { store.addWorkspaceURL($0, to: ws.id) }.contains(true)
                                }
                                .contextMenu {
                                    Button(store.t("sidebar.open")) { window.selection = .workspace(ws.id) }
                                    Button(store.t("sidebar.deleteWorkspace"), role: .destructive) {
                                        store.workspaces.removeAll { $0.id == ws.id }
                                        if window.selection == .workspace(ws.id) { window.selection = .home }
                                    }
                                }
                                .modifier(reorderRow(group: "workspaces", id: id, order: workspaceIDs))
                        }
                    }
                } header: {
                    sectionHeader(store.t("sidebar.workspaces"), help: store.t("sidebar.newWorkspace")) { window.showNewWorkspace = true }
                        .modifier(leadingDrop(group: "workspaces", order: workspaceIDs))
                }

                Section {
                    ForEach(collectionIDs, id: \.self) { id in
                        if let item = store.collections.first(where: { $0.id.uuidString == id }) {
                            nav(.vault(item.id)) {
                                SidebarLabel(item.name, symbol: item.encrypted ? "lock.fill" : "square.stack.3d.up", color: Theme.accent)
                            }
                            .help(item.encrypted ? "Encrypted" : "Unencrypted")
                            .contextMenu {
                                Button("Rename…") { renamingCollection = item }
                                Button("Delete Collection…", role: .destructive) { removingCollection = item }
                            }
                            .modifier(reorderRow(group: "collections", id: id, order: collectionIDs))
                        }
                    }
                } header: {
                    sectionHeader("Collections", help: "New Collection") { creatingCollection = true }
                        .modifier(leadingDrop(group: "collections", order: collectionIDs))
                }

                Section {
                    ForEach(favoriteIDs, id: \.self) { id in
                        favoriteRow(id).modifier(reorderRow(group: "favorites", id: id, order: favoriteIDs))
                    }
                } header: {
                    sectionHeader(store.t("sidebar.favorites"), help: store.t("sidebar.addBookmark"), action: chooseBookmarks)
                        .modifier(leadingDrop(group: "favorites", order: favoriteIDs))
                }

                Section {
                    ForEach(tagIDs, id: \.self) { id in
                        if let tag = tagCatalog.tags.first(where: { $0.name == id }) {
                            nav(.tag(tag.name)) {
                                HStack(spacing: 8) {
                                    Group {
                                        if let color = FinderTag.color(index: tag.colorIndex) { Circle().fill(color) }
                                        else { Circle().strokeBorder(Theme.tertiary, lineWidth: 1) }
                                    }.frame(width: 12, height: 12).frame(width: 18, height: 18)
                                    Text(tag.name).font(.system(size: 12)).lineLimit(1)
                                }
                            }
                            .modifier(reorderRow(group: "tags", id: id, order: tagIDs))
                        }
                    }
                } header: {
                    sectionHeader(store.t("sidebar.tags"), help: store.t("sidebar.addTag")) { showAddTag = true }
                        .modifier(leadingDrop(group: "tags", order: tagIDs))
                }

                Section {
                    ForEach(networkIDs, id: \.self) { id in
                        networkRow(id).modifier(reorderRow(group: "network", id: id, order: networkIDs))
                    }
                } header: {
                    sectionHeader(store.t("sidebar.network"), help: store.t("sidebar.addNetworkServer")) {
                        connectTarget = NetworkServer(name: "", address: "smb://")
                    }
                    .modifier(leadingDrop(group: "network", order: networkIDs))
                }

                Section {
                    ForEach(toolIDs, id: \.self) { id in
                        toolRow(id).modifier(reorderRow(group: "tools", id: id, order: toolIDs))
                    }
                } header: {
                    Text(store.t("sidebar.tools"))
                        .modifier(leadingDrop(group: "tools", order: toolIDs))
                }

                if store.tabBarPosition == "side" && !window.tabs.isEmpty {
                    Section {
                        ForEach(window.orderedTabs) { tab in
                            SidebarTabRow(tab: tab)
                                .modifier(reorderRow(group: tabGroup(tab), id: tab.id.uuidString, order: tabIDs(pinned: tab.pinned)))
                        }
                    } header: {
                        if let first = window.orderedTabs.first {
                            Text("Tabs")
                                .modifier(leadingDrop(group: tabGroup(first), order: tabIDs(pinned: first.pinned)))
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .tint(Theme.accent)

            Divider().overlay(Theme.hairline)

            Button {
                window.selection = .aboutMac
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: "laptopcomputer")
                        .font(.system(size: 20))
                        .foregroundStyle(Theme.secondary)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(hostName)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.text)
                            .lineLimit(1)
                        if diskTotal > 0 {
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Theme.strongFill)
                                    Capsule()
                                        .fill(Theme.accent)
                                        .frame(width: geo.size.width * CGFloat(max(0.02, 1 - Double(diskFree) / Double(diskTotal))))
                                }
                            }
                            .frame(height: 3)
                            Text("\(ByteCountFormatter.string(fromByteCount: diskFree, countStyle: .file)) \(store.t("sidebar.free"))")
                                .font(.system(size: 9.5))
                                .foregroundStyle(Theme.tertiary)
                        }
                    }
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Open About This Mac")
            .background(Theme.sidebarBG)
        }
        .background(Theme.sidebarBG)
        .onChange(of: window.showConnectServer) { _, show in
            if show {
                window.showConnectServer = false
                connectTarget = NetworkServer(name: "", address: "smb://")
            }
        }
        .sheet(isPresented: $creatingCollection) { CollectionForm() }
        .sheet(item: $renamingCollection) { item in CollectionForm(existing: item) }
        .alert("Move collection to Trash?", isPresented: Binding(get: { removingCollection != nil }, set: { if !$0 { removingCollection = nil } }), presenting: removingCollection) { item in
            Button("Move to Trash", role: .destructive) {
                do {
                    if FileManager.default.fileExists(atPath: item.url.path) {
                        try FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
                    }
                    if window.selection == .vault(item.id) { window.selection = .home }
                    store.collections.removeAll { $0.id == item.id }
                    store.flushState()
                } catch { window.errorMessage = error.localizedDescription }
            }
            Button("Cancel", role: .cancel) {}
        } message: { item in Text("“\(item.name)” and its stored items will be removed. Original files are unchanged.") }
        .sheet(isPresented: $showAddTag) {
            AddFinderTagSheet(initialURLs: window.isBrowsingFolder ? Array(window.focusedBrowser.selection) : [])
                .environmentObject(store).environmentObject(window)
        }
        .sheet(item: $connectTarget) { server in
            ConnectServerSheet(server: server)
                .environmentObject(store)
                .environmentObject(window)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            tagCatalog.refreshPreferences()
        }
        .task {
            tagCatalog.start()
            await tagCatalog.registerURLs(store.tagSeedPaths.map { URL(fileURLWithPath: $0) })
            let root = URL(fileURLWithPath: "/")
            if let rv = try? root.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]) {
                diskTotal = Int64(rv.volumeTotalCapacity ?? 0)
                diskFree = rv.volumeAvailableCapacityForImportantUsage ?? 0
            }
        }
    }

    private var locationIDs: [String] {
        var ids = ["home-directory", "iphone", "applications", "trash"]
        if store.iCloudDrive != nil { ids.insert("icloud", at: 0) }
        let volumeIndex = store.iCloudDrive == nil ? 1 : 2
        ids.insert(contentsOf: store.volumes.map { "drive:" + $0.path }, at: volumeIndex)
        ids.append(contentsOf: store.customLocationPaths.map { "custom:" + $0 })
        return store.sidebarOrder("locations", ids: ids)
    }
    private var collectionIDs: [String] { store.sidebarOrder("collections", ids: store.collections.map { $0.id.uuidString }) }
    private var workspaceIDs: [String] { store.sidebarOrder("workspaces", ids: store.workspaces.map { $0.id.uuidString }) }
    private var favoriteIDs: [String] { store.sidebarOrder("favorites", ids: store.favoriteFolders.map { "favorite:" + $0.path } + ["bookmarks"]) }
    private var tagIDs: [String] { store.sidebarOrder("tags", ids: tagCatalog.tags.map(\.name)) }
    private var networkIDs: [String] {
        store.sidebarOrder("network", ids: store.networkServers.map { "saved:" + $0.id.uuidString } + unlistedDiscoveredServers.map { "discovered:" + $0.id })
    }
    private var toolIDs: [String] { store.sidebarOrder("tools", ids: ["clean", "spacelens", "sync", "packages", "agents", "about"]) }

    private func tabGroup(_ tab: TabModel) -> String { tab.pinned ? "tabs-pinned" : "tabs-unpinned" }

    private func tabIDs(pinned: Bool) -> [String] {
        window.orderedTabs.filter { $0.pinned == pinned }.map { $0.id.uuidString }
    }

    private func applyInsertion(group: String, order: [String], source: String, insertion: SidebarInsertion) {
        if group == "tabs-pinned" || group == "tabs-unpinned" {
            guard let from = UUID(uuidString: source), let to = UUID(uuidString: insertion.row) else { return }
            window.moveTab(dragged: from, target: to, edge: insertion.edge)
        } else {
            store.reorderSidebar(group, ids: order, source: source, target: insertion)
        }
    }

    private func reorderRow(group: String, id: String, order: [String]) -> SidebarReorderRow {
        SidebarReorderRow(group: group, id: id, order: order, drag: $reorderDrag) { source, insertion in
            applyInsertion(group: group, order: order, source: source, insertion: insertion)
        }
    }

    private func leadingDrop(group: String, order: [String]) -> SidebarLeadingDrop {
        SidebarLeadingDrop(group: group, order: order, drag: $reorderDrag) { source, insertion in
            applyInsertion(group: group, order: order, source: source, insertion: insertion)
        }
    }

    private func nav<Content: View>(_ item: SidebarItem, @ViewBuilder label: () -> Content) -> some View {
        SidebarNavigationButton(item: item, action: { handleSelection(item) }, label: label())
    }

    @ViewBuilder private func locationRow(_ id: String) -> some View {
        switch id {
        case "icloud":
            if let url = store.iCloudDrive { nav(.folder(url.path)) { SidebarLabel(store.t("sidebar.iCloudDrive"), symbol: "cloud") } }
        case "home-directory":
            let home = FileManager.default.homeDirectoryForCurrentUser
            nav(.folder(home.path)) { SidebarLabel(home.lastPathComponent, symbol: "person.crop.circle") }
        case "iphone":
            nav(.iphone) {
                HStack(spacing: 8) {
                    SidebarLabel(iphone.deviceName ?? store.t("sidebar.yourIPhone"), symbol: "iphone", color: iphone.deviceName != nil ? Theme.accent : Theme.secondary)
                    Spacer(minLength: 0)
                    if iphone.deviceName != nil { Circle().fill(Theme.green).frame(width: 6, height: 6) }
                }
            }
        case "applications": nav(.folder("/Applications")) { SidebarLabel(store.t("sidebar.applications"), symbol: "square.grid.2x2") }
        case "trash": nav(.trash) { SidebarLabel(store.t("sidebar.trash"), symbol: "trash") }
        default:
            if id.hasPrefix("drive:") {
                let path = String(id.dropFirst(6))
                let url = URL(fileURLWithPath: path)
                nav(.folder(path)) { SidebarLabel(url.displayName, symbol: path == "/" ? "internaldrive" : "externaldrive") }
            } else if id.hasPrefix("custom:") {
                let path = String(id.dropFirst(7))
                let url = URL(fileURLWithPath: path)
                nav(.location(path)) { SidebarLabel(url.displayName, symbol: "folder") }
                    .contextMenu {
                        FileShareMenuItem(urls: [url], title: store.t("browser.share"))
                        Button(store.t("sidebar.removeLocation")) {
                            store.customLocationPaths.removeAll { $0 == path }
                            if window.selection == .location(path) { window.selection = .folder(path) }
                        }
                    }
            }
        }
    }

    @ViewBuilder private func favoriteRow(_ id: String) -> some View {
        if id == "bookmarks" {
            HStack(spacing: 2) {
                nav(.bookmarks) {
                    HStack {
                        SidebarLabel(store.t("sidebar.bookmarks"), symbol: "bookmark")
                        Spacer(minLength: 0)
                        Text("\(store.folderBookmarks.count)").font(.system(size: 10.5)).foregroundStyle(Theme.tertiary)
                    }
                }
                addButton(help: store.t("sidebar.addBookmark"), action: chooseBookmarks)
            }
            .dropDestination(for: URL.self) { urls, _ in
                let files = urls.filter(\.isFileURL)
                for url in files { store.bookmarkFolder(url) }
                return !files.isEmpty
            }
        } else {
            let path = String(id.dropFirst(9))
            let url = URL(fileURLWithPath: path)
            nav(.folder(path)) { SidebarLabel(url.displayName, symbol: symbol(for: url)) }
                .dropDestination(for: URL.self) { urls, _ in
                    window.drop(urls, onto: url, copy: NSEvent.modifierFlags.contains(.option)); return true
                }
                .contextMenu {
                    FileShareMenuItem(urls: [url], title: store.t("browser.share"))
                    Button(store.isBookmarked(url) ? store.t("sidebar.removeFromBookmarks") : store.t("sidebar.addToBookmarks")) { store.toggleBookmark(url) }
                    Button(store.isPinned(url) ? store.t("sidebar.unpinFromHome") : store.t("sidebar.pinToHome")) { store.togglePin(url) }
                }
        }
    }

    @ViewBuilder private func networkRow(_ id: String) -> some View {
        if let server = store.networkServers.first(where: { "saved:" + $0.id.uuidString == id }) {
            NetworkServerRow(server: server, onConnect: { connectTarget = server })
        } else if let found = unlistedDiscoveredServers.first(where: { "discovered:" + $0.id == id }) {
            Button { connectTarget = NetworkServer(name: found.name, address: found.address) } label: {
                SidebarLabel(found.name, symbol: "externaldrive.connected.to.line.below")
            }.buttonStyle(.plain)
        }
    }

    @ViewBuilder private func toolRow(_ id: String) -> some View {
        switch id {
        case "clean":
            nav(.smartClean) {
                HStack {
                    SidebarLabel(store.t("sidebar.freeUpSpace"), symbol: "sparkles")
                    Spacer(minLength: 0)
                    if let hint = store.freeableHint, hint > 0 {
                        ViewThatFits(in: .horizontal) {
                            Text(ByteCountFormatter.string(fromByteCount: hint, countStyle: .file))
                                .font(.system(size: 10, weight: .medium)).foregroundStyle(Theme.green)
                                .fixedSize()
                            Color.clear.frame(width: 0, height: 0)
                        }.layoutPriority(-1)
                    }
                }
            }
        case "packages":
            nav(.packages) {
                HStack {
                    SidebarLabel(store.t("sidebar.installed"), symbol: "shippingbox")
                    Spacer(minLength: 0)
                    if let count = store.packageCountHint { Text("\(count)").font(.system(size: 10.5)).foregroundStyle(Theme.tertiary) }
                }
            }
        case "spacelens": nav(.spaceLens) { SidebarLabel(store.t("sidebar.spaceLens"), symbol: "circle.hexagongrid") }
        case "sync": nav(.sync) { SidebarLabel(store.t("sidebar.sync"), symbol: "arrow.triangle.2.circlepath") }
        case "agents": nav(.aiAgents) { SidebarLabel(store.t("sidebar.aiAgents"), symbol: "cpu") }
        default: nav(.aboutMac) { SidebarLabel(store.t("sidebar.aboutMac"), symbol: "desktopcomputer") }
        }
    }

    private var unlistedDiscoveredServers: [DiscoveredServer] {
        bonjour.servers.filter { found in
            !store.networkServers.contains { saved in
                saved.name.caseInsensitiveCompare(found.name) == .orderedSame
                    || saved.address.localizedCaseInsensitiveContains(found.host)
            }
        }
    }

    private func handleSelection(_ item: SidebarItem) {
        if item == window.selection && !window.showSearch { return }
        window.closeSearch()
        switch item {
        case .folder(let path), .location(let path):
            let url = URL(fileURLWithPath: path)
            if window.focusedBrowser.directory.standardizedFileURL != url.standardizedFileURL || !window.isBrowsingFolder {
                window.openFolder(url)
            }
            window.selection = item
        case .trash:
            window.openFolder(store.trashURL)
            window.selection = .trash
        case .network(let id):
            guard let server = store.networkServers.first(where: { $0.id == id }) else { return }
            if let mount = server.mountPath, FileManager.default.fileExists(atPath: mount) {
                window.openFolder(URL(fileURLWithPath: mount))
                window.selection = .network(id)
            } else { connectTarget = server }
        default:
            window.selection = item
        }
    }

    private func addButton(help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "plus").font(.system(size: 11, weight: .semibold))
                .frame(width: 24, height: 22).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.secondary)
        .help(help).accessibilityLabel(help)
    }

    private func sectionHeader(_ title: String, help: String, action: @escaping () -> Void) -> some View {
        HStack {
            Text(title).lineLimit(1).minimumScaleFactor(0.85).help(title)
            Spacer(minLength: 3)
            addButton(help: help, action: action)
        }
    }

    private func chooseLocations() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Add Location"
        if panel.runModal() == .OK {
            for url in panel.urls { store.addLocation(url) }
        }
    }

    private func chooseBookmarks() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.prompt = "Add Bookmark"
        if panel.runModal() == .OK {
            for url in panel.urls { store.bookmarkFolder(url) }
            window.selection = .bookmarks
        }
    }

    private func symbol(for url: URL) -> String {
        switch url.lastPathComponent {
        case "Desktop": return "menubar.dock.rectangle"
        case "Documents": return "doc"
        case "Downloads": return "arrow.down.circle"
        case "Pictures": return "photo"
        case "Movies": return "film"
        case "Music": return "music.note"
        default: return "folder"
        }
    }
}

// Consistent fixed-width icon column for all standard sidebar rows.
// The route is the single source of truth for highlighting. These buttons
// intentionally never use List(selection:) or row-index selection callbacks.
private struct SidebarNavigationButton<Label: View>: View {
    let item: SidebarItem
    let action: () -> Void
    let label: Label
    @EnvironmentObject var window: WindowState
    private var selected: Bool { window.selection == item }

    var body: some View {
        Button(action: action) {
            label
                .frame(maxWidth: .infinity, minHeight: 23, alignment: .leading)
                .padding(.horizontal, 4)
                .background(RoundedRectangle(cornerRadius: 5).fill(selected ? Theme.accentSoft : Color.clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct SidebarLabel: View {
    let title: String
    let symbol: String
    var color: Color = Theme.secondary

    init(_ title: String, symbol: String, color: Color = Theme.secondary) {
        self.title = title
        self.symbol = symbol
        self.color = color
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(color)
                .frame(width: 18, height: 18)
            Text(title)
                .font(.system(size: 12))
                .lineLimit(1).minimumScaleFactor(0.88).help(title)
        }
    }
}

struct SidebarTabRow: View {
    @ObservedObject var tab: TabModel
    @ObservedObject var browser: BrowserModel
    @EnvironmentObject var window: WindowState

    init(tab: TabModel) { self.tab = tab; self.browser = tab.browser }

    private var isActive: Bool { window.activeTabID == tab.id }
    private var tint: Color { TabColor.color(tab.colorName) ?? Theme.accent }

    var body: some View {
        HStack(spacing: 6) {
            Button { window.activateTab(tab.id) } label: {
                HStack(spacing: 6) {
                    Circle()
                .fill(tint)
                .frame(width: 7, height: 7)
                .frame(width: 18, height: 18)
            Text(tab.title)
                .font(.system(size: 12, weight: isActive ? .semibold : .regular))
                .foregroundStyle(isActive ? Theme.text : Theme.secondary)
                .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if tab.pinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 8))
                    .foregroundStyle(Theme.tertiary)
            } else {
                Button {
                    window.closeTab(tab.id)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(Theme.tertiary)
                        .frame(width: 24, height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help("Close Tab")
            }
        }
        .background(RoundedRectangle(cornerRadius: 5).fill(isActive ? Theme.accentSoft : Color.clear))
        .contentShape(Rectangle())
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}

struct NetworkServerRow: View {
    let server: NetworkServer
    let onConnect: () -> Void
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var window: WindowState
    @State private var shares: [URL] = []

    private var mounted: Bool {
        if let mount = server.mountPath {
            return FileManager.default.fileExists(atPath: mount)
        }
        return false
    }

    var body: some View {
        if mounted, let mount = server.mountPath {
            DisclosureGroup {
                ForEach(shares, id: \.path) { share in
                    SidebarNavigationButton(item: .folder(share.path), action: { window.openFolder(share) },
                                            label: SidebarLabel(share.displayName, symbol: "folder"))
                }
            } label: {
                HStack(spacing: 6) {
                    SidebarNavigationButton(item: .network(server.id), action: {
                        window.openFolder(URL(fileURLWithPath: mount)); window.selection = .network(server.id)
                    }, label: SidebarLabel(server.name, symbol: "externaldrive.connected.to.line.below", color: Theme.accent))
                    Spacer(minLength: 0)
                    Button {
                        disconnect(mount: mount)
                    } label: {
                        Image(systemName: "eject.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(Theme.tertiary)
                    }
                    .buttonStyle(.plain)
                    .help("Disconnect")
                }
            }
            .task(id: mount) {
                let url = URL(fileURLWithPath: mount)
                shares = await Task.detached(priority: .utility) {
                    ((try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey])) ?? [])
                        .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }
                }.value
            }
        } else {
            SidebarNavigationButton(item: .network(server.id), action: onConnect, label: SidebarLabel(server.name, symbol: "network"))
            .contextMenu {
                Button(store.t("sidebar.connect")) { onConnect() }
                Button(store.t("sidebar.remove"), role: .destructive) {
                    store.networkServers.removeAll { $0.id == server.id }
                }
            }
        }
    }

    private func disconnect(mount: String) {
        let url = URL(fileURLWithPath: mount)
        Task {
            do {
                try await FileManager.default.unmountVolume(at: url, options: [])
            } catch {
                // Still mounted (files in use): keep the link to the mount.
                window.errorMessage = error.localizedDescription
                return
            }
            if let idx = store.networkServers.firstIndex(where: { $0.id == server.id }) {
                store.networkServers[idx].mountPath = nil
            }
        }
    }
}

enum WorkspaceCover {
    static let names = ["Purple", "Blue", "Green", "Orange", "Red", "Pink"]

    static func color(_ name: String) -> Color {
        switch name {
        case "Blue": return Theme.blue
        case "Green": return Theme.green
        case "Orange": return Theme.orange
        case "Red": return Theme.red
        case "Pink": return Theme.pink
        default: return Theme.accent
        }
    }
}

// A private drag type prevents sidebar ordering from being interpreted as a
// filesystem drop. In-process state lets us validate a source during hover,
// without asynchronously decoding an item provider after the user drops.
private struct SidebarRowDrag: Codable, Equatable {
    let group: String
    let id: String
    static let type = UTType(exportedAs: "com.finderplus.sidebar-row")
}

private struct SidebarDropOwner: Equatable {
    let group: String
    let row: String
    let isHeader: Bool
}

private struct SidebarDropHover: Equatable {
    let owner: SidebarDropOwner
    let insertion: SidebarInsertion
}

private struct SidebarDragState {
    var source: SidebarRowDrag?
    var hover: SidebarDropHover?
}

private struct SidebarInsertionDropDelegate: DropDelegate {
    let owner: SidebarDropOwner
    let order: [String]
    let rowHeight: CGFloat
    @Binding var drag: SidebarDragState
    let onMove: (String, SidebarInsertion) -> Void

    func validateDrop(info: DropInfo) -> Bool {
        guard info.hasItemsConforming(to: [SidebarRowDrag.type]),
              let source = drag.source, source.group == owner.group,
              order.contains(source.id), order.contains(owner.row) else { return false }
        return true
    }

    private func insertion(for info: DropInfo) -> SidebarInsertion? {
        guard validateDrop(info: info) else { return nil }
        let edge: SidebarInsertionEdge = owner.isHeader ? .before : .at(y: info.location.y, height: rowHeight)
        return SidebarOrdering.boundary(in: order, row: owner.row, edge: edge)
    }

    private func update(info: DropInfo) -> Bool {
        guard let insertion = insertion(for: info) else {
            if drag.hover?.owner == owner { drag.hover = nil }
            return false
        }
        let hover = SidebarDropHover(owner: owner, insertion: insertion)
        if drag.hover != hover { drag.hover = hover }
        return true
    }

    func dropEntered(info: DropInfo) { _ = update(info: info) }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: update(info: info) ? .move : .forbidden)
    }

    func dropExited(info: DropInfo) {
        // The next row may already have claimed the same gap. Don't erase
        // its indicator when the previous row receives its exit callback.
        if drag.hover?.owner == owner { drag.hover = nil }
    }

    func performDrop(info: DropInfo) -> Bool {
        guard let source = drag.source, let insertion = insertion(for: info) else {
            if drag.hover?.owner == owner { drag.hover = nil }
            return false
        }
        drag = SidebarDragState()
        onMove(source.id, insertion)
        return true
    }
}

private struct SidebarInsertionLine: View {
    var body: some View {
        HStack(spacing: 0) {
            Circle().fill(Theme.accent).frame(width: 6, height: 6)
            Capsule().fill(Theme.accent).frame(height: 2.5)
        }
        .padding(.leading, 2)
        .padding(.trailing, 4)
        .frame(height: 6)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct SidebarReorderRow: ViewModifier {
    let group: String
    let id: String
    let order: [String]
    @Binding var drag: SidebarDragState
    let onMove: (String, SidebarInsertion) -> Void
    @State private var rowHeight: CGFloat = 26

    private func showsLine(_ edge: SidebarInsertionEdge) -> Bool {
        drag.hover?.owner.group == group && drag.hover?.insertion == SidebarInsertion(row: id, edge: edge)
    }

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, minHeight: 26, alignment: .leading)
            .contentShape(Rectangle())
            .background {
                GeometryReader { geometry in
                    Color.clear
                        .onAppear { rowHeight = geometry.size.height }
                        .onChange(of: geometry.size.height) { _, height in rowHeight = height }
                }
            }
            .overlay(alignment: .top) {
                if showsLine(.before) { SidebarInsertionLine() }
            }
            .overlay(alignment: .bottom) {
                if showsLine(.after) { SidebarInsertionLine() }
            }
            .onDrag {
                let source = SidebarRowDrag(group: group, id: id)
                drag = SidebarDragState(source: source)
                let provider = NSItemProvider()
                if let data = try? JSONEncoder().encode(source) {
                    provider.registerDataRepresentation(forTypeIdentifier: SidebarRowDrag.type.identifier, visibility: .ownProcess) { completion in
                        completion(data, nil); return nil
                    }
                }
                return provider
            }
            .onDrop(of: [SidebarRowDrag.type], delegate: SidebarInsertionDropDelegate(
                owner: SidebarDropOwner(group: group, row: id, isHeader: false),
                order: order, rowHeight: rowHeight, drag: $drag, onMove: onMove))
    }
}

/// The header provides a generous target above item one. Render its indicator
/// on that first item's top edge, exactly as if its upper half were hovered.
private struct SidebarLeadingDrop: ViewModifier {
    let group: String
    let order: [String]
    @Binding var drag: SidebarDragState
    let onMove: (String, SidebarInsertion) -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if let first = order.first {
            content
                .frame(maxWidth: .infinity, minHeight: 22, alignment: .leading)
                .contentShape(Rectangle())
                .onDrop(of: [SidebarRowDrag.type], delegate: SidebarInsertionDropDelegate(
                    owner: SidebarDropOwner(group: group, row: first, isHeader: true),
                    order: order, rowHeight: 22, drag: $drag, onMove: onMove))
        } else {
            content
        }
    }
}
