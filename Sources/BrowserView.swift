import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct BrowserContainerView: View {
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore
    @State private var layoutName = ""
    @State private var inspectorWidth = InspectorWidth.saved
    /// The most the inspector can take while the files keep enough room.
    @State private var inspectorLimit = InspectorWidth.maximum
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            if window.paneLayout != .single {
                DualPaneActionBar(browser: window.showsTag ? window.tagged : window.focusedBrowser,
                                  otherBrowser: window.otherShowsTag ? window.tagged : window.otherBrowser)
                if let comparison = window.comparison { ComparisonBar(comparison: comparison) }
            }
            HStack(spacing: 0) {
                paneGrid
                    .id(window.activeTabID)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .arrives(window.activeTabID, from: window.tabDirection)
                    .clipped()
                    // The files get their final width at once and the inspector slides
                    // over the free space, like the sidebar.
                    .transaction(value: window.showPreview) { $0.animation = nil }
                if window.showPreview {
                    HStack(spacing: 0) {
                        InspectorDivider(width: $inspectorWidth, limit: inspectorLimit)
                            // Its handle is wider than the line and lies over the panel.
                            .zIndex(1)
                        PreviewPane(browser: window.shownBrowser)
                            .frame(width: InspectorWidth.clamp(inspectorWidth, limit: inspectorLimit))
                    }
                    // Its own background lets what is behind it show through.
                    .background(Theme.windowBG)
                    .transition(.move(edge: .trailing))
                    // Above the files, which already fill its place while it slides out.
                    .zIndex(1)
                }
            }
            .clipped()
            .onGeometryChange(for: CGFloat.self) { InspectorWidth.limit(in: $0.size.width) } action: { inspectorLimit = $0 }
            .animation(Theme.motion(.smooth(duration: 0.28), reduce: reduceMotion), value: window.showPreview)
            Divider().overlay(Theme.stroke)
            if window.showsTag { TagStatusBar(browser: window.tagged) }
            else if window.focusedBrowser.showsComputer { ComputerStatusBar(model: window.focusedBrowser.drives) }
            else { StatusBar(browser: window.focusedBrowser) }
        }
        .background(Theme.windowBG)
        .task(id: window.activeTabID) { window.ensureActivePanesLoaded() }
        .sheet(item: $window.pendingConflict) { prompt in
            FileConflictSheet(prompt: prompt)
                .environmentObject(window)
        }
        .alert("Save Layout", isPresented: $window.showSaveLayout) {
            TextField("Layout name", text: $layoutName)
            Button("Save") {
                window.saveCurrentLayout(named: layoutName)
                layoutName = ""
            }
            Button("Cancel", role: .cancel) { layoutName = "" }
        } message: {
            Text("Saves the current pane arrangement and folders so you can reopen it in one click.")
        }
    }

    @ViewBuilder
    private var paneGrid: some View {
        switch window.paneLayout {
        case .single:
            if let tab = window.activeTab {
                PaneContent(browser: tab.browser, index: 0, showsPath: false)
                    .id(tab.id)
            }
        case .dualHorizontal:
            HStack(spacing: 0) {
                paneCell(index: 0)
                Divider().overlay(Theme.stroke)
                paneCell(index: 1)
            }
        case .dualVertical:
            VStack(spacing: 0) {
                paneCell(index: 0)
                Divider().overlay(Theme.stroke)
                paneCell(index: 1)
            }
        case .three:
            HStack(spacing: 0) {
                paneCell(index: 0)
                Divider().overlay(Theme.stroke)
                VStack(spacing: 0) {
                    paneCell(index: 1)
                    Divider().overlay(Theme.stroke)
                    paneCell(index: 2)
                }
            }
        case .four:
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    paneCell(index: 0)
                    Divider().overlay(Theme.stroke)
                    paneCell(index: 1)
                }
                Divider().overlay(Theme.stroke)
                HStack(spacing: 0) {
                    paneCell(index: 2)
                    Divider().overlay(Theme.stroke)
                    paneCell(index: 3)
                }
            }
        }
    }

    private func paneCell(index: Int) -> some View {
        let browser = window.browser(at: index)
        return PaneContent(browser: browser, index: index)
        .background {
            PaneClickMonitor {
                guard window.showsPanes, window.peekState == nil, window.browser(at: index) === browser,
                      index < window.paneLayout.paneCount else { return }
                window.focusedPaneIndex = index
            }
        }
    }
}

/// One pane: a folder, the computer page or a tag.
private struct PaneContent: View {
    @ObservedObject var browser: BrowserModel
    let index: Int
    /// Where the pane is, when the tab is split.
    var showsPath = true
    @EnvironmentObject var window: WindowState

    var body: some View {
        VStack(spacing: 0) {
            if window.tagPaneIndex == index, let tag = window.activeTab?.tagName {
                TagResultsView(tagName: tag, paneIndex: index)
            } else if browser.showsComputer {
                if showsPath {
                    HStack(spacing: 6) {
                        Image(systemName: ComputerInfo.symbol)
                        Text(browser.title).lineLimit(1)
                        Spacer(minLength: 6)
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    Divider().overlay(Theme.hairline)
                }
                ComputerDrivesView(model: browser.drives, paneIndex: index)
                    .id(ObjectIdentifier(browser.drives))
            } else {
                if showsPath {
                    PathBarView(browser: browser, compact: true)
                    Divider().overlay(Theme.hairline)
                }
                BrowserPane(browser: browser, paneIndex: index)
                    .id(ObjectIdentifier(browser))
            }
        }
    }
}

// Observe mouse-down before native tables, buttons and scroll views consume it.
// Return the original event so selection, dragging and double-clicks still work.
private struct PaneClickMonitor: NSViewRepresentable {
    let activate: () -> Void
    func makeNSView(context: Context) -> Probe {
        let view = Probe()
        view.activate = activate
        return view
    }
    func updateNSView(_ view: Probe, context: Context) { view.activate = activate }
    static func dismantleNSView(_ view: Probe, coordinator: ()) { view.stop() }

    final class Probe: NSView {
        var activate: (() -> Void)?
        private var token: Any?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            token = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
                guard let self, let window = self.window, event.window === window,
                      window.attachedSheet == nil, !self.isHiddenOrHasHiddenAncestor,
                      self.bounds.intersection(self.visibleRect).contains(self.convert(event.locationInWindow, from: nil)) else { return event }
                self.activate?()
                return event
            }
        }
        func stop() {
            if let token { NSEvent.removeMonitor(token) }
            token = nil
        }
    }
}

// MARK: - Top bar

// The window header is shown for every page, above both sidebar and content.
struct AppHeaderBar: View {
    @ObservedObject var browser: BrowserModel
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore
    @State private var titlebarHeight: CGFloat = 28
    /// The window is too narrow for the tightest arrangement and the usual search field.
    @State private var narrow = false

    private var currentLocationTitle: String {
        if window.showSearch { return store.t("sidebar.search") }
        switch window.selection {
        case .home: return store.t("Home")
        case .computer: return store.sidebarLabel("drives", "computer", default: ComputerInfo.displayName)
        case .trash: return store.t("sidebar.trash")
        case .tag(let name):
            return name
        case .folder, .location, .network, .none:
            return browser.title
        case .some(let page):
            return store.title(of: page, tidying: window.tidyTargetURL) ?? browser.title
        }
    }

    /// What the tag and delete buttons act on: the selection of the folder or tag shown.
    private var selectedURLs: [URL] {
        guard !window.showSearch else { return [] }
        if window.showsTag { return window.tagged.shareTargets }
        return window.isBrowsingFolder ? browser.shareTargets : []
    }

    private var isInTrash: Bool {
        guard window.isBrowsingFolder else { return false }
        let trash = store.trashURL.standardizedFileURL.path
        let path = browser.directory.standardizedFileURL.path
        return path == trash || path.hasPrefix(trash + "/")
    }

    private var currentLocationHelp: String {
        window.isBrowsingFolder ? browser.directory.path : currentLocationTitle
    }

    var body: some View {
        VStack(spacing: 0) {
            // Window titlebar row aligned pixel-exact with the macOS traffic-light buttons.
            ZStack {
                Text(currentLocationTitle)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .padding(.horizontal, 90)
                    .allowsHitTesting(false)
            }
            .frame(maxWidth: .infinity)
            .frame(height: titlebarHeight)
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { NSApp.keyWindow?.titlebarDoubleClick() }
            .background(WindowTitlebarMetricsReader(titlebarHeight: $titlebarHeight))
            .help(currentLocationHelp)

            // Main toolbar row: sidebar toggle & navigation on the left, actions + search on the right.
            GlassGroup { HStack(spacing: 10) {
                HeaderButton(symbol: "sidebar.left",
                             title: window.showSidebar ? "Hide Sidebar" : "Show Sidebar",
                             active: window.showSidebar) {
                    window.showSidebar.toggle()
                }
                .headerGroup()
                HStack(spacing: 2) {
                    HeaderButton(symbol: "house", title: "Home", active: window.selection == .home && !window.showSearch) {
                        window.closeSearch()
                        window.selection = .home
                    }
                    HeaderButton(symbol: "chevron.left", title: "Back") { window.goBack() }
                        .disabled(!window.canGoBack)
                    HeaderButton(symbol: "chevron.right", title: "Forward") { window.goForward() }
                        .disabled(!window.canGoForward)
                    HeaderButton(symbol: "chevron.up", title: "Enclosing Folder") { window.goUp() }
                        .disabled(!window.canGoUp)
                    HeaderMenu(symbol: "folder", title: "Folder Hierarchy") {
                        FolderHierarchyMenuItems(browser: browser)
                    }
                    .disabled(!window.isBrowsingFolder || window.showSearch)
                }
                .headerGroup()

                Spacer(minLength: 0).layoutPriority(-1)
                // Home shows no folder, so there is nothing for these to act on.
                if (window.selection ?? .home) != .home {
                    // The widest arrangement that fits. As the window narrows, labels
                    // turn into icons and then related icons into one menu each.
                    ViewThatFits(in: .horizontal) {
                        ForEach(HeaderDensity.allCases) { density in
                            HStack(spacing: 10) {
                                if (window.showsPanes || window.showsTag) && !window.showSearch {
                                    BrowserTopBar(browser: window.shownBrowser, density: density)
                                }
                                HeaderActions(browser: browser, density: density)
                            }
                            .fixedSize()
                        }
                    }
                    .layoutPriority(1)
                    // Outside the alternatives above, so that a large selection is
                    // handed to these menus once rather than once per layout.
                    // A drive can't be tagged, shared or thrown away.
                    if window.selection != .computer {
                        HStack(spacing: 2) {
                            HeaderMenu(symbol: "tag", title: "Tags") {
                                FinderTagMenuItems(urls: selectedURLs, browser: window.shownBrowser)
                            }
                            .disabled(selectedURLs.isEmpty)
                            let shared = FileShareTargets.toolbar(in: window)
                            FileShareToolbarButton(urls: shared, title: store.t("browser.share"))
                            AirDropToolbarButton(urls: shared)
                            HeaderButton(symbol: "trash", title: "Move to Trash") { window.trash(urls: selectedURLs) }
                                .disabled(selectedURLs.isEmpty || isInTrash)
                        }
                        .headerGroup()
                    }
                }
                Spacer(minLength: 0).layoutPriority(-1)

                UniversalSearchField(browser: browser, compact: true, receivesShortcut: true)
                    .frame(minWidth: narrow ? 130 : 190, maxWidth: 300)
            } }
            .padding(.leading, 10)
            .padding(.trailing, 14)
            .padding(.top, 2)
            .padding(.bottom, 7)
        }
        .windowChrome()
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.stroke).frame(height: 1)
        }
        // Only the search field gives way, and only once the menus no longer do.
        .onGeometryChange(for: Bool.self) { $0.size.width < 770 } action: { narrow = $0 }
    }
}

private extension NSWindow {
    /// What a double click on a title bar does, as chosen in System Settings › Desktop & Dock.
    func titlebarDoubleClick() {
        switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
        case "None": break
        case "Minimize": performMiniaturize(nil)
        default: performZoom(nil)
        }
    }
}

private struct WindowTitlebarMetricsReader: NSViewRepresentable {
    @Binding var titlebarHeight: CGFloat

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { update(from: view) }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { update(from: nsView) }
    }

    private func update(from view: NSView) {
        guard let win = view.window else { return }
        if let close = win.standardWindowButton(.closeButton) {
            let rectInWindow = close.convert(close.bounds, to: nil)
            let distFromTopToCenter = win.frame.height - rectInWindow.midY
            let exactHeight = max(28, round(distFromTopToCenter * 2))
            if abs(titlebarHeight - exactHeight) > 0.5 {
                titlebarHeight = exactHeight
            }
        } else {
            let h = win.frame.height - win.contentLayoutRect.height
            if h > 0, abs(titlebarHeight - h) > 0.5 {
                titlebarHeight = h
            }
        }
    }
}

/// The folder shown and every folder above it, nearest first as in Finder.
private struct FolderHierarchyMenuItems: View {
    @ObservedObject var browser: BrowserModel

    var body: some View {
        let folders = Array(browser.directory.folderHierarchy.reversed())
        Picker("Folder Hierarchy", selection: Binding(
            get: { folders.first?.path ?? "" },
            set: { path in
                guard path != folders.first?.path, let url = folders.first(where: { $0.path == path }) else { return }
                browser.navigate(to: url)
            })) {
            ForEach(folders, id: \.path) { url in
                Label(url.labelName, systemImage: symbol(for: url)).tag(url.path)
            }
        }
        .pickerStyle(.inline)
        .labelsHidden()
    }

    private func symbol(for url: URL) -> String {
        if url.path == "/" { return "internaldrive" }
        if url.path == FileManager.default.homeDirectoryForCurrentUser.path { return "house" }
        if url.lastPathComponent == "com~apple~CloudDocs" { return "cloud" }
        return url.deletingLastPathComponent().path == "/Volumes" ? "externaldrive" : "folder"
    }
}

/// How many of the items have each tag.
@MainActor private func tagCounts(of urls: [URL], in listing: BrowserModel) -> [String: Int] {
    var counts: [String: Int] = [:]
    for url in urls {
        // The listing already knows these; only items from elsewhere need the disk.
        for name in Set(listing.item(for: url)?.tags ?? FinderTag.names(on: url)) { counts[name, default: 0] += 1 }
    }
    return counts
}

/// The first tags as a row of dots, as in Finder, and a menu with all of them.
/// `TagDotsRow` draws the row.
struct TagDotsMenuItem: View {
    let urls: [URL]
    let browser: BrowserModel?
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var window: WindowState
    @ObservedObject private var tagCatalog = FinderTagCatalog.shared
    /// As many as fit without making the menu wider.
    static let limit = 10
    static let dotSize: CGFloat = 20

    var body: some View {
        let counts = tagCounts(of: urls, in: browser ?? window.focusedBrowser)
        let every = store.tagsInOrder(tagCatalog.tags)
        let tags = every.filter { !store.isSidebarHidden("tags", $0.name) }.prefix(Self.limit)
        if !tags.isEmpty {
            Menu("Tags") {
                ForEach(tags) { tag in
                    let assigned = counts[tag.name] ?? 0, all = assigned == urls.count
                    Toggle(isOn: Binding(get: { all }, set: { _ in window.setTag(tag, enabled: !all, on: urls) })) {
                        Label { Text(tag.name) } icon: {
                            Image(nsImage: Self.dot(FinderTag.color(for: tag.name).map { NSColor($0) }, mark: all ? "checkmark" : assigned > 0 ? "minus" : nil))
                        }
                    }
                    // macOS 27 hides the pictures in menus that don't ask for them.
                    .labelStyle(.titleAndIcon)
                }
            }
        }
        if !every.isEmpty {
            Menu("All Tags") { FinderTagMenuItems(urls: urls, browser: browser, showsHidden: true) }
        }
    }

