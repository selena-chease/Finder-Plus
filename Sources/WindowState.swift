import Foundation
import Combine
import QuickLookUI
import SwiftUI
import AppKit

enum SidebarItem: Hashable {
    case home
    case computer
    case smartDownloads
    case smartClean
    case packages
    case aiAgents
    case spaceLens
    case sync
    case aboutMac
    case history
    case airDrop
    case dropArea
    case sharing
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

    /// The name a page is saved under with its tab. Home, folders, the computer page
    /// and tags have none: a tab keeps those in its panes, and Home is not in a tab.
    var pageID: String? {
        switch self {
        case .home, .computer, .folder, .location, .trash, .network, .tag: return nil
        case .smartDownloads: return "tidy"
        case .smartClean: return "clean"
        case .packages: return "packages"
        case .aiAgents: return "agents"
        case .spaceLens: return "spacelens"
        case .sync: return "sync"
        case .aboutMac: return "about"
        case .history: return "history"
        case .airDrop: return "airdrop"
        case .dropArea: return "droparea"
        case .sharing: return "sharing"
        case .allTags: return "tags"
        case .iphone: return "iphone"
        case .vault(let id): return "collection:" + id.uuidString
        case .workspace(let id): return "workspace:" + id.uuidString
        case .markdown(let url): return "markdown:" + url.path
        }
    }

    init?(pageID: String) {
        let parts = pageID.split(separator: ":", maxSplits: 1).map(String.init)
        if parts.count == 2 {
            switch (parts[0], UUID(uuidString: parts[1])) {
            case ("collection", let id?): self = .vault(id)
            case ("workspace", let id?): self = .workspace(id)
            case ("markdown", _) where parts[1].hasPrefix("/"): self = .markdown(URL(fileURLWithPath: parts[1]))
            default: return nil
            }
            return
        }
        let pages: [SidebarItem] = [.smartDownloads, .smartClean, .packages, .aiAgents, .spaceLens, .sync, .aboutMac, .history, .airDrop, .dropArea, .sharing, .allTags, .iphone]
        guard let page = pages.first(where: { $0.pageID == pageID }) else { return nil }
        self = page
    }
}

/// What is searched for in a tab, or on Home.
struct PageSearch: Equatable {
    var isShown = false
    var term = ""
    /// Nil until another one is chosen: the folder on screen, or everything.
    var scope: SearchScope?
    var includesContents = false
    var kind: SearchResult.Kind?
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

/// What the panes added by splitting a tab show.
enum NewPaneLocation: String, CaseIterable {
    /// The same as the pane that was active.
    case duplicate
    /// The computer page, which lists the drives.
    case drives
    /// The top folder of the drive the active pane is on.
    case driveRoot
    /// The folder the tab was opened with, or what the pane showed last.
    case tab

    var label: String {
        switch self {
        case .duplicate: return "Duplicate of the active pane"
        case .drives: return "Computer drives page"
        case .driveRoot: return "Root folder of the current drive"
        case .tab: return "The tab’s original pane"
        }
    }
}

/// What a new tab opens with.
enum NewTabLocation: String, CaseIterable {
    /// The same as the active pane.
    case duplicate
    /// The computer page, which lists the drives.
    case drives

    var label: String {
        switch self {
        case .duplicate: return NewPaneLocation.duplicate.label
        case .drives: return NewPaneLocation.drives.label
        }
    }
}

/// What a new window opens with.
enum NewWindowLocation: String, CaseIterable {
    /// The Home page.
    case home
    /// The computer page, which lists the drives.
    case drives
    case desktop, documents, downloads
    /// A folder the user chose.
    case folder

    var label: String {
        switch self {
        case .home: return "Home"
        case .drives: return NewPaneLocation.drives.label
        case .desktop: return "Desktop"
        case .documents: return "Documents"
        case .downloads: return "Downloads"
        case .folder: return "Choose Folder…"
        }
    }
}

/// How the tabs in the top bar are drawn.
enum TabStyle: String, CaseIterable {
    case glass, finder, legacy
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
    /// Set while two of the panes are compared.
    var comparison: PaneComparison?
    @Published var pinned = false
    @Published var customTitle: String?
    @Published var colorName: String?
    @Published var tagName: String?
    /// The pane that shows the tag, over the folder it showed last.
    var tagPane = 0
    /// A page such as Free Up Space or a workspace. It fills the tab, over the panes.
    @Published var page: SidebarItem?
    /// The folder that the Tidy page is about.
    @Published var tidyFolder: URL?
    /// Where the back button of a Markdown page leads.
    var beforeMarkdown: SidebarItem?
    /// Stays with the tab while another one is on screen.
    @Published var search = PageSearch()
    private weak var store: AppStore?

    /// The page, unless its workspace or collection is gone or its feature is turned off.
    var shownPage: SidebarItem? { page.flatMap { store?.hasPage($0) == false ? nil : $0 } }

    /// The pane that commands act on.
    var focusedPane: BrowserModel {
        let index = min(focusedPaneIndex, paneLayout.paneCount - 1)
        return index <= 0 ? browser : extraPanes[index - 1]
    }

    /// Whether the active pane is at the computer page, above the folder it showed last.
    var showsComputer: Bool {
        get { focusedPane.showsComputer }
        set {
            objectWillChange.send()
            focusedPane.showsComputer = newValue
        }
    }

    /// The tag in the active pane.
    var focusedTag: String? { tagPane == min(focusedPaneIndex, paneLayout.paneCount - 1) ? tagName : nil }
    /// The tag that names the tab, which is called after its first pane.
    var leadingTag: String? { tagPane == 0 && shownPage == nil && !search.isShown ? tagName : nil }

    var symbol: String {
        if search.isShown { return "magnifyingglass" }
        if let page = shownPage { return store?.symbol(of: page) ?? "doc" }
        return leadingTag != nil ? "tag.fill" : browser.showsComputer ? ComputerInfo.symbol : "folder.fill"
    }

    init(directory: URL, autoLoad: Bool = true, panePaths: [String] = [], tagName: String? = nil) {
        self.tagName = tagName
        browser = BrowserModel(directory: directory, autoLoad: tagName == nil ? autoLoad : false)
        extraPanes = (0..<3).map { index in
            let url = panePaths.indices.contains(index)
                ? URL(fileURLWithPath: panePaths[index], isDirectory: true) : directory
            return BrowserModel(directory: url, autoLoad: false)
        }
    }

    convenience init(persisted: PersistedTab) {
        self.init(directory: URL(fileURLWithPath: persisted.path, isDirectory: true),
                  autoLoad: false, panePaths: persisted.panePaths ?? [], tagName: persisted.tagName)
        pinned = persisted.pinned
        customTitle = persisted.title
        colorName = persisted.color
        browser.showsComputer = persisted.showsComputer == true
        for (pane, atComputer) in zip(extraPanes, persisted.panesShowComputer ?? []) { pane.showsComputer = atComputer }
        paneLayout = PaneLayout(rawValue: persisted.paneLayout ?? "") ?? .single
        focusedPaneIndex = min(max(persisted.focusedPaneIndex ?? 0, 0), paneLayout.paneCount - 1)
        // Earlier versions showed the tag over all panes.
        tagPane = min(max(persisted.tagPane ?? focusedPaneIndex, 0), paneLayout.paneCount - 1)
        page = persisted.page.flatMap(SidebarItem.init(pageID:))
        tidyFolder = persisted.tidyPath.map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    func attach(store: AppStore?) {
        self.store = store
        browser.store = store
        extraPanes.forEach { $0.store = store }
    }

    func ensureVisiblePanesLoaded() {
        // The folder behind the computer page or a tag is not on screen.
        for (index, pane) in ([browser] + extraPanes.prefix(paneLayout.paneCount - 1)).enumerated()
        where !pane.showsComputer && (tagName == nil || index != tagPane) { pane.ensureLoaded() }
    }

    var title: String {
        if let customTitle { return customTitle }
        if search.isShown {
            let term = search.term.trimmingCharacters(in: .whitespacesAndNewlines)
            return term.isEmpty ? L("Search") : L("Search “\(term)”")
        }
        if let page = shownPage, let title = store?.title(of: page, tidying: tidyFolder) { return title }
        return leadingTag ?? browser.title
    }

    var persisted: PersistedTab {
        PersistedTab(path: browser.directory.path, pinned: pinned, title: customTitle, color: colorName,
                     paneLayout: paneLayout.rawValue, panePaths: extraPanes.map(\.directory.path),
                     focusedPaneIndex: focusedPaneIndex, tagName: tagName,
                     showsComputer: browser.showsComputer ? true : nil,
                     panesShowComputer: extraPanes.contains(where: \.showsComputer) ? extraPanes.map(\.showsComputer) : nil,
                     tagPane: tagName == nil ? nil : tagPane,
                     page: page?.pageID, tidyPath: page == .smartDownloads ? tidyFolder?.path : nil)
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
    case newFolderWithItems([URL])
    case info([URL])
    case customizeFolder([URL])
    case archiveContents(URL)
    case commit(GitRepository)

    var id: String {
        switch self {
        case .newFolder(let url): return "newFolder-\(url.path)"
        case .rename(let item): return "rename-\(item.url.path)"
        case .protect(let urls): return "protect-" + urls.map(\.path).joined(separator: "|")
        case .unlock(let urls): return "unlock-" + urls.map(\.path).joined(separator: "|")
        case .batchRename(let urls): return "batchRename-" + urls.map(\.path).joined(separator: "|")
        case .convertImages(let urls): return "convertImages-" + urls.map(\.path).joined(separator: "|")
        case .reduceFileSize(let urls): return "reduceFileSize-" + urls.map(\.path).joined(separator: "|")
        case .newFolderWithItems(let urls): return "newFolderWithItems-" + urls.map(\.path).joined(separator: "|")
        case .info(let urls): return "info-" + urls.map(\.path).joined(separator: "|")
        case .customizeFolder(let urls): return "customizeFolder-" + urls.map(\.path).joined(separator: "|")
        case .archiveContents(let url): return "archiveContents-" + url.path
        case .commit(let repository): return "commit-" + repository.root.path
        }
    }
}

/// Takes up and down in the Quick Look panel for as long as it exists.
@MainActor
private final class QuickLookKeys {
    private let monitor: Any?

    init(step: @escaping @MainActor (KeyMove) -> Void) {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.window is QLPreviewPanel, [125, 126].contains(event.keyCode),
                  event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift]) else { return event }
            MainActor.assumeIsolated { step(event.keyCode == 126 ? .up : .down) }
            return nil
        }
    }

