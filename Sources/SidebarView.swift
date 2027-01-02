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
    @State private var renaming: SidebarRename?
    @State private var renameText = ""
    /// The row whose icon is being chosen, as "group/id".
    @State private var choosingIcon: String?
    @State private var tagRequest: TagRequest?
    /// Whether each favourite is a folder, read off the main thread.
    @State private var favoriteFolders: [String: Bool] = [:]

    @State private var diskTotal: Int64 = 0
    @State private var diskFree: Int64 = 0
    // Resolved once: the default of a @State is re-evaluated on every init.
    private static let localHostName = Host.current().localizedName ?? "Mac"
    @State private var hostName = SidebarView.localHostName

    var body: some View {
        VStack(spacing: 0) {
            // Above the list, so it stays in reach while the sidebar is scrolled.
            if store.showSidebarShelf { SidebarShelf() }
            // Navigation is identity-driven, not AppKit List row-position selection.
            // Reordering a row cannot cause a different location to open.
            List {
                if store.tabBarPosition == "side" && !window.tabs.isEmpty {
                    Section {
                        ForEach(window.orderedTabs) { tab in
                            SidebarTabRow(tab: tab)
                                .modifier(reorderRow(group: tabGroup(tab), id: tab.id.uuidString, order: tabIDs(pinned: tab.pinned), springTab: tab.id))
                        }
                    } header: {
                        if let first = window.orderedTabs.first {
                            sectionHeader("Tabs", help: L10n.ui("New Tab", store.locale)) {
                                window.newTab()
                            }
                                .modifier(leadingDrop(group: tabGroup(first), order: tabIDs(pinned: first.pinned)))
                        }
                    }
                }

                Section {
                    nav(.home) { SidebarLabel(store.t("Home"), symbol: "house") }
                }

                Section {
                    let order = locationIDs
                    ForEach(order, id: \.self) { id in locationRow(id, in: "locations", order: order) }
                } header: {
                    sectionHeader(store.t("sidebar.locations"), help: store.t("Add Location"), action: chooseLocations)
                        .modifier(leadingDrop(group: "locations", order: locationIDs))
                        .contextMenu { restoreMenu("locations") }
                }

                Section {
                    let order = driveIDs
                    ForEach(order, id: \.self) { id in locationRow(id, in: "drives", order: order) }
                } header: {
                    Text("Drives").foregroundStyle(Theme.secondary)
                        .modifier(leadingDrop(group: "drives", order: driveIDs))
                        .contextMenu { restoreMenu("drives") }
                }

                if store.showWorkspaces {
                    Section {
                        let order = workspaceIDs
                        if order.isEmpty {
                            Text(store.t("sidebar.noWorkspaces")).font(.system(size: 11)).foregroundStyle(Theme.tertiary)
                        }
                        ForEach(order, id: \.self) { id in
                            if let ws = store.workspaces.first(where: { $0.id.uuidString == id }) {
                                nav(.workspace(ws.id)) { SidebarLabel(ws.name, symbol: "folder.fill", color: WorkspaceCover.color(ws.cover)) }
                                    .modifier(reorderRow(group: "workspaces", id: id, order: order) { urls in
                                        for url in urls { _ = store.addWorkspaceURL(url, to: ws.id) }
                                    })
                                    .contextMenu {
                                        Button(store.t("Open")) { window.selection = .workspace(ws.id) }
                                        Button("Rename…") { beginRename("workspaces", id, ws.name) }
                                        Button(store.t("Delete Workspace"), role: .destructive) { window.deleteWorkspace(ws) }
                                    }
                            }
                        }
                    } header: {
                        sectionHeader(store.t("Workspaces"), help: store.t("New Workspace…")) { window.showNewWorkspace = true }
                            .modifier(leadingDrop(group: "workspaces", order: workspaceIDs))
                    }
                }

                if store.showCollections {
                    Section {
                        let order = collectionIDs
                        if order.isEmpty {
                            Text("No collections").font(.system(size: 11)).foregroundStyle(Theme.tertiary)
                        }
                        ForEach(order, id: \.self) { id in
                            if let item = store.collections.first(where: { $0.id.uuidString == id }) {
                                nav(.vault(item.id)) {
                                    SidebarLabel(item.name, symbol: item.symbol)
                                }
                                .modifier(reorderRow(group: "collections", id: id, order: order, files: item.isMemories ? { urls in
                                    let added = store.addToCollection(urls, id: item.id)
                                    window.statusMessage = added > 0 ? L("Added \(added) to “\(item.name)”") : L("Already in “\(item.name)”")
                                } : nil))
                                .contextMenu {
                                    Button(store.t("Open")) { window.selection = .vault(item.id) }
                                    Button("Rename…") { renamingCollection = item }
                                    Button(item.isMemories ? "Remove Collection…" : "Delete Collection…", role: .destructive) { removingCollection = item }
                                }
                            }
                        }
                    } header: {
                        sectionHeader("Collections", help: "New Collection") { creatingCollection = true }
                            .modifier(leadingDrop(group: "collections", order: collectionIDs))
                    }
                }

                if store.showFavorites {
                    Section {
                        let order = favoriteIDs
                        if order.isEmpty {
                            Text("Drop files or folders here").font(.system(size: 11)).foregroundStyle(Theme.tertiary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .takesFiles(RoundedRectangle(cornerRadius: 8)) { addFavorites($0) }
                        }
                        ForEach(order, id: \.self) { id in favoriteRow(id, order: order) }
                    } header: {
                        sectionHeader(store.t("Favorites"), help: store.t("Add Favorite"), action: chooseBookmarks)
                            .modifier(leadingDrop(group: "favorites", order: favoriteIDs) { urls, place in addFavorites(urls, at: place) })
                    }
                }

                Section {
                    let order = tagIDs
                    ForEach(order, id: \.self) { id in
                        if let tag = tagCatalog.tags.first(where: { $0.name == id }) {
                            nav(.tag(tag.name)) {
                                HStack(spacing: 8) {
                                    Group {
                                        if let color = FinderTag.color(for: tag.name) { Circle().fill(color) }
                                        else { Circle().strokeBorder(Theme.tertiary, lineWidth: 1) }
                                    }.frame(width: 12, height: 12).frame(width: 18, height: 18)
                                    Text(tag.name).font(.system(size: 12)).lineLimit(1)
                                }
                            }
                            .modifier(tagDrop(id, order: order))
                            .contextMenu {
                                Button(store.t("Open")) { window.selection = .tag(tag.name) }
                                Divider()
                                TagMenuItems(name: tag.name, request: $tagRequest)
                                Button("Hide") { store.hideSidebarItem("tags", id) }
                                Divider()
                                Button("Delete…", role: .destructive) { tagRequest = .delete(tag.name) }
                                restoreMenu("tags")
                            }
                        }
                    }
                    nav(.allTags) { SidebarLabel("All Tags", symbol: "tag") }
                } header: {
                    sectionHeader(store.t("Tags"), help: store.t("sidebar.addTag")) { showAddTag = true }
                        .modifier(leadingDrop(group: "tags", order: tagIDs))
                        .contextMenu { restoreMenu("tags") }
                }

                if store.showNetwork {
                    Section {
                        let order = networkIDs
                        ForEach(order, id: \.self) { id in networkRow(id, order: order) }
                    } header: {
                        sectionHeader(store.t("Network"), help: store.t("sidebar.addNetworkServer")) {
                            connectTarget = NetworkServer(name: "", address: "smb://")
                        }
                        .modifier(leadingDrop(group: "network", order: networkIDs))
                        .contextMenu { restoreMenu("network") }
                    }
                }

                Section {
                    let order = toolIDs
                    ForEach(order, id: \.self) { id in
                        toolRow(id)
                            .modifier(toolDrop(id, order: order))
                            .contextMenu { rowMenu("tools", id, name: toolName(id)) }
                    }
                } header: {
                    Text(store.t("sidebar.tools")).foregroundStyle(Theme.secondary)
                        .modifier(leadingDrop(group: "tools", order: toolIDs))
                        .contextMenu { restoreMenu("tools") }
                }
            }
            .listStyle(.sidebar)
            .environment(\.defaultMinListRowHeight, 24)
            .scrollContentBackground(.hidden)
            .tint(Theme.accent)
            .background(NoListDropHighlight())

            Divider().overlay(Theme.hairline)

            HStack(spacing: 0) {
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
                            Text("\(Formatters.amount(diskFree)) \(store.t("sidebar.free"))")
                                .font(.system(size: 9.5))
                                .foregroundStyle(Theme.tertiary)
                        }
                    }
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
                .hoverFill(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Open About This Mac")
            SettingsLink {
                Image(systemName: "gearshape")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.secondary)
                    .frame(width: 34, height: 34)
                    .contentShape(Rectangle())
                    .hoverFill(RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .help(store.t("settings.title"))
            .accessibilityLabel(store.t("settings.title"))
            .padding(.trailing, 6)
            }
        }
        .windowChrome()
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
        .alert("Rename", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $renameText)
            Button("Rename") { applyRename() }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
        .task(id: store.folderBookmarks.map(\.path)) {
            let paths = store.folderBookmarks.map(\.path)
            favoriteFolders = await Task.detached(priority: .utility) {
                Dictionary(paths.map { ($0, URL(fileURLWithPath: $0).isBrowsableDirectory) }, uniquingKeysWith: { first, _ in first })
            }.value
        }
        .modifier(TagRequestHandler(request: $tagRequest))
        .sheet(isPresented: $showAddTag) {
            NewTagSheet().environmentObject(store)
        }
        .sheet(item: $connectTarget) { server in
            ConnectServerSheet(server: server)
                .environmentObject(store)
                .environmentObject(window)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            tagCatalog.refreshPreferences()
            Task { await readDisk() }
        }
        // What was just copied or trashed changes the free space.
        .onChange(of: window.transferProgress == nil) { _, done in if done { Task { await readDisk() } } }
        .onChange(of: store.volumeScans) { Task { await readDisk() } }
        .onChange(of: store.detectIPhone) { _, detect in
            if detect { iphone.start() }
            else {
                iphone.stop()
                if window.selection == .iphone { window.selection = .home }
            }
        }
        .task {
            if store.detectIPhone { iphone.start() }
            tagCatalog.start()
            await tagCatalog.registerURLs(store.tagSeedPaths.map { URL(fileURLWithPath: $0) })
            await readDisk()
        }
    }

    private func readDisk() async {
        if let disk = await DiskSpace.read() { diskTotal = disk.total; diskFree = disk.free }
    }

    private func visible(_ group: String, _ ids: [String]) -> [String] {
        let shown = store.hiddenSidebarItems.isEmpty ? ids : ids.filter { !store.isSidebarHidden(group, $0) }
        return store.sidebarOrder(group, ids: shown)
    }

    private var locationIDs: [String] {
        visible("locations", store.locationRows(phoneConnected: iphone.deviceName != nil))
    }
    private var driveIDs: [String] {
        let all = ["computer"] + store.volumes.map { "drive:" + $0.path }
        let shown = store.hiddenSidebarItems.isEmpty ? all : all.filter { !store.isSidebarHidden("drives", $0) }
        let saved = store.sidebarGroupOrders["drives"] ?? []
        let seeded = (!saved.isEmpty && !saved.contains("computer")) ? ["computer"] + saved : saved
        return SidebarOrdering.apply(saved: seeded, current: shown)
    }
    private var collectionIDs: [String] { store.sidebarOrder("collections", ids: store.collections.map { $0.id.uuidString }) }
    private var workspaceIDs: [String] { store.sidebarOrder("workspaces", ids: store.workspaces.map { $0.id.uuidString }) }
    private var favoriteIDs: [String] { store.sidebarOrder("favorites", ids: store.folderBookmarks.map { "bookmark:" + $0.id.uuidString }) }
    private var tagIDs: [String] { visible("tags", tagCatalog.tags.map(\.name)) }
    private var networkIDs: [String] {
        visible("network", store.networkServers.map { "saved:" + $0.id.uuidString } + unlistedDiscoveredServers.map { "discovered:" + $0.id })
    }
    private var toolIDs: [String] { visible("tools", ["clean", "spacelens", "sync", "history", "droparea", "sharing", "packages", "agents", "about"]) }

    // MARK: Rename and remove

    private func beginRename(_ group: String, _ id: String, _ name: String) {
        renameText = name
        renaming = SidebarRename(group: group, row: id)
    }

    private func applyRename() {
        guard let target = renaming else { return }
        renaming = nil
        let name = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        switch target.group {
        case "workspaces":
            guard !name.isEmpty, let i = store.workspaces.firstIndex(where: { $0.id.uuidString == target.row }) else { return }
            store.workspaces[i].name = name
        case "favorites":
            guard !name.isEmpty, let i = store.folderBookmarks.firstIndex(where: { "bookmark:" + $0.id.uuidString == target.row }) else { return }
            store.folderBookmarks[i].name = name
        case "network" where target.row.hasPrefix("saved:"):
            guard !name.isEmpty, let i = store.networkServers.firstIndex(where: { "saved:" + $0.id.uuidString == target.row }) else { return }
            store.networkServers[i].name = name
        default:
            // An empty name restores the row's own name.
            store.setSidebarLabel(target.group, target.row, name)
        }
    }

    private func label(_ group: String, _ id: String, _ fallback: String) -> String {
        store.sidebarLabels.isEmpty ? fallback : store.sidebarLabel(group, id, default: fallback)
    }

    @ViewBuilder private func restoreMenu(_ group: String) -> some View {
        let count = store.hiddenSidebarCount(group)
        if count > 0 {
            Divider()
            Button("Show Removed Items (\(count))") { store.restoreHiddenSidebarItems(group) }
        }
    }

    /// Rename and remove for rows that are part of the app, not the user's own data.
    @ViewBuilder private func rowMenu(_ group: String, _ id: String, name: String) -> some View {
        Button("Rename…") { beginRename(group, id, label(group, id, name)) }
        Button("Remove from Sidebar", role: .destructive) { store.hideSidebarItem(group, id) }
        restoreMenu(group)
    }

    private func toolName(_ id: String) -> String {
        switch id {
        case "clean": return store.t("sidebar.freeUpSpace")
        case "packages": return store.t("sidebar.installed")
        case "spacelens": return store.t("sidebar.spaceLens")
        case "sync": return store.t("Synchronization")
        case "history": return store.t("History")
        case "droparea": return store.t("Drop Area")
        case "sharing": return L("Sharing")
        case "agents": return store.t("AI Agents")
        default: return store.t("sidebar.aboutMac")
        }
    }

    @discardableResult
    private func addFavorites(_ urls: [URL], at insertion: SidebarInsertion? = nil) -> Bool {
        let files = urls.filter(\.isFileURL)
        var place = insertion
        for url in files where !store.isBookmarked(url) {
            store.bookmarkFolder(url)
            guard let target = place, let added = store.folderBookmarks.last else { continue }
            let id = "bookmark:" + added.id.uuidString
            store.reorderSidebar("favorites", ids: favoriteIDs, source: id, target: target)
            place = SidebarInsertion(row: id, edge: .after)
        }
        return !files.isEmpty
    }

    private func tabGroup(_ tab: TabModel) -> String { tab.pinned ? "tabs-pinned" : "tabs-unpinned" }

    private func tabIDs(pinned: Bool) -> [String] {
        window.orderedTabs.filter { $0.pinned == pinned }.map { $0.id.uuidString }
    }

    private func applyInsertion(_ group: String, _ order: [String], _ source: String, _ insertion: SidebarInsertion) {
        if group == "tabs-pinned" || group == "tabs-unpinned" {
            guard let from = UUID(uuidString: source), let to = UUID(uuidString: insertion.row) else { return }
            window.moveTab(dragged: from, target: to, edge: insertion.edge)
        } else {
            store.reorderSidebar(group, ids: order, source: source, target: insertion)
        }
    }

    private func reorderRow(group: String, id: String, order: [String], files: (([URL]) -> Void)? = nil, springTab: UUID? = nil,
                            opens: SpringTarget? = nil, inserts: SidebarFileInsertion? = nil) -> SidebarReorderRow {
        SidebarReorderRow(group: group, id: id, order: order, drag: $reorderDrag, onMove: applyInsertion, onFiles: files, springTab: springTab, opens: opens, onInsertFiles: inserts)
    }

    private func leadingDrop(group: String, order: [String], inserts: SidebarFileInsertion? = nil) -> SidebarLeadingDrop {
        SidebarLeadingDrop(group: group, order: order, drag: $reorderDrag, onMove: applyInsertion, onInsertFiles: inserts)
    }

    private func nav<Content: View>(_ item: SidebarItem, @ViewBuilder label: () -> Content) -> some View {
        SidebarNavigationButton(item: item, action: { handleSelection(item) }, label: label())
    }

    /// A row of Locations or Drives.
    private func locationRow(_ id: String, in group: String, order: [String]) -> some View {
        locationContent(id, in: group)
            .modifier(reorderRow(group: group, id: id, order: order, files: dropAction(id), opens: springTarget(id)))
            .contextMenu { locationMenu(id, in: group) }
            .popover(isPresented: Binding(get: { choosingIcon == group + "/" + id }, set: { if !$0 { choosingIcon = nil } }), arrowEdge: .trailing) {
                let standard = locationSymbol(id)
                SidebarIconPicker(standard: standard, symbol: Binding(
                    get: { store.sidebarIcon(group, id) },
                    set: { store.setSidebarIcon(group, id, $0 == standard ? nil : $0) }))
            }
    }

    /// Files held over a folder, a drive or the computer open it.
    private func springTarget(_ id: String) -> SpringTarget? {
        if id == "computer" { return SpringTarget(url: nil) { handleSelection(.computer) } }
        if id == AppStore.airDropRow, !store.finderAirDrop { return SpringTarget(url: nil) { handleSelection(.airDrop) } }
        guard let url = locationURL(id) else { return nil }
        return SpringTarget(url: url) { handleSelection(id.hasPrefix("custom:") ? .location(url.path) : .folder(url.path)) }
    }

    /// Files dropped on a tag get it; held over it, they open its page.
    private func tagDrop(_ name: String, order: [String]) -> SidebarReorderRow {
        reorderRow(group: "tags", id: name, order: order, files: { window.addTag(name, to: $0) },
                   opens: SpringTarget(url: nil) { handleSelection(.tag(name)) })
    }

    /// Files dropped on Drop Area are held there; held over it, they open the page.
    private func toolDrop(_ id: String, order: [String]) -> SidebarReorderRow {
        guard id == "droparea" else { return reorderRow(group: "tools", id: id, order: order) }
        return reorderRow(group: "tools", id: id, order: order, files: { ShelfController.shared.hold($0) },
                          opens: SpringTarget(url: nil) { handleSelection(.dropArea) })
    }

    /// Files dropped on a location go into its folder, or to the Trash.
    private func dropAction(_ id: String) -> (([URL]) -> Void)? {
        if id == "trash" { return { window.trash(urls: $0) } }
        if id == AppStore.airDropRow { return { AirDrop.take($0, in: window) } }
        guard !id.hasPrefix("drive:"), let url = locationURL(id) else { return nil }
        return { urls in window.drop(urls, onto: url, copy: NSEvent.modifierFlags.contains(.option)) }
    }

    private func locationName(_ id: String) -> String {
        switch id {
        case "computer": return ComputerInfo.displayName
        case "icloud": return store.t("sidebar.iCloudDrive")
        case "iphone": return iphone.deviceName ?? store.t("Your iPhone")
        case "applications": return URL(fileURLWithPath: "/Applications").displayName
        case "trash": return store.t("sidebar.trash")
        case AppStore.airDropRow: return store.t("AirDrop")
        default:
            guard let colon = id.firstIndex(of: ":") else { return id }
            return URL(fileURLWithPath: String(id[id.index(after: colon)...])).displayName
        }
    }

    /// A row's own icon, shown unless another one is chosen for it.
    private func locationSymbol(_ id: String) -> String {
        switch id {
        case "computer": return ComputerInfo.symbol
        case "icloud": return "cloud"
        case "iphone": return "iphone"
        case "applications": return "square.grid.2x2"
        case "trash": return "trash"
        case AppStore.airDropRow: return AirDropIcon.symbol
        case "drive:/": return "internaldrive"
        default:
            if id.hasPrefix("drive:") { return "externaldrive" }
            return id.hasPrefix("user:") ? locationURL(id).map(symbol) ?? "folder" : "folder"
        }
    }

    private func locationURL(_ id: String) -> URL? {
        switch id {
        case "icloud": return store.iCloudDrive
        case "applications": return URL(fileURLWithPath: "/Applications")
        case "computer", "iphone", "trash", AppStore.airDropRow: return nil
        default:
            guard let colon = id.firstIndex(of: ":") else { return nil }
            return URL(fileURLWithPath: String(id[id.index(after: colon)...]))
        }
    }

    @ViewBuilder private func locationMenu(_ id: String, in group: String) -> some View {
        if let url = locationURL(id) {
            FileShareMenuItem(urls: [url], title: store.t("browser.share"))
            if store.showFavorites {
                Button(store.isBookmarked(url) ? store.t("sidebar.removeFromBookmarks") : store.t("sidebar.addToBookmarks")) { store.toggleBookmark(url) }
            }
            Button(store.isPinned(url) ? store.t("Unpin from Home") : store.t("Pin to Home")) { store.togglePin(url) }
            Divider()
        }
        if id == "trash" {
            Button("Empty Trash…") { window.confirmEmptyTrash() }
            Divider()
        }
        Button("Rename…") { beginRename(group, id, label(group, id, locationName(id))) }
        Button("Change Icon…") { choosingIcon = group + "/" + id }
        if id.hasPrefix("custom:") {
            let path = String(id.dropFirst(7))
            Button(store.t("sidebar.removeLocation"), role: .destructive) {
                store.customLocationPaths.removeAll { $0 == path }
                store.setSidebarLabel("locations", id, "")
                store.setSidebarIcon("locations", id, nil)
                if window.selection == .location(path) { window.selection = .folder(path) }
            }
        } else {
            Button("Remove from Sidebar", role: .destructive) {
                // It comes back with its switch in Settings › Features.
                if id == AppStore.airDropRow { store.showAirDrop = false } else { store.hideSidebarItem(group, id) }
            }
        }
        restoreMenu(group)
    }

    @ViewBuilder private func locationContent(_ id: String, in group: String) -> some View {
        let name = label(group, id, locationName(id))
        let icon = store.sidebarIcon(group, id) ?? locationSymbol(id)
        switch id {
        case "computer":
            nav(.computer) { SidebarLabel(name, symbol: icon) }
        case "icloud":
            if let url = store.iCloudDrive { nav(.folder(url.path)) { SidebarLabel(name, symbol: icon) } }
        case "iphone":
            nav(.iphone) {
                HStack(spacing: 8) {
                    SidebarLabel(name, symbol: icon)
                    Spacer(minLength: 0)
                    Circle().fill(Theme.green).frame(width: 6, height: 6)
                }
            }
        case "applications": nav(.folder("/Applications")) { SidebarLabel(name, symbol: icon) }
        case "trash": nav(.trash) { SidebarLabel(name, symbol: icon) }
        case AppStore.airDropRow:
            SidebarNavigationButton(item: .airDrop, action: { AirDrop.open(in: window) }, label: SidebarLabel(name, symbol: icon))
        default:
            if id.hasPrefix("drive:") {
                let path = String(id.dropFirst(6))
                HStack(spacing: 6) {
                    nav(.folder(path)) { SidebarLabel(name, symbol: icon) }
                    if store.ejectableVolumes.contains(path) {
                        SidebarEjectButton(title: "Eject") { window.eject(URL(fileURLWithPath: path), named: name) }
                    }
                }
            } else if id.hasPrefix("user:") {
                let url = URL(fileURLWithPath: String(id.dropFirst(5)))
                nav(.folder(url.path)) { SidebarLabel(name, symbol: icon) }
            } else if id.hasPrefix("custom:") {
                let path = String(id.dropFirst(7))
                nav(.location(path)) { SidebarLabel(name, symbol: icon) }
            }
        }
    }

    @ViewBuilder private func favoriteRow(_ id: String, order: [String]) -> some View {
        if let mark = store.folderBookmarks.first(where: { "bookmark:" + $0.id.uuidString == id }) {
            let url = URL(fileURLWithPath: mark.path)
            let isFolder = favoriteFolders[mark.path] ?? url.pathExtension.isEmpty
            SidebarNavigationButton(item: .folder(mark.path), action: { openFavorite(url, folder: isFolder) },
                                    label: SidebarLabel(mark.displayName, symbol: isFolder ? symbol(for: url) : "doc"))
                .modifier(reorderRow(group: "favorites", id: id, order: order, inserts: { urls, place in addFavorites(urls, at: place) }))
                .contextMenu {
                    Button(store.t("Open")) { openFavorite(url, folder: isFolder) }
                    Button("Show in Enclosing Folder") {
                        window.showInFolder(url, isFolder: false)
                    }
                    FileShareMenuItem(urls: [url], title: store.t("browser.share"))
                    if isFolder {
                        Button(store.isPinned(url) ? store.t("Unpin from Home") : store.t("Pin to Home")) { store.togglePin(url) }
                    }
                    Divider()
                    Button("Rename…") { beginRename("favorites", id, mark.displayName) }
                    Button(store.t("sidebar.removeFromBookmarks"), role: .destructive) {
                        store.folderBookmarks.removeAll { $0.id == mark.id }
                    }
                }
        }
    }

    private func openFavorite(_ url: URL, folder: Bool) {
        Task {
            guard await Task.detached(operation: { FileManager.default.fileExists(atPath: url.path) }).value else {
                window.errorMessage = L("“\(url.labelName)” is no longer available.")
                return
            }
            if folder { handleSelection(.folder(url.path)) } else { window.open([url]) }
        }
    }

    @ViewBuilder private func networkRow(_ id: String, order: [String]) -> some View {
        if let server = store.networkServers.first(where: { "saved:" + $0.id.uuidString == id }) {
            NetworkServerRow(server: server, onConnect: { connectTarget = server })
                .modifier(reorderRow(group: "network", id: id, order: order))
                .contextMenu {
                    Button(store.t("Connect")) { connectTarget = server }
                    Button("Rename…") { beginRename("network", id, server.name) }
                    Button(store.t("Remove"), role: .destructive) {
                        store.networkServers.removeAll { $0.id == server.id }
                        // Its saved password goes with it, unless another saved server uses the same one.
                        if let endpoint = NetworkEndpoint(server.address), !server.username.isEmpty,
                           !store.networkServers.contains(where: { $0.username == server.username && NetworkEndpoint($0.address)?.keychainService == endpoint.keychainService }) {
                            KeychainHelper.delete(endpoint: endpoint, account: server.username)
                        }
                    }
                }
        } else if let found = unlistedDiscoveredServers.first(where: { "discovered:" + $0.id == id }) {
            Button { connectTarget = NetworkServer(name: found.name, address: found.address) } label: {
                SidebarLabel(label("network", id, found.name), symbol: "externaldrive.connected.to.line.below")
                    .contentShape(Rectangle())
            }.buttonStyle(DraggableButtonStyle())
                .modifier(reorderRow(group: "network", id: id, order: order))
                .contextMenu { rowMenu("network", id, name: found.name) }
        }
    }

    @ViewBuilder private func toolRow(_ id: String) -> some View {
        switch id {
        case "clean":
            nav(.smartClean) {
                HStack {
                    SidebarLabel(label("tools", "clean", store.t("sidebar.freeUpSpace")), symbol: "sparkles")
                    Spacer(minLength: 0)
                    if let hint = store.freeableHint, hint > 0 {
                        ViewThatFits(in: .horizontal) {
                            Text(Formatters.amount(hint))
                                .font(.system(size: 10, weight: .medium)).foregroundStyle(Theme.greenText)
                                .fixedSize()
                            Color.clear.frame(width: 0, height: 0)
                        }.layoutPriority(-1)
                    }
                }
            }
        case "packages":
            nav(.packages) {
                HStack {
                    SidebarLabel(label("tools", "packages", store.t("sidebar.installed")), symbol: "shippingbox")
                    Spacer(minLength: 0)
                    if let count = store.packageCountHint { Text("\(count)").font(.system(size: 10.5)).foregroundStyle(Theme.tertiary) }
                }
            }
        case "spacelens": nav(.spaceLens) { SidebarLabel(label("tools", "spacelens", store.t("sidebar.spaceLens")), symbol: "circle.hexagongrid") }
        case "sync": nav(.sync) { SidebarLabel(label("tools", "sync", store.t("Synchronization")), symbol: "arrow.triangle.2.circlepath") }
        case "history": nav(.history) { SidebarLabel(label("tools", "history", store.t("History")), symbol: "clock.arrow.circlepath") }
        case "droparea":
            nav(.dropArea) {
                HStack {
                    SidebarLabel(label("tools", "droparea", store.t("Drop Area")), symbol: DropAreaView.symbol)
                    Spacer(minLength: 0)
                    DropAreaCount()
                }
            }
        case "sharing": nav(.sharing) { SidebarLabel(label("tools", "sharing", L("Sharing")), symbol: PhoneSharingView.symbol) }
        case "agents": nav(.aiAgents) { SidebarLabel(label("tools", "agents", store.t("AI Agents")), symbol: "cpu") }
        default: nav(.aboutMac) { SidebarLabel(label("tools", "about", store.t("sidebar.aboutMac")), symbol: "desktopcomputer") }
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
            if let mount = server.mountPath, store.isConnected(server) {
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
            Text(L10n.ui(title, store.locale)).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.85).help(L10n.ui(title, store.locale))
            Spacer(minLength: 3)
            addButton(help: help, action: action)
        }
    }

    private func chooseLocations() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = L("Add Location")
        if panel.runModal() == .OK {
            for url in panel.urls { store.addLocation(url) }
        }
    }

    private func chooseBookmarks() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.prompt = L("Add Favorite")
        if panel.runModal() == .OK {
            for url in panel.urls { store.bookmarkFolder(url) }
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
                .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
                .padding(.horizontal, 7)
                .sidebarHighlight(selected, outset: 3)
                .padding(.horizontal, -3)
                .contentShape(Rectangle())
        }
        // On macOS 15 a plain button keeps the mouse, and the row can't be dragged.
        .buttonStyle(DraggableButtonStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private extension View {
    /// The highlight of a selected row, as large as Finder's: the full height of
    /// the row, 4 points more than its content above and below.
    func sidebarHighlight(_ selected: Bool, outset: CGFloat) -> some View {
        background(RoundedRectangle(cornerRadius: 10).fill(Theme.accentSoft)
            .opacity(selected ? 1 : 0)
            .animation(Theme.motion(.easeOut(duration: 0.16)), value: selected)
            .padding(.horizontal, -outset).padding(.vertical, -4))
    }
}

struct SidebarLabel: View {
    let title: String
    let symbol: String
    var color: Color = Theme.secondary

    @Environment(\.locale) private var locale

    init(_ title: String, symbol: String, color: Color = Theme.secondary) {
        self.title = title
        self.symbol = symbol
        self.color = color
    }

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if symbol == AirDropIcon.symbol { AirDropIcon().frame(width: 14, height: 14) }
                else { Image(systemName: symbol).font(.system(size: 12, weight: .medium)) }
            }
            .foregroundStyle(color)
            .frame(width: 18, height: 18)
            Text(L10n.ui(title, locale))
                .font(.system(size: 12))
                .lineLimit(1).minimumScaleFactor(0.88).help(L10n.ui(title, locale))
        }
    }
}

