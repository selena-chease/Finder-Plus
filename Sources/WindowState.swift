import Foundation
import SwiftUI
import AppKit

enum SidebarItem: Hashable {
    case home
    case bookmarks
    case webBookmarks
    case webBookmarksFavourites
    case smartDownloads
    case smartClean
    case packages
    case aiAgents
    case aboutMac
    case workspace(UUID)
    case folder(String)
    case location(String)
    case trash
    case network(UUID)
    case tag(String)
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
    @Published var pinned = false
    @Published var customTitle: String?
    @Published var colorName: String?

    init(directory: URL, autoLoad: Bool = true) {
        browser = BrowserModel(directory: directory, autoLoad: autoLoad)
    }

    var title: String { customTitle ?? browser.title }

    var persisted: PersistedTab {
        PersistedTab(path: browser.directory.path, pinned: pinned, title: customTitle, color: colorName)
    }
}

enum BrowserSheet: Identifiable {
    case newFolder(URL)
    case rename(FileItem)
    case markdown(URL)
    case protect([URL])
    case unlock([URL])

    var id: String {
        switch self {
        case .newFolder(let url): return "newFolder-\(url.path)"
        case .rename(let item): return "rename-\(item.url.path)"
        case .markdown(let url): return "markdown-\(url.path)"
        case .protect(let urls): return "protect-" + urls.map(\.path).joined(separator: "|")
        case .unlock(let urls): return "unlock-" + urls.map(\.path).joined(separator: "|")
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
    @Published var paneLayout: PaneLayout = .single
    @Published var focusedPaneIndex = 0
    @Published var showSidebar = true
    @Published var showPreview = false
    @Published var showSearch = false
    @Published var showGoToFolder = false
    @Published var showConnectServer = false
    @Published var showSaveLayout = false
    @Published var sheet: BrowserSheet?
    @Published var quickLookURL: URL?
    @Published var peekState: PeekState?
    @Published var errorMessage: String?
    @Published var undoJournal: [(from: URL, to: URL)] = []
    @Published var statusMessage: String?
    @Published var draggedTabID: UUID?
    @Published var searchTerm = ""
    @Published var searchScope: SearchScope = .all
    @Published var searchFocusRequest = UUID()
    @Published var searchAction: SearchAction?
    @Published var showNewWorkspace = false
    @Published var tidyTargetURL: URL?
    @Published var pendingConflict: FileConflictPrompt?
    @Published var transferProgress: TransferProgress?

    /// Extra panes (index 0 corresponds to pane 1, index 1 to pane 2, index 2 to pane 3).
    let extraPanes: [BrowserModel]
    weak var store: AppStore?
    private var clipboard: (urls: [URL], cut: Bool)?
    private var restored = false

    init(initialDirectory: URL = FileManager.default.homeDirectoryForCurrentUser, autoLoad: Bool = true) {
        let home = initialDirectory
        let first = TabModel(directory: home, autoLoad: autoLoad)
        tabs = [first]
        activeTabID = first.id
        extraPanes = [
            BrowserModel(directory: home, autoLoad: false),
            BrowserModel(directory: home, autoLoad: false),
            BrowserModel(directory: home, autoLoad: false),
        ]
    }

    var dualPane: Bool {
        get { paneLayout != .single }
        set { setPaneLayout(newValue ? .dualHorizontal : .single) }
    }

    var focusedSecondary: Bool {
        get { focusedPaneIndex > 0 }
        set { focusedPaneIndex = newValue ? 1 : 0 }
    }

    var secondary: BrowserModel { extraPanes[0] }

    var activeTab: TabModel? {
        tabs.first { $0.id == activeTabID } ?? tabs.first
    }

    var activeBrowser: BrowserModel? { activeTab?.browser }

    var orderedTabs: [TabModel] {
        tabs.filter(\.pinned) + tabs.filter { !$0.pinned }
    }

    func browser(at paneIndex: Int) -> BrowserModel {
        if paneIndex == 0 { return activeBrowser ?? extraPanes[0] }
        let idx = min(max(paneIndex - 1, 0), extraPanes.count - 1)
        return extraPanes[idx]
    }

    var focusedBrowser: BrowserModel {
        if paneLayout == .single || focusedPaneIndex == 0 {
            return activeBrowser ?? extraPanes[0]
        }
        return browser(at: min(focusedPaneIndex, paneLayout.paneCount - 1))
    }

    var otherBrowser: BrowserModel {
        let count = paneLayout.paneCount
        guard count > 1 else { return extraPanes[0] }
        let next = (focusedPaneIndex + 1) % count
        return browser(at: next)
    }

    func setPaneLayout(_ layout: PaneLayout) {
        paneLayout = layout
        if focusedPaneIndex >= layout.paneCount {
            focusedPaneIndex = 0
        }
        if layout.paneCount > 1 {
            for idx in 0..<(layout.paneCount - 1) {
                extraPanes[idx].ensureLoaded()
            }
        }
        persistLayout()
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
        statusMessage = "Saved layout “\(trimmed)”"
    }

    func applySavedLayout(_ layout: SavedLayout) {
        let mode = PaneLayout(rawValue: layout.layoutMode) ?? .dualHorizontal
        paneLayout = mode
        for (idx, path) in layout.paths.enumerated() where idx < mode.paneCount {
            let url = URL(fileURLWithPath: path)
            guard FileManager.default.fileExists(atPath: path) else { continue }
            browser(at: idx).navigate(to: url)
        }
        focusedPaneIndex = 0
        showBrowser()
        persistLayout()
    }

    func persistLayout() {
        guard let store else { return }
        if store.paneLayout != paneLayout.rawValue {
            store.paneLayout = paneLayout.rawValue
        }
        let paths = extraPanes.map(\.directory.path)
        if store.persistedPanePaths != paths {
            store.persistedPanePaths = paths
        }
    }

    func attach(store: AppStore) {
        self.store = store
        showPreview = store.showPreviewByDefault
        for tab in tabs { tab.browser.store = store }
        for pane in extraPanes { pane.store = store }
        restoreTabsIfNeeded()
        restoreLayoutIfNeeded()
    }

    // MARK: - Persistence

    func restoreLayoutIfNeeded() {
        guard let store else { return }
        if let savedMode = PaneLayout(rawValue: store.paneLayout) {
            paneLayout = savedMode
        }
        let fm = FileManager.default
        for (idx, path) in store.persistedPanePaths.enumerated() where idx < extraPanes.count {
            if fm.fileExists(atPath: path) {
                extraPanes[idx].navigate(to: URL(fileURLWithPath: path), recordHistory: false)
            }
        }
    }

    func restoreTabsIfNeeded() {
        guard !restored, let store else { return }
        restored = true
        guard store.restoreTabs, !store.persistedTabs.isEmpty else { return }
        let fm = FileManager.default
        var restoredTabs: [TabModel] = []
        for persisted in store.persistedTabs {
            guard fm.fileExists(atPath: persisted.path) else { continue }
            let tab = TabModel(directory: URL(fileURLWithPath: persisted.path))
            tab.pinned = persisted.pinned
            tab.customTitle = persisted.title
            tab.colorName = persisted.color
            tab.browser.store = store
            restoredTabs.append(tab)
        }
        guard !restoredTabs.isEmpty else { return }
        tabs = restoredTabs
        let index = min(store.activeTabIndex ?? 0, restoredTabs.count - 1)
        activeTabID = restoredTabs[max(0, index)].id
        if store.openLastFolderOnLaunch {
            selection = sidebarItem(for: restoredTabs[max(0, index)].browser.directory)
        }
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
        guard let dragged, dragged != target,
              let source = tabs.first(where: { $0.id == dragged }),
              let destination = tabs.first(where: { $0.id == target }),
              source.pinned == destination.pinned else { return }
        let order = orderedTabs.map { $0.id.uuidString }
        let moved = SidebarOrdering.move(order, source: dragged.uuidString, target: target.uuidString)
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
        let dir = directory ?? activeBrowser?.directory ?? FileManager.default.homeDirectoryForCurrentUser
        let tab = TabModel(directory: dir)
        tab.browser.store = store
        tabs.append(tab)
        activateTab(tab.id)
    }

    func activateTab(_ id: UUID) {
        guard let tab = tabs.first(where: { $0.id == id }) else { return }
        closeSearch()
        activeTabID = id
        focusedPaneIndex = 0
        selection = sidebarItem(for: tab.browser.directory)
        store?.lastFolder = tab.browser.directory.path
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
            focusedPaneIndex = 0
            if let tab = activeTab { selection = sidebarItem(for: tab.browser.directory) }
            else { newTab() }
        }
    }

    func openFolder(_ url: URL) {
        closeSearch()
        if activeBrowser == nil {
            newTab(directory: url)
        }
        guard let browser = activeBrowser else { return }
        browser.navigate(to: url)
        updateSidebarSelection(for: url)
        if focusedPaneIndex != 0 {
            focusedPaneIndex = 0
        }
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

    func open(_ urls: [URL]) {
        let locked = urls.filter(ProtectedArchive.isProtected)
        if !locked.isEmpty { unlock(locked); return }
        for url in urls {
            if url.isBrowsableDirectory {
                openFolder(url)
            } else if url.pathExtension.lowercased() == "md" || url.pathExtension.lowercased() == "markdown" {
                openMarkdown(url)
            } else {
                NSWorkspace.shared.open(url)
                store?.addRecent(url)
            }
        }
    }

    func quickLookSelection() {
        if let url = focusedBrowser.selection.first { quickLook(url) }
    }

    func quickLook(_ url: URL) {
        if ProtectedArchive.isProtected(url) { unlock([url]) }
        else { quickLookURL = url }
    }

    func peek(url: URL, in browser: BrowserModel) {
        if ProtectedArchive.isProtected(url) { unlock([url]); return }
        let urls = browser.items.map(\.url)
        let normalized = url.standardizedFileURL
        if let index = urls.firstIndex(where: { $0.standardizedFileURL == normalized }) {
            peekState = PeekState(urls: urls, index: index)
        } else {
            peekState = PeekState(urls: [url], index: 0)
        }
    }

    func swapPanes() {
        guard paneLayout != .single, let active = activeBrowser else { return }
        let a = active.directory
        let b = extraPanes[0].directory
        active.navigate(to: b)
        extraPanes[0].navigate(to: a)
        persistLayout()
    }

    func openInTerminal(directory: URL? = nil) {
        let dir = directory ?? focusedBrowser.directory
        let name = store?.terminalApp ?? "Terminal"
        let app = store?.appURL(named: name) ?? URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
        NSWorkspace.shared.open([dir], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    }

    func openInEditor(directory: URL? = nil) {
        let dir = directory ?? focusedBrowser.directory
        let installed = store?.installedApps(named: AppStore.editorCandidates) ?? []
        let name = store?.editorApp ?? installed.first ?? "Xcode"
        guard let app = store?.appURL(named: name) else {
            statusMessage = "No editor found. Pick one in Settings › General."
            return
        }
        NSWorkspace.shared.open([dir], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    }

    // MARK: - File operations

    func copySelection() {
        let urls = Array(focusedBrowser.selection)
        guard !urls.isEmpty else { return }
        clipboard = (urls, false)
        statusMessage = "Copied \(urls.count) item\(urls.count == 1 ? "" : "s")"
    }

    func cutSelection() {
        let urls = Array(focusedBrowser.selection)
        guard !urls.isEmpty else { return }
        clipboard = (urls, true)
        statusMessage = "Cut \(urls.count) item\(urls.count == 1 ? "" : "s")"
    }

    func paste() {
        guard let clip = clipboard else { return }
        let dest = focusedBrowser.directory
        transfer(clip.urls, to: dest, copy: !clip.cut)
        if clip.cut { clipboard = nil }
    }

    func trashSelection() {
        trash(urls: Array(focusedBrowser.selection))
    }

    func trash(urls: [URL]) {
        guard !urls.isEmpty else { return }
        perform {
            let journal = try FileOps.trash(urls)
            await MainActor.run { self.undoJournal = journal }
            return "Moved \(journal.count) item\(journal.count == 1 ? "" : "s") to Trash"
        }
    }

    func undoLast() {
        let journal = undoJournal
        guard !journal.isEmpty else { return }
        perform {
            try FileOps.undo(journal)
            await MainActor.run {
                self.moveNotes(journal.map { (from: $0.to, to: $0.from) })
                self.undoJournal = []
            }
            return "Undid last action (\(journal.count) item\(journal.count == 1 ? "" : "s"))"
        }
    }

    func compressSelection() {
        compress(urls: Array(focusedBrowser.selection))
    }

    func compress(urls: [URL]) {
        guard !urls.isEmpty else { return }
        perform {
            let archives = try FileOps.compress(urls)
            return "Created \(archives.count) archive\(archives.count == 1 ? "" : "s")"
        }
    }

    func copyToClipboard(urls: [URL], cut: Bool) {
        guard !urls.isEmpty else { return }
        clipboard = (urls, cut)
        statusMessage = "\(cut ? "Cut" : "Copied") \(urls.count) item\(urls.count == 1 ? "" : "s")"
    }

    func extractSelection() {
        let urls = focusedBrowser.selectedItems.filter { $0.ext == "zip" }.map(\.url)
        guard !urls.isEmpty else { return }
        perform {
            for url in urls { _ = try FileOps.extract(url) }
            return "Extracted \(urls.count) archive\(urls.count == 1 ? "" : "s")"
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
        let dir = destination.isBrowsableDirectory ? destination : destination.deletingLastPathComponent()
        let sources = urls.filter { $0.deletingLastPathComponent().standardizedFileURL != dir.standardizedFileURL }
        guard !sources.isEmpty else { return }
        transfer(sources, to: dir, copy: copy)
    }

    func transfer(_ urls: [URL], to destination: URL, copy: Bool, resolution: ConflictResolution? = nil) {
        if resolution == nil {
            let conflicts = FileOps.detectConflicts(urls: urls, destination: destination)
            if !conflicts.isEmpty {
                pendingConflict = FileConflictPrompt(urls: urls, conflicts: conflicts, destination: destination, copy: copy)
                return
            }
        }
        let chosen = resolution ?? .keepBoth
        let cancelFlag = CancellationFlag()
        let label = copy ? "Copying to \(destination.displayName)" : "Moving to \(destination.displayName)"
        transferProgress = TransferProgress(label: label, current: 0, total: urls.count, fileName: "", cancelFlag: cancelFlag)

        Task {
            do {
                let message = try await Task.detached(priority: .userInitiated) { () -> String in
                    let onProgress: (Int, Int, String) -> Void = { current, total, name in
                        Task { @MainActor in
                            self.transferProgress?.current = current
                            self.transferProgress?.total = total
                            self.transferProgress?.fileName = name
                        }
                    }
                    if copy {
                        let copied = try FileOps.copy(urls, to: destination, resolution: chosen, cancelFlag: cancelFlag, onProgress: onProgress)
                        return "Copied \(copied.count) item\(copied.count == 1 ? "" : "s") to \(destination.displayName)"
                    } else {
                        let journal = try FileOps.move(urls, to: destination, resolution: chosen, cancelFlag: cancelFlag, onProgress: onProgress)
                        await MainActor.run {
                            self.undoJournal = journal
                            self.moveNotes(journal)
                        }
                        return "Moved \(journal.count) item\(journal.count == 1 ? "" : "s") to \(destination.displayName)"
                    }
                }.value
                transferProgress = nil
                statusMessage = message
                await reloadAllPanes()
            } catch FileOpsError.cancelled {
                transferProgress = nil
                statusMessage = "Transfer cancelled"
                await reloadAllPanes()
            } catch {
                transferProgress = nil
                errorMessage = error.localizedDescription
                await reloadAllPanes()
            }
        }
    }

    func reloadAllPanes() async {
        await activeBrowser?.reload()
        if paneLayout != .single {
            for idx in 0..<(paneLayout.paneCount - 1) {
                await extraPanes[idx].reload()
            }
        }
    }

    private func moveNotes(_ journal: [(from: URL, to: URL)]) {
        guard let store else { return }
        for entry in journal {
            store.moveNote(from: entry.from.path, to: entry.to.path)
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
