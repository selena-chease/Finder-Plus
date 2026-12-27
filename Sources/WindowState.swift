import Foundation
import SwiftUI
import AppKit

enum SidebarItem: Hashable {
    case home
    case smartDownloads
    case smartClean
    case packages
    case aiAgents
    case spaceLens
    case sync
    case aboutMac
    case vault(UUID)
    case workspace(UUID)
    case folder(String)
    case location(String)
    case trash
    case network(UUID)
    case tag(String)
    case allTags
    case iphone
    case markdown(URL)
}

enum PaneLayout: String, CaseIterable, Identifiable {
    case single
    case dualHorizontal
    case dualVertical
    case three
    case four

    var id: String { rawValue }

    var label: String {
        switch self {
        case .single: return "Single Pane"
        case .dualHorizontal: return "Side by Side"
        case .dualVertical: return "Stacked"
        case .three: return "Three Panes"
        case .four: return "Four Panes"
        }
    }

    var symbol: String {
        switch self {
        case .single: return "rectangle"
        case .dualHorizontal: return "rectangle.split.2x1"
        case .dualVertical: return "rectangle.split.1x2"
        case .three: return "rectangle.split.3x1"
        case .four: return "rectangle.split.2x2"
        }
    }

    var paneCount: Int {
        switch self {
        case .single: return 1
        case .dualHorizontal, .dualVertical: return 2
        case .three: return 3
        case .four: return 4
        }
    }
}

/// How the tabs in the top bar are drawn.
enum TabStyle: String, CaseIterable {
    case glass, finder
}

enum TabColor {
    static let names = ["Red", "Orange", "Yellow", "Green", "Blue", "Purple"]

    static func color(_ name: String?) -> Color? {
        switch name {
        case "Red": return Theme.red
        case "Orange": return Theme.orange
        case "Yellow": return Theme.yellow
        case "Green": return Theme.green
        case "Blue": return Theme.blue
        case "Purple": return Theme.accent
        default: return nil
        }
    }
}

@MainActor
final class TabModel: ObservableObject, Identifiable {
    let id = UUID()
    let browser: BrowserModel
    let extraPanes: [BrowserModel]
    var paneLayout: PaneLayout = .single
    var focusedPaneIndex = 0
    @Published var pinned = false
    @Published var customTitle: String?
    @Published var colorName: String?

    init(directory: URL, autoLoad: Bool = true, panePaths: [String] = []) {
        browser = BrowserModel(directory: directory, autoLoad: autoLoad)
        extraPanes = (0..<3).map { index in
            let url = panePaths.indices.contains(index)
                ? URL(fileURLWithPath: panePaths[index], isDirectory: true) : directory
            return BrowserModel(directory: url, autoLoad: false)
        }
    }

    convenience init(persisted: PersistedTab) {
        self.init(directory: URL(fileURLWithPath: persisted.path, isDirectory: true),
                  autoLoad: false, panePaths: persisted.panePaths ?? [])
        pinned = persisted.pinned
        customTitle = persisted.title
        colorName = persisted.color
        paneLayout = PaneLayout(rawValue: persisted.paneLayout ?? "") ?? .single
        focusedPaneIndex = min(max(persisted.focusedPaneIndex ?? 0, 0), paneLayout.paneCount - 1)
    }

    func attach(store: AppStore?) {
        browser.store = store
        extraPanes.forEach { $0.store = store }
    }

    func ensureVisiblePanesLoaded() {
        browser.ensureLoaded()
        for pane in extraPanes.prefix(paneLayout.paneCount - 1) { pane.ensureLoaded() }
    }

    var title: String { customTitle ?? browser.title }

    var persisted: PersistedTab {
        PersistedTab(path: browser.directory.path, pinned: pinned, title: customTitle, color: colorName,
                     paneLayout: paneLayout.rawValue, panePaths: extraPanes.map(\.directory.path),
                     focusedPaneIndex: focusedPaneIndex)
    }
}

enum BrowserSheet: Identifiable {
    case newFolder(URL)
    case rename(FileItem)
    case protect([URL])
    case unlock([URL])
    case batchRename([URL])
    case convertImages([URL])
    case reduceFileSize([URL])

