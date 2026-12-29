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
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var window: WindowState
    @State private var volumes: [ComputerVolumeItem] = []
    @State private var selectedID: String?

    private static let networkTileID = "__network__"

    private var startupVolumes: [ComputerVolumeItem] { volumes.filter { $0.category == .startup } }
    private var removableVolumes: [ComputerVolumeItem] { volumes.filter { $0.category == .removable } }
    private var remoteVolumes: [ComputerVolumeItem] { volumes.filter { $0.category == .remote } }

    private var iconSize: CGFloat {
        min(max(store.iconPx * 0.72, 76), 132)
    }

    private var tileMinWidth: CGFloat {
        max(168, iconSize + 56)
    }

    var body: some View {
        VStack(spacing: 0) {
            if store.tabBarPosition != "side" {
                BrowserTabBar()
                Divider().overlay(Theme.stroke)
            }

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
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: tileMinWidth), spacing: 18)], alignment: .leading, spacing: 18) {
                                ForEach(remoteVolumes) { item in
                                    volumeTile(item)
                                }
                                if store.showNetwork {
                                    networkTile
                                }
                            }
                        }
                    }
                }
                .padding(.bottom, 24)
            }
            .contentShape(Rectangle())
            .onTapGesture { selectedID = nil }

            Divider().overlay(Theme.stroke)
            footerBar
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.windowBG)
        .task(id: store.volumes.map(\.path)) {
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
                .padding(.horizontal, 24)
                .padding(.vertical, 20)
        }
    }

    private func volumeGrid(_ items: [ComputerVolumeItem]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: tileMinWidth), spacing: 18)], alignment: .leading, spacing: 18) {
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
            select: { selectedID = item.id },
            open: { window.openFolder(item.url) }
        )
        .contextMenu {
            Button(store.t("sidebar.open")) { window.openFolder(item.url) }
            Button("Open in New Tab") { window.openInNewTab(item.url) }
            Divider()
            Button("Get Info") { window.sheet = .info([item.url]) }
            if store.showFavorites {
                Button(store.isBookmarked(item.url) ? store.t("sidebar.removeFromBookmarks") : store.t("sidebar.addToBookmarks")) {
                    store.toggleBookmark(item.url)
                }
            }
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
            select: { selectedID = Self.networkTileID },
            open: { window.showConnectServer = true }
        )
        .contextMenu {
            Button("Connect to Server…") { window.showConnectServer = true }
        }
    }

    private var footerBar: some View {
        let count = volumes.count + (store.showNetwork ? 1 : 0)
        return HStack {
            Text(store.sidebarLabel("drives", "computer", default: ComputerInfo.displayName))
                .font(.system(size: 11))
                .foregroundStyle(Theme.secondary)
            Spacer()
            Text("\(count) \(store.t("browser.items"))")
                .font(.system(size: 11))
                .foregroundStyle(Theme.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(Theme.sidebarBG.opacity(0.55))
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