    deinit { if let monitor { NSEvent.removeMonitor(monitor) } }
}

struct PeekState {
    var urls: [URL]
    var index: Int
    /// The listing the items come from, whose selection follows the preview.
    weak var browser: BrowserModel?
    var url: URL? { urls.indices.contains(index) ? urls[index] : nil }
}

struct FileConflictPrompt: Identifiable {
    let id = UUID()
    let urls: [URL]
    let conflicts: [URL]
    let destination: URL
    let copy: Bool
    /// Some conflicts are folders whose contents can be combined.
    var canMerge = false
    /// Merge was chosen; `conflicts` are the clashing items inside the folders.
    var merging = false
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

/// One running operation, as the window names it while it runs.
struct WorkingNote: Identifiable, Equatable {
    let id = UUID()
    let text: String
    /// Stops it, for work that can be stopped.
    var cancelFlag: CancellationFlag?

    static func == (one: WorkingNote, other: WorkingNote) -> Bool { one.id == other.id }
}

struct TransferProgress: Identifiable {
    let id = UUID()
    var label: String
    var current: Int
    var total: Int
    var fileName: String
    /// Bytes copied so far; the total is 0 when only items are counted.
    var bytes: Int64 = 0
    var totalBytes: Int64 = 0
    let cancelFlag: CancellationFlag

    /// How full the bar is; nil when the end is not known.
    var fraction: Double? {
        if totalBytes > 0 { return Double(bytes) / Double(totalBytes) }
        return total > 0 ? Double(current) / Double(total) : nil
    }
}

@MainActor
final class WindowState: ObservableObject {
    @Published var selection: SidebarItem? = .home {
        didSet {
            guard oldValue != selection else { return }
            // Another page in the same tab comes from no side.
            if !isActivatingTab { tabDirection = .elsewhere }
            if oldValue == .home { homeSearch = PageSearch() }
            // The tab shows something else now. One that is only brought back keeps its search.
            if selection != .home, !isActivatingTab { closeSearch() }
            switch selection ?? .home {
            case .home: break
            case .tag(let name):
                activeTab?.page = nil
                ensureTagTab(name)
            case .computer:
                activeTab?.page = nil
                ensureComputerTab()
            case .folder, .location, .trash, .network:
                if let tab = activeTab, tab.page != nil || tab.showsComputer || tab.focusedTag != nil {
                    tab.page = nil
                    if tab.focusedTag != nil { tab.tagName = nil }
                    tab.showsComputer = false
                    tab.ensureVisiblePanesLoaded()
                    persistTabs()
                }
            case .smartDownloads, .smartClean, .packages, .aiAgents, .spaceLens, .sync, .aboutMac, .history, .airDrop, .dropArea, .sharing,
                 .vault, .workspace, .allTags, .iphone, .markdown:
                ensurePageTab()
            }
            if !isNavigatingHistory, let next = selection {
                recordNavigation(next)
            }
        }
    }
    private var isActivatingTab = false
    @Published private(set) var navHistory: [SidebarItem] = [.home]
    /// The tab each step of the history was in.
    private var navTabs: [UUID?] = [nil]
    @Published private(set) var navIndex: Int = 0
    private var isNavigatingHistory = false
    @Published var tabs: [TabModel] = []
    @Published var activeTabID: UUID? {
        didSet {
            let order = orderedTabs.map(\.id)
            guard activeTabID != oldValue, let old = order.firstIndex(where: { $0 == oldValue }),
                  let new = order.firstIndex(where: { $0 == activeTabID }) else { tabDirection = .elsewhere; return }
            tabDirection = new > old ? .forward : .back
        }
    }
    /// The side the active tab is on, seen from the one before it.
    private(set) var tabDirection = Arrival.Direction.elsewhere
    /// The tab being dragged in the tab bar.
    var draggedTab: UUID?
    @Published var showSidebar = true
    @Published var showPreview = false

