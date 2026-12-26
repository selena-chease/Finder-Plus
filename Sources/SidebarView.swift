import SwiftUI
import AppKit

struct SidebarView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var window: WindowState
    @ObservedObject private var iphone = IPhoneManager.shared
    @ObservedObject private var bonjour = BonjourBrowser.shared
    @ObservedObject private var tagCatalog = FinderTagCatalog.shared
    @State private var connectTarget: NetworkServer?
    @State private var diskTotal: Int64 = 0
    @State private var diskFree: Int64 = 0
    @State private var hostName = Host.current().localizedName ?? "Mac"

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(nsImage: store.appIconImage)
                    .resizable()
                    .frame(width: 22, height: 22)
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                Text("Finder Plus")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Theme.text)
                Spacer()
                Button {
                    window.newTab()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.secondary)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(Theme.subtleFill))
                }
                .buttonStyle(.plain)
                .help("New Tab (⌘T)")
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 8)

            Button {
                window.showSearch = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 10.5))
                    Text(store.t("sidebar.search"))
                        .font(.system(size: 11.5))
                    Spacer()
                    Text("⌘K")
                        .font(.system(size: 9.5, weight: .semibold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Theme.strongFill))
                }
                .foregroundStyle(Theme.secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 7).fill(Theme.subtleFill))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.hairline, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 12)
            .padding(.bottom, 6)

            List(selection: $window.selection) {
                Section {
                    Label(store.t("sidebar.home"), systemImage: "house")
                        .font(.system(size: 12))
                        .tag(SidebarItem.home)
                }

                if store.tabBarPosition == "side" && !window.tabs.isEmpty {
                    Section("Tabs") {
                        ForEach(window.orderedTabs) { tab in
                            SidebarTabRow(tab: tab)
                        }
                    }
                }

                Section(store.t("sidebar.workspaces")) {
                    ForEach(store.workspaces) { ws in
                        HStack(spacing: 7) {
                            Image(systemName: "folder.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(WorkspaceCover.color(ws.cover))
                            Text(ws.name)
                                .font(.system(size: 12))
                                .lineLimit(1)
                        }
                        .tag(SidebarItem.workspace(ws.id))
                        .contextMenu {
                            Button("Open") { window.selection = .workspace(ws.id) }
                            Button("Delete Workspace", role: .destructive) {
                                store.workspaces.removeAll { $0.id == ws.id }
                                if window.selection == .workspace(ws.id) { window.selection = .home }
                            }
                        }
                    }
                    Button {
                        window.showNewWorkspace = true
                    } label: {
                        Label(store.t("sidebar.newWorkspace"), systemImage: "plus")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.secondary)
                    }
                    .buttonStyle(.plain)
                }

                Section(store.t("sidebar.bookmarks")) {
                    HStack {
                        Label(store.t("sidebar.allBookmarks"), systemImage: "bookmark")
                            .font(.system(size: 12))
                        Spacer()
                        Text("\(store.webBookmarks.count)")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.tertiary)
                    }
                    .tag(SidebarItem.webBookmarks)
                    HStack {
                        Label(store.t("sidebar.favourites"), systemImage: "star")
                            .font(.system(size: 12))
                        Spacer()
                        Text("\(store.webBookmarks.filter(\.favourite).count)")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.tertiary)
                    }
                    .tag(SidebarItem.webBookmarksFavourites)
                }

                Section(store.t("sidebar.favorites")) {
                    ForEach(store.favoriteFolders, id: \.path) { url in
                        Label(url.displayName, systemImage: symbol(for: url))
                            .font(.system(size: 12))
                            .tag(SidebarItem.folder(url.path))
                            .dropDestination(for: URL.self) { urls, _ in
                                window.drop(urls, onto: url, copy: NSEvent.modifierFlags.contains(.option))
                                return true
                            }
                            .contextMenu {
                                Button("Move Up") { store.moveFavorite(url.path, by: -1) }
                                Button("Move Down") { store.moveFavorite(url.path, by: 1) }
                                Button(store.isPinned(url) ? "Unpin from Home" : "Pin to Home") { store.togglePin(url) }
                            }
                    }
                    ForEach(store.folderBookmarks) { bookmark in
                        Label(bookmark.name, systemImage: "folder")
                            .font(.system(size: 12))
                            .tag(SidebarItem.folder(bookmark.path))
                            .dropDestination(for: URL.self) { urls, _ in
                                window.drop(urls, onto: URL(fileURLWithPath: bookmark.path), copy: NSEvent.modifierFlags.contains(.option))
                                return true
                            }
                            .contextMenu {
                                Button("Remove from Sidebar") {
                                    store.folderBookmarks.removeAll { $0.id == bookmark.id }
                                }
                            }
                    }
                }

                Section(store.t("sidebar.tools")) {
                    HStack {
                        Label(store.t("sidebar.freeUpSpace"), systemImage: "sparkles")
                            .font(.system(size: 12))
                        Spacer()
                        if let hint = store.freeableHint, hint > 0 {
                            Text(ByteCountFormatter.string(fromByteCount: hint, countStyle: .file))
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(Theme.green)
                        }
                    }
                    .tag(SidebarItem.smartClean)
                    HStack {
                        Label(store.t("sidebar.installed"), systemImage: "shippingbox")
                            .font(.system(size: 12))
                        Spacer()
                        if let count = store.packageCountHint {
                            Text("\(count)")
                                .font(.system(size: 10.5))
                                .foregroundStyle(Theme.tertiary)
                        }
                    }
                    .tag(SidebarItem.packages)
                    Label(store.t("sidebar.aiAgents"), systemImage: "cpu")
                        .font(.system(size: 12))
                        .tag(SidebarItem.aiAgents)
                    Label(store.t("sidebar.aboutMac"), systemImage: "desktopcomputer")
                        .font(.system(size: 12))
                        .tag(SidebarItem.aboutMac)
                }

                Section(store.t("sidebar.locations")) {
                    if let iCloud = store.iCloudDrive {
                        Label(store.t("sidebar.iCloudDrive"), systemImage: "cloud")
                            .font(.system(size: 12))
                            .tag(SidebarItem.folder(iCloud.path))
                    }
                    Label(FileManager.default.homeDirectoryForCurrentUser.lastPathComponent, systemImage: "person.crop.circle")
                        .font(.system(size: 12))
                        .tag(SidebarItem.folder(FileManager.default.homeDirectoryForCurrentUser.path))
                    ForEach(store.volumes, id: \.path) { url in
                        Label(url.displayName, systemImage: url.path == "/" ? "internaldrive" : "externaldrive")
                            .font(.system(size: 12))
                            .tag(SidebarItem.folder(url.path))
                    }
                    HStack(spacing: 6) {
                        Image(systemName: "iphone")
                            .font(.system(size: 12))
                            .foregroundStyle(iphone.deviceName != nil ? Theme.accent : Theme.secondary)
                        Text(iphone.deviceName ?? store.t("sidebar.yourIPhone"))
                            .font(.system(size: 12))
                            .lineLimit(1)
                        Spacer()
                        if iphone.deviceName != nil {
                            Circle()
                                .fill(Theme.green)
                                .frame(width: 6, height: 6)
                        }
                    }
                    .tag(SidebarItem.iphone)
                    Label(store.t("sidebar.applications"), systemImage: "square.grid.2x2")
                        .font(.system(size: 12))
                        .tag(SidebarItem.folder("/Applications"))
                    Label(store.t("sidebar.trash"), systemImage: "trash")
                        .font(.system(size: 12))
                        .tag(SidebarItem.trash)
                }

                Section {
                    ForEach(store.networkServers) { server in
                        NetworkServerRow(server: server, onConnect: { connectTarget = server })
                    }
                    ForEach(unlistedDiscoveredServers) { found in
                        Button {
                            connectTarget = NetworkServer(name: found.name, address: found.address)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "externaldrive.connected.to.line.below")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Theme.tertiary)
                                Text(found.name)
                                    .font(.system(size: 12))
                                    .foregroundStyle(Theme.secondary)
                                    .lineLimit(1)
                                Spacer()
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    Button {
                        connectTarget = NetworkServer(name: "", address: "smb://")
                    } label: {
                        Label(store.t("sidebar.connectServer"), systemImage: "plus")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.secondary)
                    }
                    .buttonStyle(.plain)
                } header: {
                    HStack(spacing: 5) {
                        Text(store.t("sidebar.network"))
                        Text("BETA")
                            .font(.system(size: 8, weight: .bold))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Theme.accent.opacity(0.28)))
                            .foregroundStyle(Theme.accent)
                    }
                }

                Section(store.t("sidebar.tags")) {
                    ForEach(tagCatalog.tags) { tag in
                        HStack(spacing: 7) {
                            Circle()
                                .fill(tag.color)
                                .frame(width: 9, height: 9)
                            Text(tag.name)
                                .font(.system(size: 12))
                        }
                        .tag(SidebarItem.tag(tag.name))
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
        .onChange(of: window.selection) { _, new in
            handleSelection(new)
        }
        .onChange(of: window.showConnectServer) { _, show in
            if show {
                window.showConnectServer = false
                connectTarget = NetworkServer(name: "", address: "smb://")
            }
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

    private func handleSelection(_ item: SidebarItem?) {
        switch item {
        case .folder(let path):
            let url = URL(fileURLWithPath: path)
            if window.activeBrowser?.directory.standardizedFileURL != url.standardizedFileURL {
                window.openFolder(url)
            }
        case .trash:
            if window.activeBrowser?.directory.standardizedFileURL != store.trashURL.standardizedFileURL {
                window.openFolder(store.trashURL)
            }
        case .network(let id):
            guard let server = store.networkServers.first(where: { $0.id == id }) else { return }
            if let mount = server.mountPath,
               FileManager.default.fileExists(atPath: mount) {
                window.openFolder(URL(fileURLWithPath: mount))
                window.selection = .network(id)
            } else {
                connectTarget = server
            }
        default:
            break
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

struct SidebarTabRow: View {
    @ObservedObject var tab: TabModel
    @EnvironmentObject var window: WindowState

    private var isActive: Bool { window.activeTabID == tab.id }
    private var tint: Color { TabColor.color(tab.colorName) ?? Theme.accent }

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(tint)
                .frame(width: 7, height: 7)
            Text(tab.title)
                .font(.system(size: 12, weight: isActive ? .semibold : .regular))
                .foregroundStyle(isActive ? Theme.text : Theme.secondary)
                .lineLimit(1)
            Spacer()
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
                }
                .buttonStyle(.plain)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            window.activateTab(tab.id)
        }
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
                    Label(share.displayName, systemImage: "folder")
                        .font(.system(size: 12))
                        .tag(SidebarItem.folder(share.path))
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "externaldrive.connected.to.line.below")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.accent)
                    Text(server.name)
                        .font(.system(size: 12))
                        .lineLimit(1)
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
            HStack(spacing: 6) {
                Image(systemName: "network")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.tertiary)
                Text(server.name)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
            }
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