    var id: String {
        switch self {
        case .newFolder(let url): return "newFolder-\(url.path)"
        case .rename(let item): return "rename-\(item.url.path)"
        case .protect(let urls): return "protect-" + urls.map(\.path).joined(separator: "|")
        case .unlock(let urls): return "unlock-" + urls.map(\.path).joined(separator: "|")
        case .batchRename(let urls): return "batchRename-" + urls.map(\.path).joined(separator: "|")
        case .convertImages(let urls): return "convertImages-" + urls.map(\.path).joined(separator: "|")
        case .reduceFileSize(let urls): return "reduceFileSize-" + urls.map(\.path).joined(separator: "|")
        }
    }
}

struct PeekState {
    var urls: [URL]
    var index: Int
    var url: URL? { urls.indices.contains(index) ? urls[index] : nil }
}

struct FileConflictPrompt: Identifiable {
    let id = UUID()
    let urls: [URL]
    let conflicts: [URL]
    let destination: URL
    let copy: Bool
}

/// Limits progress callbacks from a file loop to about ten per second.
final class ProgressThrottle: @unchecked Sendable {
    private let lock = NSLock()
    private var last: CFAbsoluteTime = 0

    func shouldEmit(final: Bool) -> Bool {
        let now = CFAbsoluteTimeGetCurrent()
        lock.lock()
        defer { lock.unlock() }
        guard final || now - last >= 0.1 else { return false }
        last = now
        return true
    }
}

struct TransferProgress: Identifiable {
    let id = UUID()
    var label: String
    var current: Int
    var total: Int
    var fileName: String
    let cancelFlag: CancellationFlag
}

@MainActor
final class WindowState: ObservableObject {
    @Published var selection: SidebarItem? = .home {
        didSet {
            if oldValue != selection {
                if showSearch { closeSearch() }
                else { searchScope = isBrowsingFolder ? .currentFolder : .all }
            }
        }
    }
    @Published var previousSelection: SidebarItem = .home
    @Published var tabs: [TabModel] = []
    @Published var activeTabID: UUID?
    @Published var showSidebar = true
    @Published var showPreview = false
    @Published var showSearch = false
    @Published var showGoToFolder = false
    @Published var showConnectServer = false
    @Published var showSaveLayout = false
    @Published var sheet: BrowserSheet?
    @Published var quickLookURL: URL?
    /// Items the Quick Look panel can step through with the arrow keys.
    @Published var quickLookItems: [URL] = []
    @Published var peekState: PeekState?
    @Published var errorMessage: String?
    @Published var undoJournal: [FileJournalEntry] = []
    @Published var statusMessage: String?
    /// The status message whose operation `undoJournal` can undo; the toast
    /// offers Undo only for that message.
    @Published var undoableMessage: String?
    @Published var searchTerm = ""
    @Published var searchScope: SearchScope = .all
    @Published var searchFocusRequest = UUID()
    @Published var searchAction: SearchAction?
    @Published var showNewWorkspace = false
    @Published var tidyTargetURL: URL?
    @Published var pendingConflict: FileConflictPrompt?
    @Published var transferProgress: TransferProgress?

    // Used only by the header when the last tab has been closed.
    private let fallbackBrowser: BrowserModel
    var paneLayout: PaneLayout { activeTab?.paneLayout ?? .single }
    var focusedPaneIndex: Int {
        get { activeTab?.focusedPaneIndex ?? 0 }
        set {
            guard let tab = activeTab else { return }
            let index = min(max(newValue, 0), tab.paneLayout.paneCount - 1)
            guard tab.focusedPaneIndex != index else { return }
            objectWillChange.send()
            tab.focusedPaneIndex = index
            syncFocusedLocation()
            persistTabs()
        }
    }
    weak var store: AppStore?
    private var clipboard: (urls: [URL], cut: Bool)?
    private var restored = false

    init(initialDirectory: URL = FileManager.default.homeDirectoryForCurrentUser, autoLoad: Bool = true) {
        let home = initialDirectory
        let first = TabModel(directory: home, autoLoad: autoLoad)
        tabs = [first]
        activeTabID = first.id
        fallbackBrowser = BrowserModel(directory: home, autoLoad: false)
        configureTab(first)
    }

    var dualPane: Bool {
        get { paneLayout != .single }
        set { setPaneLayout(newValue ? .dualHorizontal : .single) }
    }

    var activeTab: TabModel? {
        tabs.first { $0.id == activeTabID } ?? tabs.first
    }

    var activeBrowser: BrowserModel? { activeTab?.browser }

    var orderedTabs: [TabModel] {
        tabs.filter(\.pinned) + tabs.filter { !$0.pinned }
    }