    /// The search on Home, which is not in a tab.
    @Published private var homeSearch = PageSearch()
    /// The search on screen: each tab has its own.
    var search: PageSearch {
        get { selection == .home ? homeSearch : activeTab?.search ?? homeSearch }
        set {
            guard newValue != search else { return }
            if newValue.isShown != search.isShown { tabDirection = .elsewhere }
            if selection != .home, let tab = activeTab {
                objectWillChange.send()
                tab.search = newValue
            } else { homeSearch = newValue }
        }
    }
    var showSearch: Bool {
        get { search.isShown }
        set { search.isShown = newValue }
    }
    @Published var showGoToFolder = false
    @Published var showConnectServer = false
    @Published var showSaveLayout = false
    @Published var sheet: BrowserSheet?
    @Published var quickLookURL: URL? {
        didSet {
            if quickLookURL == nil { quickLookBrowser = nil; quickLookKeys = nil }
            else if quickLookKeys == nil { quickLookKeys = QuickLookKeys { [weak self] in self?.stepQuickLook($0) } }
        }
    }
    /// Items the Quick Look panel can step through with the arrow keys.
    @Published var quickLookItems: [URL] = []
    /// The listing those items come from, whose selection follows the panel.
    private weak var quickLookBrowser: BrowserModel? {
        didSet {
            quickLookFollowing = quickLookBrowser?.$selection.dropFirst().receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.quickLookFollowSelection() }
        }
    }
    private var quickLookFollowing: AnyCancellable?
    private var quickLookKeys: QuickLookKeys?
    @Published var peekState: PeekState?
    /// The item selected on a tag page and those listed with it, for Quick Look in the menu bar.
    @Published var tagSelection: PeekState?
    /// The items on the tag page, with a view, order and selection like a folder's.
    let tagged = BrowserModel(directory: URL(fileURLWithPath: "/", isDirectory: true), autoLoad: false, listsTagged: true)
    /// What Space Lens measured, kept while the window is open. Made when the
    /// page is first opened, since making it starts the measuring.
    private(set) lazy var spaceLens = SpaceLensModel(start: FileManager.default.homeDirectoryForCurrentUser)
    /// The files put on the AirDrop page, kept while the window is open.
    let airDrop = AirDropTray()
    /// The same for the drives on the computer page.
    @Published var driveSelection: PeekState?
    /// Whether a table, and not the pane around it, had the keyboard when Peek opened.
    var peekOpenedFromTable = false
    @Published var errorMessage: String?
    /// Finished operations, oldest first. `undoLast` takes the newest.
    @Published private(set) var doneSteps: [HistoryStep] = []
    /// Undone operations, the next one to redo last.
    @Published private(set) var undoneSteps: [HistoryStep] = []
    /// The operation that is being undone or redone; it is in neither list meanwhile.
    @Published private(set) var replayingStep: HistoryStep?
    var undoSteps: [[FileJournalEntry]] { doneSteps.map(\.journal) }
    var redoSteps: [[RedoEntry]] { undoneSteps.map(\.redo) }
    private var isReplaying = false {
        didSet { if oldValue, !isReplaying { replays += 1 } }
    }
    /// Goes up when an undo or redo has finished, for pages that list what is on disk.
    @Published private(set) var replays = 0
    /// Goes up with every recorded operation. The number of steps stops growing at the limit.
    @Published private(set) var recordings = 0
    private static let undoLimit = 50
    var canUndo: Bool { !doneSteps.isEmpty }
    var canRedo: Bool { !undoneSteps.isEmpty }
    @Published var statusMessage: String?
    /// What is being done at the moment, by operations that say so and take a while.
    @Published var workingNotes: [WorkingNote] = []
    /// The Git repository of the folder on screen; see `lookForRepository`.
    @Published var repository: GitRepository?
    var repositoryLookup: Task<Void, Never>?
    /// Whether a push or pull is under way in this window.
    @Published var usesGit = false
    /// The status message whose operation `undoLast` can undo; the toast
    /// offers Undo only for that message.
    @Published var undoableMessage: String?
    var searchTerm: String {
        get { search.term }
        set { search.term = newValue }
    }
    var searchScope: SearchScope {
        get { search.scope ?? (isBrowsingFolder ? .currentFolder : .all) }
        set { search.scope = newValue }
    }
    @Published var searchFocusRequest = UUID()
    @Published var searchAction: SearchAction?
    /// Gives the keyboard from the search field to the files of the active pane.
    @Published var filesFocusRequest: FilesFocusRequest?
    /// The search field that has the keyboard; Home has one besides that of the header.
    var focusedSearchField: UUID?
    @Published var showNewWorkspace = false
    /// The workspace the user is asked about before it is deleted.
    @Published var workspaceToDelete: Workspace?
    /// The folder of the Tidy page in the active tab.
    var tidyTargetURL: URL? { activeTab?.tidyFolder }
    @Published var pendingConflict: FileConflictPrompt?
    /// Items waiting for the user to confirm Empty Trash.
    @Published var emptyTrashItems: [URL]?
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
        // Of three or four panes, the two that are compared belong together.
        if let comparison = activeTab?.comparison {
            if focusedBrowser === comparison.left { return comparison.right }
            if focusedBrowser === comparison.right { return comparison.left }
        }
        let next = (focusedPaneIndex + 1) % count
        return browser(at: next)
    }

    /// `placing` puts the added panes where the settings say; otherwise they
    /// stay where they were.
    func setPaneLayout(_ layout: PaneLayout, placing: Bool = true) {
        if activeTab == nil { newTab(directory: focusedBrowser.directory) }
        guard let tab = activeTab else { return }
        objectWillChange.send()
        if placing {
            let active = tab.focusedPane
            for pane in tab.extraPanes.prefix(layout.paneCount - 1).dropFirst(tab.paneLayout.paneCount - 1) { place(pane, beside: active) }
        }
        tab.paneLayout = layout
        if tab.focusedPaneIndex >= layout.paneCount { tab.focusedPaneIndex = 0 }
        if tab.tagPane >= layout.paneCount { tab.tagName = nil; tab.tagPane = 0 }
        let visible = [tab.browser] + tab.extraPanes.prefix(layout.paneCount - 1)
        if let comparison = tab.comparison, !visible.contains(where: { $0 === comparison.left }) || !visible.contains(where: { $0 === comparison.right }) {
            endComparison(in: tab)
        }
        if showsPanes { tab.ensureVisiblePanesLoaded(); syncFocusedLocation() }
        persistTabs()
    }

    private func place(_ pane: BrowserModel, beside active: BrowserModel) {
        switch store?.newPaneLocation ?? .tab {
        case .tab: break
        case .duplicate:
            pane.start(at: active.directory, showsComputer: active.showsComputer)
            pane.copyViewOptions(from: active)
        case .drives: pane.start(at: active.directory, showsComputer: true)
        case .driveRoot:
            // The computer page is above every drive.
            pane.start(at: store?.driveRoot(of: active.directory) ?? active.directory, showsComputer: active.showsComputer)
        }
    }

    func ensureActivePanesLoaded() {
        activeTab?.ensureVisiblePanesLoaded()
    }

    private func syncFocusedLocation() {
        guard showsPanes, let tab = activeTab else { return }
        if let tag = tab.focusedTag {
            selection = .tag(tag)
            return
        }
        if tab.showsComputer {
            selection = .computer
            return
        }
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
        let panes = (0..<paneLayout.paneCount).map(browser(at:))
        let atComputer = panes.indices.filter { panes[$0].showsComputer }
        store.savedLayouts.append(SavedLayout(name: trimmed, layoutMode: paneLayout.rawValue, paths: panes.map(\.directory.path),
                                              computerPanes: atComputer.isEmpty ? nil : atComputer,
                                              tagName: tagPaneIndex == nil ? nil : activeTab?.tagName, tagPane: tagPaneIndex))
        statusMessage = L("Saved layout “\(trimmed)”")
    }

    func applySavedLayout(_ layout: SavedLayout) {
        let mode = PaneLayout(rawValue: layout.layoutMode) ?? .dualHorizontal
        if activeTab == nil { newTab(directory: focusedBrowser.directory) }
        setPaneLayout(mode, placing: false)
        activeTab?.tagName = layout.tagName
        activeTab?.tagPane = min(max(layout.tagPane ?? 0, 0), mode.paneCount - 1)
        for (idx, path) in layout.paths.enumerated() where idx < mode.paneCount {
            let url = URL(fileURLWithPath: path)
            let pane = browser(at: idx)
            let placement = UUID()
            pane.placement = placement
            pane.showsComputer = layout.computerPanes?.contains(idx) == true
            if pane.showsComputer { continue }
            let start = pane.directory
            Task {
                guard await Task.detached(operation: { FileManager.default.fileExists(atPath: path) }).value else { return }
                // Looking for the folder can take a while. A layout chosen since, or
                // another folder opened in the pane, must not be undone by this one.
                guard pane.placement == placement, pane.directory == start, !pane.showsComputer else { return }
                pane.navigate(to: url)
                persistLayout()
            }
        }
        if let tag = activeTab?.focusedTag { selection = .tag(tag) }
        else if activeTab?.showsComputer == true { selection = .computer }
        else { showBrowser() }
        ensureActivePanesLoaded()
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
                    self.lookForRepository()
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
        tagged.store = store
        if !restored {
            let asked = store.foldersForNewWindows.isEmpty ? nil : store.foldersForNewWindows.removeFirst()
            let lastFolder = asked == nil && store.openLastFolderOnLaunch && !store.hasOpenedWindow
            store.hasOpenedWindow = true
            showFirstPage(asked, lastFolder: lastFolder, besideTabs: restoreTabs(showing: lastFolder))
            if let asked { store.addRecent(asked) }
        }
        driveMoves = store.driveMoves.sink { [weak self] in self?.followDrive(from: $0.from, to: $0.to) }
        // A day-old copy made for the clipboard is no longer needed.
        Task.detached(priority: .background) { FolderSets.removeStages(olderThan: 86_400) }
    }

    private var driveMoves: AnyCancellable?

    /// Tabs, history and Undo stay with a drive that got another name.
    private func followDrive(from old: String, to new: String) {
        for tab in tabs {
            for browser in [tab.browser] + tab.extraPanes { browser.followDrive(from: old, to: new) }
        }
        fallbackBrowser.followDrive(from: old, to: new)
        func moved(_ entry: FileJournalEntry) -> FileJournalEntry {
            FileJournalEntry(from: entry.from.moved(from: old, to: new), to: entry.to.moved(from: old, to: new), kind: entry.kind)
        }
        for index in doneSteps.indices { doneSteps[index].journal = doneSteps[index].journal.map(moved) }
        for index in undoneSteps.indices {
            undoneSteps[index].redo = undoneSteps[index].redo.map {
                RedoEntry(entry: moved($0.entry), trashedAt: $0.trashedAt?.moved(from: old, to: new))
            }
        }
        persistTabs()
    }

    // MARK: - Persistence

    /// Returns whether there were any. `showing` opens the active one instead of Home.
    private func restoreTabs(showing: Bool) -> Bool {
        guard !restored, let store else { return false }
        restored = true
        guard store.restoreTabs, !store.persistedTabs.isEmpty else { return false }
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
        guard !restoredTabs.isEmpty else { return false }
        tabs = restoredTabs
        activeTabID = selectedID ?? restoredTabs[0].id
        if showing, let tab = activeTab {
            selection = page(of: tab)
            resetNavigationHistory()
            if isBrowsingFolder { tab.ensureVisiblePanesLoaded() }
        }
        persistTabs()
        return true
    }

    /// Opens the folder asked for, the last folder at launch, or what the settings say a new window shows.
    /// A folder that is gone, or on a drive that is not connected, leaves the window at Home.
    private func showFirstPage(_ asked: URL?, lastFolder: Bool, besideTabs: Bool) {
        guard let store, selection == .home else { return }
        let folder = asked ?? (lastFolder ? store.lastFolder.map { URL(fileURLWithPath: $0) } : store.newWindowURL)
        guard let folder else {
            if !lastFolder, store.newWindowLocation == .drives { begin(at: nil, besideTabs: besideTabs) }
            return
        }
        Task {
            let exists = await Task.detached {
                var isFolder: ObjCBool = false
                return FileManager.default.fileExists(atPath: folder.path, isDirectory: &isFolder) && isFolder.boolValue
            }.value
            // Something else may have been opened in the meantime.
            guard exists, selection == .home else { return }
            if lastFolder { openFolder(folder) } else { begin(at: folder, besideTabs: besideTabs) }
        }
    }

    /// Starts the window at a folder, or at the computer page without one. Restored tabs
    /// keep their folders: one that shows it already is used, or a tab is added.
    private func begin(at folder: URL?, besideTabs: Bool) {
        let path = folder?.standardizedFileURL.path
        let existing = tabs.first {
            $0.paneLayout == .single && $0.tagName == nil && $0.browser.showsComputer == (folder == nil)
                && (path == nil || $0.browser.directory.standardizedFileURL.path == path)
        }
        if let existing { activateTab(existing.id) }
        else {
            let tab = TabModel(directory: folder ?? focusedBrowser.directory, autoLoad: false)
            for pane in [tab.browser] + tab.extraPanes { pane.showsComputer = folder == nil }
            configureTab(tab)
            if besideTabs { tabs.append(tab) } else { tabs = [tab] }
            activateTab(tab.id)
        }
        // The window begins here, so Back doesn't lead to Home.
        resetNavigationHistory()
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

    func moveTab(dragged: UUID?, target: UUID, edge: SidebarInsertionEdge) {
        guard let dragged, dragged != target,
              let source = tabs.first(where: { $0.id == dragged }),
              let destination = tabs.first(where: { $0.id == target }),
              source.pinned == destination.pinned else { return }
        let order = orderedTabs.map { $0.id.uuidString }
        let moved = SidebarOrdering.insert(order, source: dragged.uuidString, at: SidebarInsertion(row: target.uuidString, edge: edge))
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

    /// Whether the search field filters the active pane rather than searching.
    var isFiltering: Bool { isBrowsingFolder && !showSearch && focusedBrowser.isFiltering }

    func focusSearch() {
        if !showSearch {
            // What was typed as a filter is searched for.
            if isFiltering {
                let term = focusedBrowser.filter
                focusedBrowser.endFilter()
                searchTerm = term
            }
        }
        showSearch = true
        searchFocusRequest = UUID()
    }

    /// Lets the search field filter the open folder, by what was being searched for if anything.
    func focusFilter() {
        guard isBrowsingFolder else { return }
        if showSearch {
            focusedBrowser.startFilter(searchTerm)
            closeSearch()
        } else if !isFiltering {
            focusedBrowser.startFilter()
        }
        searchFocusRequest = UUID()
    }

    /// The button in the search field. Without a text it only changes what the field does.
    func switchSearchField() {
        if !isFiltering { focusFilter() }
        else if focusedBrowser.filterTerm.isEmpty {
            focusedBrowser.endFilter()
            searchFocusRequest = UUID()
        } else { focusSearch() }
    }

    /// Shows all files again and goes back to them.
    func closeFilter() {
        focusedBrowser.endFilter()
        filesFocusRequest = FilesFocusRequest(selectsFirst: false)
    }

    func closeSearch() {
        search = PageSearch()
    }

    var isBrowsingFolder: Bool {
        switch selection {
        case .folder, .location, .trash, .network: return true
        default: return false
        }
    }

    /// Whether the panes of the active tab are on screen. One of them can be at the
    /// computer page or show a tag, which fill the window when the tab has no other pane.
    var showsPanes: Bool { isBrowsingFolder || selection == .computer || showsTag }

    /// Whether the active pane shows a tag.
    var showsTag: Bool {
        if case .tag = selection { return true }
        return false
    }

    /// The pane with a tag, also while another one is active; `nil` when none is on screen.
    var tagPaneIndex: Int? {
        guard showsPanes, let tab = activeTab, tab.tagName != nil, tab.tagPane < tab.paneLayout.paneCount else { return nil }
        return tab.tagPane
    }

    /// Whether the next pane shows a tag.
    var otherShowsTag: Bool { !showsTag && tagPaneIndex.map { browser(at: $0) === otherBrowser } == true }

    /// Whether files can be copied to the next pane. The computer page and a tag are not folders.
    var canUseOtherPane: Bool { paneLayout != .single && !otherBrowser.showsComputer && !otherShowsTag }

    // MARK: - Tabs

    /// Without a folder the new tab opens where the settings say.
    func newTab(directory: URL? = nil) {
        let computer = directory == nil && (store?.newTabLocation == .drives || activeTab?.showsComputer == true)
        let tab = TabModel(directory: directory ?? focusedBrowser.directory, autoLoad: false)
        if directory == nil, !computer { tab.browser.copyViewOptions(from: focusedBrowser) }
        for pane in [tab.browser] + tab.extraPanes { pane.showsComputer = computer }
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
        copy.search = source.search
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

    /// The active pane shows the tag, unless another one has it already. A tab shows one
    /// tag at a time: a second takes it from its pane, where the folder comes back.
    private func ensureTagTab(_ name: String) {
        if let tab = activeTab {
            if tab.tagName == name { tab.focusedPaneIndex = tab.tagPane }
            else {
                tab.tagPane = min(tab.focusedPaneIndex, tab.paneLayout.paneCount - 1)
                tab.tagName = name
            }
            let covered = browser(at: tab.tagPane)
            if let comparison = tab.comparison, comparison.left === covered || comparison.right === covered { endComparison(in: tab) }
            if tab.paneLayout != .single { tab.ensureVisiblePanesLoaded() }
        } else { addTab(tagName: name) }
        persistTabs()
    }

    /// Opens a tag from Home, leaving the folders in the other tabs as they are.
    func openTagInOwnTab(_ name: String) {
        if let existing = tabs.first(where: { $0.tagName == name }) { activeTabID = existing.id }
        else { addTab(tagName: name) }
        selection = .tag(name)
        persistTabs()
    }

    /// Opens a page from Home, leaving the other tabs as they are.
    func openInOwnTab(_ page: SidebarItem) {
        if let existing = tabs.first(where: { $0.page == page }) { activeTabID = existing.id }
        else { addTab() }
        selection = page
        persistTabs()
    }

    /// The page opens in the selected tab, over its panes.
    private func ensurePageTab() {
        if activeTab == nil { addTab() }
        guard let tab = activeTab, tab.page != selection else { return }
        tab.page = selection
        tab.beforeMarkdown = nil
        persistTabs()
    }

    private func addTab(tagName: String? = nil) {
        let tab = TabModel(directory: focusedBrowser.directory, autoLoad: false, tagName: tagName)
        configureTab(tab)
        tabs.append(tab)
        activeTabID = tab.id
    }

    /// The computer page belongs to the active pane as a folder does.
    private func ensureComputerTab() {
        if activeTab == nil { addTab() }
        if activeTab?.focusedTag != nil { activeTab?.tagName = nil }
        activeTab?.showsComputer = true
        persistTabs()
    }

    /// What a tab shows.
    private func page(of tab: TabModel) -> SidebarItem {
        if let page = tab.shownPage { return page }
        if let tag = tab.focusedTag { return .tag(tag) }
        return tab.showsComputer ? .computer : sidebarItem(for: focusedBrowser.directory)
    }

    func activateTab(_ id: UUID) {
        guard let tab = tabs.first(where: { $0.id == id }) else { return }
        activeTabID = id
        if tab.shownPage == nil { tab.page = nil }
        isActivatingTab = true
        selection = page(of: tab)
        isActivatingTab = false
        // The step is the same when both tabs show the same, but Back has to find this one.
        if !isNavigatingHistory, navTabs.indices.contains(navIndex), navHistory[navIndex] == selection { navTabs[navIndex] = id }
        // So that the arrow keys and Return reach the results again.
        if showSearch { searchFocusRequest = UUID() }
        guard isBrowsingFolder else {
            persistTabs()
            return
        }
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

    // MARK: Files dragged over a tab

    /// How long files have to stay over a tab before it opens.
    static var springDelay = SpringLoading.systemDelay
    /// The tab under the files being dragged.
    private(set) var springTab: UUID?
    private var springTask: Task<Void, Never>?

    /// Opens the tab when the files stay over it, so that they can be dropped in a folder there.
    func filesEntered(tab id: UUID) {
        guard springTab != id else { return }
        springTask?.cancel()
        springTab = id
        springTask = Task { [weak self] in
            try? await Task.sleep(for: Self.springDelay)
            guard !Task.isCancelled, let self, self.springTab == id else { return }
            self.activateTab(id)
        }
    }

    func filesLeft(tab id: UUID) {
        // The next tab may already have them.
        guard springTab == id else { return }
        springTask?.cancel()
        springTab = nil
    }

    /// Shows a folder or a drive in the pane where files are held over it.
    func springOpen(_ url: URL, in source: BrowserModel) {
        if let index = (0..<paneLayout.paneCount).first(where: { index in
            let pane = browser(at: index)
            if source.listsTagged { return index == tagPaneIndex }
            return pane === source || (source.listsDrives && pane.showsComputer && pane.drives === source)
        }) { focusedPaneIndex = index }
        open([url], in: source)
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
            else { newTab(directory: focusedBrowser.directory) }
        }
    }

    // MARK: - Window Navigation History

    private func recordNavigation(_ item: SidebarItem) {
        if navIndex < navHistory.count, navHistory[navIndex] == item { return }
        // The same folder under another name, such as a server and the drive it is
        // mounted as, or a favorite that is also a location: one step, or the first
        // Back would only move the highlight in the sidebar.
        if navIndex < navHistory.count, let folder = folderURL(for: item)?.standardizedFileURL,
           folderURL(for: navHistory[navIndex])?.standardizedFileURL == folder {
            navHistory[navIndex] = item
            navTabs[navIndex] = activeTab?.id
            return
        }
        if navIndex < navHistory.count - 1 {
            navHistory = Array(navHistory.prefix(navIndex + 1))
            navTabs = Array(navTabs.prefix(navIndex + 1))
        }
        navHistory.append(item)
        navTabs.append(item == .home ? nil : activeTab?.id)
        if navHistory.count > 100 {
            navHistory.removeFirst()
            navTabs.removeFirst()
        }
        navIndex = navHistory.count - 1
    }

    private func resetNavigationHistory() {
        let current = selection ?? .home
        navHistory = [current]
        navTabs = [current == .home ? nil : activeTab?.id]
        navIndex = 0
    }

    private func isValidHistoryTarget(_ item: SidebarItem) -> Bool {
        store?.hasPage(item) ?? true
    }

    private func previousValidHistoryIndex() -> Int? {
        guard navIndex > 0 else { return nil }
        var idx = navIndex - 1
        while idx >= 0 {
            if isValidHistoryTarget(navHistory[idx]) { return idx }
            idx -= 1
        }
        return nil
    }

    private func nextValidHistoryIndex() -> Int? {
        guard navIndex + 1 < navHistory.count else { return nil }
        var idx = navIndex + 1
        while idx < navHistory.count {
            if isValidHistoryTarget(navHistory[idx]) { return idx }
            idx += 1
        }
        return nil
    }

    private func folderURL(for item: SidebarItem) -> URL? {
        switch item {
        case .folder(let path), .location(let path):
            return URL(fileURLWithPath: path)
        case .trash:
            return store?.trashURL
        case .network(let id):
            return store?.networkServers.first(where: { $0.id == id })?.mountPath.map { URL(fileURLWithPath: $0) }
        default:
            return nil
        }
    }

    private func restoreHistoryItem(at idx: Int, goingBack: Bool) {
        let target = navHistory[idx]
        let from = activeTabID
        navIndex = idx
        isNavigatingHistory = true
        defer { isNavigatingHistory = false }
        if let url = folderURL(for: target) {
            if activeBrowser == nil { newTab(directory: url) }
            if focusedBrowser.directory.standardizedFileURL != url.standardizedFileURL {
                if goingBack, focusedBrowser.backStack.last?.standardizedFileURL == url.standardizedFileURL {
                    focusedBrowser.goBack()
                } else if !goingBack, focusedBrowser.forwardStack.last?.standardizedFileURL == url.standardizedFileURL {
                    focusedBrowser.goForward()
                } else if !showHistoryFolder(url) {
                    focusedBrowser.navigate(to: url, recordHistory: false)
                }
            }
            activeTab?.ensureVisiblePanesLoaded()
        } else if target.pageID != nil, let id = navTabs[idx], tabs.contains(where: { $0.id == id }) {
            // The page goes back to the tab it was in, not over what another one shows.
            activeTabID = id
        }
        // In another tab, a search over the page stays: Back was for the tab, not for the search.
        isActivatingTab = target != .home && activeTabID != from && activeTab.map { page(of: $0) } == target
        defer { isActivatingTab = false }
        selection = target
        if isActivatingTab, showSearch { searchFocusRequest = UUID() }
    }

    /// A step that was a click on another pane or tab is taken back by going to
    /// that pane or tab again. Loading its folder into the pane in front would
    /// show the folder twice and lose the one this pane was at.
    private func showHistoryFolder(_ url: URL) -> Bool {
        let wanted = url.standardizedFileURL
        if let tab = activeTab, tab.paneLayout.paneCount > 1,
           let pane = (0..<tab.paneLayout.paneCount).first(where: { browser(at: $0).directory.standardizedFileURL == wanted }) {
            focusedPaneIndex = pane
            return true
        }
        if let tab = tabs.first(where: { $0.id != activeTabID && $0.shownPage == nil && $0.focusedTag == nil && !$0.showsComputer && $0.focusedPane.directory.standardizedFileURL == wanted }) {
            activeTabID = tab.id
            return true
        }
        return false
    }

    var canGoBack: Bool {
        showSearch || previousValidHistoryIndex() != nil || (isBrowsingFolder && focusedBrowser.canGoBack)
    }

    var canGoForward: Bool {
        nextValidHistoryIndex() != nil || (isBrowsingFolder && focusedBrowser.canGoForward)
    }

    /// Steps back through Search, special pages (All Tags, Tools, Workspaces, Markdown, etc.), and folders.
    func goBack() {
        if showSearch {
            closeSearch()
            return
        }
        if let idx = previousValidHistoryIndex() {
            restoreHistoryItem(at: idx, goingBack: true)
            return
        }
        if isBrowsingFolder {
            focusedBrowser.goBack()
        }
    }

    func goForward() {
        if showSearch { closeSearch() }
        if let idx = nextValidHistoryIndex() {
            restoreHistoryItem(at: idx, goingBack: false)
            return
        }
        if focusedBrowser.canGoForward {
            showFolder()
            focusedBrowser.goForward()
        }
    }

    /// Home and the computer page have nothing above them.
    var canGoUp: Bool {
        switch selection ?? .home {
        case .home, .computer: return false
        default: return isBrowsingFolder || activeTab?.showsComputer != true
        }
    }

    /// Opens the enclosing folder. Above the top folder of a drive is the computer
    /// page, which lists the drives, rather than `/Volumes`.
    func goUp() {
        guard canGoUp else { return }
        if store?.isDriveRoot(focusedBrowser.directory) ?? (focusedBrowser.directory.path == "/") {
            closeSearch()
            selection = .computer
            return
        }
        showFolder()
        focusedBrowser.goUp()
    }

    /// So that a folder never changes unseen behind a search or another page.
    private func showFolder() {
        if showSearch { closeSearch() }
        if !isBrowsingFolder { showBrowser() }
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

    /// Opens a folder from Home, leaving the folders in the other tabs as they are.
    func openInNewTab(_ url: URL) {
        newTab(directory: url)
        store?.addRecent(url)
    }

    /// Whether the tab has room for this many more panes.
    func canAddPanels(_ count: Int) -> Bool { paneLayout.paneCount + count <= PaneLayout.four.paneCount }

    /// Opens a folder in a pane added to the tab, leaving the other panes as they are.
    func openInNewPanel(_ url: URL) {
        let next: PaneLayout
        switch paneLayout {
        case .single: next = .dualHorizontal
        case .dualHorizontal, .dualVertical: next = .three
        case .three: next = .four
        case .four: return
        }
        let index = paneLayout.paneCount
        // Place the pane before it is shown, so that it doesn't load another folder first.
        browser(at: index).start(at: url)
        setPaneLayout(next, placing: false)
        focusedPaneIndex = index
        store?.addRecent(url)
    }

    func openMarkdown(_ url: URL) {
        // From one document to the next, the way back stays the same.
        var previous = selection ?? .home
        if case .markdown = previous { previous = activeTab?.beforeMarkdown ?? previous }
        store?.addRecent(url)
        selection = .markdown(url)
        if case .markdown = previous { return }
        activeTab?.beforeMarkdown = previous
    }

    func closeMarkdown() {
        guard let tab = activeTab else { selection = .home; return }
        let previous = tab.beforeMarkdown
        tab.page = nil
        selection = previous ?? page(of: tab)
        tab.ensureVisiblePanesLoaded()
        persistTabs()
    }

    func tidyFolder(_ url: URL) {
        if selection == .home {
            if let existing = tabs.first(where: { $0.page == .smartDownloads && $0.tidyFolder == url }) { activeTabID = existing.id }
            else { addTab() }
        }
        selection = .smartDownloads
        objectWillChange.send()
        activeTab?.tidyFolder = url
        persistTabs()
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
    func open(_ urls: [URL], in source: BrowserModel? = nil, inNewTab: Bool = false) -> Task<Void, Never>? {
        let locked = urls.filter(ProtectedArchive.isProtected)
        if !locked.isEmpty { unlock(locked); return nil }
        let request = UUID()
        openRequest = request
        let listed = source ?? focusedBrowser
        let known = urls.compactMap { url in listed.item(for: url).map { (url, $0.isBrowsable) } }
        // Network is not a folder; servers are reached through its window.
        if listed.listsDrives, urls.contains(where: { listed.item(for: $0)?.isNetwork == true }) { showConnectServer = true; return nil }
        if known.count == urls.count { open(known, in: source, inNewTab: inNewTab); return nil }
        return Task {
            let checked = await Task.detached(priority: .userInitiated) { urls.map { ($0, $0.isBrowsableDirectory) } }.value
            // Something else was opened in the meantime.
            guard openRequest == request else { return }
            open(checked, in: source, inNewTab: inNewTab)
        }
    }

    private func open(_ items: [(url: URL, isFolder: Bool)], in source: BrowserModel?, inNewTab: Bool) {
        for (url, isFolder) in items {
            if isFolder {
                if inNewTab {
                    openInNewTab(url)
                } else if let source, let index = (0..<paneLayout.paneCount).first(where: { browser(at: $0) === source }),
                   isBrowsingFolder {
                    focusedPaneIndex = index
                    source.navigate(to: url)
                } else {
                    openFolder(url)
                }
            } else if url.pathExtension.lowercased() == "md" || url.pathExtension.lowercased() == "markdown" {
                openMarkdown(url)
            } else {
                openFile(url)
                store?.addRecent(url)
            }
        }
    }

    func quickLookSelection() {
        if let shown = visiblePageSelection, let url = shown.url { toggleQuickLook(url, among: shown.urls, in: shownBrowser) }
        else if let url = selectedFiles.first { toggleQuickLook(url, among: focusedBrowser.previewURLs(around: url), in: focusedBrowser) }
    }

    var canQuickLook: Bool { !selectedFiles.isEmpty || visiblePageSelection?.url != nil }

    /// What is selected on a tag page or the computer page, when that is on screen.
    private var visiblePageSelection: PeekState? {
        guard handlesFileCommands else { return nil }
        switch selection {
        case .tag: return tagSelection
        case .computer: return driveSelection
        default: return nil
        }
    }

    /// The drive selected on the computer page; `nil` when another page is shown, or
    /// when a file inside a drive is selected there, alone or with a drive.
    var selectedDrive: URL? {
        guard selection == .computer, selectedFiles.isEmpty,
              focusedBrowser.drives.selectedItems.allSatisfy({ $0.drive != nil }) else { return nil }
        return visiblePageSelection?.url
    }

    /// All of them, when several are selected.
    var selectedDrives: [URL] {
        guard let selectedDrive else { return [] }
        let all = focusedBrowser.drives.selectedItems.filter { !$0.isNetwork }.map(\.url)
        return all.contains(selectedDrive) ? all : [selectedDrive]
    }

    /// What the view commands act on: the folder of the active pane, its drives on the
    /// computer page, or the items of a tag.
    var shownBrowser: BrowserModel {
        if showsTag { return tagged }
        return selection == .computer ? focusedBrowser.drives : focusedBrowser
    }

    /// The computer page shows no folder, so commands must not fall back to the
    /// one in the tab behind it.
    var canUseFolderBehind: Bool { selection != .computer }

    /// Whether Open in Terminal and Open in Editor have a folder to open.
    var canOpenInTools: Bool { canUseFolderBehind || selectedDrive != nil || !selectedFiles.isEmpty }

    func refresh() {
        if selection == .computer { store?.refreshSystemLocations() }
        else if showsTag { Task { await tagged.reload() } }
        else { Task { await focusedBrowser.reload() } }
        // Reloading doesn't notice what changed inside subfolders.
        comparison?.compare()
    }

    /// Opens the native macOS Quick Look panel. With a browser, the panel can
    /// step through that folder's other (unprotected) items.
    func quickLook(_ url: URL, in browser: BrowserModel? = nil) {
        quickLook(url, among: browser?.previewURLs(around: url) ?? [], in: browser)
    }

    func quickLook(_ url: URL, among listed: [URL], in browser: BrowserModel? = nil) {
        if ProtectedArchive.isProtected(url) { unlock([url]); return }
        quickLookBrowser = browser
        var items = listed.filter { !ProtectedArchive.isProtected($0) }
        if let match = items.first(where: { $0 == url || $0.standardizedFileURL == url.standardizedFileURL }) {
            quickLookItems = items
            quickLookURL = match
        } else {
            items = [url]
            quickLookItems = items
            quickLookURL = url
        }
    }

    /// The Quick Look panel went to another of its items, or closed.
    func quickLookMoved(to url: URL?) {
        guard url != quickLookURL else { return }
        quickLookURL = url
        if let url { quickLookBrowser?.followPreview(to: url) }
    }

    /// As in Finder, the open panel shows what is selected in the window behind it.
    /// It keeps its item while several are selected, or none.
    private func quickLookFollowSelection() {
        guard let quickLookURL, let browser = quickLookBrowser, browser.selection.count == 1,
              let url = browser.selection.first, url != quickLookURL, !ProtectedArchive.isProtected(url) else { return }
        let listed = browser.previewURLs(around: url).filter { !ProtectedArchive.isProtected($0) }
        guard listed.contains(url) else { return }
        quickLookItems = listed
        self.quickLookURL = url
    }

    /// Up and down in the Quick Look panel, which itself only knows left and right.
    func stepQuickLook(_ move: KeyMove) {
        guard let url = quickLookURL else { return }
        if let next = previewStep(from: url, move, among: quickLookItems, in: quickLookBrowser) { quickLookMoved(to: next) }
    }

    /// Up and down in Peek.
    func stepPeek(_ move: KeyMove) {
        guard let state = peekState, let url = state.url,
              let next = previewStep(from: url, move, among: state.urls, in: state.browser),
              let index = state.urls.firstIndex(of: next) else { return }
        stepPeek(index - state.index)
    }

    private func previewStep(from url: URL, _ move: KeyMove, among urls: [URL], in browser: BrowserModel?) -> URL? {
        guard let browser, let store else { return BrowserModel.neighbor(of: url, move, in: urls) }
        let columns = GridNavigation.columns(width: browser.gridWidth, minimum: store.iconGridMin, spacing: store.iconGridSpacing)
        return browser.previewStep(from: url, move, among: urls, columns: columns)
    }

    /// Shows the next or previous item in Peek.
    func stepPeek(_ delta: Int) {
        guard var state = peekState, state.urls.indices.contains(state.index + delta) else { return }
        state.index += delta
        peekState = state
        if let url = state.url { state.browser?.followPreview(to: url) }
    }

    /// As in Finder: the key that opened Quick Look for an item also closes it,
    /// even while the file list has the keyboard.
    private func toggleQuickLook(_ url: URL, among listed: [URL], in browser: BrowserModel?) {
        if quickLookURL?.standardizedFileURL == url.standardizedFileURL { quickLookURL = nil }
        else { quickLook(url, among: listed, in: browser) }
    }

    /// Space bar preview, routed by the "Quick preview" setting.
    func quickPreview(url: URL, in browser: BrowserModel) {
        if store?.nativeQuickPreview == true { toggleQuickLook(url, among: browser.previewURLs(around: url), in: browser) }
        else { peek(url: url, in: browser) }
    }

    func quickPreview(url: URL, among listed: [URL], in browser: BrowserModel? = nil) {
        if store?.nativeQuickPreview == true { toggleQuickLook(url, among: listed, in: browser) }
        else { peek(url: url, among: listed, in: browser) }
    }

    func peek(url: URL, in browser: BrowserModel) {
        peek(url: url, among: browser.previewURLs(around: url), in: browser)
    }

    private func peek(url: URL, among urls: [URL], in browser: BrowserModel?) {
        if ProtectedArchive.isProtected(url) { unlock([url]); return }
        let normalized = url.standardizedFileURL
        if let index = urls.firstIndex(where: { $0.standardizedFileURL == normalized }) {
            peekState = PeekState(urls: urls, index: index, browser: browser)
        } else {
            peekState = PeekState(urls: [url], index: 0)
        }
    }

    func swapPanes() {
        guard paneLayout != .single else { return }
        let active = focusedBrowser
        let other = otherBrowser
        let a = active.directory, atComputer = (active.showsComputer, other.showsComputer)
        active.navigate(to: other.directory)
        other.navigate(to: a)
        active.showsComputer = atComputer.1
        other.showsComputer = atComputer.0
        if let tab = activeTab, let index = tagPaneIndex {
            let mine = min(tab.focusedPaneIndex, tab.paneLayout.paneCount - 1)
            if index == mine { tab.tagPane = (0..<tab.paneLayout.paneCount).first { browser(at: $0) === other } ?? index }
            else if browser(at: index) === other { tab.tagPane = mine }
            tab.ensureVisiblePanesLoaded()
        }
        syncFocusedLocation()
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

    /// The selected drive on the computer page, otherwise `toolFolder` for the
    /// active pane. A selection nobody can see doesn't count.
    var currentToolFolder: URL {
        if let selectedDrive { return selectedDrive }
        if selection == .computer { return focusedBrowser.drives.toolFolder }
        if showsTag {
            return Self.toolFolder(selection: Set(selectedFiles), directory: focusedBrowser.directory) { tagged.item(for: $0)?.isBrowsable ?? (tagged.columnFolder == $0) }
        }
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
        guard directory != nil || canOpenInTools else { return }
        let dir = directory ?? currentToolFolder
        let name = store?.preferredTerminal ?? "Terminal"
        let app = store?.appURL(named: name) ?? URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
        openFolder(dir, with: app, named: name)
    }

    func openInEditor(directory: URL? = nil) {
        guard directory != nil || canOpenInTools else { return }
        let dir = directory ?? currentToolFolder
        let name = store?.preferredEditor ?? "Xcode"
        guard let app = store?.appURL(named: name) else {
            statusMessage = L("No editor found. Pick one in Settings › General.")
            return
        }
        openFolder(dir, with: app, named: name)
    }

    /// Opens files in the editor chosen in Settings (TextEdit when there is none),
    /// for files whose normal "open" may do something else, such as running a script.
    func editFiles(_ urls: [URL]) {
        ScriptRunner.edit(urls)
    }

    // MARK: - File operations

    func copySelection() {
        copyToClipboard(urls: selectedFiles, cut: false)
    }

    func cutSelection() {
        copyToClipboard(urls: selectedFiles, cut: true)
    }

    func paste(into folder: URL? = nil) {
        guard let clip = FileClipboard.read() else { return }
        // Cut items are cleared from the clipboard by `transfer` once the move
        // has happened, so cancelling a conflict prompt keeps them.
        transfer(clip.urls, to: folder ?? focusedBrowser.directory, copy: !clip.cut)
    }

    func trashSelection() {
        trash(urls: selectedFiles)
    }

    func trash(urls: [URL]) {
        let urls = FileOps.withoutNested(urls)
        guard !urls.isEmpty else { return }
        performRecorded(working: L("Moving to Trash…"), failed: { [weak self] error in
            self?.offerDeleting(urls, after: error) ?? false
        }) {
            let journal = try FileOps.trash(urls)
            return (journal, L("Moved \(journal.count) item\(L10n.s(journal.count)) to Trash"))
        }
    }

    /// Most file servers, and some drives, have no Trash. Moving there fails,
    /// and without this nothing on such a drive could be removed at all. As in
    /// Finder, the items are deleted at once after the user agrees to it.
    /// Returns whether the failure was one of this kind.
    private func offerDeleting(_ urls: [URL], after error: Error) -> Bool {
        guard FileOps.hasNoTrash(error) else { return false }
        let left = urls.filter(FileOps.itemExists)
        guard let first = left.first else { return true }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = left.count == 1
            ? L("This drive has no Trash. “\(first.lastPathComponent)” will be deleted immediately.")
            : L("This drive has no Trash. \(left.count) items will be deleted immediately.")
        alert.informativeText = L("This can’t be undone.")
        alert.addButton(withTitle: L("Cancel"))
        alert.addButton(withTitle: L("Delete"))
        guard alert.runModal() == .alertSecondButtonReturn else { return true }
        perform {
            for url in left {
                try FileOps.explainingLock(of: url) { try FileManager.default.removeItem(at: url) }
            }
            return L("Deleted \(left.count) item\(L10n.s(left.count))")
        }
        return true
    }

    // MARK: Undo and Redo

    /// Adds a finished operation to the Undo history. `message` is the status
    /// text that offers Undo; without one, only the menu and `⌘Z` do.
    func recordUndo(_ journal: [FileJournalEntry], message: String? = nil) {
        guard !journal.isEmpty else { return }
        doneSteps.append(HistoryStep(date: .now, message: message, journal: journal))
        tagged.noteTagged(journal)
        recordings += 1
        if doneSteps.count > Self.undoLimit { doneSteps.removeFirst(doneSteps.count - Self.undoLimit) }
        // A new operation starts a new history from here.
        undoneSteps = []
        undoableMessage = message
    }

    func undoLast() { undo(steps: 1) }

    func redoLast() { redo(steps: 1) }

    /// Undoes the last `count` operations, newest first, and stops at the first that fails.
    func undo(steps count: Int) {
        // Undoing two steps at once could run them in the wrong order.
        guard !isReplaying, count > 0 else { return }
        var ids = Array(doneSteps.suffix(count).map(\.id))
        guard let first = nextStep(of: &ids, in: \.doneSteps) else { return }
        isReplaying = true
        undoableMessage = nil
        let waiting = ids
        perform {
            var step = first, waiting = waiting, finished = 1
            while true {
                do {
                    let redo = try FileOps.undo(step.journal)
                    let undone = step, left = waiting
                    let next = await MainActor.run { () -> (HistoryStep?, [UUID]) in
                        self.restoreNotes(undone.journal)
                        if !redo.isEmpty { self.undoneSteps.append(HistoryStep(id: undone.id, date: undone.date, message: undone.message, redo: redo)) }
                        return self.continueReplay(left, in: \.doneSteps)
                    }
                    guard let following = next.0 else { break }
                    step = following
                    waiting = next.1
                    finished += 1
                } catch {
                    let failed = step
                    await MainActor.run {
                        if let partial = error as? UndoBatchError {
                            self.restoreNotes(partial.undone)
                            self.doneSteps.append(HistoryStep(date: failed.date, message: failed.message, journal: partial.remaining))
                            if !partial.redo.isEmpty {
                                self.undoneSteps.append(HistoryStep(date: failed.date, message: failed.message, redo: partial.redo))
                            }
                        }
                        self.endReplay()
                    }
                    throw error
                }
            }
            return finished > 1 ? L("Undid \(finished) actions")
                : L("Undid last action (\(first.journal.itemCount) item\(L10n.s(first.journal.itemCount)))")
        }
    }

    /// Does the last `count` undone operations again, in their original order.
    func redo(steps count: Int) {
        guard !isReplaying, count > 0 else { return }
        var ids = Array(undoneSteps.suffix(count).map(\.id))
        guard let first = nextStep(of: &ids, in: \.undoneSteps) else { return }
        isReplaying = true
        let waiting = ids
        perform {
            var step = first, waiting = waiting, finished = 1, items = 0
            while true {
                do {
                    let journal = try FileOps.redo(step.redo)
                    items = journal.itemCount
                    let redone = step, left = waiting
                    let next = await MainActor.run { () -> (HistoryStep?, [UUID]) in
                        self.moveNotes(journal)
                        self.tagged.noteTagged(journal)
                        self.doneSteps.append(HistoryStep(id: redone.id, date: redone.date, message: redone.message, journal: journal))
                        return self.continueReplay(left, in: \.undoneSteps)
                    }
                    guard let following = next.0 else { break }
                    step = following
                    waiting = next.1
                    finished += 1
                } catch {
                    let failed = step
                    await MainActor.run {
                        if let partial = error as? RedoBatchError {
                            self.moveNotes(partial.journal)
                            if !partial.journal.isEmpty {
                                self.doneSteps.append(HistoryStep(date: failed.date, message: failed.message, journal: partial.journal))
                            }
                            self.undoneSteps.append(HistoryStep(date: failed.date, message: failed.message, redo: partial.remaining))
                        }
                        self.endReplay()
                    }
                    throw error
                }
            }
            return finished > 1 ? L("Redid \(finished) actions") : L("Redid last action (\(items) item\(L10n.s(items)))")
        }
    }

    /// Takes the next step to undo or redo out of its list. Nil when none is left, or when
    /// the list changed meanwhile: a new operation may need what the older steps did.
    private func nextStep(of ids: inout [UUID], in list: ReferenceWritableKeyPath<WindowState, [HistoryStep]>) -> HistoryStep? {
        guard let id = ids.popLast(), self[keyPath: list].last?.id == id else { return nil }
        replayingStep = self[keyPath: list].popLast()
        return replayingStep
    }

    private func continueReplay(_ ids: [UUID], in list: ReferenceWritableKeyPath<WindowState, [HistoryStep]>) -> (HistoryStep?, [UUID]) {
        var ids = ids
        let next = nextStep(of: &ids, in: list)
        if next == nil { endReplay() }
        return (next, ids)
    }

    private func endReplay() {
        replayingStep = nil
        isReplaying = false
    }

    /// Forgets steps that need items the Trash no longer holds.
    func forgetMissingUndoSteps() async {
        let undo = doneSteps, redo = undoneSteps, seen = recordings
        let (keptUndo, keptRedo) = await Task.detached(priority: .userInitiated) { () -> ([HistoryStep], [HistoryStep]) in
            (undo.compactMap { step in
                var kept = step
                kept.journal = step.journal.filter { $0.kind != .trashed || FileOps.itemExists($0.to) }
                return kept.journal.isEmpty ? nil : kept
            }, redo.filter { step in step.redo.allSatisfy { $0.trashedAt.map(FileOps.itemExists) ?? true } })
        }.value
        // Leave the history alone if it moved on in the meantime.
        guard recordings == seen else { return }
        if doneSteps.count == undo.count { doneSteps = keptUndo }
        if undoneSteps.count == redo.count { undoneSteps = keptRedo }
    }

    func compressSelection() {
        compress(urls: selectedFiles)
    }

    func compress(urls: [URL]) {
        let urls = FileOps.withoutNested(urls)
        guard !urls.isEmpty else { return }
        performRecorded(working: L("Compressing…")) {
            let archives = try FileOps.compress(urls)
            return (archives.map { FileJournalEntry(from: $0, to: $0, kind: .created) },
                    L("Created \(archives.count) archive\(L10n.s(archives.count))"))
        }
    }

    func copyToClipboard(urls: [URL], cut: Bool) {
        let urls = FileOps.withoutNested(urls)
        guard !urls.isEmpty else { return }
        FileClipboard.write(urls, cut: cut)
        statusMessage = cut ? L("Cut \(urls.count) item\(L10n.s(urls.count))") : L("Copied \(urls.count) item\(L10n.s(urls.count))")
    }

    func extractSelection() {
        extract(selectedFiles)
    }

    func copyToOtherPane(move: Bool) {
        guard canUseOtherPane else { return }
        let urls = selectedFiles
        guard !urls.isEmpty else { return }
        let dest = otherBrowser.directory
        transfer(urls, to: dest, copy: !move)
    }

    /// `copy` is true while `⌥` is held. Otherwise items move within a drive and
    /// are copied to another one, unless `⌘` asks to move them.
    func drop(_ urls: [URL], onto destination: URL, copy: Bool = false,
              forceMove: Bool = NSEvent.modifierFlags.contains(.command)) {
        Task {
            let (dir, sources, copies) = await Task.detached(priority: .userInitiated) { () -> (URL, [URL], Bool) in
                let dir = destination.isBrowsableDirectory ? destination : destination.deletingLastPathComponent()
                let target = dir.standardizedFileURL
                var sources = FileOps.withoutNested(urls).filter { !SystemApplications.isListed($0, in: target) }
                // Let go over one of the dragged folders, or inside one: nothing
                // happens, as in Finder. Moving the others in and then reporting
                // that a folder can't go into itself would do half the job.
                let into = target.path
                if sources.contains(where: { let from = $0.standardizedFileURL.path; return into == from || into.hasPrefix(from + "/") }) { sources = [] }
                return (dir, sources, FileOps.dropCopies(sources, to: dir, option: copy, command: forceMove))
            }.value
            guard !sources.isEmpty else { return }
            transfer(sources, to: dir, copy: copies)
        }
    }

    func transfer(_ urls: [URL], to destination: URL, copy: Bool, resolution: ConflictResolution? = nil, merge: Bool = false) {
        guard let chosen = resolution else {
            Task {
                // After choosing Merge, only files that clash inside the folders still need an answer.
                let (conflicts, canMerge) = await Task.detached(priority: .userInitiated) { () -> ([URL], Bool) in
                    if merge { return (FileOps.mergeClashes(urls, destination: destination), false) }
                    let found = FileOps.detectConflicts(urls: urls, destination: destination)
                    return (found, FileOps.canMerge(found, into: destination))
                }.value
                if conflicts.isEmpty { transfer(urls, to: destination, copy: copy, resolution: .keepBoth, merge: merge) }
                else {
                    pendingConflict = FileConflictPrompt(urls: urls, conflicts: conflicts, destination: destination,
                                                         copy: copy, canMerge: canMerge, merging: merge)
                }
            }
            return
        }
        let cancelFlag = CancellationFlag()
        let label = copy ? L("Copying to \(destination.labelName)") : L("Moving to \(destination.labelName)")
        transferProgress = TransferProgress(label: label, current: 0, total: urls.count, fileName: "", cancelFlag: cancelFlag)

        let throttle = ProgressThrottle(), byteThrottle = ProgressThrottle()
        Task {
            // Another transfer may have replaced the banner; only touch our own.
            let finish = { if self.transferProgress?.cancelFlag === cancelFlag { self.transferProgress = nil } }
            let record: @MainActor ([FileJournalEntry], String?) -> Void = { journal, message in
                guard !journal.isEmpty else { return }
                self.recordUndo(journal, message: message)
                guard !copy else { return }
                self.moveNotes(journal)
                FileClipboard.clearCut(urls)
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
                    let onBytes: (Int64, Int64, String) -> Void = { bytes, total, name in
                        guard byteThrottle.shouldEmit(final: false) else { return }
                        Task { @MainActor in
                            guard var progress = self.transferProgress, progress.cancelFlag === cancelFlag,
                                  bytes >= progress.bytes else { return }
                            progress.bytes = bytes
                            progress.totalBytes = total
                            progress.fileName = name
                            self.transferProgress = progress
                        }
                    }
                    if copy {
                        let journal = try FileOps.copy(urls, to: destination, resolution: chosen, cancelFlag: cancelFlag, merge: merge,
                                                       onProgress: onProgress, onBytes: onBytes)
                        let message = L("Copied \(journal.itemCount) item\(L10n.s(journal.itemCount)) to \(destination.displayName)")
                        await record(journal, message)
                        return message
                    } else {
                        let journal = try FileOps.move(urls, to: destination, resolution: chosen, cancelFlag: cancelFlag, merge: merge,
                                                       onProgress: onProgress, onBytes: onBytes)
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

    /// Asks first if the workspace holds notes or webpages, which are nowhere else.
    func deleteWorkspace(_ workspace: Workspace, confirmed: Bool = false) {
        guard confirmed || !workspace.holdsWriting else {
            workspaceToDelete = workspace
            return
        }
        store?.workspaces.removeAll { $0.id == workspace.id }
        if selection == .workspace(workspace.id) { selection = .home }
    }

    func languageChanged() {
        for tab in tabs {
            for browser in [tab.browser] + tab.extraPanes { browser.languageChanged() }
        }
        if tagPaneIndex != nil { Task { await tagged.reload() } }
    }

    func reloadAllPanes() async {
        if tagPaneIndex != nil { await tagged.reload() }
        guard let tab = activeTab else { return }
        let browsers = [tab.browser] + Array(tab.extraPanes.prefix(tab.paneLayout.paneCount - 1))
        for browser in browsers {
            await browser.reload()
            if browser.showsComputer { await browser.drives.reload() }
        }
        tab.comparison?.compare()
    }

    func moveNotes(_ journal: [FileJournalEntry]) {
        // Notes and favorites stay behind when items are only thrown away.
        guard let store, !journal.allSatisfy({ $0.kind == .trashed }) else { return }
        for entry in journal where entry.kind != .copied && entry.kind != .created {
            store.moveNote(from: entry.from.path, to: entry.to.path)
        }
        panesFollow(journal.filter { $0.kind == .moved || $0.kind == .staged }.map { ($0.from, $0.to) })
    }

    /// Newest first, so a moved folder's note leaves before the replaced one returns.
    private func restoreNotes(_ journal: [FileJournalEntry]) {
        guard let store else { return }
        for entry in journal.reversed() where entry.kind != .copied && entry.kind != .created {
            store.moveNote(from: entry.to.path, to: entry.from.path)
        }
        panesFollow(journal.reversed().filter { $0.kind == .moved || $0.kind == .staged }.map { ($0.to, $0.from) })
    }

    /// Another pane or tab that is at or inside a folder renamed or moved here goes
    /// with it, with its history, instead of showing "no longer available".
    private func panesFollow(_ moves: [(from: URL, to: URL)]) {
        let panes = tabs.flatMap { [$0.browser] + $0.extraPanes }
        func places() -> [String] { panes.map { $0.directory.standardizedFileURL.path } }
        var shown = places()
        var followed = false
        // A journal can name thousands of files; only what a pane is in matters.
        for move in moves {
            let old = move.from.standardizedFileURL.path, inside = old + "/"
            guard shown.contains(where: { $0 == old || $0.hasPrefix(inside) }) else { continue }
            let new = move.to.standardizedFileURL.path
            for pane in panes { pane.followDrive(from: old, to: new) }
            shown = places()
            followed = true
        }
        if followed { syncFocusedLocation(); persistTabs() }
    }

    /// Runs disk work in the background, then shows its message or its error.
    /// `@Sendable` is what takes it off the main thread: without it a closure
    /// written in a view or in this class is tied to the main actor, and the
    /// detached task would come straight back to it and freeze the window.
    func perform(_ operation: @escaping @Sendable () async throws -> String) {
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