    /// A tag without a colour is a ring. The mark says that all of the items have the tag, or only some.
    static func dot(_ color: NSColor?, mark: String?) -> NSImage {
        let image = NSImage(size: NSSize(width: dotSize, height: dotSize), flipped: false) { rect in
            let circle = NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1))
            if let color { color.setFill(); circle.fill() }
            else { NSColor.secondaryLabelColor.setStroke(); circle.stroke() }
            let style = NSImage.SymbolConfiguration(pointSize: 10, weight: .bold)
                .applying(.init(paletteColors: [color == nil ? .labelColor : .white]))
            if let mark, let symbol = NSImage(systemSymbolName: mark, accessibilityDescription: nil)?.withSymbolConfiguration(style) {
                symbol.draw(in: NSRect(x: rect.midX - symbol.size.width / 2, y: rect.midY - symbol.size.height / 2,
                                       width: symbol.size.width, height: symbol.size.height))
            }
            return true
        }
        image.isTemplate = false
        return image
    }
}

extension WindowState {
    func setTag(_ tag: FinderTagDefinition, enabled: Bool, on urls: [URL]) {
        perform {
            for url in urls { try FinderTag.set(tag, enabled: enabled, on: url) }
            return L("Updated tags on \(urls.count) item\(L10n.s(urls.count))")
        }
    }
}

/// Finder's tags with their state on the given items, in the order of the All Tags
/// page. Those hidden from the sidebar are only in the "Show All" menu below. Choosing
/// one adds it to all of the items, or removes it when all of them have it.
struct FinderTagMenuItems: View {
    let urls: [URL]
    var browser: BrowserModel?
    /// Lists all of the tags at once, without "Show All".
    var showsHidden = false
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var window: WindowState
    @ObservedObject private var tagCatalog = FinderTagCatalog.shared

    var body: some View {
        let counts = tagCounts(of: urls, in: browser ?? window.focusedBrowser)
        let all = store.tagsInOrder(tagCatalog.tags)
        let shown = all.filter { showsHidden || !store.isSidebarHidden("tags", $0.name) }
        toggles(shown, counts)
        if all.isEmpty {
            Text("No Finder tags found")
        }
        if shown.count < all.count {
            if !shown.isEmpty { Divider() }
            Menu("Show All") { toggles(all, counts) }
        }
        if !counts.isEmpty {
            Divider()
            Button("Remove All Tags") {
                window.perform {
                    for url in urls { try FinderTag.removeAll(on: url) }
                    return L("Removed tags")
                }
            }
        }
    }

    private func toggles(_ tags: [FinderTagDefinition], _ counts: [String: Int]) -> some View {
        ForEach(tags) { tag in
            let assigned = counts[tag.name] ?? 0
            let allAssigned = !urls.isEmpty && assigned == urls.count
            let all = Binding(get: { allAssigned }, set: { _ in window.setTag(tag, enabled: !allAssigned, on: urls) })
            // A check mark when all have the tag, a dash when only some do.
            Toggle(sources: [all, .constant(assigned > 0)], isOn: \.self) {
                Label { Text(tag.name) } icon: { Image(nsImage: TagMenuItems.swatch(NSColor(tag.color))) }
            }
            // macOS 27 hides the pictures in menus that don't ask for them.
            .labelStyle(.titleAndIcon)
            .disabled(urls.isEmpty)
        }
    }
}

/// How much the top bar is condensed, from the roomiest to the tightest.
enum HeaderDensity: Int, CaseIterable, Identifiable {
    /// Every command is an icon.
    case icons
    /// Rarely combined commands share a menu: Open In, More.
    case groups
    /// The view controls are grouped as well.
    case compact
    /// One View menu and one Actions menu.
    case menus

    var id: Int { rawValue }
}

/// An icon that opens a menu, in the size and style of `HeaderButton`.
struct HeaderMenu<Content: View>: View {
    let symbol: String
    let title: String
    var active = false
    @ViewBuilder let content: () -> Content
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.locale) private var locale

    var body: some View {
        Menu(content: content) {
            // Without its own label, the menu takes the name of a new picture for its own.
            Image(systemName: symbol)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(active ? Theme.accentText : Theme.secondary)
                .accessibilityLabel(L10n.ui(title, locale))
        }
        .menuStyle(.borderlessButton)
        .tint(active ? Theme.accentText : Theme.secondary)
        .fixedSize()
        .padding(.horizontal, 6)
        .frame(height: 30)
        .background(Capsule().fill(active ? Theme.accentSoft : hovering && isEnabled ? Theme.strongFill : Color.clear))
        .animation(Theme.motion(.easeOut(duration: 0.12)), value: hovering)
        .onHover { hovering = $0 }
        .help(L10n.ui(title, locale))
        .accessibilityLabel(L10n.ui(title, locale))
    }
}

private extension View {
    /// The piece of glass that holds related header buttons.
    func headerGroup() -> some View {
        padding(2).liquidGlass(interactive: true, fill: Theme.subtleFill)
    }
}

/// New Folder, Terminal, Favorites and the other commands for the folder shown.
struct HeaderActions: View {
    @ObservedObject var browser: BrowserModel
    let density: HeaderDensity
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore

    private struct Command: Identifiable {
        let symbol: String
        let title: String
        var active = false
        var enabled = true
        let run: () -> Void
        var id: String { symbol }
    }

    /// The computer page shows drives rather than the folder in `browser`.
    private var onComputer: Bool { !window.canUseFolderBehind }

    private var favoriteTargets: [URL] {
        if onComputer || window.showsTag { return window.favoriteTargets }
        return window.isBrowsingFolder && !browser.selection.isEmpty ? Array(browser.selection) : [browser.directory]
    }

    private var newFolder: Command {
        Command(symbol: "folder.badge.plus", title: L("New Folder in \(browser.title)")) { window.sheet = .newFolder(browser.directory) }
    }
    private var tidy: Command {
        Command(symbol: "wand.and.stars", title: L("Tidy \(browser.title)")) { window.tidyFolder(browser.directory) }
    }
    private var terminal: Command {
        Command(symbol: "terminal",
                title: window.canOpenInTools ? L("Open \(window.currentToolFolder.labelName) in Terminal") : "Open in Terminal",
                enabled: window.canOpenInTools) { window.openInTerminal() }
    }
    private var editor: Command {
        Command(symbol: "chevron.left.forwardslash.chevron.right",
                title: window.canOpenInTools ? L("Open \(window.currentToolFolder.labelName) in Editor") : "Open in Editor",
                enabled: window.canOpenInTools) { window.openInEditor() }
    }
    private var favorite: Command {
        Command(symbol: "star.fill", title: "Add to or Remove from Favorites",
                active: !favoriteTargets.isEmpty && favoriteTargets.allSatisfy { store.isBookmarked($0) },
                enabled: !favoriteTargets.isEmpty) {
            let targets = favoriteTargets
            if targets.allSatisfy({ store.isBookmarked($0) }) {
                for url in targets { store.toggleBookmark(url) }
                window.statusMessage = L("Removed from Favorites")
            } else {
                for url in targets { store.bookmarkFolder(url) }
                window.statusMessage = L("Added to Favorites")
            }
        }
    }
    private var hidden: Command {
        Command(symbol: browser.showHidden ? "eye.fill" : "eye.slash",
                title: browser.showHidden ? "Hide Hidden Files" : "Show Hidden Files",
                active: browser.showHidden) { browser.showHidden.toggle() }
    }
    private var refresh: Command {
        Command(symbol: "arrow.clockwise", title: onComputer || window.showsTag ? "Refresh" : L("Refresh \(browser.title)")) {
            if onComputer || window.showsTag { window.refresh() } else { Task { await browser.reload() } }
        }
    }

    var body: some View {
        HStack(spacing: 2) {
            if onComputer { driveActions } else { folderActions }
        }
        .headerGroup()
    }

    /// There is nothing to create, tidy or hide among the drives.
    @ViewBuilder private var driveActions: some View {
        let items = store.showFavorites ? [terminal, editor, favorite, refresh] : [terminal, editor, refresh]
        if density == .menus {
            HeaderMenu(symbol: "ellipsis.circle", title: "Actions") { entries(items) }
        } else {
            ForEach(items, content: button)
        }
    }

    @ViewBuilder private var folderActions: some View {
        switch density {
        case .icons:
            let items = store.showFavorites
                ? [newFolder, tidy, terminal, editor, favorite, hidden, refresh]
                : [newFolder, tidy, terminal, editor, hidden, refresh]
            ForEach(items, content: button)
        case .groups, .compact:
            button(newFolder)
            menu("terminal", "Open In", [terminal, editor])
            if store.showFavorites { button(favorite) }
            menu("ellipsis.circle", "More", [tidy, hidden, refresh], active: browser.showHidden)
        case .menus:
            HeaderMenu(symbol: "ellipsis.circle", title: "Actions") {
                entries([newFolder])
                Divider()
                entries([terminal, editor])
                Divider()
                entries(store.showFavorites ? [favorite, tidy, hidden, refresh] : [tidy, hidden, refresh])
            }
        }
    }

    private func button(_ command: Command) -> some View {
        HeaderButton(symbol: command.symbol, title: command.title, active: command.active, action: command.run)
            .disabled(!command.enabled)
    }

    private func menu(_ symbol: String, _ title: String, _ commands: [Command], active: Bool = false) -> some View {
        HeaderMenu(symbol: symbol, title: title, active: active) { entries(commands) }
    }

    private func entries(_ commands: [Command]) -> some View {
        ForEach(commands) { command in
            Button(action: command.run) { Label(L10n.ui(command.title), systemImage: command.symbol) }
                .disabled(!command.enabled)
        }
    }
}

/// View mode, sorting, grouping and pane layout of the folder, drives or tag shown.
struct BrowserTopBar: View {
    @ObservedObject var browser: BrowserModel
    var density = HeaderDensity.icons
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore

    var body: some View {
        HStack(spacing: 5) {
            switch density {
            case .icons, .groups:
                HStack(spacing: 2) {
                    ForEach(ViewMode.allCases) { mode in
                        HeaderButton(symbol: mode.symbol, title: mode.label, active: browser.viewMode == mode, marksActive: false) { browser.show(mode) }
                    }
                }
                .background {
                    SlidingHighlight(x: ViewMode.allCases.firstIndex(of: browser.viewMode).map { CGFloat($0) * (HeaderButton.width + 2) },
                                     width: HeaderButton.width) { Capsule().fill(Theme.accentSoft) }
                }
                .headerGroup()
                HStack(spacing: 2) {
                    HeaderMenu(symbol: "arrow.up.arrow.down", title: L10n.ui("Sort by") + " · " + L10n.ui(browser.sortKey.label, store.locale)) { SortMenuItems(browser: browser, direction: false) }
                    HeaderButton(symbol: browser.sortAscending ? "arrow.up" : "arrow.down",
                                 title: browser.sortAscending ? "Sort Descending" : "Sort Ascending") {
                        browser.sortAscending.toggle()
                    }
                    HeaderMenu(symbol: "rectangle.3.group", title: L10n.ui("Group by") + " · " + L10n.ui(browser.grouping.rawValue, store.locale),
                               active: browser.grouping != .none) { GroupMenuItems(browser: browser) }
                }
                .headerGroup()
                HStack(spacing: 2) { paneButtons }.headerGroup()
            case .compact:
                HStack(spacing: 2) {
                    HeaderMenu(symbol: browser.viewMode.symbol, title: "View as") { ViewMenuItems(browser: browser) }
                    HeaderMenu(symbol: "arrow.up.arrow.down", title: L10n.ui("Sort by") + " · " + L10n.ui("Group by"),
                               active: browser.grouping != .none) { arrangeItems }
                    paneButtons
                }
                .headerGroup()
            case .menus:
                HeaderMenu(symbol: browser.viewMode.symbol, title: "View") {
                    ViewMenuItems(browser: browser)
                    arrangeItems
                    Divider()
                    Menu("Pane layout") { LayoutMenuItems() }
                    Toggle("Inspector", isOn: $window.showPreview)
                }
                .headerGroup()
            }
        }
    }

    @ViewBuilder private var paneButtons: some View {
        HeaderMenu(symbol: window.paneLayout.symbol, title: "Pane layout", active: window.paneLayout != .single) { LayoutMenuItems() }
        HeaderButton(symbol: "sidebar.right", title: "Toggle Inspector", active: window.showPreview) {
            window.showPreview.toggle()
        }
    }

    @ViewBuilder private var arrangeItems: some View {
        SortMenuItems(browser: browser)
        GroupMenuItems(browser: browser)
    }
}

// The choices of the top bar, also used by the menu of a folder's empty space.

struct ViewMenuItems: View {
    @ObservedObject var browser: BrowserModel

    var body: some View {
        Picker("View as", selection: Binding(get: { browser.viewMode }, set: browser.show)) {
            ForEach(ViewMode.allCases) { mode in Label(L10n.ui(mode.label), systemImage: mode.symbol).tag(mode) }
        }.pickerStyle(.inline)
    }
}

struct SortMenuItems: View {
    @ObservedObject var browser: BrowserModel
    /// The top bar has a button of its own for the direction when there is room.
    var direction = true
    @EnvironmentObject var store: AppStore

    var body: some View {
        Picker("Sort by", selection: $browser.sortKey) {
            ForEach(browser.listsDrives ? SortKey.forDrives : browser.listsTagged ? SortKey.allCases : SortKey.forFolders) { key in
                Text(L10n.ui(key.label, store.locale)).tag(key)
            }
        }.pickerStyle(.inline)
        if direction {
            Button(browser.sortAscending ? "Sort Descending" : "Sort Ascending") { browser.sortAscending.toggle() }
        }
    }
}

struct GroupMenuItems: View {
    @ObservedObject var browser: BrowserModel
    @EnvironmentObject var store: AppStore

    var body: some View {
        Picker("Group by", selection: Binding(get: { browser.grouping }, set: browser.group(by:))) {
            ForEach(browser.listsDrives ? Grouping.forDrives : Grouping.allCases) { group in
                Text(L10n.ui(group.rawValue, store.locale)).tag(group)
            }
        }.pickerStyle(.inline)
    }
}

struct LayoutMenuItems: View {
    /// The context menu leaves them out; they are in the toolbar and the View menu.
    var saved = true
    @EnvironmentObject var window: WindowState

    var body: some View {
        Picker("Pane layout", selection: Binding(get: { window.paneLayout }, set: { window.setPaneLayout($0) })) {
            ForEach(PaneLayout.allCases) { layout in
                Label(L10n.ui(layout.label), systemImage: layout.symbol).tag(layout)
            }
        }
        .pickerStyle(.inline)
        .labelsHidden()
        if window.paneLayout.paneCount == 2 {
            Divider()
            Button("Swap Panes") { window.swapPanes() }
        }
        if saved {
            Divider()
            SavedLayoutItems()
        }
    }
}

struct SavedLayoutItems: View {
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore

    var body: some View {
        Button("Save Current Layout…") { window.showSaveLayout = true }
        if !store.savedLayouts.isEmpty {
            Menu("Saved Layouts") {
                ForEach(store.savedLayouts) { saved in
                    Button(saved.name) { window.applySavedLayout(saved) }
                }
                Divider()
                Button("Clear Saved Layouts") { store.savedLayouts = [] }
            }
        }
    }
}

extension BrowserModel {
    /// Only icons are grouped.
    func show(_ mode: ViewMode) {
        viewMode = mode
        if mode != .icons { grouping = .none }
    }

    func group(by group: Grouping) {
        // First the view: the drives come back to icons grouped by kind.
        if group != .none { viewMode = .icons }
        grouping = group
    }
}

// Full label-sized hit regions, rather than only the painted SF Symbol.
struct HeaderButton: View {
    let symbol: String
    let title: String
    var active = false
    /// Off in a row whose highlight slides from one button to the next.
    var marksActive = true
    let action: () -> Void
    static let width: CGFloat = 32
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.locale) private var locale

    private var fill: Color {
        if active { return marksActive ? Theme.accentSoft : .clear }
        return hovering && isEnabled ? Theme.strongFill : .clear
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(active ? Theme.accentText : Theme.secondary)
                .frame(width: Self.width, height: 30)
                .background(Capsule().fill(fill))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(Theme.motion(.easeOut(duration: 0.12)), value: hovering)
        .onHover { hovering = $0 }
        .help(L10n.ui(title, locale))
        .accessibilityLabel(L10n.ui(title, locale))
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

/// The tabs above what the active one shows, the same for every page but Home.
struct TabbedPage<Content: View>: View {
    @EnvironmentObject var store: AppStore
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            if store.tabBarPosition != "side" { BrowserTabBar() }
            Divider().overlay(Theme.stroke)
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct BrowserTabBar: View {
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore

    var body: some View {
        Group {
            switch store.tabStyle {
            case .glass: glassBar
            case .finder: FinderTabBar()
            case .legacy: LegacyTabBar()
            }
        }
        .padding(.horizontal, store.tabStyle == .legacy ? 0 : 10)
        .windowChrome()
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.stroke).frame(height: 1).allowsHitTesting(false)
        }
    }

    private static let gap: CGFloat = 4

    private var glassBar: some View {
        HStack(spacing: 6) {
            TabScroller {
                HStack(spacing: Self.gap) {
                    ForEach(window.orderedTabs) { tab in
                        TabChip(tab: tab)
                            .id(tab.id)
                            .modifier(TabReorderDrop(tab: tab))
                    }
                }
                .background { activeTab }
                .padding(.vertical, 5)
                .animatesTabs(window.orderedTabs)
            }
            HeaderButton(symbol: "plus", title: "New Tab") {
                window.newTab()
            }
            .headerGroup()
        }
    }

    private var activeTab: some View {
        let tabs = window.orderedTabs
        let index = tabs.firstIndex { $0.id == window.activeTabID }
        return SlidingHighlight(x: index.map { tabs[..<$0].reduce(0) { $0 + TabChip.width(of: $1) + Self.gap } },
                                width: index.map { TabChip.width(of: tabs[$0]) } ?? 0) {
            Color.clear.liquidGlass(fill: Theme.windowBG)
        }
    }
}

/// Scrolls the tabs sideways and keeps the active one in view.
private struct TabScroller<Content: View>: View {
    @EnvironmentObject var window: WindowState
    @ViewBuilder let content: Content

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) { content }
                .onChange(of: window.activeTabID) { _, id in
                    // Files held over a tab opened it: another one must not slide under them.
                    if let id, window.springTab == nil { Task { @MainActor in
                        await Task.yield()
                        guard window.activeTabID == id, window.tabs.contains(where: { $0.id == id }) else { return }
                        proxy.scrollTo(id, anchor: .center)
                    } }
                }
                .onAppear {
                    if let id = window.activeTabID { proxy.scrollTo(id) }
                }
        }
    }
}

private struct TabMotion: ViewModifier {
    let ids: [UUID]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.animation(Theme.motion(.easeInOut(duration: 0.18), reduce: reduceMotion), value: ids)
    }
}

private extension View {
    /// Tabs make room when one is opened, closed or moved. Resizing the window
    /// or switching tabs changes no order, so neither is animated.
    func animatesTabs(_ tabs: [TabModel]) -> some View { modifier(TabMotion(ids: tabs.map(\.id))) }
}

/// Moves a tab dragged onto another one before or after it. A line shows where it goes.
private struct TabReorderDrop: ViewModifier {
    let tab: TabModel
    @EnvironmentObject var window: WindowState
    @State private var width: CGFloat = 0
    @State private var edge: SidebarInsertionEdge?

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .overlay(alignment: edge == .after ? .trailing : .leading) {
                if edge != nil {
                    Capsule().fill(Theme.accent).frame(width: 2.5).padding(.vertical, 4)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .onDrop(of: [.fileURL, .plainText], delegate: TabDrop(target: tab, window: window, width: width, edge: $edge))
    }
}

/// Another tab goes before or after this one. Files only open the tab.
private struct TabDrop: DropDelegate {
    let target: TabModel
    let window: WindowState
    let width: CGFloat
    @Binding var edge: SidebarInsertionEdge?

    private func carriesFiles(_ info: DropInfo) -> Bool { info.hasItemsConforming(to: [.fileURL]) }

    /// Pinned tabs stay in front of the others, so a tab can't cross over.
    private var dragged: TabModel? {
        guard let id = window.draggedTab, id != target.id, let tab = window.tabs.first(where: { $0.id == id }),
              tab.pinned == target.pinned else { return nil }
        return tab
    }

    /// Nil where letting go would leave the tab in its place.
    private func edge(for info: DropInfo) -> SidebarInsertionEdge? {
        guard !carriesFiles(info), let dragged else { return nil }
        let edge: SidebarInsertionEdge = info.location.x < width / 2 ? .before : .after
        let order = window.orderedTabs.map { $0.id.uuidString }
        let moved = SidebarOrdering.insert(order, source: dragged.id.uuidString, at: SidebarInsertion(row: target.id.uuidString, edge: edge))
        return moved == order ? nil : edge
    }

    func validateDrop(info: DropInfo) -> Bool { carriesFiles(info) || dragged != nil }

    func dropEntered(info: DropInfo) {
        if carriesFiles(info) { window.filesEntered(tab: target.id) } else { edge = edge(for: info) }
    }

    func dropExited(info: DropInfo) {
        window.filesLeft(tab: target.id)
        edge = nil
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        if carriesFiles(info) { return DropProposal(operation: .cancel) }
        let new = edge(for: info)
        if new != edge { edge = new }
        return DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        window.filesLeft(tab: target.id)
        let place = edge(for: info), id = window.draggedTab
        edge = nil
        window.draggedTab = nil
        guard let place, let id, let provider = info.itemProviders(for: [.plainText]).first else { return false }
        // Other text can be dropped here too, after a tab that was let go elsewhere.
        _ = provider.loadObject(ofClass: String.self) { [window, target] text, _ in
            guard text == id.uuidString else { return }
            DispatchQueue.main.async { window.moveTab(dragged: id, target: target.id, edge: place) }
        }
        return true
    }
}

/// The right-click menu of a tab, in the top bar and in the sidebar.
struct TabContextMenu: ViewModifier {
    @ObservedObject var tab: TabModel
    @EnvironmentObject var window: WindowState
    @State private var showRename = false
    @State private var renameText = ""

    private func hasColor(_ name: String?) -> Binding<Bool> {
        Binding(get: { tab.colorName == name }, set: { _ in tab.colorName = name; window.persistTabs() })
    }

    func body(content: Content) -> some View {
        content
            .contextMenu {
                Button(tab.pinned ? "Unpin Tab" : "Pin Tab") { window.togglePin(tab.id) }
                Button("Duplicate Tab") { window.duplicateTab(tab.id) }
                Button("Rename Tab…") {
                    renameText = tab.title
                    showRename = true
                }
                Menu("Color") {
                    Toggle("None", isOn: hasColor(nil))
                    ForEach(TabColor.names, id: \.self) { name in
                        Toggle(L10n.ui(name), isOn: hasColor(name))
                    }
                }
                Divider()
                Button("Close Tab") { window.closeTab(tab.id) }
                    .disabled(tab.pinned)
                Button("Close Other Tabs") {
                    for other in window.tabs where other.id != tab.id && !other.pinned {
                        window.closeTab(other.id)
                    }
                }
                .disabled(!window.tabs.contains { $0.id != tab.id && !$0.pinned })
            }
            .alert("Rename Tab", isPresented: $showRename) {
                TextField("Title", text: $renameText)
                Button("Rename") {
                    let trimmed = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
                    tab.customTitle = trimmed.isEmpty ? nil : trimmed
                    window.persistTabs()
                }
                Button("Cancel", role: .cancel) {}
            }
    }
}

struct TabChip: View {
    @ObservedObject var tab: TabModel
    @ObservedObject var browser: BrowserModel
    @EnvironmentObject var window: WindowState
    // The names of workspaces and collections come from here.
    @EnvironmentObject var store: AppStore
    @State private var hovering = false

    init(tab: TabModel) {
        self.tab = tab
        self.browser = tab.browser
    }

    static let height: CGFloat = 30
    static func width(of tab: TabModel) -> CGFloat { tab.pinned ? 112 : 174 }

    private var isActive: Bool { window.activeTabID == tab.id }
    private var tint: Color {
        TabColor.color(tab.colorName)
            ?? tab.leadingTag.flatMap { FinderTag.color(for: $0) }
            ?? Theme.accent
    }

    var body: some View {
        HStack(spacing: 5) {
            Button { window.activateTab(tab.id) } label: {
                HStack(spacing: 5) {
                    Image(systemName: tab.symbol).font(.system(size: 10)).foregroundStyle(tint)
                    Text(tab.title).font(.system(size: 11.5, weight: isActive ? .semibold : .regular))
                        .foregroundStyle(isActive ? Theme.text : Theme.secondary).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, minHeight: Self.height, alignment: .leading)
                .contentShape(Rectangle())
            }
            // On macOS 15 a plain button keeps the mouse, and the tab can't be dragged.
            .buttonStyle(DraggableButtonStyle())
            .onDrag {
                window.draggedTab = tab.id
                return NSItemProvider(object: tab.id.uuidString as NSString)
            }
            if tab.pinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 8))
                    .foregroundStyle(Theme.tertiary)
            } else {
                Button { window.closeTab(tab.id) } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(Theme.secondary)
                        .hoverFill(Circle().inset(by: -5))
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Close Tab")
                .accessibilityLabel("Close Tab")
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, 4)
        .frame(width: Self.width(of: tab), height: Self.height)
        // The glass of the active tab lies behind the whole row and slides along it.
        .background(Capsule().fill(isActive ? Color.clear : hovering ? Theme.strongFill : Theme.subtleFill))
        .contentShape(Capsule())
        .onHover { hovering = $0 }
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .modifier(TabContextMenu(tab: tab))
    }
}

// MARK: - Finder-style tabs

/// Tabs as in macOS Finder: one capsule across the window, shared equally by
/// the tabs, with a round New Tab button beside it.
private struct FinderTabBar: View {
    @EnvironmentObject var window: WindowState
    @Environment(\.locale) private var locale
    @State private var hoveringAdd = false

    private static let height: CGFloat = 28
    private static let inset: CGFloat = 2
    /// Below this width the tabs scroll instead of shrinking further.
    private static let minTabWidth: CGFloat = 120

    var body: some View {
        HStack(spacing: 5) {
            GeometryReader { geometry in
                let tabs = window.orderedTabs
                let available = geometry.size.width - Self.inset * 2
                let width = max(Self.minTabWidth, available / CGFloat(max(tabs.count, 1)))
                TabScroller {
                    HStack(spacing: 0) {
                        ForEach(Array(tabs.enumerated()), id: \.element.id) { index, tab in
                            FinderTab(tab: tab, showsSeparator: showsSeparator(after: index, in: tabs))
                                .frame(width: width)
                                .id(tab.id)
                                .modifier(TabReorderDrop(tab: tab))
                        }
                    }
                    .background {
                        SlidingHighlight(x: tabs.firstIndex { $0.id == window.activeTabID }.map { CGFloat($0) * width }, width: width) {
                            Color.clear.liquidGlass(fill: Theme.tabSelected)
                        }
                    }
                    .padding(Self.inset)
                    .animatesTabs(tabs)
                }
            }
            .frame(height: Self.height)
            .background(Capsule().fill(Theme.tabTrack))
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(Theme.stroke, lineWidth: 0.5).allowsHitTesting(false))

            Button { window.newTab() } label: {
                Image(systemName: "plus")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.text)
                    .frame(width: Self.height, height: Self.height)
                    .background(Circle().fill(hoveringAdd ? Theme.strongFill : Color.clear))
                    .background(Circle().fill(Theme.tabTrack))
                    .overlay(Circle().strokeBorder(Theme.stroke, lineWidth: 0.5))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .onHover { hoveringAdd = $0 }
            .help(L10n.ui("New Tab", locale))
            .accessibilityLabel(L10n.ui("New Tab", locale))
        }
        .padding(.vertical, 5)
    }

    /// Finder draws a line only between two tabs that are both inactive.
    private func showsSeparator(after index: Int, in tabs: [TabModel]) -> Bool {
        guard index + 1 < tabs.count else { return false }
        return tabs[index].id != window.activeTabID && tabs[index + 1].id != window.activeTabID
    }
}

/// Tabs as in Finder up to macOS Sequoia: rectangles that fill the bar from edge
/// to edge, the active one in the color of the toolbar above it.
private struct LegacyTabBar: View {
    @EnvironmentObject var window: WindowState
    @Environment(\.locale) private var locale
    @State private var hoveringAdd = false

    private static let height: CGFloat = 27
    private static let minTabWidth: CGFloat = 120

    var body: some View {
        HStack(spacing: 0) {
            GeometryReader { geometry in
                let tabs = window.orderedTabs
                let width = max(Self.minTabWidth, geometry.size.width / CGFloat(max(tabs.count, 1)))
                TabScroller {
                    HStack(spacing: 0) {
                        ForEach(tabs) { tab in
                            FinderTab(tab: tab, showsSeparator: true, legacy: true)
                                .frame(width: width, height: Self.height)
                                .id(tab.id)
                                .modifier(TabReorderDrop(tab: tab))
                        }
                    }
                    .animatesTabs(tabs)
                }
            }
            Button { window.newTab() } label: {
                Image(systemName: "plus")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondary)
                    .frame(width: 30, height: Self.height)
                    .background(hoveringAdd ? Theme.strongFill : Color.clear)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hoveringAdd = $0 }
            .help(L10n.ui("New Tab", locale))
            .accessibilityLabel(L10n.ui("New Tab", locale))
        }
        .frame(height: Self.height)
        .background(Theme.tabLegacyTrack)
        .overlay(alignment: .top) {
            Rectangle().fill(Theme.stroke).frame(height: 1).allowsHitTesting(false)
        }
    }
}

private struct FinderTab: View {
    @ObservedObject var tab: TabModel
    @ObservedObject var browser: BrowserModel
    let showsSeparator: Bool
    let legacy: Bool
    @EnvironmentObject var window: WindowState
    // The names of workspaces and collections come from here.
    @EnvironmentObject var store: AppStore
    @State private var hovering = false