    func browser(at paneIndex: Int) -> BrowserModel {
        guard let tab = activeTab else { return fallbackBrowser }
        if paneIndex <= 0 { return tab.browser }
        return tab.extraPanes[min(paneIndex - 1, tab.extraPanes.count - 1)]
    }

    var focusedBrowser: BrowserModel {
        if paneLayout == .single || focusedPaneIndex == 0 {
            return activeBrowser ?? fallbackBrowser
        }
        return browser(at: min(focusedPaneIndex, paneLayout.paneCount - 1))
    }

    var otherBrowser: BrowserModel {
        let count = paneLayout.paneCount
        guard count > 1 else { return browser(at: 1) }
        let next = (focusedPaneIndex + 1) % count
        return browser(at: next)
    }

    func setPaneLayout(_ layout: PaneLayout) {
        if activeTab == nil { newTab() }
        guard let tab = activeTab else { return }
        objectWillChange.send()
        tab.paneLayout = layout
        if tab.focusedPaneIndex >= layout.paneCount { tab.focusedPaneIndex = 0 }
        if isBrowsingFolder { tab.ensureVisiblePanesLoaded(); syncFocusedLocation() }
        persistTabs()
    }

    func ensureActivePanesLoaded() {
        activeTab?.ensureVisiblePanesLoaded()
    }

    private func syncFocusedLocation() {
        guard isBrowsingFolder, activeTab != nil else { return }
        let url = focusedBrowser.directory
        updateSidebarSelection(for: url)
        store?.lastFolder = url.path
    }

    func cyclePaneFocus() {
        guard paneLayout.paneCount > 1 else { return }
        focusedPaneIndex = (focusedPaneIndex + 1) % paneLayout.paneCount
    }

    func saveCurrentLayout(named name: String) {
        guard let store else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let paths = (0..<paneLayout.paneCount).map { browser(at: $0).directory.path }
        store.savedLayouts.append(SavedLayout(name: trimmed, layoutMode: paneLayout.rawValue, paths: paths))
        statusMessage = L("Saved layout “\(trimmed)”")
    }

    func applySavedLayout(_ layout: SavedLayout) {
        let mode = PaneLayout(rawValue: layout.layoutMode) ?? .dualHorizontal
        if activeTab == nil { newTab() }
        setPaneLayout(mode)
        for (idx, path) in layout.paths.enumerated() where idx < mode.paneCount {
            let url = URL(fileURLWithPath: path)
            let pane = browser(at: idx)
            Task {
                guard await Task.detached(operation: { FileManager.default.fileExists(atPath: path) }).value else { return }
                pane.navigate(to: url)
                persistLayout()
            }
        }
        showBrowser()
        persistLayout()
    }

    func persistLayout() { persistTabs() }

    private func configureTab(_ tab: TabModel) {
        tab.attach(store: store)
        for browser in [tab.browser] + tab.extraPanes {
            browser.onDirectoryChanged = { [weak self] changed in
                guard let self else { return }
                if changed === self.focusedBrowser, self.isBrowsingFolder {
                    self.updateSidebarSelection(for: changed.directory)
                    self.store?.lastFolder = changed.directory.path
                }
                self.persistTabs()
            }
        }
    }

    func attach(store: AppStore) {
        self.store = store
        showPreview = store.showPreviewByDefault
        for tab in tabs { configureTab(tab) }
        fallbackBrowser.store = store
        restoreTabsIfNeeded()
    }

    // MARK: - Persistence

    func restoreTabsIfNeeded() {
        guard !restored, let store else { return }
        restored = true
        guard store.restoreTabs, !store.persistedTabs.isEmpty else { return }
        var restoredTabs: [TabModel] = []
        let selectedIndex = min(max(store.activeTabIndex ?? 0, 0), store.persistedTabs.count - 1)
        var selectedID: UUID?
        for (index, persisted) in store.persistedTabs.enumerated() {
            // Keep offline drives and protected folders in the session. Do not
            // probe inactive tabs (and request permission) at startup.
            guard persisted.path.hasPrefix("/") else { continue }
            let tab = TabModel(persisted: persisted)
            configureTab(tab)
            restoredTabs.append(tab)
            if index == selectedIndex { selectedID = tab.id }
        }
        guard !restoredTabs.isEmpty else { return }
        tabs = restoredTabs
        activeTabID = selectedID ?? restoredTabs[0].id
        if store.openLastFolderOnLaunch, let tab = activeTab {
            selection = sidebarItem(for: focusedBrowser.directory)
            tab.ensureVisiblePanesLoaded()
        }
        persistTabs()
    }

