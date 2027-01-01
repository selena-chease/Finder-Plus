import SwiftUI
import AppKit
import Darwin

enum ComputerInfo {
    static let displayName: String = Host.current().localizedName ?? "Mac"

    static let symbol: String = {
        guard let model = systemValue("hw.model") else { return "desktopcomputer" }
        // Only Intel portables are called "MacBook…" here; newer ones are "Mac14,9"
        // like the desktops, so a built-in battery tells them apart.
        let portable = model.localizedCaseInsensitiveContains("Book") || MacStatus.read().battery != nil
        return portable ? "laptopcomputer" : "desktopcomputer"
    }()

    /// A text the system knows about the Mac, such as `hw.model`.
    static func systemValue(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(cString: buffer)
    }

    static let networkGlobeIcon: NSImage? = NSImage(
        contentsOfFile: "/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/GenericNetworkIcon.icns"
    )
}

struct ComputerVolumeItem: Identifiable, Hashable {
    /// In the order of the sections.
    enum Category: Int, Hashable {
        case startup
        case removable
        case remote
        /// Not a drive: the way to connect to a server.
        case network

        /// The kind of one drive, in English.
        var kind: String {
            switch self {
            case .startup: return "Startup Disk"
            case .removable: return "Removable Volume"
            case .remote: return "Remote Volume"
            case .network: return "Network"
            }
        }
    }

    let url: URL
    let name: String
    let total: Int64
    let free: Int64
    let category: Category
    let canEject: Bool
    /// False for servers and for read-only drives.
    var canRename = false
    /// False for the startup disk, whose top folder belongs to macOS, and for read-only drives.
    var takesFiles = false
    /// Tells this drive from another one at the same path.
    var uuid: String? = nil

    var id: String { url.path }

    /// Whether the drive is still there. macOS would rename whatever holds the path: another
    /// drive that came in the meantime or, with only a folder left there, the startup disk.
    nonisolated static func isDrive(_ url: URL, uuid: String?) -> Bool {
        // A new URL: the old one remembers its values.
        let found = try? URL(fileURLWithPath: url.path, isDirectory: true).resourceValues(forKeys: [.isVolumeKey, .volumeUUIDStringKey])
        return found?.isVolume == true && (uuid == nil || found?.volumeUUIDString == uuid)
    }

    /// Gives the drive another name. macOS also moves its folder in /Volumes.
    nonisolated static func rename(_ url: URL, uuid: String? = nil, to newName: String) throws {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.contains("/"), !name.contains(":") else { throw FileOpsError.invalidName }
        guard isDrive(url, uuid: uuid) else { throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: url.path]) }
        var url = url, values = URLResourceValues()
        values.volumeName = name
        do { try url.setResourceValues(values) } catch CocoaError.fileWriteUnknown {
            // macOS only says that a file couldn't be saved. FAT drives take 11 characters.
            throw NameRefused(name: name)
        }
    }

    struct NameRefused: LocalizedError {
        let name: String
        var errorDescription: String? { L("The drive couldn’t be renamed to “\(name)”. The name may be too long or have characters this drive doesn’t allow.") }
    }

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
            .volumeSupportsRenamingKey,
            .volumeIsReadOnlyKey,
            .volumeUUIDStringKey,
        ]

        for url in candidates {
            let path = url.standardizedFileURL.path
            guard seen.insert(path).inserted else { continue }
            let rv = try? url.resourceValues(forKeys: keys)
            let disk = DiskSpace.measure(url)
            let isRoot = (rv?.volumeIsRootFileSystem ?? false) || path == "/"
            let isLocal = rv?.volumeIsLocal ?? true
            let category: Category = isRoot ? .startup : (isLocal ? .removable : .remote)
            let canEject = !isRoot && rv?.canEject ?? !isLocal
            let name = disk?.name ?? rv?.volumeName ?? url.displayName
            items.append(ComputerVolumeItem(
                url: url,
                name: name,
                total: disk?.total ?? 0,
                free: disk?.free ?? 0,
                category: category,
                canEject: canEject,
                canRename: isLocal && rv?.volumeSupportsRenaming == true && rv?.volumeIsReadOnly == false,
                takesFiles: FileManager.default.isWritableFile(atPath: path),
                uuid: rv?.volumeUUIDString
            ))
        }
        return items
    }

    /// The Computer page as a listing, so the views for folders can show it.
    nonisolated static func listing(volumes: [URL], network: Bool) -> [FileItem] {
        var items = scan(volumes: volumes).map { drive -> FileItem in
            let rv = try? drive.url.resourceValues(forKeys: [.volumeCreationDateKey, .creationDateKey, .contentModificationDateKey])
            return FileItem(url: drive.url, name: drive.name, isDirectory: true, isPackage: false, isHidden: false,
                            size: drive.total, modified: rv?.contentModificationDate, created: rv?.volumeCreationDate ?? rv?.creationDate,
                            kind: drive.category.kind, tags: [], drive: drive)
        }
        if network {
            let name = L10n.t("Network", language: L10n.active)
            let entry = ComputerVolumeItem(url: URL(fileURLWithPath: "/Network", isDirectory: true), name: name,
                                           total: 0, free: 0, category: .network, canEject: false)
            items.append(FileItem(url: entry.url, name: name, isDirectory: false, isPackage: false, isHidden: false, size: 0,
                                  modified: nil, created: nil, kind: entry.category.kind, tags: [], drive: entry))
        }
        return items
    }
}