    init(tab: TabModel, showsSeparator: Bool, legacy: Bool = false) {
        self.tab = tab
        self.browser = tab.browser
        self.showsSeparator = showsSeparator
        self.legacy = legacy
    }

    private var shape: AnyShape { legacy ? AnyShape(Rectangle()) : AnyShape(Capsule()) }

    private var isActive: Bool { window.activeTabID == tab.id }

    var body: some View {
        Button { window.activateTab(tab.id) } label: {
            HStack(spacing: 5) {
                if let color = TabColor.color(tab.colorName) {
                    Circle().fill(color).frame(width: 7, height: 7)
                }
                Text(tab.title)
                    .font(.system(size: 11, weight: legacy ? .regular : .medium))
                    .foregroundStyle(isActive ? Theme.text : Theme.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            // Room for the close button on the left, matched on the right so
            // the title stays centered.
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                if isActive {
                    // Otherwise the glass behind the row marks it.
                    if legacy { Theme.sidebarBG }
                } else if hovering {
                    shape.fill(Theme.subtleFill)
                }
            }
            .contentShape(shape)
        }
        // On macOS 15 a plain button keeps the mouse, and the tab can't be dragged.
        .buttonStyle(DraggableButtonStyle())
        .onDrag {
            window.draggedTab = tab.id
            return NSItemProvider(object: tab.id.uuidString as NSString)
        }
        .overlay(alignment: .leading) { leadingControl.padding(.leading, 4) }
        .overlay(alignment: .trailing) {
            if showsSeparator {
                Rectangle().fill(Theme.strongFill).frame(width: 1, height: legacy ? nil : 16).allowsHitTesting(false)
            }
        }
        .onHover { hovering = $0 }
        .help(tab.title)
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .modifier(TabContextMenu(tab: tab))
    }

    @ViewBuilder
    private var leadingControl: some View {
        if tab.pinned {
            Image(systemName: "pin.fill")
                .font(.system(size: 8))
                .foregroundStyle(Theme.tertiary)
                .frame(width: 18, height: 18)
                .allowsHitTesting(false)
        } else if hovering {
            Button { window.closeTab(tab.id) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(Theme.secondary)
                    .frame(width: legacy ? 16 : 18, height: legacy ? 16 : 18)
                    .background(legacy ? AnyShape(RoundedRectangle(cornerRadius: 3)).fill(Theme.strongFill) : AnyShape(Circle()).fill(Theme.strongFill))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Close Tab")
            .accessibilityLabel("Close Tab")
        }
    }
}

// MARK: - Path bar

struct PathBreadcrumbsView: View {
    @ObservedObject var browser: BrowserModel
    var compact = false

    private static let end = "end"
    private var crumbs: [URL] { browser.directory.folderHierarchy }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 3) {
                    ForEach(Array(crumbs.enumerated()), id: \.element.path) { index, url in
                        if index > 0 {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 8, weight: .semibold))
                                .foregroundStyle(Theme.tertiary)
                        }
                        Button { browser.navigate(to: url) } label: {
                            Text(url.displayName)
                                .font(.system(size: compact ? 10.5 : 11, weight: index == crumbs.count - 1 ? .semibold : .regular))
                                .foregroundStyle(index == crumbs.count - 1 ? Theme.text : Theme.secondary)
                                // Reaches into the space around the name, so the bar stays as high as it was.
                                .padding(.horizontal, 3).padding(.vertical, 2)
                                .contentShape(Rectangle())
                                .hoverFill(RoundedRectangle(cornerRadius: 4))
                                .padding(.horizontal, -3).padding(.vertical, -2)
                        }
                        .buttonStyle(.plain)
                    }
                    Color.clear.frame(width: 1, height: 1).id(Self.end)
                }
            }
            // The end of a long path says where you are; the start can be scrolled to.
            // Scrolling has to wait until the new width is laid out.
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { _ in
                Task { proxy.scrollTo(Self.end, anchor: .trailing) }
            }
            .onChange(of: browser.directory) { _, _ in
                Task { proxy.scrollTo(Self.end, anchor: .trailing) }
            }
        }
    }
}

struct PathBarView: View {
    @ObservedObject var browser: BrowserModel
    var compact = false

    var body: some View {
        HStack(spacing: 6) {
            PathBreadcrumbsView(browser: browser, compact: compact)
            Spacer(minLength: 6)
        }
        .padding(.horizontal, compact ? 10 : 12)
        .padding(.vertical, compact ? 4 : 5)
    }
}

// MARK: - Status bar & Dual Pane bar

struct StatusBar: View {
    @ObservedObject var browser: BrowserModel
    @EnvironmentObject var store: AppStore
    @State private var freeSpace: String?

    var body: some View {
        HStack(spacing: 8) {
            PathBreadcrumbsView(browser: browser, compact: false)
                .layoutPriority(1)

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                if browser.isLoading && browser.items.isEmpty {
                    // Not "0 items" for a folder that is still being read.
                    Text(L("Loading…"))
                } else if let count = browser.filterCount {
                    Text(L("\(count.shown) of \(count.total) items"))
                } else {
                    Text(L("\(browser.items.count) items"))
                }
                if !browser.selection.isEmpty {
                    let selected = browser.selectedItems
                    let total = selected.reduce(Int64(0)) { $0 + $1.size }
                    Text("· " + L("\(selected.count) selected") + (total > 0 ? " (\(Formatters.amount(total)))" : ""))
                }
                if let free = freeSpace {
                    Text("· \(free) \(store.t("browser.available"))")
                }
            }
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)

            IconSizeSlider(width: 84, compact: true)
                .disabled(browser.viewMode != .icons)
                .opacity(browser.viewMode == .icons ? 1 : 0.4)
        }
        .font(.system(size: 11))
        .foregroundStyle(Theme.secondary)
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .padding(.vertical, 3)
        .windowChrome()
        // Read again when the folder's contents change: copying or trashing in it
        // is what changes the space left.
        .task(id: browser.directory.path + "|\(browser.items.count)") {
            let dir = browser.directory
            freeSpace = await DiskSpace.read(dir).map { Formatters.amount($0.free) }
        }
    }
}

/// Seven-step icon size slider shared by the status bar and Settings.
struct IconSizeSlider: View {
    @EnvironmentObject var store: AppStore
    var width: CGFloat = 120
    var compact = false

    private var step: Binding<Double> {
        Binding(get: { Double(store.iconSizeStep) },
                set: { store.iconSizeStep = Int($0.rounded()) })
    }

    var body: some View {
        HStack(spacing: compact ? 1 : 3) {
            stepButton("square.grid.3x3", L("Smaller icons"), delta: -1, size: compact ? 9 : 11)
            Slider(value: step, in: 0...Double(AppStore.iconSizeSteps.count - 1), step: 1)
                .controlSize(compact ? .mini : .small)
                .frame(width: width)
                .labelsHidden()
                .accessibilityLabel(store.t("settings.iconDensity"))
            stepButton("square.grid.2x2", L("Larger icons"), delta: 1, size: compact ? 11 : 13)
        }
        .fixedSize()
        .help(store.t("settings.iconDensity"))
    }

    private func stepButton(_ symbol: String, _ label: String, delta: Int, size: CGFloat) -> some View {
        Button { store.iconSizeStep += delta } label: {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(Theme.secondary)
                .statusBarHitArea(compact)
        }
        .buttonStyle(.plain)
        .disabled(!(0..<AppStore.iconSizeSteps.count).contains(store.iconSizeStep + delta))
        .help(label)
        .accessibilityLabel(label)
    }
}

private extension View {
    /// At least 20 points to hit. In the status bar that reaches into its margins,
    /// so the bar doesn't get higher and take room from the files.
    func statusBarHitArea(_ compact: Bool) -> some View {
        frame(minWidth: 20, minHeight: 20)
            .contentShape(Rectangle())
            .padding(.vertical, compact ? -4 : 0)
    }
}

/// Seven-step slider for the space between items in icon view.
struct IconSpacingSlider: View {
    @EnvironmentObject var store: AppStore
    var width: CGFloat = 170

    var body: some View {
        HStack(spacing: 7) {
            stepButton("arrow.right.and.line.vertical.and.arrow.left", L("Less space between icons"), delta: -1)
            Slider(value: Binding(get: { Double(store.iconSpacing) }, set: { set(Int($0.rounded())) }),
                   in: 0...Double(AppStore.iconSpacings.count - 1), step: 1)
                .controlSize(.small)
                .frame(width: width)
                .labelsHidden()
                .accessibilityLabel(L("Space between icons"))
            stepButton("arrow.left.and.line.vertical.and.arrow.right", L("More space between icons"), delta: 1)
        }
        .fixedSize()
        .help(L("Space between icons"))
    }

    private func set(_ step: Int) {
        let step = min(max(step, 0), AppStore.iconSpacings.count - 1)
        if step != store.iconSpacing { store.iconSpacing = step }
    }

    private func stepButton(_ symbol: String, _ label: String, delta: Int) -> some View {
        Button { set(store.iconSpacing + delta) } label: {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.secondary)
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!(0..<AppStore.iconSpacings.count).contains(store.iconSpacing + delta))
        .help(label)
        .accessibilityLabel(label)
    }
}

struct DualPaneActionBar: View {
    @ObservedObject var browser: BrowserModel
    @ObservedObject var otherBrowser: BrowserModel
    @EnvironmentObject var window: WindowState

    var body: some View {
        HStack(spacing: 10) {
            transferButton("Copy to “\(otherBrowser.title)”", move: false)
            transferButton("Move to “\(otherBrowser.title)”", move: true)

            Spacer()
            compareButton
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Theme.sidebarBG.opacity(0.7))
    }

    private var compareButton: some View {
        let isOn = window.comparison != nil
        return Button { window.toggleComparison() } label: {
            Label("Compare", systemImage: "plus.forwardslash.minus")
                .font(.system(size: 11.5, weight: .semibold))
                .lineLimit(1)
                .foregroundStyle(isOn ? Theme.onAccent : Theme.text)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(isOn ? Theme.accent : Theme.subtleFill))
                .contentShape(Capsule())
                .hoverFill()
        }
        .buttonStyle(.plain)
        .fixedSize()
        .disabled(window.showsTag || window.otherShowsTag)
        .help("Marks what is different in the two folders")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func transferButton(_ title: LocalizedStringKey, move: Bool) -> some View {
        Button {
            window.copyToOtherPane(move: move)
        } label: {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .lineLimit(1)
                .foregroundStyle(Theme.text)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(Theme.subtleFill))
                .contentShape(Capsule())
                .hoverFill()
        }
        .buttonStyle(.plain)
        .disabled(browser.selection.isEmpty || browser.showsComputer || otherBrowser.showsComputer || otherBrowser.listsTagged)
    }
}

struct TransferProgressBanner: View {
    let progress: TransferProgress

    var body: some View {
        HStack(spacing: 10) {
            // Without a total, only the number of items looked at is known.
            if let fraction = progress.fraction {
                // The system bar animates every change and falls behind frequent ones.
                Capsule().fill(Theme.stroke)
                    .overlay(alignment: .leading) { Capsule().fill(Theme.accent).frame(width: 110 * min(max(fraction, 0), 1)) }
                    .frame(width: 110, height: 5)
                    .accessibilityRepresentation { ProgressView(value: fraction) }
            } else {
                ProgressView().controlSize(.small)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("\(progress.label) (\(([progress.current] + (progress.total > 0 ? [progress.total] : [])).map { $0.formatted(.number.locale(L10n.locale)) }.joined(separator: "/")))")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Theme.text)
                if !progress.fileName.isEmpty {
                    Text(progress.fileName)
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                if progress.totalBytes > 0 {
                    Text("\(Formatters.amount(progress.bytes)) of \(Formatters.amount(progress.totalBytes))")
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(Theme.secondary)
                }
            }
            // Names of changing length must not move the Cancel button.
            .frame(minWidth: progress.totalBytes > 0 ? 220 : nil, maxWidth: 320, alignment: .leading)
            .fixedSize(horizontal: progress.totalBytes == 0, vertical: true)
            Button("Cancel") {
                progress.cancelFlag.cancel()
            }
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Theme.redText)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .liquidGlass(floats: true)
    }
}

struct FileConflictSheet: View {
    let prompt: FileConflictPrompt
    @EnvironmentObject var window: WindowState
    @Environment(\.dismiss) private var dismiss

    /// While merging, a single clash is inside one of the folders.
    private var folder: URL {
        prompt.merging && prompt.conflicts.count == 1 ? prompt.conflicts[0].deletingLastPathComponent() : prompt.destination
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(Theme.orangeText)
                    .font(.system(size: 18))
                Text(prompt.conflicts.count == 1 ? "“\(prompt.conflicts[0].displayName)” already exists"
                     : prompt.merging ? "\(prompt.conflicts.count) items inside the folders already exist"
                     : "\(prompt.conflicts.count) items already exist")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Theme.text)
            }
            Text("A file or folder with the same name is already in “\(folder.displayName)”. What would you like to do?")
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Skip Existing") {
                    resolve(.skip)
                }
                Button("Keep Both") {
                    resolve(.keepBoth)
                }
                .keyboardShortcut(.defaultAction)
                if prompt.canMerge {
                    Button("Merge") { resolve(nil, merge: true) }
                        .help("Combines folders of the same name. You are asked again if files inside them clash.")
                }
                Button("Replace") {
                    resolve(.replace)
                }
                .tint(Theme.red)
            }
        }
        .padding(20)
        .frame(width: prompt.canMerge ? 500 : 440)
        .background(Theme.card)
    }

    private func resolve(_ resolution: ConflictResolution?, merge: Bool = false) {
        let p = prompt
        dismiss()
        window.transfer(p.urls, to: p.destination, copy: p.copy, resolution: resolution, merge: merge || p.merging)
    }
}

// MARK: - Pane

struct BrowserPane: View {
    @ObservedObject var browser: BrowserModel
    let paneIndex: Int
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore
    @StateObject private var columns = ColumnChain()
    @State private var renamingURL: URL?
    @State private var renameText = ""
    /// Clicking an item must end typing elsewhere, so `⌘C` copies the file.
    @FocusState private var hasKeyboard: Bool

    private var isFocused: Bool {
        window.focusedPaneIndex == paneIndex
    }

    private var emptyText: String {
        switch browser.obstacle {
        case .noAccess: return "browser.noAccess"
        case .missing: return "browser.missing"
        case nil where browser.hidesMatches && browser.filter.isEmpty: return "No differences"
        case nil: return browser.filter.isEmpty ? "Empty folder" : "No matches"
        }
    }

    var body: some View {
        keyboardPane(observedPane(paneContent))
            .takesFiles(Rectangle(), filled: false) { urls in
                let copy = NSEvent.modifierFlags.contains(.option)
                window.drop(urls, onto: browser.directory, copy: copy)
                return true
            }
    }