struct SidebarTabRow: View {
    @ObservedObject var tab: TabModel
    @ObservedObject var browser: BrowserModel
    @EnvironmentObject var window: WindowState
    // The names of workspaces and collections come from here.
    @EnvironmentObject var store: AppStore

    init(tab: TabModel) { self.tab = tab; self.browser = tab.browser }

    private var isActive: Bool { window.activeTabID == tab.id }
    private var tint: Color {
        TabColor.color(tab.colorName)
            ?? tab.leadingTag.flatMap { FinderTag.color(for: $0) }
            ?? Theme.accent
    }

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
            .buttonStyle(DraggableButtonStyle())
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
                        .hoverFill(Circle().inset(by: -5))
                        .frame(width: 24, height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help("Close Tab")
                .accessibilityLabel("Close Tab")
            }
        }
        .sidebarHighlight(isActive, outset: 6)
        .contentShape(Rectangle())
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .modifier(TabContextMenu(tab: tab))
    }
}

/// At the end of a drive or a connected server, as in Finder's sidebar.
private struct SidebarEjectButton: View {
    let title: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "eject.fill")
                .font(.system(size: 9))
                .foregroundStyle(Theme.tertiary)
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
                .hoverFill(RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
    }
}

struct NetworkServerRow: View {
    let server: NetworkServer
    let onConnect: () -> Void
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var window: WindowState
    @State private var shares: [URL] = []
    @State private var expanded = false