    func persistTabs() {
        guard let store else { return }
        let newTabs = orderedTabs.map(\.persisted)
        if store.persistedTabs != newTabs {
            store.persistedTabs = newTabs
        }
        let newIdx = activeTab.flatMap { active in orderedTabs.firstIndex(where: { $0.id == active.id }) }
        if store.activeTabIndex != newIdx {
            store.activeTabIndex = newIdx
        }
    }

    func moveTab(dragged: UUID?, before target: UUID) {
        moveTab(dragged: dragged, target: target, edge: nil)
    }

    func moveTab(dragged: UUID?, target: UUID, edge: SidebarInsertionEdge?) {
        guard let dragged, dragged != target,
              let source = tabs.first(where: { $0.id == dragged }),
              let destination = tabs.first(where: { $0.id == target }),
              source.pinned == destination.pinned else { return }
        let order = orderedTabs.map { $0.id.uuidString }
        let moved: [String]
        if let edge {
            moved = SidebarOrdering.insert(order, source: dragged.uuidString, at: SidebarInsertion(row: target.uuidString, edge: edge))
        } else {
            // Preserve the existing horizontal tab-strip drag behaviour.
            moved = SidebarOrdering.move(order, source: dragged.uuidString, target: target.uuidString)
        }
        guard moved != order else { return }
        let previous = tabs
        tabs = moved.compactMap { id in previous.first(where: { $0.id.uuidString == id }) }
        persistTabs()
    }

    func cycleTab(by offset: Int) {
        let ordered = orderedTabs
        guard !ordered.isEmpty else { return }
        let current = ordered.firstIndex(where: { $0.id == activeTabID }) ?? 0
        let next = ((current + offset) % ordered.count + ordered.count) % ordered.count
        activateTab(ordered[next].id)
    }

    func focusSearch() {
        if !showSearch {
            searchScope = isBrowsingFolder ? .currentFolder : .all
        }
        showSearch = true
        searchFocusRequest = UUID()
    }

    func closeSearch() {
        showSearch = false
        searchTerm = ""
        searchScope = isBrowsingFolder ? .currentFolder : .all
    }

    var isBrowsingFolder: Bool {
        switch selection {
        case .folder, .location, .trash, .network: return true
        default: return false
        }
    }

    // MARK: - Tabs

    func newTab(directory: URL? = nil) {
        let dir = directory ?? focusedBrowser.directory
        let tab = TabModel(directory: dir)
        configureTab(tab)
        tabs.append(tab)
        activateTab(tab.id)
    }

    /// Opens a copy of a tab next to it: same folders, panes and view options.
    /// The copy of a pinned tab is not pinned, so it can be closed right away.
    func duplicateTab(_ id: UUID) {
        guard let source = tabs.first(where: { $0.id == id }) else { return }
        var persisted = source.persisted
        persisted.pinned = false
        let copy = TabModel(persisted: persisted)
        for (from, to) in zip([source.browser] + source.extraPanes, [copy.browser] + copy.extraPanes) {
            to.copyViewOptions(from: from)
        }
        configureTab(copy)
        let index = source.pinned
            ? tabs.firstIndex { !$0.pinned }
            : tabs.firstIndex { $0.id == id }.map { $0 + 1 }
        tabs.insert(copy, at: index ?? tabs.count)
        activateTab(copy.id)
    }

    func togglePin(_ id: UUID) {
        guard let tab = tabs.first(where: { $0.id == id }) else { return }
        // Pinning changes the order of the tabs, which the tab bar reads from here.
        objectWillChange.send()
        tab.pinned.toggle()
        persistTabs()
    }

    func activateTab(_ id: UUID) {
        guard let tab = tabs.first(where: { $0.id == id }) else { return }
        closeSearch()
        activeTabID = id
        selection = sidebarItem(for: focusedBrowser.directory)
        tab.ensureVisiblePanesLoaded()
        store?.lastFolder = focusedBrowser.directory.path
        persistTabs()
    }