    private var paneContent: some View {
        ZStack {
            Theme.windowBG
                .onTapGesture(perform: deselect)
            Group { switch browser.viewMode {
            case .icons:
                CardGridView(browser: browser, select: select, pressEmptySpace: pressEmptySpace, renamingURL: $renamingURL, renameText: $renameText, commitRename: commitRename)
            case .list:
                FileListView(browser: browser, select: select, pressEmptySpace: pressEmptySpace)
            case .tree:
                FileTreeView(browser: browser)
            case .columns:
                ColumnBrowserView(browser: browser, chain: columns, paneIndex: paneIndex, takeKeyboard: takeKeyboardBack)
            case .gallery:
                GalleryView(browser: browser, takeKeyboard: takeKeyboardBack)
            } }
            .arrives(browser.arrival, from: browser.arrival.direction)
            if browser.isLoading && browser.items.isEmpty {
                LateSpinner()
            } else if browser.items.isEmpty && browser.treeRows.isEmpty && !browser.isLoading {
                VStack(spacing: 8) {
                    Image(systemName: browser.obstacle == .noAccess ? "lock" : "folder")
                        .font(.system(size: 34))
                        .foregroundStyle(Theme.tertiary)
                    Text(store.t(emptyText))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.secondary)
                }
            }
        }
        // What comes in from the side stays within the pane.
        .clipped()
        // Items have their own menu; this one is for the empty space around them.
        .contentShape(Rectangle())
        .contextMenu { FolderContextMenu(directory: browser.directory, browser: browser) }
        .safeAreaInset(edge: .top, spacing: 0) {
            if window.isTrash(browser.directory) { TrashBar(isEmpty: browser.items.isEmpty) }
        }
        .overlay(alignment: .top) {
            if window.paneLayout != .single && isFocused {
                Rectangle().fill(Theme.accent).frame(height: 2)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            // The search field and the status bar are about the active pane only.
            if !isFocused, !browser.filterTerm.isEmpty { FilterBadge(browser: browser).padding(10) }
        }
        .focusable()
        .focused($hasKeyboard)
        .focusEffectDisabled()
        // An opened folder and a pane reached with Tab can be used from the keyboard at once.
        .onAppear(perform: takeKeyboard)
    }

    private func observedPane<Content: View>(_ content: Content) -> some View {
        content
            .onChange(of: browser.selection) { _, selection in
                // The tree takes the keyboard by itself; icons and the list do it on a click.
                guard isFocused, window.peekState == nil, !selection.isEmpty, browser.viewMode == .columns || browser.viewMode == .gallery else { return }
                // The filter being typed hid some of what was selected.
                guard !(browser.isFiltering && Keyboard.isTyping) else { return }
                hasKeyboard = true
            }
            .onChange(of: browser.directory) { _, _ in takeKeyboard() }
            .onChange(of: isFocused) { _, _ in if NSApp.currentEvent?.type == .keyDown { takeKeyboard() } }
            // The table takes the keyboard with it when another view replaces it.
            .onChange(of: browser.viewMode) { _, _ in if !Keyboard.isTyping { takeKeyboardBack() } }
            // A table gets it back from Peek.
            .onChange(of: window.peekState == nil) { _, closed in if closed, !window.peekOpenedFromTable { takeKeyboardBack() } }
            .onChange(of: renamingURL == nil) { _, ended in if ended { takeKeyboardBack() } }
            .onChange(of: window.filesFocusRequest) { _, request in
                guard let request, isFocused else { return }
                takeKeyboardFromFilter(selectsFirst: request.selectsFirst)
            }
            .onChange(of: browser.renameRequest) { _, request in
                guard let request else { return }
                browser.renameRequest = nil
                window.focusedPaneIndex = paneIndex
                // A name still being typed for another item is kept, not dropped.
                if renamingURL != nil, renamingURL != request { commitRename() }
                browser.selection = [request]
                renameText = request.lastPathComponent
                renamingURL = request
                // The name field only exists for an icon on screen.
                browser.reveal = RevealRequest(url: request)
            }
    }

    private func keyboardPane<Content: View>(_ content: Content) -> some View {
        content
            .onKeyPress(phases: [.down, .repeat], action: navigate)
            .onKeyPress(.space, action: handleSpaceKey)
            .onKeyPress(.return, action: handleReturnKey)
            .onKeyPress(.escape, action: handleEscapeKey)
            .onKeyPress(keys: Self.deleteKeys, action: handleDeleteKey)
            .onKeyPress(keys: [.tab], action: handleTabKey)
    }

    private func handleSpaceKey() -> KeyPress.Result {
        guard isFocused, window.peekState == nil, !window.showSearch, renamingURL == nil, !Keyboard.isTyping else { return .ignored }
        let listed = browser.viewMode == .columns ? columns.typingItems(in: browser) : browser.visibleItems
        if browser.continuesTyping(with: " ", among: listed) {
            type(" ")
            return .handled
        }
        // The first one as listed: a set has no order of its own.
        guard let url = browser.selectedItems.first?.url ?? browser.selection.first else { return .ignored }
        window.quickPreview(url: url, in: browser)
        return .handled
    }

    private func handleReturnKey() -> KeyPress.Result {
        guard !Keyboard.isTyping else { return .ignored }
        if isFocused, browser.selection.count > 1, renamingURL == nil {
            window.batchRename(Array(browser.selection))
            return .handled
        }
        guard isFocused, renamingURL == nil, browser.selection.count == 1, let url = browser.selection.first,
              let item = browser.item(for: url) ?? DirectoryLoader.item(url) else { return .ignored }
        // Edit the on-disk name: the display name can hide the extension.
        if browser.viewMode == .icons {
            renameText = url.lastPathComponent
            renamingURL = url
            // The name field only exists for an icon on screen.
            browser.reveal = RevealRequest(url: url)
        } else {
            window.sheet = .rename(item)
        }
        return .handled
    }

    private func handleEscapeKey() -> KeyPress.Result {
        guard isFocused, renamingURL != nil || !Keyboard.isTyping else { return .ignored }
        if renamingURL != nil {
            renamingURL = nil
        } else if browser.selection.isEmpty, browser.isFiltering {
            browser.endFilter()
        } else {
            browser.selection = []
        }
        return .handled
    }

    private func handleDeleteKey(_ press: KeyPress) -> KeyPress.Result {
        // While a name is typed, `⌘⌫` deletes text and must not touch the file.
        guard isFocused, renamingURL == nil, !Keyboard.isTyping, press.modifiers.contains(.command) else { return .ignored }
        if window.isTrash(browser.directory) { window.putBack(Array(browser.selection)) }
        else { window.trash(urls: Array(browser.selection)) }
        return .handled
    }

    private func handleTabKey(_ press: KeyPress) -> KeyPress.Result {
        guard renamingURL == nil, !press.modifiers.contains(.control), !press.modifiers.contains(.command) else { return .ignored }
        if window.paneLayout != .single {
            window.cyclePaneFocus()
            return .handled
        }
        return .ignored
    }

    /// The Delete key types U+007F, while SwiftUI's `.delete` is U+0008.
    static let deleteKeys: Set<KeyEquivalent> = [.delete, KeyEquivalent("\u{7F}")]

    /// Arrows, Home, End, `⌘↓` and typing a name.
    private func navigate(_ press: KeyPress) -> KeyPress.Result {
        guard isFocused, renamingURL == nil, window.peekState == nil, !window.showSearch, !Keyboard.isTyping else { return .ignored }
        let modifiers = press.modifiers.intersection([.command, .option, .control])
        if press.key == .downArrow, modifiers == .command, !browser.selection.isEmpty {
            window.open(browser.inOrder(browser.selection), in: browser)
            return .handled
        }
        guard modifiers.isEmpty else { return .ignored }
        if let move = KeyMove(press.key) {
            let extend = press.modifiers.contains(.shift)
            if browser.viewMode == .columns { return columns.move(move, extend: extend, in: browser) ? .handled : .ignored }
            let count = GridNavigation.columns(width: browser.gridWidth, minimum: store.iconGridMin, spacing: store.iconGridSpacing)
            return browser.moveSelection(move, extend: extend, columns: count) ? .handled : .ignored
        }
        // Space, Return, Tab and function keys have their own meaning.
        let typable = CharacterSet.alphanumerics.union(.punctuationCharacters).union(.symbols)
        guard !press.characters.isEmpty, press.characters.unicodeScalars.allSatisfy(typable.contains) else { return .ignored }
        type(press.characters)
        return .handled
    }

    private func type(_ characters: String) {
        if browser.viewMode == .columns { columns.typeSelect(characters, in: browser) }
        else { browser.typeSelect(characters) }
    }

    /// Peek, a name field, a table or a preview had the keyboard. Unless the pane asks
    /// for it, closing them leaves it nowhere, and the arrow keys and Space do nothing.
    private func takeKeyboardBack() {
        guard isFocused, !window.showSearch else { return }
        // It may still count as focused from before, and then `true` changes nothing.
        hasKeyboard = false
        Task {
            await Task.yield()
            hasKeyboard = true
        }
    }

    private func takeKeyboardFromFilter(selectsFirst: Bool) {
        Task {
            // Return can come before the last letters have filtered the list.
            await browser.settled()
            if selectsFirst, browser.selection.isEmpty {
                if browser.viewMode == .columns { columns.selectFirstFiltered(in: browser) }
                else if let first = browser.visibleItems.first { browser.selectFromKeyboard(first.url) }
            }
            takeKeyboardBack()
        }
    }

    /// Never takes the keyboard from a text field or from the table itself.
    private func takeKeyboard() {
        let responder = NSApp.keyWindow?.firstResponder
        guard isFocused, !hasKeyboard, window.peekState == nil, !window.showSearch,
              !(responder is NSText), !(responder is NSTableView) else { return }
        hasKeyboard = true
    }

    private func commitRename() {
        guard let url = renamingURL else { return }
        let newName = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        renamingURL = nil
        guard !newName.isEmpty, newName != url.lastPathComponent else { return }
        window.rename(url, to: newName)
    }

    private func deselect() { pressEmptySpace(keepSelection: false) }

    private func pressEmptySpace(keepSelection: Bool) {
        if renamingURL != nil { commitRename() }
        if !keepSelection, !browser.selection.isEmpty { browser.selection = [] }
        if !isFocused { window.focusedPaneIndex = paneIndex }
        if !hasKeyboard { hasKeyboard = true }
    }

    private func select(_ item: FileItem) {
        browser.click(item, flags: NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags)
        if !isFocused { window.focusedPaneIndex = paneIndex }
        if !hasKeyboard { hasKeyboard = true }
    }
}

/// Says that a pane that isn't active lists only some of its files.
private struct FilterBadge: View {
    @ObservedObject var browser: BrowserModel

    var body: some View {
        Button { browser.endFilter() } label: {
            HStack(spacing: 5) {
                Image(systemName: "line.3.horizontal.decrease")
                Text(verbatim: browser.filterTerm).lineLimit(1).frame(maxWidth: 140).fixedSize(horizontal: true, vertical: false)
                Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.secondary)
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .liquidGlass(floats: true)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help("Close filter")
        .accessibilityLabel("Close filter")
    }
}

// MARK: - Miller Column View

struct ColumnBrowserView: View {
    @ObservedObject var browser: BrowserModel
    @ObservedObject var chain: ColumnChain
    let paneIndex: Int
    /// Gives the keyboard back to the pane after a click in the preview.
    let takeKeyboard: () -> Void
    @EnvironmentObject var window: WindowState
    @State private var widths = ColumnWidths.saved
    @State private var viewport: CGFloat = 0

    private static let previewID = "preview"

    /// The file shown beside the columns. The inspector would show the same one.
    private var previewed: FileItem? {
        window.showPreview ? nil : browser.previewedInColumns
    }

    var body: some View {
        let previewed = previewed
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: true) {
                HStack(spacing: 0) {
                    ForEach(Array(chain.folders.enumerated()), id: \.element.path) { idx, dirURL in
                        let items = chain.items(idx, of: browser)
                        GeometryReader { column in
                            ScrollViewReader { rows in
                            ScrollView {
                                LazyVStack(spacing: 1) {
                                    ForEach(items) { item in
                                        let isNextDir = idx + 1 < chain.folders.count && chain.folders[idx + 1] == item.url
                                        let isSelected = browser.selection.contains(item.url) || isNextDir
                                        HStack(spacing: 7) {
                                            if item.drive != nil {
                                                DriveIcon(item: item, size: 16)
                                            } else if item.isBrowsable {
                                                FolderGlyph(url: item.url, size: 12.5, color: isSelected ? Theme.onAccent : Theme.accent)
                                            } else {
                                                AsyncFileIcon(url: item.url)
                                                    .frame(width: 15, height: 15)
                                            }
                                            Text(item.name)
                                                .font(.system(size: 12))
                                                .foregroundStyle(isSelected ? Theme.onAccent : Theme.text)
                                                .lineLimit(1)
                                            Spacer()
                                            ComparisonBadge(browser: browser, url: item.url)
                                            if item.isBrowsable {
                                                Image(systemName: "chevron.right")
                                                    .font(.system(size: 9, weight: .semibold))
                                                    .foregroundStyle(isSelected ? Theme.onAccent.opacity(0.8) : Theme.tertiary)
                                            }
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(RoundedRectangle(cornerRadius: 6).fill(isSelected ? Theme.accent : Color.clear))
                                        .padding(.horizontal, 5)
                                        .fileElement(item, in: browser, selected: isSelected, select: { choose(item, atColumn: idx, proxy) }) {
                                            window.open([item.url], in: browser)
                                        }
                                        .contentShape(Rectangle())
                                        .onTapGesture(count: 2) { window.open([item.url], in: browser) }
                                        // Keeps a click from reaching the empty space behind.
                                        .onTapGesture {}
                                        .fileDragSource(item, in: browser, look: DragLook(width: 15, leading: 15)) { choose(item, atColumn: idx, proxy) }
                                        // The folder whose column is open is filled with the accent already.
                                        .outlinedOnContextClick(cornerRadius: 6, margin: 5, color: isSelected ? Theme.onAccent : Theme.accent) { browser.selection.contains(item.url) }
                                        .contextMenu { ItemContextMenu(urls: browser.targets(clicked: item.url), browser: browser) }
                                        .takesFiles(into: item, RoundedRectangle(cornerRadius: 6), in: browser, window,
                                                    open: opening(item, atColumn: idx, proxy, isOpen: isNextDir))
                                    }
                                }
                                .padding(.vertical, 6)
                                // Empty space in a column: nothing selected, deeper columns closed.
                                .frame(minHeight: column.size.height, alignment: .top)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    window.focusedPaneIndex = paneIndex
                                    browser.selection = []
                                    browser.columnFolder = nil
                                    chain.close(after: idx)
                                }
                            }
                            .onReveal(in: browser) { url in
                                guard items.contains(where: { $0.url == url }) else { return }
                                rows.scrollTo(url)
                            }
                            }
                        }
                        .frame(width: widths[idx])
                        .contentShape(Rectangle())
                        .modifier(DeeperColumnDrop(folder: idx > 0 ? dirURL : nil))
                        .contextMenu { FolderContextMenu(directory: dirURL, browser: browser) }
                        .id(dirURL.path)
                        ColumnDivider(width: Binding(get: { widths[idx] }, set: { widths[idx] = $0 })) { ColumnWidths.saved = widths }
                            // Its handle is wider than the line and lies over both columns.
                            .zIndex(1)
                    }
                    if let previewed {
                        PreviewContent(item: previewed, resizable: true)
                            .id(previewed.url)
                            .returnsKeyboard(whenReplaced: previewed.url, to: takeKeyboard)
                            .frame(width: widths.preview(beside: chain.folders.count, in: viewport))
                            .id(Self.previewID)
                    }
                }
                .frame(maxHeight: .infinity, alignment: .leading)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { viewport = $0 }
            .onChange(of: previewed?.url) { _, url in
                guard url != nil else { return }
                // Once it is laid out.
                Task {
                    await Task.yield()
                    withAnimation(Theme.motion(.easeOut(duration: 0.15))) { proxy.scrollTo(Self.previewID, anchor: .trailing) }
                }
            }
            // Moving with the keyboard keeps the newest column in sight.
            .onChange(of: browser.reveal) { _, request in
                if let request { chain.follow(request.url, in: browser) }
                // A file brings its preview into view instead.
                if self.previewed == nil, let last = chain.folders.last { proxy.scrollTo(last.path, anchor: .trailing) }
            }
        }
        .onAppear {
            browser.columns = chain
            chain.reset(to: browser.directory)
            // Coming back from another tab, Home or Search, the columns start again
            // at the first one. What was selected in a deeper one is no longer on
            // screen and must not stay the target of ⌘⌫ and the File menu.
            let folder = Self.plainPath(browser.directory)
            // The items of a tag are in many folders, and all in the first column.
            let shown = browser.selection.filter { browser.listsTagged ? browser.lists($0) : Self.plainPath($0.deletingLastPathComponent()) == folder }
            if shown != browser.selection { browser.selection = shown }
            browser.deeperSelection = []
            browser.columnFolder = nil
        }
        .onChange(of: browser.directory) { _, folder in chain.reset(to: folder) }
        // A filter goes with its column.
        .onChange(of: chain.folders) { _, folders in
            if let filtered = browser.filteredColumn, !folders.contains(filtered) { browser.endFilter() }
        }
        // The first column follows the browser's own listing. Reload the deeper
        // ones with it, so trashed, renamed or moved items don't linger.
        .onChange(of: browser.columnReloads) { _, _ in chain.reloadDeeper(of: browser) }
        // The deeper columns are sorted like the first one.
        .onChange(of: browser.sortKey) { _, _ in chain.reloadDeeper(of: browser) }
        .onChange(of: browser.sortAscending) { _, _ in chain.reloadDeeper(of: browser) }
    }

