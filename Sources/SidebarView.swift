import SwiftUI
import AppKit

struct SidebarView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var window: WindowState
    @ObservedObject private var iphone = IPhoneManager.shared
    @ObservedObject private var bonjour = BonjourBrowser.shared
    @ObservedObject private var tagCatalog = FinderTagCatalog.shared
    @State private var connectTarget: NetworkServer?
    @State private var showAddTag = false

    private var sidebarSelection: Binding<SidebarItem?> {
        Binding(get: { window.selection }, set: { item in
            // SwiftUI can clear List selection when the active directory has no
            // sidebar row. Only explicit row selections should navigate.
            guard let item, item != window.selection else { return }
            handleSelection(item)
        })
    }
    @State private var diskTotal: Int64 = 0
    @State private var diskFree: Int64 = 0
    @State private var hostName = Host.current().localizedName ?? "Mac"

    var body: some View {
        VStack(spacing: 0) {
            List(selection: sidebarSelection) {
                Section {
                    SidebarLabel(store.t("sidebar.home"), symbol: "house")
                        .tag(SidebarItem.home)
                }

                Section {
                    if let iCloud = store.iCloudDrive {
                        SidebarLabel(store.t("sidebar.iCloudDrive"), symbol: "cloud")
                            .tag(SidebarItem.folder(iCloud.path))
                    }
                    SidebarLabel(FileManager.default.homeDirectoryForCurrentUser.lastPathComponent, symbol: "person.crop.circle")
                        .tag(SidebarItem.folder(FileManager.default.homeDirectoryForCurrentUser.path))
                    ForEach(store.volumes, id: \.path) { url in
                        SidebarLabel(url.displayName, symbol: url.path == "/" ? "internaldrive" : "externaldrive")
                            .tag(SidebarItem.folder(url.path))
                    }
                    HStack(spacing: 8) {
                        SidebarLabel(iphone.deviceName ?? store.t("sidebar.yourIPhone"), symbol: "iphone",
                                     color: iphone.deviceName != nil ? Theme.accent : Theme.secondary)
                        Spacer(minLength: 0)
                        if iphone.deviceName != nil {
                            Circle().fill(Theme.green).frame(width: 6, height: 6)
                        }
                    }
                    .tag(SidebarItem.iphone)
                    SidebarLabel(store.t("sidebar.applications"), symbol: "square.grid.2x2")
                        .tag(SidebarItem.folder("/Applications"))
                    SidebarLabel(store.t("sidebar.trash"), symbol: "trash")
                        .tag(SidebarItem.trash)
                    ForEach(store.customLocationPaths, id: \.self) { path in
                        let url = URL(fileURLWithPath: path)
                        SidebarLabel(url.displayName, symbol: "folder")
                            .tag(SidebarItem.location(path))
                            .contextMenu {
                                Button("Remove Location") {
                                    store.customLocationPaths.removeAll { $0 == path }
                                    if window.selection == .location(path) { window.selection = .folder(path) }
                                }
                            }
                    }
                } header: {
                    sectionHeader(store.t("sidebar.locations"), help: "Add Location", action: chooseLocations)
                }

                Section {
                    if store.workspaces.isEmpty {
                        Text("No workspaces")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.tertiary)
                    }
                    ForEach(store.workspaces) { ws in
                        SidebarLabel(ws.name, symbol: "folder.fill", color: WorkspaceCover.color(ws.cover))
                            .tag(SidebarItem.workspace(ws.id))
                            .dropDestination(for: URL.self) { urls, _ in
                                urls.map { store.addWorkspaceURL($0, to: ws.id) }.contains(true)
                            }
                            .contextMenu {
                                Button("Open") { window.selection = .workspace(ws.id) }
                                Button("Delete Workspace", role: .destructive) {
                                    store.workspaces.removeAll { $0.id == ws.id }
                                    if window.selection == .workspace(ws.id) { window.selection = .home }
                                }
                            }
                    }
                } header: {
                    sectionHeader(store.t("sidebar.workspaces"), help: "New Workspace") { window.showNewWorkspace = true }
                }

                Section {
                    ForEach(store.favoriteFolders, id: \.path) { url in
                        SidebarLabel(url.displayName, symbol: symbol(for: url))
                            .tag(SidebarItem.folder(url.path))
                            .dropDestination(for: URL.self) { urls, _ in
                                window.drop(urls, onto: url, copy: NSEvent.modifierFlags.contains(.option))
                                return true
                            }
                            .contextMenu {
                                Button("Move Up") { store.moveFavorite(url.path, by: -1) }
                                Button("Move Down") { store.moveFavorite(url.path, by: 1) }
                                Button(store.isBookmarked(url) ? "Remove from Bookmarks" : "Add to Bookmarks") {
                                    store.toggleBookmark(url)
                                }
                                Button(store.isPinned(url) ? "Unpin from Home" : "Pin to Home") { store.togglePin(url) }
                            }
                    }
                    HStack {
                        SidebarLabel(store.t("sidebar.bookmarks"), symbol: "bookmark")
                        Spacer(minLength: 0)
                        Text("\(store.folderBookmarks.count)")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.tertiary)
                        addButton(help: "Add Bookmark", action: chooseBookmarks)
                    }
                    .tag(SidebarItem.bookmarks)
                    .dropDestination(for: URL.self) { urls, _ in
                        let files = urls.filter(\.isFileURL)
                        for url in files { store.bookmarkFolder(url) }
                        return !files.isEmpty
                    }
                } header: {
                    sectionHeader(store.t("sidebar.favorites"), help: "Add Bookmark", action: chooseBookmarks)
                }

                Section {
                    ForEach(tagCatalog.tags) { tag in
                        HStack(spacing: 8) {
                            Circle()
                                .fill(tag.color)
                                .frame(width: 9, height: 9)
                                .frame(width: 18, height: 18)
                            Text(tag.name)
                                .font(.system(size: 12))
                                .lineLimit(1)
                        }
                        .tag(SidebarItem.tag(tag.name))
                    }
                } header: {
                    sectionHeader(store.t("sidebar.tags"), help: "Add Finder Tag") { showAddTag = true }
                }

                Section {
                    ForEach(store.networkServers) { server in
                        NetworkServerRow(server: server, onConnect: { connectTarget = server })
                    }
                    ForEach(unlistedDiscoveredServers) { found in
                        Button { connectTarget = NetworkServer(name: found.name, address: found.address) } label: {
                            SidebarLabel(found.name, symbol: "externaldrive.connected.to.line.below")
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    sectionHeader(store.t("sidebar.network"), help: "Add Network Server") {
                        connectTarget = NetworkServer(name: "", address: "smb://")
                    }
                }

                Section(store.t("sidebar.tools")) {
                    HStack {
                        SidebarLabel(store.t("sidebar.freeUpSpace"), symbol: "sparkles")
                        Spacer(minLength: 0)
                        if let hint = store.freeableHint, hint > 0 {
                            Text(ByteCountFormatter.string(fromByteCount: hint, countStyle: .file))
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(Theme.green)
                        }
                    }
                    .tag(SidebarItem.smartClean)
                    HStack {
                        SidebarLabel(store.t("sidebar.installed"), symbol: "shippingbox")
                        Spacer(minLength: 0)
                        if let count = store.packageCountHint {
                            Text("\(count)")
                                .font(.system(size: 10.5))
                                .foregroundStyle(Theme.tertiary)
                        }
                    }
                    .tag(SidebarItem.packages)
                    SidebarLabel(store.t("sidebar.aiAgents"), symbol: "cpu")
                        .tag(SidebarItem.aiAgents)
                    SidebarLabel(store.t("sidebar.aboutMac"), symbol: "desktopcomputer")
                        .tag(SidebarItem.aboutMac)
                }

                if store.tabBarPosition == "side" && !window.tabs.isEmpty {
                    Section("Tabs") {
                        ForEach(window.orderedTabs) { tab in SidebarTabRow(tab: tab) }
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
            BonjourBrowser.shared.start()
            let root = URL(fileURLWithPath: "/")
            if let rv = try? root.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]) {
                diskTotal = Int64(rv.volumeTotalCapacity ?? 0)
                diskFree = rv.volumeAvailableCapacityForImportantUsage ?? 0
            }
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
        switch item {
        case .folder(let path), .location(let path):
            let url = URL(fileURLWithPath: path)
            if window.activeBrowser?.directory.standardizedFileURL != url.standardizedFileURL || !window.isBrowsingFolder {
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
            Text(title)
            Spacer()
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
                .lineLimit(1)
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
        .contentShape(Rectangle())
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
                    SidebarLabel(share.displayName, symbol: "folder")
                        .tag(SidebarItem.folder(share.path))
                }
            } label: {
                HStack(spacing: 6) {
                    SidebarLabel(server.name, symbol: "externaldrive.connected.to.line.below", color: Theme.accent)
                    Spacer()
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
            SidebarLabel(server.name, symbol: "network")
            .tag(SidebarItem.network(server.id))
            .contextMenu {
                Button("Connect") { onConnect() }
                Button("Remove", role: .destructive) {
                    store.networkServers.removeAll { $0.id == server.id }
                }
            }
        }
    }

    private func disconnect(mount: String) {
        let url = URL(fileURLWithPath: mount)
        Task {
            try? await FileManager.default.unmountVolume(at: url, options: [])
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