/// The icon of a drive, or the globe of Network.
struct DriveIcon: View {
    let item: FileItem
    let size: CGFloat

    var body: some View {
        Group {
            if !item.isNetwork {
                AsyncFileIcon(url: item.url, size: size).aspectRatio(contentMode: .fit)
            } else if let globe = ComputerInfo.networkGlobeIcon, let copy = globe.copy() as? NSImage {
                let _ = (copy.size = NSSize(width: size, height: size))
                Image(nsImage: copy).resizable().aspectRatio(contentMode: .fit)
            } else {
                Image(systemName: "network").font(.system(size: size * 0.68)).foregroundStyle(Theme.teal)
            }
        }
        .frame(width: size, height: size)
    }
}

/// The size of a drive and what is free on it, for the lists.
struct DriveSpaceText: View {
    let drive: ComputerVolumeItem

    var body: some View {
        Text(drive.total > 0 ? L("\(Formatters.amount(drive.total)), \(Formatters.amount(drive.free)) free") : "")
            .font(.system(size: 11.5))
            .foregroundStyle(Theme.secondary)
            .lineLimit(1)
    }
}

/// The context menu of drives. Nothing here can change what is on them.
struct DriveMenuItems: View {
    let items: [FileItem]
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore

    var body: some View {
        let drives = items.filter { !$0.isNetwork }
        if items.count == 1, let item = drives.first {
            Button(store.t("Open")) { window.openFolder(item.url) }
            Button("Open in New Tab") { window.openInNewTab(item.url) }
            Divider()
            Button("Quick Look") { window.quickLook(item.url, in: window.focusedBrowser.drives) }
            Button("Get Info") { window.showInfo([item.url]) }
            if item.drive?.canRename == true {
                Button("Rename…") { window.sheet = .rename(item) }
            }
            if store.showFavorites {
                Button(store.isBookmarked(item.url) ? store.t("sidebar.removeFromBookmarks") : store.t("sidebar.addToBookmarks")) {
                    store.toggleBookmark(item.url)
                }
            }
            Divider()
            Button("Open in Terminal") { window.openInTerminal(directory: item.url) }
            Button("Open in Editor") { window.openInEditor(directory: item.url) }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
            if let drive = item.drive, drive.canEject {
                Divider()
                Button("Eject") { window.eject(drive) }
            }
        } else if drives.isEmpty {
            Button("Connect to Server…") { window.showConnectServer = true }
        } else {
            Button("Get Info") { window.showInfo(drives.map(\.url)) }
        }
    }
}

extension WindowState {
    /// What Rename asks a new name for: one file, or a drive on the computer page.
    var itemToRename: FileItem? {
        guard handlesFileCommands else { return nil }
        let files = selectedFiles
        if files.isEmpty {
            // Counted by the selection: what is inside a drive may not be listed yet.
            guard selection == .computer, focusedBrowser.drives.selection.count == 1,
                  let item = focusedBrowser.drives.selectedItems.first, item.drive?.canRename == true else { return nil }
            return item
        }
        return files.count == 1 ? shownBrowser.selectedItems.first : nil
    }