    /// A folder's path without the `/private` a listing puts before /tmp, /var and /etc.
    private static func plainPath(_ url: URL) -> String {
        let path = url.standardizedFileURL.path
        return ["/private/tmp", "/private/var", "/private/etc"].contains { path == $0 || path.hasPrefix($0 + "/") } ? String(path.dropFirst(8)) : path
    }

    /// Files held over a folder open its column, unless it is already there.
    private func opening(_ item: FileItem, atColumn idx: Int, _ columns: ScrollViewProxy, isOpen: Bool) -> (@MainActor () -> Void)? {
        if isOpen { return nil }
        return { choose(item, atColumn: idx, columns) }
    }

    /// Selects an item and brings the column it opens into view.
    private func choose(_ item: FileItem, atColumn idx: Int, _ columns: ScrollViewProxy) {
        select(item, atColumn: idx)
        guard item.isBrowsable else { return }
        withAnimation(Theme.motion(.easeOut(duration: 0.15))) { columns.scrollTo(item.url.path, anchor: .trailing) }
    }

    private func select(_ item: FileItem, atColumn idx: Int) {
        window.focusedPaneIndex = paneIndex
        // Only a click brings ⌘ or ⇧ with it; files held over a folder open it plainly.
        let click = NSApp.currentEvent.flatMap { [.leftMouseDown, .leftMouseUp].contains($0.type) ? $0.modifierFlags : nil } ?? []
        chain.select(item, atColumn: idx, in: browser, flags: click)
    }
}

/// How wide the columns are, by their place from the left. Remembered for every pane.
struct ColumnWidths: Equatable {
    static let key = "columnBrowserWidths"
    static let standard: CGFloat = 235
    static let minPreview: CGFloat = 300
    private var chosen: [Int: CGFloat] = [:]

    static func clamp(_ width: CGFloat) -> CGFloat { min(600, max(140, width)) }

    subscript(column: Int) -> CGFloat {
        get { chosen[column] ?? Self.standard }
        set { chosen[column] = newValue == Self.standard ? nil : Self.clamp(newValue) }
    }

    /// The preview takes what the columns and their lines leave.
    func preview(beside columns: Int, in total: CGFloat) -> CGFloat {
        max(Self.minPreview, total - (0..<columns).reduce(0) { $0 + self[$1] + 1 })
    }

    static var saved: ColumnWidths {
        get {
            var widths = ColumnWidths()
            for (column, width) in UserDefaults.standard.dictionary(forKey: key) as? [String: Double] ?? [:] {
                if let column = Int(column) { widths[column] = width }
            }
            return widths
        }
        set {
            UserDefaults.standard.set(Dictionary(uniqueKeysWithValues: newValue.chosen.map { (String($0.key), Double($0.value)) }), forKey: key)
        }
    }
}

/// The line after a column. Dragging it sets the width; a double-click restores the usual one.
private struct ColumnDivider: View {
    @Binding var width: CGFloat
    let save: () -> Void
    @State private var dragStart: CGFloat?

    var body: some View {
        Rectangle()
            .fill(Theme.stroke)
            .frame(width: 1)
            .overlay {
                Color.clear
                    .frame(width: 8)
                    .contentShape(Rectangle())
                    .columnResizePointer()
                    // In the window's coordinates: the line moves along with the pointer.
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                        .onChanged { value in
                            let start = dragStart ?? width
                            dragStart = start
                            width = ColumnWidths.clamp(start + value.translation.width)
                        }
                        .onEnded { _ in
                            dragStart = nil
                            save()
                        })
                    .simultaneousGesture(TapGesture(count: 2).onEnded {
                        width = ColumnWidths.standard
                        save()
                    })
            }
            .accessibilityElement()
            .accessibilityLabel(Text("Columns"))
            .accessibilityValue(Text(verbatim: "\(Int(width))"))
            .accessibilityAdjustableAction { direction in
                width = ColumnWidths.clamp(width + (direction == .increment ? 40 : -40))
                save()
            }
    }
}

/// Files dropped beside the folders of a deeper column go to that column's folder.
/// The first one belongs to the pane.
private struct DeeperColumnDrop: ViewModifier {
    let folder: URL?
    @EnvironmentObject var window: WindowState

    @ViewBuilder func body(content: Content) -> some View {
        if let folder {
            content.takesFiles(Rectangle(), filled: false) { urls in
                window.drop(urls, onto: folder, copy: NSEvent.modifierFlags.contains(.option))
                return true
            }
        } else { content }
    }
}

// MARK: - Card grid (FileOS icons view)

struct CardGridView: View {
    @ObservedObject var browser: BrowserModel
    let select: (FileItem) -> Void
    var pressEmptySpace: (_ keepSelection: Bool) -> Void = { _ in }
    @Binding var renamingURL: URL?
    @Binding var renameText: String
    let commitRename: () -> Void
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore
    @State private var marquee = Marquee()

    private var columns: [GridItem] {
        // From the top, so the icons of a row stay level when only some names take two lines.
        [GridItem(.adaptive(minimum: store.iconGridMin), spacing: store.iconGridSpacing, alignment: .top)]
    }

    var body: some View {
        GeometryReader { viewport in
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                switch browser.grouping {
                case .none:
                    grid(browser.items)
                case .tags:
                    ForEach(browser.tagGroups) { group in
                        HStack(spacing: 7) {
                            if let name = group.tag {
                                if let color = FinderTag.color(for: name) {
                                    Circle().fill(color).frame(width: 9, height: 9)
                                } else {
                                    Circle().strokeBorder(Theme.tertiary, lineWidth: 1).frame(width: 9, height: 9)
                                }
                            }
                            SectionHeader(title: group.label, count: group.items.count)
                        }
                        grid(group.items)
                    }
                default:
                    ForEach(browser.grouping == .date ? browser.dateGroups : browser.itemGroups, id: \.label) { group in
                        SectionHeader(title: group.label, count: group.items.count)
                        grid(group.items)
                    }
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { browser.gridWidth = $0 }
            .padding(16)
            // The scroll view covers the pane, so the empty space between and
            // below the cards has to take clicks and drags itself.
            .frame(maxWidth: .infinity, minHeight: viewport.size.height, alignment: .topLeading)
            .background(MarqueeArea(marquee: marquee, browser: browser, press: pressEmptySpace))
            .overlay(alignment: .topLeading) { MarqueeOverlay(marquee: marquee) }
        }
        .onReveal(in: browser) { proxy.scrollTo($0) }
        }
        }
    }

    private func grid(_ items: [FileItem]) -> some View {
        // Next to files, folder cards take the same height. With Finder's icons they
        // always do, so the plate of a selected folder is the square a file has.
        let tall = FinderSelection.isOn || items.contains { !$0.isBrowsable }
        return LazyVGrid(columns: columns, spacing: store.iconGridSpacing) {
            ForEach(items) { item in
                cell(item, tall: tall)
            }
        }
    }

    private func cell(_ item: FileItem, tall: Bool) -> some View {
        IconCell(item: item, mark: browser.mark(for: item.url), selected: browser.selection.contains(item.url), renaming: renamingURL == item.url,
                 width: store.iconPx, tall: tall, browser: browser, window: window,
                 // Only for the name this cell edits: the field of an earlier rename
                 // ends its editing after the next one has begun, and would end that.
                 renameText: $renameText, commitRename: { if renamingURL == item.url { commitRename() } },
                 cancelRename: { if renamingURL == item.url { renamingURL = nil } }, select: { select(item) })
            .equatable()
    }
}

/// One card of the icon view. Compared by what it shows, so selecting an item
/// redraws that card and not every card on screen.
private struct IconCell: View, Equatable {
    let item: FileItem
    let mark: FolderComparison.Status?
    let selected: Bool
    let renaming: Bool
    let width: CGFloat
    let tall: Bool
    // Not observed here: the window changes far more often than a card.
    let browser: BrowserModel
    let window: WindowState
    @Binding var renameText: String
    let commitRename: () -> Void
    let cancelRename: () -> Void
    let select: () -> Void

    nonisolated static func == (a: IconCell, b: IconCell) -> Bool {
        a.item == b.item && a.mark == b.mark && a.selected == b.selected && !a.renaming && !b.renaming
            && a.width == b.width && a.tall == b.tall && a.browser === b.browser && a.window === b.window
    }

    var body: some View {
        base.takesFiles(into: item, in: browser, window)
    }

    private var hitArea: IconHitArea {
        // A folder is 0.72 as high as it is wide and sits centred in a tall card.
        IconHitArea(iconWidth: width, topGap: item.isBrowsable && tall ? width * 0.14 : 0)
    }

    private var base: some View {
        card
            .fileElement(item, in: browser, selected: selected, editing: renaming, select: select) { window.open([item.url], in: browser) }
            // The name field is wider than the icon, so it gets the whole card.
            .contentShape(renaming ? AnyShape(Rectangle()) : AnyShape(hitArea))
            .onTapGesture(count: 2) { window.open([item.url], in: browser) }
            .fileDragSource(item, in: browser, hitArea: hitArea,
                            look: DragLook(width: width, top: IconHitArea.verticalPadding + hitArea.topGap)) { if !renaming { select() } }
            .selectsOnContextClick(item, in: browser, hitArea: hitArea, select: select)
            .contextMenu { SelectionContextMenu(url: item.url, browser: browser) }
    }

    @ViewBuilder private var card: some View {
        if item.isBrowsable {
            MeasuredFolderCard(item: item, mark: mark, selected: selected, width: width, tall: tall, renaming: renaming,
                               renameText: $renameText, commitRename: commitRename, cancelRename: cancelRename, showInfo: {
                if let index = (0..<window.paneLayout.paneCount).first(where: { window.browser(at: $0) === browser }) {
                    window.focusedPaneIndex = index
                }
                browser.selection = [item.url]
                window.showPreview = true
            })
        } else {
            FileCard(item: item, mark: mark, selected: selected, width: width, renaming: renaming,
                     renameText: $renameText, commitRename: commitRename, cancelRename: cancelRename)
        }
    }
}

/// The menu of an item, always for the selection as it is now.
struct SelectionContextMenu: View {
    let url: URL
    @ObservedObject var browser: BrowserModel

    var body: some View { ItemContextMenu(urls: browser.targets(clicked: url), browser: browser) }
}

/// What a view measures: again for another folder or date of change, and when sizes are turned on or off.
struct FolderToMeasure: Equatable {
    var item: FileItem?
    var url: URL?
    let sizes: Bool
}

/// A folder card with its measured size. Only this view watches the size
/// cache, so a new result redraws the cards on screen and not the whole grid.
private struct MeasuredFolderCard: View {
    let item: FileItem
    let mark: FolderComparison.Status?
    let selected: Bool
    let width: CGFloat
    let tall: Bool
    let renaming: Bool
    @Binding var renameText: String
    let commitRename: () -> Void
    let cancelRename: () -> Void
    let showInfo: () -> Void
    @EnvironmentObject var folderStats: FolderStats

    var body: some View {
        FolderCard(item: item, mark: mark, selected: selected, width: width, tall: tall, stat: folderStats.stats[item.url],
                   renaming: renaming, renameText: $renameText, commitRename: commitRename,
                   cancelRename: cancelRename, showInfo: showInfo)
            // Keyed on the item, so a changed modification date measures it again.
            .task(id: FolderToMeasure(item: item, sizes: folderStats.measuresSizes)) { await folderStats.measure(item.url, modified: item.modified) }
    }
}

/// The item count and size of a folder in list view, watching the size cache on its own.
struct FolderItemCount: View {
    let url: URL
    // Not from the environment: while the columns move, AppKit lays out the cells of a
    // table once more that was just replaced by another view. Theirs is gone by then,
    // and asking it for an object ends the app.
    @ObservedObject var store: AppStore
    @ObservedObject private var folderStats = FolderStats.shared

    init(url: URL, store: AppStore) {
        self.url = url
        self.store = store
    }

    var body: some View {
        Text(folderStats.stats[url]?.summary ?? "")
            .font(.system(size: 11.5))
            .foregroundStyle(Theme.secondary)
            .task(id: FolderToMeasure(url: url, sizes: folderStats.measuresSizes)) { await folderStats.measure(url) }
    }
}

struct FolderCard: View {
    let item: FileItem
    var mark: FolderComparison.Status?
    let selected: Bool
    let width: CGFloat
    var tall = false
    let stat: FolderStats.Stat?
    var subtitle: String?
    var renaming: Bool = false
    @Binding var renameText: String
    var commitRename: () -> Void = {}
    var cancelRename: () -> Void = {}
    var showInfo: () -> Void = {}
    @EnvironmentObject var store: AppStore

    private var tint: Color { stat?.dominant.color ?? Theme.accent }
    private var symbol: String { stat?.symbol ?? "folder.fill" }