    func closeTab(_ id: UUID) {
        guard let index = tabs.firstIndex(where: { $0.id == id }), !tabs[index].pinned else { return }
        // Choose the next tab in visual order, including pinned tabs, before
        // removing the current tab. Closing a background tab never activates it.
        let visible = orderedTabs.map(\.id)
        let visibleIndex = visible.firstIndex(of: id) ?? 0
        let next = visible.dropFirst(visibleIndex + 1).first ?? visible.prefix(visibleIndex).last
        let wasActive = activeTabID == id
        tabs.remove(at: index)
        if wasActive {
            if let next { activateTab(next) }
            else {
                closeSearch()
                activeTabID = nil
                focusedPaneIndex = 0
                selection = .home
            }
        }
        persistTabs()
    }

    func closeActiveTab() {
        if let id = activeTabID { closeTab(id) }
    }

    // MARK: - Navigation

    func sidebarItem(for url: URL) -> SidebarItem {
        let path = url.standardizedFileURL.path
        if path == store?.trashURL.standardizedFileURL.path { return .trash }
        if store?.customLocationPaths.contains(path) == true { return .location(path) }
        return .folder(path)
    }

    // A directory can have multiple sidebar destinations (for example a custom
    // Location and a Favourite). Keep the explicitly selected destination when
    // the browser reports that same directory, rather than selecting its alias.
    func updateSidebarSelection(for url: URL) {
        let path = url.standardizedFileURL.path
        let currentPath: String?
        switch selection {
        case .folder(let p), .location(let p): currentPath = p
        case .trash: currentPath = store?.trashURL.path
        case .network(let id): currentPath = store?.networkServers.first(where: { $0.id == id })?.mountPath
        default: currentPath = nil
        }
        if let currentPath, URL(fileURLWithPath: currentPath).standardizedFileURL.path == path { return }
        selection = sidebarItem(for: url)
    }

    func showBrowser() {
        switch selection {
        case .folder, .location, .trash, .network:
            break
        default:
            if let tab = activeTab {
                selection = sidebarItem(for: focusedBrowser.directory)
                tab.ensureVisiblePanesLoaded()
            }
            else { newTab() }
        }
    }

    func openFolder(_ url: URL) {
        closeSearch()
        if activeBrowser == nil {
            newTab(directory: url)
        }
        focusedBrowser.navigate(to: url)
        updateSidebarSelection(for: url)
        store?.lastFolder = url.path
        ensureActivePanesLoaded()
        persistTabs()
    }

    func openMarkdown(_ url: URL) {
        if case .markdown = selection {
            // keep existing previousSelection
        } else {
            previousSelection = selection ?? .home
        }
        store?.addRecent(url)
        selection = .markdown(url)
    }

    func closeMarkdown() {
        selection = previousSelection
    }

    func tidyFolder(_ url: URL) {
        tidyTargetURL = url
        selection = .smartDownloads
    }

    func protect(_ urls: [URL]) {
        let eligible = urls.filter { $0.isFileURL && !ProtectedArchive.isProtected($0) }
        guard !eligible.isEmpty else { return }
        peekState = nil
        quickLookURL = nil
        sheet = .protect(eligible)
    }

    func unlock(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        peekState = nil
        quickLookURL = nil
        sheet = .unlock(urls)
    }

    private var openRequest = UUID()

    /// Whether an item is a folder is usually known from the listing; if not, the
    /// disk is asked in the background, since a network drive may take a while.
    @discardableResult
    func open(_ urls: [URL], in source: BrowserModel? = nil) -> Task<Void, Never>? {
        let locked = urls.filter(ProtectedArchive.isProtected)
        if !locked.isEmpty { unlock(locked); return nil }
        let request = UUID()
        openRequest = request
        let listed = source ?? focusedBrowser
        let known = urls.compactMap { url in listed.item(for: url).map { (url, $0.isBrowsable) } }
        if known.count == urls.count { open(known, in: source); return nil }
        return Task {
            let checked = await Task.detached(priority: .userInitiated) { urls.map { ($0, $0.isBrowsableDirectory) } }.value
            // Something else was opened in the meantime.
            guard openRequest == request else { return }
            open(checked, in: source)
        }
    }

    private func open(_ items: [(url: URL, isFolder: Bool)], in source: BrowserModel?) {
        for (url, isFolder) in items {
            if isFolder {
                if let source, let index = (0..<paneLayout.paneCount).first(where: { browser(at: $0) === source }),
                   isBrowsingFolder {
                    focusedPaneIndex = index
                    source.navigate(to: url)
                } else {
                    openFolder(url)
                }
            } else if url.pathExtension.lowercased() == "md" || url.pathExtension.lowercased() == "markdown" {
                openMarkdown(url)
            } else {
                NSWorkspace.shared.openInBackground(url)
                store?.addRecent(url)
            }
        }
    }