    /// The store hears of the new name from macOS, as when Finder renames a drive.
    func rename(_ drive: ComputerVolumeItem, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines), url = drive.url
        guard name != drive.name else { return }
        Task {
            do {
                try await Task.detached(priority: .userInitiated) { try ComputerVolumeItem.rename(url, uuid: drive.uuid, to: name) }.value
                statusMessage = L("Renamed to “\(name)”")
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    func eject(_ drive: ComputerVolumeItem) { eject(drive.url, named: drive.name) }

    func eject(_ url: URL, named name: String) {
        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    try NSWorkspace.shared.unmountAndEjectDevice(at: url)
                }.value
                store?.refreshSystemLocations()
                statusMessage = L("Ejected “\(name)”")
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

/// The Computer page: the drives, in any of the views a folder has. The tree and
/// the columns also lead into the drives.
struct ComputerDrivesView: View {
    @ObservedObject var model: BrowserModel
    let paneIndex: Int
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var window: WindowState
    @StateObject private var columns = ColumnChain()
    @FocusState private var hasKeyboard: Bool

    private static let contentPadding: CGFloat = 24

    private var isActive: Bool { paneIndex == window.focusedPaneIndex }

    private struct Source: Equatable {
        let scans: Int
        let network: Bool
        let language: String
    }

    private struct ShownSelection: Equatable {
        let isActive: Bool
        let url: URL?
        let urls: [URL]
    }

    /// What Space and Quick Look preview and step through.
    private var shownSelection: ShownSelection {
        let listed = model.viewMode == .columns ? columns.typingItems(in: model) : model.visibleItems
        return ShownSelection(isActive: isActive, url: model.selectedItems.first { !$0.isNetwork }?.url,
                              urls: BrowserModel.previewable(listed))
    }

    var body: some View {
        page
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.windowBG)
            .contentShape(Rectangle())
            .contextMenu { FolderContextMenu(directory: model.directory, browser: model) }
            .task(id: Source(scans: store.volumeScans, network: store.showNetwork, language: store.language)) {
                await model.reload()
            }
            .focusable()
            .focused($hasKeyboard)
            .focusEffectDisabled()
            .onAppear(perform: takeKeyboard)
            .onChange(of: isActive) { _, _ in if NSApp.currentEvent?.type == .keyDown { takeKeyboard() } }
            // The table takes the keyboard with it when another view replaces it.
            .onChange(of: model.viewMode) { _, _ in if !Keyboard.isTyping { takeKeyboardBack() } }
            // A table gets it back from Peek.
            .onChange(of: window.peekState == nil) { _, closed in if closed, !window.peekOpenedFromTable { takeKeyboardBack() } }
            .onChange(of: model.selection) { _, selection in
                // The tree takes the keyboard by itself, and the icons and the list on a click.
                guard isActive, window.peekState == nil, !selection.isEmpty, model.viewMode == .columns || model.viewMode == .gallery else { return }
                hasKeyboard = true
            }
            .onKeyPress(keys: [.tab]) { press in
                guard window.paneLayout != .single, press.modifiers.isDisjoint(with: [.control, .command]) else { return .ignored }
                window.cyclePaneFocus()
                return .handled
            }
            .onKeyPress(phases: [.down, .repeat], action: navigate)
            .onKeyPress(.space) {
                guard isActive, window.peekState == nil, !window.showSearch, !Keyboard.isTyping else { return .ignored }
                // A space can be part of a name being typed.
                let listed = model.viewMode == .columns ? columns.typingItems(in: model) : model.visibleItems
                if model.continuesTyping(with: " ", among: listed) {
                    type(" ")
                    return .handled
                }
                let shown = shownSelection
                guard let url = shown.url else { return .ignored }
                window.quickPreview(url: url, among: shown.urls, in: model)
                return .handled
            }
            .onKeyPress(.return) {
                guard isActive, !Keyboard.isTyping, let item = window.itemToRename else { return .ignored }
                window.sheet = .rename(item)
                return .handled
            }
            .onKeyPress(.escape) {
                guard isActive, window.peekState == nil, !Keyboard.isTyping, !model.selection.isEmpty else { return .ignored }
                model.selection = []
                return .handled
            }
            .onKeyPress(keys: BrowserPane.deleteKeys) { press in
                let files = model.selectedFilesInDrives
                guard isActive, !Keyboard.isTyping, press.modifiers.contains(.command), !files.isEmpty else { return .ignored }
                window.trash(urls: files)
                return .handled
            }
            .onChange(of: shownSelection, initial: true) { _, shown in
                guard shown.isActive else { return }
                window.driveSelection = shown.url.map { PeekState(urls: shown.urls, index: shown.urls.firstIndex(of: $0) ?? 0) }
            }
            .onDisappear {
                // Another tab at this page has already set its own.
                guard window.selection != .computer else { return }
                window.driveSelection = nil
                if !model.selection.isEmpty { model.selection = [] }
            }
            .overlay(alignment: .top) {
                if window.paneLayout != .single && isActive { Rectangle().fill(Theme.accent).frame(height: 2) }
            }
    }

    @ViewBuilder private var page: some View {
        switch model.viewMode {
        case .icons: iconPage
        case .list: FileListView(browser: model, select: select, pressEmptySpace: pressEmptySpace)
        case .tree: FileTreeView(browser: model)
        case .columns: ColumnBrowserView(browser: model, chain: columns, paneIndex: paneIndex, takeKeyboard: takeKeyboardBack)
        case .gallery: GalleryView(browser: model, takeKeyboard: takeKeyboardBack)
        }
    }

    // MARK: List

    private func select(_ item: FileItem) {
        model.click(item, flags: NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags)
        activate()
    }

    private func pressEmptySpace(keepSelection: Bool) {
        if !keepSelection, !model.selection.isEmpty { model.selection = [] }
        activate()
    }

    private func activate() {
        if !isActive { window.focusedPaneIndex = paneIndex }
        if !hasKeyboard { hasKeyboard = true }
    }

    // MARK: Keyboard

    /// Never takes the keyboard from a text field or from a table.
    private func takeKeyboard() {
        let responder = NSApp.keyWindow?.firstResponder
        guard isActive, window.peekState == nil, !window.showSearch, !(responder is NSText), !(responder is NSTableView) else { return }
        hasKeyboard = true
    }

    /// The view may still count as focused from before, and then `true` changes nothing.
    private func takeKeyboardBack() {
        guard isActive, !window.showSearch else { return }
        hasKeyboard = false
        Task {
            await Task.yield()
            hasKeyboard = true
        }
    }

    private func type(_ characters: String) {
        if model.viewMode == .columns { columns.typeSelect(characters, in: model) }
        else { model.typeSelect(characters) }
    }

    /// Arrows, Home, End, `⌘↓` and typing a name.
    private func navigate(_ press: KeyPress) -> KeyPress.Result {
        guard isActive, window.peekState == nil, !window.showSearch, !Keyboard.isTyping else { return .ignored }
        let modifiers = press.modifiers.intersection([.command, .option, .control])
        if press.key == .downArrow, modifiers == .command, !model.selection.isEmpty {
            window.open(Array(model.selection), in: model)
            return .handled
        }
        guard modifiers.isEmpty else { return .ignored }
        if let move = KeyMove(press.key) {
            // Among the icons one drive is selected at a time.
            let extend = press.modifiers.contains(.shift) && model.viewMode != .icons
            if model.viewMode == .columns { return columns.move(move, extend: extend, in: model) ? .handled : .ignored }
            let count = GridNavigation.columns(width: model.gridWidth, minimum: store.iconGridMin, spacing: store.iconGridSpacing)
            return model.moveSelection(move, extend: extend, columns: count) ? .handled : .ignored
        }
        // Space, Return, Tab and function keys have their own meaning.
        let typable = CharacterSet.alphanumerics.union(.punctuationCharacters).union(.symbols)
        guard !press.characters.isEmpty, press.characters.unicodeScalars.allSatisfy(typable.contains) else { return .ignored }
        type(press.characters)
        return .handled
    }

    // MARK: Icons

    private var sections: [(label: String, items: [FileItem])] {
        switch model.grouping {
        case .none: return [("", model.items)]
        case .date: return model.dateGroups
        default: return model.itemGroups
        }
    }

    private var iconPage: some View {
        ScrollViewReader { scroller in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    let sections = sections
                    ForEach(sections, id: \.label) { section in
                        if !section.label.isEmpty {
                            if section.label != sections.first?.label { Divider().overlay(Theme.stroke) }
                            Text(L10n.ui(section.label))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Theme.secondary)
                                .padding(.horizontal, 22)
                                .padding(.vertical, 10)
                            Divider().overlay(Theme.hairline)
                        }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: store.iconGridMin), spacing: store.iconGridSpacing, alignment: .top)],
                                  alignment: .leading, spacing: store.iconGridSpacing) {
                            ForEach(section.items) { tile($0) }
                        }
                        .padding(.horizontal, Self.contentPadding)
                        .padding(.vertical, 20)
                    }
                }
                .padding(.bottom, 24)
            }
            .contentShape(Rectangle())
            .onTapGesture { model.selection = []; hasKeyboard = true }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { model.gridWidth = $0 - 2 * Self.contentPadding }
            .onChange(of: model.reveal) { _, request in if let request { scroller.scrollTo(request.url) } }
        }
    }

    private func selectTile(_ item: FileItem) {
        model.selection = [item.url]
        model.anchor = item.url
        model.cursor = (item.url, 0)
        hasKeyboard = true
    }

    private func tile(_ item: FileItem) -> some View {
        let isSelected = model.selection.contains(item.url)
        return VStack(spacing: 8) {
            DriveIcon(item: item, size: store.iconPx)
                .finderIconPlate(selected: isSelected)

            VStack(spacing: 4) {
                Text(item.name)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .selectedNameHighlight(isSelected && FinderSelection.isOn)

                // Under small icons the space takes two lines. Network has no size.
                Text(item.size > 0 ? L("\(Formatters.amount(item.size)), \(Formatters.amount(item.drive?.free ?? 0)) free") : " ")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.blue)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.vertical, IconHitArea.verticalPadding)
        .padding(.horizontal, 8)
        // Cards that show their background are all as high as the highest of the row.
        .frame(maxWidth: .infinity, maxHeight: store.showItemCards ? .infinity : nil, alignment: .top)
        .fileOSCard(selected: isSelected && !FinderSelection.isOn, chrome: store.showItemCards)
        .contentShape(Rectangle())
        .onClick(
            select: { selectTile(item) },
            open: { window.open([item.url], in: model) }
        )
        .selectsOnContextClick(item, in: model) { selectTile(item) }
        .contextMenu { DriveMenuItems(items: [item]) }
        .takesFiles(into: item, in: model, window)
    }
}