    var body: some View {
        VStack(spacing: 8) {
            FolderIcon(
                url: item.url,
                color: tint,
                symbol: symbol,
                countText: stat.flatMap { $0.readable ? L("\($0.count) items") : nil },
                sizeText: stat.flatMap { $0.readable ? Formatters.short($0.size) : nil },
                infoAction: store.showFolderInfoButton ? showInfo : nil,
                width: width,
                modified: item.modified
            )
            .frame(height: tall ? width : nil)
            .finderIconPlate(selected: selected)
            if renaming {
                InlineRenameField(text: $renameText, isFolder: item.isDirectory, commit: commitRename, cancel: cancelRename)
                    .frame(maxWidth: width + 20)
            } else {
                CardName(item: item, mark: mark, selected: selected)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                } else {
                    Text(stat?.iconSummary ?? L("Loading…"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.vertical, IconHitArea.verticalPadding)
        .padding(.horizontal, 8)
        // Cards that show their background are all as high as the highest of the row.
        .frame(maxWidth: .infinity, maxHeight: store.showItemCards ? .infinity : nil, alignment: .top)
        .fileOSCard(selected: selected && !FinderSelection.isOn, chrome: store.showItemCards)
        .opacity(item.isHidden ? 0.55 : 1)
    }
}

/// The name under an icon, on up to two lines, after its tag dots as in Finder.
struct CardName: View {
    let item: FileItem
    var mark: FolderComparison.Status?
    var selected = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            if let mark, mark != .same {
                ComparisonSymbol(status: mark).help(mark.label).accessibilityLabel(mark.label)
            }
            if !item.tags.isEmpty { NativeTagDots(item: item, size: 9.5) }
            Text(item.name)
                .font(.system(size: 12, weight: .medium))
                .multilineTextAlignment(.center)
                .lineLimit(2)
        }
        .selectedNameHighlight(selected && FinderSelection.isOn)
    }
}

/// The name of a card while it is being changed.
private struct InlineRenameField: View {
    @Binding var text: String
    let isFolder: Bool
    let commit: () -> Void
    let cancel: () -> Void

    var body: some View {
        RenameTextField(text: $text, isFolder: isFolder, commit: commit, cancel: cancel)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 5).fill(Theme.elevated))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Theme.accent))
    }
}

/// An AppKit field, because it takes the keyboard itself. A SwiftUI field in a
/// card asks for it through the window's focus, which gives it to the search field.
struct RenameTextField: NSViewRepresentable {
    @Binding var text: String
    let isFolder: Bool
    let commit: () -> Void
    let cancel: () -> Void

    /// The part of a name to select first: like Finder, all but a file's extension.
    static func stem(of name: String, isFolder: Bool) -> NSRange {
        let whole = name as NSString
        let ext = whole.pathExtension as NSString
        return NSRange(location: 0, length: isFolder || ext.length == 0 ? whole.length : whole.length - ext.length - 1)
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> Field {
        let field = Field()
        field.stringValue = text
        field.isFolder = isFolder
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.alignment = .center
        field.font = .systemFont(ofSize: 12, weight: .medium)
        field.textColor = NSColor(Theme.text)
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.setAccessibilityLabel(L("New name"))
        field.delegate = context.coordinator
        return field
    }

    func updateNSView(_ field: Field, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text { field.stringValue = text }
    }

    final class Field: NSTextField {
        var isFolder = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // The card is still being laid out.
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window, window.makeFirstResponder(self) else { return }
                self.currentEditor()?.selectedRange = RenameTextField.stem(of: self.stringValue, isFolder: self.isFolder)
            }
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: RenameTextField
        init(_ parent: RenameTextField) { self.parent = parent }

        func controlTextDidChange(_ note: Notification) {
            if let field = note.object as? NSTextField { parent.text = field.stringValue }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            switch command {
            case #selector(NSResponder.insertNewline(_:)): parent.commit()
            case #selector(NSResponder.cancelOperation(_:)): parent.cancel()
            default: return false
            }
            return true
        }

        /// Clicking elsewhere keeps the new name. After Return or Esc nothing is left to do.
        func controlTextDidEndEditing(_ note: Notification) {
            let commit = parent.commit
            DispatchQueue.main.async { commit() }
        }
    }
}

struct FileCard: View {
    let item: FileItem
    var mark: FolderComparison.Status?
    let selected: Bool
    let width: CGFloat
    var renaming: Bool = false
    @Binding var renameText: String
    var commitRename: () -> Void = {}
    var cancelRename: () -> Void = {}
    @State private var duration: String?
    @EnvironmentObject var store: AppStore

    private var badge: String {
        item.ext.isEmpty ? item.group.badge : item.ext.uppercased()
    }

    var body: some View {
        VStack(spacing: 8) {
            ZStack(alignment: .topLeading) {
                FileThumbnail(url: item.url, size: width, corner: 8, previews: store.filePreviewStyle, modified: item.modified)
                if store.showFolderInfoButton && !(item.isAlias && item.ext.isEmpty) {
                    Text(badge)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Theme.text(onFill: item.group.color))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(RoundedRectangle(cornerRadius: 5).fill(item.group.color.opacity(0.92)))
                        .padding(6)
                }
                if let duration, store.filePreviewStyle == .filled {
                    HStack(spacing: 3) {
                        Image(systemName: "play.fill").font(.system(size: 7))
                        Text(duration).font(.system(size: 9.5, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2.5)
                    .background(Capsule().fill(Color.black.opacity(0.65)))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(6)
                }
            }
            .frame(width: width, height: width)
            .finderIconPlate(selected: selected)
            if renaming {
                InlineRenameField(text: $renameText, isFolder: item.isDirectory, commit: commitRename, cancel: cancelRename)
                    .frame(maxWidth: width + 20)
            } else {
                CardName(item: item, mark: mark, selected: selected)
                // An empty file keeps the line, so the cards of a row stay level.
                Text(item.size > 0 ? Formatters.short(item.size) : " ")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, IconHitArea.verticalPadding)
        .padding(.horizontal, 8)
        // Cards that show their background are all as high as the highest of the row.
        .frame(maxWidth: .infinity, maxHeight: store.showItemCards ? .infinity : nil, alignment: .top)
        .fileOSCard(selected: selected && !FinderSelection.isOn, chrome: store.showItemCards)
        .opacity(item.isHidden ? 0.55 : 1)
        .task(id: item.url) {
            if item.group == .videos {
                duration = await ThumbnailCache.shared.duration(for: item.url)
            }
        }
    }
}

// MARK: - List view

/// A card for each item. Lists of folders and of the Computer page describe the item
/// under its name. The items of a tag come from many folders: there the line says
/// which one, and a button leads to it.
struct FileListView: View {
    @ObservedObject var browser: BrowserModel
    /// The color of folders.
    var tint = Theme.accent
    let select: (FileItem) -> Void
    let pressEmptySpace: (_ keepSelection: Bool) -> Void
    @EnvironmentObject private var window: WindowState
    @State private var marquee = Marquee()

    var body: some View {
        GeometryReader { viewport in
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 5) {
                        ForEach(browser.items) { item in
                            ListCard(item: item, mark: browser.mark(for: item.url), selected: browser.selection.contains(item.url),
                                     tint: tint, browser: browser, window: window) { select(item) }
                                .equatable()
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 12)
                    // Around the cards, a click clears the selection and a drag selects what it touches.
                    .frame(maxWidth: .infinity, minHeight: viewport.size.height, alignment: .topLeading)
                    .background(MarqueeArea(marquee: marquee, browser: browser, press: pressEmptySpace))
                    .overlay(alignment: .topLeading) { MarqueeOverlay(marquee: marquee) }
                }
                .onReveal(in: browser) { proxy.reveal(row: $0) }
            }
        }
    }
}

/// One card of the list. Compared by what it shows, so selecting an item redraws
/// that card and not every card on screen.
private struct ListCard: View, Equatable {
    let item: FileItem
    let mark: FolderComparison.Status?
    let selected: Bool
    let tint: Color
    // Not observed here: the window changes far more often than a card.
    let browser: BrowserModel
    let window: WindowState
    let select: () -> Void
    @EnvironmentObject private var store: AppStore

    nonisolated static func == (a: ListCard, b: ListCard) -> Bool {
        a.item == b.item && a.mark == b.mark && a.selected == b.selected && a.tint == b.tint
            && a.browser === b.browser && a.window === b.window
    }

    private var isTagged: Bool { browser.listsTagged }

    var body: some View {
        if isTagged {
            // The button is part of the card for VoiceOver.
            card.accessibilityAction(named: Text("Show in Folder"), show)
        } else { card }
    }

    private var card: some View {
        row
            .fileElement(item, in: browser, selected: selected, select: select, open: open)
            .contentShape(Rectangle())
            .onTapGesture(count: 2, perform: open)
            .fileDragSource(item, in: browser, look: DragLook(width: 28, leading: 12, nameSize: 12.5, corner: 5, tint: tint), select: select)
            .outlinedOnContextClick(cornerRadius: Theme.cardRadius) { browser.selection.contains(item.url) }
            .contextMenu { SelectionContextMenu(url: item.url, browser: browser) }
            .takesFiles(into: item, in: browser, window)
    }

    private func open() { window.open([item.url], in: browser) }
    private func show() { window.showInFolder(item.url, isFolder: item.isBrowsable) }

    private var row: some View {
        HStack(spacing: 10) {
            Group {
                if item.drive != nil { DriveIcon(item: item, size: 28) }
                else if item.isBrowsable { FolderIcon(url: item.url, color: tint, width: 28) }
                else { FileThumbnail(url: item.url, size: 28, corner: 5, modified: item.modified) }
            }
            .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(item.name)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    ComparisonBadge(browser: browser, url: item.url)
                }
                HStack(spacing: 6) {
                    Group {
                        if isTagged { Text(item.url.deletingLastPathComponent().shortPath).truncationMode(.middle) }
                        else { description }
                    }
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
                    if !isTagged, !item.tags.isEmpty { NativeTagDots(item: item, size: 7) }
                }
            }
            .opacity(item.isHidden ? 0.55 : 1)
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                if !item.isBrowsable, item.drive == nil { detail(Formatters.size(item.size)).frame(minWidth: 64, alignment: .trailing) }
                detail(RelativeDate.string(item.modified)).frame(minWidth: 96, alignment: .trailing)
                if isTagged {
                    Button("Show", action: show)
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.accentText)
                }
            }
            // In a narrow pane the name and the line under it give way.
            .fixedSize()
        }
        .padding(.horizontal, 12)
        // One height for all, so a long list doesn't measure every card.
        .frame(height: 45)
        .fileOSCard(selected: selected)
    }

    @ViewBuilder private var description: some View {
        if let drive = item.drive {
            Text(([L10n.ui(item.kind, store.locale)] + (drive.total > 0 ? [L("\(Formatters.amount(drive.total)), \(Formatters.amount(drive.free)) free")] : []))
                .joined(separator: " · "))
        } else if item.isBrowsable { FolderSummary(item: item) }
        else { FileSummary(item: item) }
    }

    private func detail(_ text: String) -> some View {
        Text(text).font(.system(size: 11)).foregroundStyle(Theme.tertiary)
    }
}

/// How many items a folder has and how large they are; its kind until that is known.
private struct FolderSummary: View {
    let item: FileItem
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var folderStats = FolderStats.shared

    var body: some View {
        let summary = folderStats.stats[item.url]?.summary ?? ""
        Text(summary.isEmpty ? L10n.ui(item.kind, store.locale) : summary)
            .task(id: FolderToMeasure(url: item.url, sizes: folderStats.measuresSizes)) { await folderStats.measure(item.url) }
    }
}

/// The kind of a file, with the dimensions of a picture, the length of a recording
/// or the version of an app.
private struct FileSummary: View {
    let item: FileItem
    @EnvironmentObject private var store: AppStore
    @State private var facts: [String] = []

    private struct Source: Hashable { let url: URL, modified: Date? }

    var body: some View {
        Text(([L10n.ui(item.kind, store.locale)] + facts).filter { !$0.isEmpty }.joined(separator: " · "))
            .task(id: Source(url: item.url, modified: item.modified)) {
                let url = item.url
                let found = await Task.detached(priority: .utility) { InspectorDetails.summary(of: url) }.value
                if !Task.isCancelled, found != facts { facts = found }
            }
    }
}

/// SwiftUI Table offers native alternation but no custom stripe palette.
/// Set the enclosing AppKit row's background, not the individual cells:
/// the native table continues to draw selection, focus and drop highlights.
struct FileListRowStripe: NSViewRepresentable {
    let color: NSColor

    func makeNSView(context: Context) -> RowProbe {
        let view = RowProbe()
        view.stripeColor = color
        return view
    }

    func updateNSView(_ view: RowProbe, context: Context) {
        view.stripeColor = color
        view.applyStripe()
    }

    final class RowProbe: NSView {
        var stripeColor: NSColor = .clear
        private weak var observedRow: NSTableRowView?
        private var observation: NSKeyValueObservation?
        private var applying = false

        override func viewDidMoveToSuperview() {
            super.viewDidMoveToSuperview()
            applyStripe()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            applyStripe()
        }

        override func layout() {
            super.layout()
            applyStripe()
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func applyStripe() {
            var ancestor = superview
            while let view = ancestor {
                if let row = view as? NSTableRowView {
                    observe(row)
                    color(row)
                    return
                }
                ancestor = view.superview
            }
        }

        /// The table gives the rows of a list that just opened its own background
        /// some time after filling them; the stripe has to win.
        private func observe(_ row: NSTableRowView) {
            guard observedRow !== row else { return }
            observedRow = row
            observation = row.observe(\.backgroundColor) { [weak self] row, _ in
                MainActor.assumeIsolated {
                    guard let self, self.isDescendant(of: row) else { return }
                    self.color(row)
                }
            }
        }

        private func color(_ row: NSTableRowView) {
            guard !applying, row.backgroundColor != stripeColor else { return }
            applying = true
            row.backgroundColor = stripeColor
            row.needsDisplay = true
            applying = false
        }
    }
}

/// The name in a line of the tree.
struct NameCell: View {
    let item: FileItem
    let browser: BrowserModel

    var body: some View {
        HStack(spacing: 7) {
            if ProtectedArchive.isProtected(item.url) {
                Image(systemName: "lock.shield.fill").font(.system(size: 13)).foregroundStyle(Theme.accentText)
            } else if item.drive != nil {
                DriveIcon(item: item, size: 16)
            } else if item.isBrowsable {
                FolderGlyph(url: item.url, size: 13)
            } else {
                AsyncFileIcon(url: item.url)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 16, height: 16)
            }
            Text(item.name)
                .font(.system(size: 12))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .opacity(item.isHidden ? 0.55 : 1)
            ComparisonBadge(browser: browser, url: item.url)
            // As in Finder, at the end of the column, so the dots of all rows line up.
            if !item.tags.isEmpty {
                Spacer(minLength: 0)
                NativeTagDots(item: item, size: 8.5)
            }
        }
    }
}

// MARK: - Context menu

/// The menu of a folder's empty space.
struct FolderContextMenu: View {
    let directory: URL
    let browser: BrowserModel
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore

    var body: some View {
        // Nothing can be created or pasted among the drives.
        if browser.listsDrives, directory == browser.directory {
            Button("Connect to Server…") { window.showConnectServer = true }
            Button("Refresh") { window.refresh() }
        } else if browser.listsTagged, directory == browser.directory {
            // The page of a tag is not a folder either.
            Button("Refresh") { window.refresh() }
        } else { folderItems }
    }

    @ViewBuilder private var folderItems: some View {
        if window.isTrash(directory) {
            Button("Empty Trash…") { window.confirmEmptyTrash() }
            Divider()
        }
        Button(store.t("New Folder")) { window.sheet = .newFolder(directory) }
        Button("New File") { window.newFile(in: directory) }
        Divider()
        Button("Paste") { window.paste(into: directory) }
        Divider()
        Button(store.t("Show Info")) { window.showInfo([directory]) }
        CopyPathButton(urls: [directory])
        Divider()
        // The names of the submenus say what the lists in them are for.
        Menu("View") { ViewMenuItems(browser: browser).labelsHidden() }
        Menu(store.t("Sorting")) { SortMenuItems(browser: browser).labelsHidden() }
        Menu(store.t("Grouping")) { GroupMenuItems(browser: browser).labelsHidden() }
        Menu(store.t("Panels")) { LayoutMenuItems(saved: false) }
        Divider()
        Button("Open in Terminal") { window.openInTerminal(directory: directory) }
        Button("Open in Editor") { window.openInEditor(directory: directory) }
        Divider()
        if !window.isTrash(directory) { Menu(store.t("Quick Actions")) { QuickActionMenuItems(urls: [directory]) } }
        AddToMenu(urls: [directory], folders: true)
        Divider()
        Button(store.t("Open in Finder")) { NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: directory.path) }
    }
}