    func quickLookSelection() {
        if let url = focusedBrowser.selection.first { quickLook(url, in: focusedBrowser) }
    }

    /// Opens the native macOS Quick Look panel. With a browser, the panel can
    /// step through that folder's other (unprotected) items.
    func quickLook(_ url: URL, in browser: BrowserModel? = nil) {
        if ProtectedArchive.isProtected(url) { unlock([url]); return }
        var items = browser?.items.map(\.url).filter { !ProtectedArchive.isProtected($0) } ?? []
        if let match = items.first(where: { $0 == url || $0.standardizedFileURL == url.standardizedFileURL }) {
            quickLookItems = items
            quickLookURL = match
        } else {
            items = [url]
            quickLookItems = items
            quickLookURL = url
        }
    }

    /// Space bar preview, routed by the "Quick preview" setting.
    func quickPreview(url: URL, in browser: BrowserModel) {
        if store?.nativeQuickPreview == true { quickLook(url, in: browser) }
        else { peek(url: url, in: browser) }
    }

    func peek(url: URL, in browser: BrowserModel) {
        if ProtectedArchive.isProtected(url) { unlock([url]); return }
        let urls = browser.visibleItems.map(\.url)
        let normalized = url.standardizedFileURL
        if let index = urls.firstIndex(where: { $0.standardizedFileURL == normalized }) {
            peekState = PeekState(urls: urls, index: index)
        } else {
            peekState = PeekState(urls: [url], index: 0)
        }
    }

    func swapPanes() {
        guard paneLayout != .single else { return }
        let active = focusedBrowser
        let other = otherBrowser
        let a = active.directory
        active.navigate(to: other.directory)
        other.navigate(to: a)
        persistLayout()
    }

    /// The folder Open in Terminal and Open in Editor act on: a single selected
    /// folder, the folder holding the selection (in column view it can be deeper
    /// than the pane's own folder), or the folder being shown.
    nonisolated static func toolFolder(selection: Set<URL>, directory: URL, isFolder: (URL) -> Bool) -> URL {
        if selection.count == 1, let url = selection.first, isFolder(url) { return url }
        let parents = Set(selection.map { $0.deletingLastPathComponent().standardizedFileURL.path })
        guard parents.count == 1, let parent = parents.first else { return directory }
        return URL(fileURLWithPath: parent, isDirectory: true)
    }

    /// `toolFolder` for the active pane. A selection nobody can see doesn't count.
    var currentToolFolder: URL {
        let browser = focusedBrowser
        return isBrowsingFolder && !showSearch ? browser.toolFolder : browser.directory
    }