struct ComputerStatusBar: View {
    @ObservedObject var model: BrowserModel

    var body: some View { PageStatusBar(model: model, title: model.title, resizesIcons: model.viewMode == .icons) }
}

/// The status bar of a page that isn't a folder: the Computer page and the page of a tag.
struct PageStatusBar: View {
    @ObservedObject var model: BrowserModel
    let title: String
    /// Whether the view on screen follows the icon size.
    let resizesIcons: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text(title).lineLimit(1)
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                Text("\(model.items.count) items")
                if !model.selection.isEmpty { Text("· " + L("\(model.selection.count) selected")) }
            }
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)

            IconSizeSlider(width: 84, compact: true)
                .disabled(!resizesIcons)
                .opacity(resizesIcons ? 1 : 0.4)
        }
        .font(.system(size: 11))
        .foregroundStyle(Theme.secondary)
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .padding(.vertical, 3)
        .background(Theme.sidebarBG.opacity(0.5))
    }
}

extension URLResourceValues {
    static let ejectKeys: Set<URLResourceKey> = [.volumeIsRootFileSystemKey, .volumeIsLocalKey, .volumeIsEjectableKey, .volumeIsRemovableKey, .volumeIsInternalKey]

    /// Whether a drive read with `ejectKeys` can be taken out: a disk image, an external drive or a server.
    var canEject: Bool {
        volumeIsRootFileSystem != true
            && (volumeIsEjectable == true || volumeIsRemovable == true || volumeIsLocal == false || volumeIsInternal == false)
    }
}