struct ItemContextMenu: View {
    let urls: [URL]
    var browser: BrowserModel? = nil
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore
    @Environment(\.openWindow) private var openWindow

    private var shareURLs: [URL] {
        if urls.count == 1, let clicked = urls.first, let browser {
            return FileShareTargets.context(clicked: clicked, selection: browser.selection)
        }
        if let browser, urls.count == browser.selection.count, urls.allSatisfy(browser.selection.contains) {
            return browser.shareTargets
        }
        return FileShareTargets.files(urls)
    }

    // The listing already knows these; only items from elsewhere need the disk.
    private func item(_ url: URL) -> FileItem? { (browser ?? window.focusedBrowser).item(for: url) }
    private func isFolder(_ url: URL) -> Bool { item(url)?.isBrowsable ?? url.isBrowsableDirectory }

    /// Folders open here, protected items need their password first, and macOS
    /// refuses to open what is in the Trash.
    private var canOpenWith: Bool {
        !urls.isEmpty && !urls.contains {
            isFolder($0) || ProtectedArchive.isProtected($0) || window.isTrash($0.deletingLastPathComponent())
        }
    }

    /// Unlike Open With, folders have Quick Actions too.
    private var hasQuickActions: Bool {
        !urls.isEmpty && !urls.contains { ProtectedArchive.isProtected($0) || window.isTrash($0.deletingLastPathComponent()) }
    }

    var body: some View {
        let drives = browser?.listsDrives == true ? urls.compactMap(item).filter { $0.drive != nil } : []
        if !drives.isEmpty { DriveMenuItems(items: drives) }
        else if !urls.isEmpty, urls.allSatisfy(isFolder) { folderItems }
        else { fileItems }
    }

    /// Only folders were clicked. What else can be done with them is in the File menu.
    @ViewBuilder private var folderItems: some View {
        let inTrash = urls.allSatisfy { window.isTrash($0.deletingLastPathComponent()) }
        Button(store.t("Open")) { window.open(urls, in: browser) }
        Menu(store.t("Open in")) {
            Button("New Window") {
                for url in urls {
                    store.foldersForNewWindows.append(url)
                    openWindow(id: "main")
                }
            }
            Button("New Tab") { urls.forEach(window.openInNewTab) }
            Button(store.t("New Panel")) { urls.forEach(window.openInNewPanel) }
                .disabled(!window.canAddPanels(urls.count))
        }
        Divider()
        Button("Copy") { window.copyToClipboard(urls: urls, cut: false) }
        Button("Cut") { window.copyToClipboard(urls: urls, cut: true) }
        renameItem
        if !inTrash {
            Button("Duplicate") { window.duplicate(urls) }
            Button("Make Alias") { window.makeAliases(urls) }
        }
        Button("Compress") { window.compress(urls: urls) }
        // Into the folder that was clicked.
        Button("Paste") { window.paste(into: urls[0]) }
            .disabled(urls.count != 1)
        if inTrash { Button("Put Back") { window.putBack(urls) } }
        else { Button("Move to Trash") { window.trash(urls: urls) } }
        Divider()
        Button("Peek") { window.peek(url: urls[0], in: browser ?? window.focusedBrowser) }
        Button("Quick Look") { window.quickLook(urls[0], in: browser) }
        Button(store.t("Show Info")) { window.showInfo(urls) }
        CopyPathButton(urls: urls)
        Divider()
        FileShareMenuItem(urls: shareURLs, title: store.t("browser.share"))
        Divider()
        TagDotsMenuItem(urls: urls, browser: browser)
        if FolderBadge.isSupported {
            Button { window.sheet = .customizeFolder(urls) } label: { Label(store.t("Customize Folder…"), systemImage: "tag") }
                .labelStyle(.titleAndIcon)
        }
        Divider()
        Button("Open in Terminal") { urls.forEach { window.openInTerminal(directory: $0) } }
        Button("Open in Editor") { urls.forEach { window.openInEditor(directory: $0) } }
        Divider()
        if hasQuickActions { Menu(store.t("Quick Actions")) { QuickActionMenuItems(urls: shareURLs) } }
        AddToMenu(urls: urls, folders: true)
        Divider()
        Button(store.t("Open in Finder")) {
            for url in urls { NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: url.path) }
        }
        if let tag = browser?.tagName { TagPageMenuItems(urls: urls, tagName: tag) }
    }

    @ViewBuilder private var fileItems: some View {
        let scripts = urls.filter(ScriptRunner.isScript)
        let inTrash = urls.allSatisfy { window.isTrash($0.deletingLastPathComponent()) }
        let shareURLs = shareURLs
        // Opening a script can run it, and the command says so.
        Button(L10n.ui(store.runScriptsOnOpen && !scripts.isEmpty && scripts.count == urls.count ? "Run in Terminal" : "Open", store.locale)) { window.open(urls, in: browser) }
        if canOpenWith {
            Menu("Open With") { OpenWithMenuItems(urls: urls) }
        }
        Divider()
        Button("Copy") { window.copyToClipboard(urls: urls, cut: false) }
        Button("Cut") { window.copyToClipboard(urls: urls, cut: true) }
        renameItem
        if !inTrash {
            Button("Duplicate") { window.duplicate(urls) }
            Button("Make Alias") { window.makeAliases(urls) }
        }
        Button("Compress") { window.compress(urls: urls) }
        if inTrash { Button("Put Back") { window.putBack(urls) } }
        else { Button("Move to Trash") { window.trash(urls: urls) } }
        Divider()
        Button("Peek") {
            if let url = urls.first { window.peek(url: url, in: browser ?? window.focusedBrowser) }
        }
        Button("Quick Look") { if let url = urls.first { window.quickLook(url, in: browser) } }
        Button(store.t("Show Info")) { window.showInfo(urls) }
        CopyPathButton(urls: urls)
        Divider()
        FileShareMenuItem(urls: shareURLs, title: store.t("browser.share"))
        Divider()
        TagDotsMenuItem(urls: urls, browser: browser)
        Divider()
        Menu(store.t("Advanced Operations")) { advancedItems(scripts: scripts, inTrash: inTrash) }
        // These act on the whole selection when it was right-clicked.
        Menu(store.t("Convert")) {
            Button(store.t("Convert Images…")) { window.convertImages(shareURLs) }
                .disabled(!shareURLs.contains(where: ImageTools.isImage))
            Button(store.t("Reduce File Size…")) { window.reduceFileSize(shareURLs) }
                .disabled(!shareURLs.contains(where: ImageTools.isCompressible))
        }
        Divider()
        if hasQuickActions { Menu(store.t("Quick Actions")) { QuickActionMenuItems(urls: shareURLs) } }
        AddToMenu(urls: urls, folders: false)
        Divider()
        Button(store.t("Open in Finder")) { NSWorkspace.shared.activateFileViewerSelecting(urls) }
        if let tag = browser?.tagName { TagPageMenuItems(urls: urls, tagName: tag) }
    }

    @ViewBuilder private var renameItem: some View {
        if urls.count > 1 {
            Button(String(format: store.t("Rename %d Items…"), urls.count)) { window.batchRename(urls) }
        } else if let url = urls.first {
            Button(browser.map(window.renamesInPlace) == true ? "Rename" : "Rename…") {
                // The listing doesn't have the files of a deeper column.
                if let item = item(url) ?? DirectoryLoader.item(url) { window.beginRename(item, in: browser) }
            }
        }
    }

    /// What is not needed as often.
    @ViewBuilder private func advancedItems(scripts: [URL], inTrash: Bool) -> some View {
        let archives = urls.filter(ArchiveFormat.isArchive)
        if !scripts.isEmpty {
            if store.runScriptsOnOpen { Button("Edit Script") { window.editFiles(scripts) } }
            else { Button("Run in Terminal") { scripts.forEach(ScriptRunner.run) } }
        }
        if !archives.isEmpty {
            Button("Extract") { window.extract(archives) }
            if urls.count == 1 { Button("Show Archive Contents…") { window.sheet = .archiveContents(archives[0]) } }
        }
        if urls.contains(where: isFolder) {
            Button("Flat Copy (Files Only)") { window.copyFolderSet(.flat, of: urls) }
        }
        if !inTrash { Button("New Folder with Selection…") { window.newFolderWithSelection(urls) } }
        if urls.contains(where: { !ProtectedArchive.isProtected($0) }) { Button("Password Protect…") { window.protect(urls) } }
        if urls.contains(where: ProtectedArchive.isProtected) {
            Button("Unlock Protected Items…") { window.unlock(urls.filter(ProtectedArchive.isProtected)) }
        }
    }
}

/// Collections, a workspace, Favorites and the folders pinned to Home: the same in the
/// menus of files, folders and the empty space. What is turned off in Settings is left out.
struct AddToMenu: View {
    let urls: [URL]
    /// Only folders can be pinned.
    let folders: Bool
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore

    var body: some View {
        Menu(store.t("Add to")) {
            if store.showCollections {
                let collections = store.collections.filter(\.isMemories)
                Menu(store.t("Collections")) {
                    ForEach(collections) { collection in
                        Button { add(toCollection: collection) } label: { Text(verbatim: collection.name) }
                    }
                    if collections.isEmpty { Button(store.t("No collections")) {}.disabled(true) }
                }
            }
            if store.showWorkspaces {
                Menu(store.t("Workspace")) {
                    ForEach(store.workspaces) { workspace in
                        Button {
                            for url in urls { store.addWorkspaceURL(url, to: workspace.id) }
                            window.statusMessage = L("Added to \(workspace.name)")
                        } label: { Text(verbatim: workspace.name) }
                    }
                    if store.workspaces.isEmpty { Button(store.t("No workspaces")) {}.disabled(true) }
                }
            }
            if store.showFavorites {
                toggle("Favorites", has: store.isBookmarked, change: store.toggleBookmark)
            }
            toggle("Pinned", has: store.isPinned, change: store.togglePin)
                .disabled(!folders)
        }
    }

    private func add(toCollection collection: FileCollection) {
        let added = store.addToCollection(urls, id: collection.id)
        window.statusMessage = added > 0 ? L("Added \(added) to “\(collection.name)”") : L("Already in “\(collection.name)”")
    }

    /// Ticked when all of the items are there; then it takes them out again.
    private func toggle(_ title: String, has: @escaping (URL) -> Bool, change: @escaping (URL) -> Void) -> some View {
        let all = !urls.isEmpty && urls.allSatisfy(has)
        return Toggle(store.t(title), isOn: Binding(get: { all }, set: { _ in
            for url in urls where has(url) == all { change(url) }
        }))
    }
}

struct CopyPathButton: View {
    let urls: [URL]

    var body: some View {
        Button("Copy Path") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(urls.map(\.path).joined(separator: "\n"), forType: .string)
        }
    }
}

/// What the context menu of folders leaves out and no other menu has; in the File menu.
struct FolderOperationItems: View {
    let urls: [URL]
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore

    /// Whether these are folders, and only folders.
    @MainActor static func apply(to urls: [URL], in window: WindowState) -> Bool {
        !urls.isEmpty && urls.allSatisfy { window.shownBrowser.item(for: $0)?.isBrowsable ?? $0.isBrowsableDirectory }
    }

    var body: some View {
        Button("Flat Copy (Files Only)") { window.copyFolderSet(.flat, of: urls) }
        FolderSetMenuItems(urls: urls, isFolder: { _ in true })
        if urls.count == 1, let url = urls.first {
            Button("Tidy This Folder…") { window.tidyFolder(url) }
        }
    }
}

// MARK: - Sheets

/// A sheet doesn't get the window from the view that shows it: without
/// passing it on, the sheet's buttons crash the app.
struct BrowserSheetView: View {
    let sheet: BrowserSheet
    let window: WindowState

    var body: some View {
        content.environmentObject(window)
    }

    @ViewBuilder private var content: some View {
        switch sheet {
        case .newFolder(let parent): NewFolderSheet(parent: parent)
        case .rename(let item): RenameSheet(item: item)
        case .protect(let urls): ProtectionActionSheet(urls: urls, action: .protect)
        case .unlock(let urls): ProtectionActionSheet(urls: urls, action: .unlock)
        case .batchRename(let urls): BatchRenameSheet(urls: urls)
        case .convertImages(let urls): ConvertImagesSheet(urls: urls)
        case .reduceFileSize(let urls): ReduceFileSizeSheet(urls: urls)
        case .newFolderWithItems(let urls): NewFolderSheet(parent: urls[0].enclosingFolder, items: urls)
        case .info(let urls): FileInfoSheet(urls: urls)
        case .customizeFolder(let urls): CustomizeFolderSheet(urls: urls)
        case .archiveContents(let url): ArchiveContentsSheet(url: url)
        case .commit(let repository): CommitSheet(repository: repository)
        }
    }
}

struct NewFolderSheet: View {
    let parent: URL
    /// Items to move into the new folder.
    var items: [URL] = []
    @EnvironmentObject var window: WindowState
    @Environment(\.dismiss) private var dismiss
    @State private var name = Self.usualName
    /// The name proposed, which stays the same while another one is typed.
    @State private var proposed = Self.usualName
    private static var usualName: String { L("untitled folder") }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("New Folder in “\(parent.displayName)”").font(.headline)
            TextField("Name", text: $name)
                .textFieldStyle(.roundedBorder)
                .frame(minWidth: 340)
                .background(NameSelection(name: proposed, isFolder: true).id(proposed))
                .onSubmit(create)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Create", action: create)
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .task {
            // Finder's "untitled folder 2" when the usual name is taken. The disk may be slow.
            let usual = Self.usualName, parent = parent
            let free = await Task.detached(priority: .userInitiated) {
                FileOps.uniqueDestination(for: parent.appendingPathComponent(usual, isDirectory: true), in: parent, isFolder: true).lastPathComponent
            }.value
            if name == usual, free != usual { name = free; proposed = free }
        }
    }

    private func create() {
        // Return reaches here even while the Create button is dimmed.
        let folderName = name.trimmingCharacters(in: .whitespaces)
        guard !folderName.isEmpty else { return }
        window.newFolder(in: parent, named: folderName, containing: items)
        dismiss()
    }
}

struct RenameSheet: View {
    let item: FileItem
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var name: String

    init(item: FileItem) {
        self.item = item
        _name = State(initialValue: Self.currentName(of: item))
    }

    private static func currentName(of item: FileItem) -> String { item.drive?.name ?? item.url.lastPathComponent }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Rename “\(item.name)”").font(.headline)
            TextField("New name", text: $name)
                .textFieldStyle(.roundedBorder)
                .frame(minWidth: 340)
                .background(NameSelection(name: Self.currentName(of: item), isFolder: item.isDirectory || item.drive != nil))
                .onSubmit(rename)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Rename", action: rename)
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
    }

    private func rename() {
        if let drive = item.drive { window.rename(drive, to: name) } else { window.rename(item.url, to: name) }
        dismiss()
    }
}