    private var mounted: Bool {
        store.isConnected(server)
    }

    var body: some View {
        if mounted, let mount = server.mountPath {
            DisclosureGroup(isExpanded: $expanded) {
                ForEach(shares, id: \.path) { share in
                    SidebarNavigationButton(item: .folder(share.path), action: { window.openFolder(share) },
                                            label: SidebarLabel(share.labelName, symbol: "folder"))
                }
            } label: {
                HStack(spacing: 6) {
                    SidebarNavigationButton(item: .network(server.id), action: {
                        window.openFolder(URL(fileURLWithPath: mount)); window.selection = .network(server.id)
                    }, label: SidebarLabel(server.name, symbol: "externaldrive.connected.to.line.below"))
                    Spacer(minLength: 0)
                    SidebarEjectButton(title: "Disconnect") { disconnect(mount: mount) }
                }
            }
            // Only while they show: a server can take long to answer.
            .task(id: expanded ? mount : nil) {
                guard expanded else { return }
                let url = URL(fileURLWithPath: mount)
                shares = await Task.detached(priority: .utility) {
                    ((try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey])) ?? [])
                        .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }
                }.value
            }
        } else {
            SidebarNavigationButton(item: .network(server.id), action: onConnect, label: SidebarLabel(server.name, symbol: "network"))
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
private struct SidebarRename {
    let group: String
    let row: String
}

struct SidebarRowDrag: Codable, Equatable {
    let group: String
    let id: String
    static let type = UTType(exportedAs: "com.finderplus.sidebar-row")

    var provider: NSItemProvider {
        let provider = NSItemProvider()
        if let data = try? JSONEncoder().encode(self) {
            provider.registerDataRepresentation(forTypeIdentifier: Self.type.identifier, visibility: .ownProcess) { completion in
                completion(data, nil); return nil
            }
        }
        return provider
    }

    /// Runs once the mouse button is up and a drop has been handled. An item let
    /// go where nothing takes it gets no drop, and its line would stay.
    @MainActor static func afterDrag(_ action: @escaping @MainActor () -> Void) {
        Task { @MainActor in
            repeat { try? await Task.sleep(for: .milliseconds(200)) } while NSEvent.pressedMouseButtons & 1 != 0
            // The drop itself comes first.
            try? await Task.sleep(for: .milliseconds(300))
            if NSEvent.pressedMouseButtons & 1 == 0 { action() }
        }
    }
}

/// The group and its order, the dragged row, and where it goes.
private typealias SidebarMove = (String, [String], String, SidebarInsertion) -> Void

/// Files dropped between the rows of a group; nil where it has none.
private typealias SidebarFileInsertion = ([URL], SidebarInsertion?) -> Void

private struct SidebarDropOwner: Equatable {
    let group: String
    let row: String
    let isHeader: Bool
}

private struct SidebarDropHover: Equatable {
    /// The row or header under the pointer; the insertion can be in another group.
    let owner: SidebarDropOwner
    let group: String
    let insertion: SidebarInsertion
}

private struct SidebarDragState {
    var source: SidebarRowDrag?
    /// The rows of the source's group.
    var order: [String] = []
    var hover: SidebarDropHover?
    /// The one row files are over. A row isn't always told that they left for the next one.
    var filesOver: SidebarDropOwner?
}

private struct SidebarInsertionDropDelegate: DropDelegate {
    let owner: SidebarDropOwner
    let order: [String]
    let rowHeight: CGFloat
    @Binding var drag: SidebarDragState
    let onMove: SidebarMove
    /// Files dropped on the row itself (not a row being reordered).
    var onFiles: (([URL]) -> Void)?
    /// The tab of the row, which opens when files are held over it.
    var spring: (window: WindowState, tab: UUID)?
    /// Whether the row takes files or opens for them.
    var marksFiles = false
    /// Files that become rows of the group, where the line shows.
    var onInsertFiles: SidebarFileInsertion?

    private func carriesFiles(_ info: DropInfo) -> Bool {
        (onFiles != nil || spring != nil || marksFiles || onInsertFiles != nil) && info.hasItemsConforming(to: [.fileURL]) && !info.hasItemsConforming(to: [SidebarRowDrag.type])
    }

    func validateDrop(info: DropInfo) -> Bool {
        carriesFiles(info) || validateReorder(info: info)
    }

    private func validateReorder(info: DropInfo) -> Bool {
        guard info.hasItemsConforming(to: [SidebarRowDrag.type]),
              let source = drag.source, drag.order.contains(source.id) else { return false }
        return source.group == owner.group ? order.contains(owner.row) : nearestEnd(for: source) != nil
    }

    private func nearestEnd(for source: SidebarRowDrag) -> SidebarInsertion? {
        SidebarOrdering.nearestEnd(of: source.group, order: drag.order, over: owner.group)
    }

    private func insertion(for info: DropInfo) -> SidebarInsertion? {
        guard validateReorder(info: info), let source = drag.source else { return nil }
        if source.group != owner.group { return nearestEnd(for: source) }
        return boundary(for: info)
    }

    private func boundary(for info: DropInfo) -> SidebarInsertion? {
        let edge: SidebarInsertionEdge = owner.isHeader ? .before : .at(y: info.location.y, height: rowHeight)
        return SidebarOrdering.boundary(in: order, row: owner.row, edge: edge)
    }

    private func update(info: DropInfo) -> Bool {
        guard let source = drag.source, let insertion = insertion(for: info) else {
            if drag.hover?.owner == owner { drag.hover = nil }
            return false
        }
        let hover = SidebarDropHover(owner: owner, group: source.group, insertion: insertion)
        if drag.hover != hover { drag.hover = hover }
        return true
    }

    private func showFileInsertion(_ info: DropInfo) {
        let hover = boundary(for: info).map { SidebarDropHover(owner: owner, group: owner.group, insertion: $0) }
        if drag.hover != hover { drag.hover = hover }
    }

    func dropEntered(info: DropInfo) {
        if carriesFiles(info) {
            if let spring { spring.window.filesEntered(tab: spring.tab) }
            if marksFiles {
                drag.filesOver = owner
                let state = $drag
                // Also when they are let go elsewhere and the row isn't told.
                if NSEvent.pressedMouseButtons & 1 != 0 {
                    SidebarRowDrag.afterDrag { if state.wrappedValue.filesOver != nil { state.wrappedValue.filesOver = nil } }
                }
            } else if drag.filesOver != nil { drag.filesOver = nil }
            if onInsertFiles != nil { showFileInsertion(info) }
            return
        }
        _ = update(info: info)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        if carriesFiles(info) {
            if onInsertFiles != nil { showFileInsertion(info); return DropProposal(operation: .copy) }
            return DropProposal(operation: onFiles == nil ? .cancel : .copy)
        }
        return DropProposal(operation: update(info: info) ? .move : .forbidden)
    }

    func dropExited(info: DropInfo) {
        if let spring { spring.window.filesLeft(tab: spring.tab) }
        if drag.filesOver == owner { drag.filesOver = nil }
        // The next row may already have claimed the same gap. Don't erase
        // its indicator when the previous row receives its exit callback.
        if drag.hover?.owner == owner { drag.hover = nil }
    }

    func performDrop(info: DropInfo) -> Bool {
        if let spring { spring.window.filesLeft(tab: spring.tab) }
        if drag.filesOver != nil { drag.filesOver = nil }
        if carriesFiles(info), onFiles != nil || onInsertFiles != nil {
            // Where the line shows.
            let place = drag.hover?.owner == owner ? drag.hover?.insertion : boundary(for: info)
            if drag.hover?.owner == owner { drag.hover = nil }
            let providers = info.itemProviders(for: [.fileURL])
            Task { @MainActor in
                var urls: [URL] = []
                for provider in providers {
                    let data: Data? = await withCheckedContinuation { done in
                        _ = provider.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { data, _ in done.resume(returning: data) }
                    }
                    if let data, let url = URL(dataRepresentation: data, relativeTo: nil), url.isFileURL { urls.append(url) }
                }
                guard !urls.isEmpty else { return }
                if let onInsertFiles { onInsertFiles(urls, place) } else { onFiles?(urls) }
            }
            return true
        }
        guard let source = drag.source, let insertion = insertion(for: info) else {
            if drag.hover?.owner == owner { drag.hover = nil }
            return false
        }
        let order = drag.order
        drag = SidebarDragState()
        onMove(source.group, order, source.id, insertion)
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

/// The list lights up the row under any drag it accepts, also where the row is no
/// target: a row being reordered and a new favourite go between two others. The rows
/// show themselves what takes a drop, so the list's own mark is off.
struct NoListDropHighlight: NSViewRepresentable {
    func makeNSView(context: Context) -> Finder { Finder() }
    func updateNSView(_ view: Finder, context: Context) { view.apply() }

    /// Sits behind the list and finds the table that AppKit draws it with.
    final class Finder: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // The table joins the window together with this view.
            DispatchQueue.main.async { [weak self] in self?.apply() }
        }

        func apply() {
            guard window != nil else { return }
            func find(_ view: NSView) -> NSTableView? { view as? NSTableView ?? view.subviews.lazy.compactMap(find).first }
            var parent = superview
            while let view = parent {
                if let table = find(view) { table.draggingDestinationFeedbackStyle = .none; return }
                parent = view.superview
            }
        }
    }
}

private struct SidebarReorderRow: ViewModifier {
    let group: String
    let id: String
    let order: [String]
    @Binding var drag: SidebarDragState
    let onMove: SidebarMove
    var onFiles: (([URL]) -> Void)?
    var springTab: UUID?
    var opens: SpringTarget?
    var onInsertFiles: SidebarFileInsertion?
    @EnvironmentObject private var window: WindowState
    @State private var rowHeight: CGFloat = 26

    private var owner: SidebarDropOwner { SidebarDropOwner(group: group, row: id, isHeader: false) }

    private func showsLine(_ edge: SidebarInsertionEdge) -> Bool {
        drag.hover?.group == group && drag.hover?.insertion == SidebarInsertion(row: id, edge: edge)
    }

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
            .contentShape(Rectangle())
            .background {
                GeometryReader { geometry in
                    Color.clear
                        .onAppear { rowHeight = geometry.size.height }
                        .onChange(of: geometry.size.height) { _, height in rowHeight = height }
                }
            }
            .overlay {
                // As large as the highlight of a selected row.
                if drag.filesOver == owner {
                    SpringHighlight(shape: RoundedRectangle(cornerRadius: 8), target: opens)
                        .padding(.horizontal, -6).padding(.vertical, -4)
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
                drag = SidebarDragState(source: source, order: order)
                let state = $drag
                SidebarRowDrag.afterDrag { state.wrappedValue = SidebarDragState() }
                return source.provider
            }
            .onDrop(of: onFiles == nil && springTab == nil && opens == nil && onInsertFiles == nil ? [SidebarRowDrag.type] : [SidebarRowDrag.type, .fileURL], delegate: SidebarInsertionDropDelegate(
                owner: owner,
                order: order, rowHeight: rowHeight, drag: $drag, onMove: onMove, onFiles: onFiles, spring: springTab.map { (window, $0) },
                marksFiles: onFiles != nil || opens != nil, onInsertFiles: onInsertFiles))
    }
}

/// The header provides a generous target above item one. Render its indicator
/// on that first item's top edge, exactly as if its upper half were hovered.
private struct SidebarLeadingDrop: ViewModifier {
    let group: String
    let order: [String]
    @Binding var drag: SidebarDragState
    let onMove: SidebarMove
    var onInsertFiles: SidebarFileInsertion?

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, minHeight: 22, alignment: .leading)
            .contentShape(Rectangle())
            .onDrop(of: onInsertFiles == nil ? [SidebarRowDrag.type] : [SidebarRowDrag.type, .fileURL], delegate: SidebarInsertionDropDelegate(
                owner: SidebarDropOwner(group: group, row: order.first ?? "", isHeader: true),
                order: order, rowHeight: 22, drag: $drag, onMove: onMove, onInsertFiles: onInsertFiles))
    }
}