    private func openFolder(_ dir: URL, with app: URL, named name: String) {
        Task {
            guard await Task.detached(operation: { FileManager.default.fileExists(atPath: dir.path) }).value else {
                errorMessage = L("“\(dir.labelName)” no longer exists.")
                return
            }
            do {
                _ = try await NSWorkspace.shared.open([dir], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
            } catch {
                let reason = error.localizedDescription
                errorMessage = L("Couldn’t open “\(dir.labelName)” in \(name): \(reason)")
            }
        }
    }

    func openInTerminal(directory: URL? = nil) {
        let dir = directory ?? currentToolFolder
        let name = store?.terminalApp ?? "Terminal"
        let app = store?.appURL(named: name) ?? URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
        openFolder(dir, with: app, named: name)
    }

    func openInEditor(directory: URL? = nil) {
        let dir = directory ?? currentToolFolder
        let installed = store?.installedApps(named: AppStore.editorCandidates) ?? []
        let name = store?.editorApp ?? installed.first ?? "Xcode"
        guard let app = store?.appURL(named: name) else {
            statusMessage = L("No editor found. Pick one in Settings › General.")
            return
        }
        openFolder(dir, with: app, named: name)
    }

    /// Opens files in the editor chosen in Settings (TextEdit when there is none),
    /// for files whose normal "open" does something else, such as running a script.
    func editFiles(_ urls: [URL]) {
        let installed = store?.installedApps(named: AppStore.editorCandidates) ?? []
        let name = store?.editorApp ?? installed.first
        let app = name.flatMap { store?.appURL(named: $0) } ?? URL(fileURLWithPath: "/System/Applications/TextEdit.app")
        NSWorkspace.shared.open(urls, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            if error != nil { Task { @MainActor in NSSound.beep() } }
        }
    }

    // MARK: - File operations

    func copySelection() {
        let urls = Array(focusedBrowser.selection)
        guard !urls.isEmpty else { return }
        clipboard = (urls, false)
        statusMessage = L("Copied \(urls.count) item\(L10n.s(urls.count))")
    }

    func cutSelection() {
        let urls = Array(focusedBrowser.selection)
        guard !urls.isEmpty else { return }
        clipboard = (urls, true)
        statusMessage = L("Cut \(urls.count) item\(L10n.s(urls.count))")
    }

    func paste(into folder: URL? = nil) {
        guard let clip = clipboard else { return }
        // A cut clipboard is cleared by `transfer` once the move has happened,
        // so cancelling a conflict prompt keeps it.
        transfer(clip.urls, to: folder ?? focusedBrowser.directory, copy: !clip.cut)
    }

    func trashSelection() {
        trash(urls: Array(focusedBrowser.selection))
    }

    func trash(urls: [URL]) {
        guard !urls.isEmpty else { return }
        perform {
            do {
                let journal = try FileOps.trash(urls)
                let message = L("Moved \(journal.count) item\(L10n.s(journal.count)) to Trash")
                if !journal.isEmpty {
                    await MainActor.run { self.undoJournal = journal; self.undoableMessage = message }
                }
                return message
            } catch let partial as TrashBatchError {
                if !partial.journal.isEmpty { await MainActor.run { self.undoJournal = partial.journal } }
                throw partial
            }
        }
    }

    func undoLast() {
        let journal = undoJournal
        guard !journal.isEmpty else { return }
        // Claim the journal first so a second Undo cannot replay the same steps.
        undoJournal = []
        undoableMessage = nil
        perform {
            do {
                try FileOps.undo(journal)
            } catch let partial as UndoBatchError {
                await MainActor.run {
                    self.restoreNotes(partial.undone)
                    if self.undoJournal.isEmpty { self.undoJournal = partial.remaining }
                }
                throw partial
            }
            await MainActor.run { self.restoreNotes(journal) }
            return L("Undid last action (\(journal.itemCount) item\(L10n.s(journal.itemCount)))")
        }
    }

    func compressSelection() {
        compress(urls: Array(focusedBrowser.selection))
    }

    func compress(urls: [URL]) {
        guard !urls.isEmpty else { return }
        perform {
            let archives = try FileOps.compress(urls)
            return L("Created \(archives.count) archive\(L10n.s(archives.count))")
        }
    }

    func copyToClipboard(urls: [URL], cut: Bool) {
        guard !urls.isEmpty else { return }
        clipboard = (urls, cut)
        statusMessage = cut ? L("Cut \(urls.count) item\(L10n.s(urls.count))") : L("Copied \(urls.count) item\(L10n.s(urls.count))")
    }

    func extractSelection() {
        let urls = focusedBrowser.selectedItems.filter { $0.ext == "zip" }.map(\.url)
        guard !urls.isEmpty else { return }
        perform {
            for url in urls { _ = try FileOps.extract(url) }
            return L("Extracted \(urls.count) archive\(L10n.s(urls.count))")
        }
    }

    func copyToOtherPane(move: Bool) {
        guard paneLayout != .single else { return }
        let urls = Array(focusedBrowser.selection)
        guard !urls.isEmpty else { return }
        let dest = otherBrowser.directory
        transfer(urls, to: dest, copy: !move)
    }

    func drop(_ urls: [URL], onto destination: URL, copy: Bool = false) {
        Task {
            let (dir, sources) = await Task.detached(priority: .userInitiated) { () -> (URL, [URL]) in
                let dir = destination.isBrowsableDirectory ? destination : destination.deletingLastPathComponent()
                let target = dir.standardizedFileURL
                return (dir, urls.filter { $0.deletingLastPathComponent().standardizedFileURL != target })
            }.value
            guard !sources.isEmpty else { return }
            transfer(sources, to: dir, copy: copy)
        }
    }

    func transfer(_ urls: [URL], to destination: URL, copy: Bool, resolution: ConflictResolution? = nil) {
        guard let chosen = resolution else {
            Task {
                let conflicts = await Task.detached(priority: .userInitiated) {
                    FileOps.detectConflicts(urls: urls, destination: destination)
                }.value
                if conflicts.isEmpty { transfer(urls, to: destination, copy: copy, resolution: .keepBoth) }
                else { pendingConflict = FileConflictPrompt(urls: urls, conflicts: conflicts, destination: destination, copy: copy) }
            }
            return
        }
        let cancelFlag = CancellationFlag()
        let label = copy ? L("Copying to \(destination.labelName)") : L("Moving to \(destination.labelName)")
        transferProgress = TransferProgress(label: label, current: 0, total: urls.count, fileName: "", cancelFlag: cancelFlag)

        let throttle = ProgressThrottle()
        Task {
            // Another transfer may have replaced the banner; only touch our own.
            let finish = { if self.transferProgress?.cancelFlag === cancelFlag { self.transferProgress = nil } }
            let record: @MainActor ([FileJournalEntry], String?) -> Void = { journal, message in
                guard !journal.isEmpty else { return }
                self.undoJournal = journal
                self.undoableMessage = message
                guard !copy else { return }
                self.moveNotes(journal)
                if let clip = self.clipboard, clip.cut, Set(clip.urls) == Set(urls) { self.clipboard = nil }
            }
            do {
                let message = try await Task.detached(priority: .userInitiated) { () -> String in
                    let onProgress: (Int, Int, String) -> Void = { current, total, name in
                        guard throttle.shouldEmit(final: current == total) else { return }
                        Task { @MainActor in
                            guard var progress = self.transferProgress, progress.cancelFlag === cancelFlag,
                                  current >= progress.current else { return }
                            progress.current = current
                            progress.total = total
                            progress.fileName = name
                            self.transferProgress = progress
                        }
                    }
                    if copy {
                        let journal = try FileOps.copy(urls, to: destination, resolution: chosen, cancelFlag: cancelFlag, onProgress: onProgress)
                        let message = L("Copied \(journal.itemCount) item\(L10n.s(journal.itemCount)) to \(destination.displayName)")
                        await record(journal, message)
                        return message
                    } else {
                        let journal = try FileOps.move(urls, to: destination, resolution: chosen, cancelFlag: cancelFlag, onProgress: onProgress)
                        let message = L("Moved \(journal.itemCount) item\(L10n.s(journal.itemCount)) to \(destination.displayName)")
                        await record(journal, message)
                        return message
                    }
                }.value
                finish()
                statusMessage = message
                await reloadAllPanes()
            } catch FileOpsError.cancelled {
                finish()
                statusMessage = L("Transfer cancelled")
                await reloadAllPanes()
            } catch let partial as TransferBatchError {
                finish()
                if partial.isCancellation {
                    let count = partial.journal.itemCount
                    let message = L("Transfer cancelled after \(count) item\(L10n.s(count))")
                    record(partial.journal, message)
                    statusMessage = message
                } else {
                    record(partial.journal, nil)
                    errorMessage = partial.localizedDescription
                }
                await reloadAllPanes()
            } catch {
                finish()
                errorMessage = error.localizedDescription
                await reloadAllPanes()
            }
        }
    }

    func languageChanged() {
        for tab in tabs {
            for browser in [tab.browser] + tab.extraPanes { browser.languageChanged() }
        }
    }

    func reloadAllPanes() async {
        guard let tab = activeTab else { return }
        let browsers = [tab.browser] + Array(tab.extraPanes.prefix(tab.paneLayout.paneCount - 1))
        for browser in browsers { await browser.reload() }
    }

    private func moveNotes(_ journal: [FileJournalEntry]) {
        guard let store else { return }
        for entry in journal {
            store.moveNote(from: entry.from.path, to: entry.to.path)
        }
    }

    /// Newest first, so a moved folder's note leaves before the replaced one returns.
    private func restoreNotes(_ journal: [FileJournalEntry]) {
        guard let store else { return }
        for entry in journal.reversed() where entry.kind != .copied {
            store.moveNote(from: entry.to.path, to: entry.from.path)
        }
    }

    func perform(_ operation: @escaping () async throws -> String) {
        Task {
            do {
                let message = try await Task.detached(priority: .userInitiated) { try await operation() }.value
                statusMessage = message
                await reloadAllPanes()
            } catch {
                errorMessage = error.localizedDescription
                await reloadAllPanes()
            }
        }
    }
}
