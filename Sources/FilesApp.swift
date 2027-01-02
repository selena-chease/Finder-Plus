import SwiftUI
import AppKit
import QuickLook

@main
struct FilesApp: App {
    // Held, not observed: a change in either must redraw the views that read
    // it, not the whole scene graph of every window.
    @State private var store = AppStore()
    @State private var folderStats = FolderStats.shared

    init() {
        // The app has tabs of its own. Those of macOS would add “Show Tab Bar” and
        // “Show All Tabs” to the View menu, which know nothing of them.
        NSWindow.allowsAutomaticWindowTabbing = false
        TagDotsRow.install()
    }

    var body: some Scene {
        WindowGroup(id: "main") {
            // The reader answers for the window's smallest size. Without it, SwiftUI
            // measured every toolbar layout again for each frame of a resize.
            GeometryReader { _ in
                // On first start this asks for Full Disk Access before any folder is read.
                StartGate()
                    .environmentObject(store)
                    .environmentObject(folderStats)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(minWidth: 720, minHeight: 640)
            .background(WindowSizeRecorder())
        }
        .windowStyle(.hiddenTitleBar)
        // Otherwise SwiftUI opens every further window at its default size, and then
        // remembers that one for the next launch.
        .defaultWindowPlacement { _, context in
            WindowPlacement(size: WindowSize.saved.map { WindowSize.fit($0, in: context.defaultDisplay.visibleRect.size) })
        }
        .commands { FilesCommands() }
        Settings {
            SettingsScene()
                .environmentObject(store)
        }
    }
}

/// Reads the language itself, so the app root does not have to observe the store.
private struct SettingsScene: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        SettingsView().environment(\.locale, store.locale)
    }
}

/// Stands in for the main window on first start, before any folder is read, so
/// that one switch replaces macOS's separate questions for Desktop, Documents,
/// Downloads, external drives and network volumes.
struct StartGate: View {
    @EnvironmentObject var store: AppStore
    @State private var granted = FullDiskAccess.isGranted()

    var body: some View {
        if FullDiskAccess.shouldAsk(declined: store.fullDiskAccessDeclined, granted: granted) {
            FullDiskAccessSetupView(granted: $granted)
                .environment(\.locale, store.locale)
        } else {
            RootView()
        }
    }
}

struct RootView: View {
    @EnvironmentObject var store: AppStore
    @StateObject private var window = WindowState(autoLoad: false)
    @State private var newWorkspaceName = ""
    @State private var newWorkspaceCover = "Purple"
    @State private var sidebarWidth = SidebarWidth.saved
    @State private var sidebarDragStart: CGFloat?
    /// Follows `window.showSidebar` with the animation.
    @State private var sidebarShown = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 0) {
            AppHeaderBar(browser: window.focusedBrowser)
            // The content gets its final width at once and then slides together with
            // the sidebar. Laying it out again for every frame made it stutter.
            ZStack(alignment: .leading) {
                DetailView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.leading, window.showSidebar ? sidebarWidth + 1 : 0)
                    .offset(x: window.showSidebar ? -(sidebarWidth + 1) : 0)
                    .transaction { $0.animation = nil }
                    .geometryGroup()
                    .offset(x: sidebarShown ? sidebarWidth + 1 : 0)

                HStack(spacing: 0) {
                    SidebarView().frame(width: sidebarWidth)
                    Rectangle()
                        .fill(Theme.stroke)
                        .frame(width: 1)
                        .overlay {
                            Color.clear
                                .frame(width: 8)
                                .contentShape(Rectangle())
                                .columnResizePointer()
                                // In the window's coordinates: the divider moves along with the pointer.
                                .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                                    .onChanged { value in
                                        let start = sidebarDragStart ?? sidebarWidth
                                        sidebarDragStart = start
                                        sidebarWidth = SidebarWidth.clamp(start + value.translation.width)
                                    }
                                    .onEnded { _ in
                                        sidebarDragStart = nil
                                        SidebarWidth.saved = sidebarWidth
                                    })
                                // As in the columns of Finder, a double-click restores the usual width.
                                .simultaneousGesture(TapGesture(count: 2).onEnded {
                                    sidebarWidth = SidebarWidth.standard
                                    SidebarWidth.saved = sidebarWidth
                                })
                        }
                }
                .offset(x: sidebarShown ? 0 : -(sidebarWidth + 5))
                .allowsHitTesting(window.showSidebar)
                .accessibilityHidden(!window.showSidebar)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.windowBG)
            .clipped()
            .onChange(of: window.showSidebar) { _, show in
                withAnimation(Theme.motion(.smooth(duration: 0.28), reduce: reduceMotion)) { sidebarShown = show }
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .background(SidebarShortcut { window.showSidebar.toggle() })
        .background(PhoneWindowLink(window: window))
        .environmentObject(window)
        // For the whole window: the menus must work even when nothing in it has
        // the keyboard, such as on Home, after a dialog or on a tool's page.
        .focusedSceneObject(window)
        .focusedSceneObject(store)
        .focusedSceneObject(window.shownBrowser)
        .tint(Theme.accent)
        .environment(\.locale, store.locale)
        .onAppear {
            store.applyAppearance()
            store.applyAppIcon()
            window.attach(store: store)
            ShelfController.shared.attach(store: store)
            SyncRunner.shared.startSchedule(store: store)
            PhoneAccess.shared.attach(store: store, window: window) { openWindow(id: "main") }
            Task.detached(priority: .utility) { Unfinished.sweep() }
        }
        .onDisappear { PhoneAccess.shared.detach(window: window) }
        .onChange(of: store.language) { window.languageChanged() }
        .onChange(of: window.folderOnScreen, initial: true) { window.lookForRepository() }
        .onOpenURL { url in if ProtectedArchive.isProtected(url) { window.unlock([url]) } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            SyncRunner.shared.cancelAll()
            Unfinished.finishBeforeQuit()
            TrashOrigins.shared.flush()
            store.flushState()
            store.cloud.finishBeforeQuit()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            // The branch may have been switched in Terminal.
            window.lookForRepository()
            // Finder may have changed a file's tags while this app was inactive.
            switch window.selection {
            case .folder, .location, .trash, .network, .tag:
                Task { await window.reloadAllPanes() }
            default:
                break
            }
        }
        .sheet(item: $window.sheet) { BrowserSheetView(sheet: $0, window: window) }
        .overlay(alignment: .bottom) {
            VStack(spacing: 8) {
                if let progress = window.transferProgress {
                    TransferProgressBanner(progress: progress).transition(.fromBelow)
                }
                if let note = window.workingNotes.last {
                    WorkingToast(note: note).transition(.fromBelow)
                }
                if let message = window.statusMessage {
                    StatusToast(message: message, window: window).transition(.fromBelow)
                }
            }
            .animation(Theme.motion(.easeOut(duration: 0.2), reduce: reduceMotion), value: window.workingNotes.last)
            // Only coming and going moves; the text and the bar inside change at once.
            .animation(Theme.motion(.easeOut(duration: 0.2), reduce: reduceMotion), value: window.transferProgress?.id)
            .animation(Theme.motion(.easeOut(duration: 0.2), reduce: reduceMotion), value: window.statusMessage == nil)
            .padding(.bottom, 30)
        }
        .overlay {
            ZStack {
                if window.peekState != nil {
                    PeekView()
                        .environmentObject(window)
                        .environmentObject(store)
                        .transition(.opacity)
                }
            }
            // Closing is immediate, so the keyboard is back in the folder at once.
            .animation(window.peekState == nil ? nil : Theme.motion(.easeOut(duration: 0.15), reduce: reduceMotion), value: window.peekState != nil)
        }
        .sheet(isPresented: $window.showGoToFolder) {
            GoToFolderSheet()
                .environmentObject(window)
        }
        .alert("New Workspace", isPresented: $window.showNewWorkspace) {
            TextField("Name", text: $newWorkspaceName)
            Button("Create") {
                let name = newWorkspaceName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { return }
                let ws = Workspace(name: name, cover: newWorkspaceCover)
                store.workspaces.append(ws)
                window.selection = .workspace(ws.id)
                newWorkspaceName = ""
            }
            Button("Cancel", role: .cancel) { newWorkspaceName = "" }
        } message: {
            Text("Gather files, folders, notes and webpages in one place. Nothing moves on disk.")
        }
        .alert("Something went wrong", isPresented: errorPresented) {
            Button("OK") {}.keyboardShortcut(.defaultAction)
        } message: {
            Text(L10n.ui(window.errorMessage ?? "", store.locale))
        }
        .modifier(EmptyTrashAlert(window: window))
        .modifier(DeleteWorkspaceAlert(window: window))
        .quickLookPreview(Binding(get: { window.quickLookURL }, set: { window.quickLookMoved(to: $0) }), in: window.quickLookItems)
    }

    private var errorPresented: Binding<Bool> {
        Binding(
            get: { window.errorMessage != nil },
            set: { if !$0 { window.errorMessage = nil } }
        )
    }
}

/// How wide the sidebar is, remembered for new windows and the next start.
enum SidebarWidth {
    static let standard: CGFloat = 250
    private static let key = "sidebarWidth"

    static func clamp(_ width: CGFloat) -> CGFloat { min(300, max(200, width)) }

    static var saved: CGFloat {
        get { (UserDefaults.standard.object(forKey: key) as? Double).map { clamp($0) } ?? standard }
        set { UserDefaults.standard.set(Double(newValue), forKey: key) }
    }
}

/// The size of the main window used last, which the next one opens with.
enum WindowSize {
    private static let key = "mainWindowSize"

    static func fit(_ size: CGSize, in screen: CGSize) -> CGSize {
        CGSize(width: min(size.width, screen.width), height: min(size.height, screen.height))
    }

    static func moved(_ frame: CGRect, into screen: CGRect) -> CGRect {
        CGRect(x: max(screen.minX, min(frame.minX, screen.maxX - frame.width)),
               y: max(screen.minY, min(frame.minY, screen.maxY - frame.height)),
               width: frame.width, height: frame.height)
    }

    static var saved: CGSize? {
        get {
            guard let sides = UserDefaults.standard.array(forKey: key) as? [Double], sides.count == 2,
                  sides[0] > 0, sides[1] > 0 else { return nil }
            return CGSize(width: sides[0], height: sides[1])
        }
        set { UserDefaults.standard.set(newValue.map { [Double($0.width), Double($0.height)] }, forKey: key) }
    }
}

/// Saves the size of its window when it is resized or becomes the main one. In full
/// screen the size is that of the screen, so the one from before is kept.
private struct WindowSizeRecorder: NSViewRepresentable {
    final class Probe: NSView {
        private static var isFirstWindow = true

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let center = NotificationCenter.default
            center.removeObserver(self)
            guard let window else { return }
            if Self.isFirstWindow {
                Self.isFirstWindow = false
                restoreSize(of: window)
            }
            for name in [NSWindow.didResizeNotification, NSWindow.didEndLiveResizeNotification,
                         NSWindow.didBecomeMainNotification] {
                center.addObserver(self, selector: #selector(save), name: name, object: window)
            }
        }

        /// SwiftUI opens the first window with the frame of the one closed last, which
        /// need not be the one used last. The top left corner stays where it is.
        private func restoreSize(of window: NSWindow) {
            guard let saved = WindowSize.saved, let screen = window.screen ?? NSScreen.main else { return }
            let size = WindowSize.fit(saved, in: screen.visibleFrame.size)
            guard size != window.frame.size else { return }
            let frame = NSRect(x: window.frame.minX, y: window.frame.maxY - size.height, width: size.width, height: size.height)
            window.setFrame(WindowSize.moved(frame, into: screen.visibleFrame), display: false)
        }

        @objc private func save() {
            // While the edge is dragged, only the size at the end counts.
            guard let window, !window.inLiveResize, !window.styleMask.contains(.fullScreen) else { return }
            WindowSize.saved = window.frame.size
        }
    }

    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ view: Probe, context: Context) {}
}

private extension AnyTransition {
    static var fromBelow: AnyTransition { .move(edge: .bottom).combined(with: .opacity) }
}

/// What just happened, for four seconds, with Undo when it can be undone. It
/// stays while the pointer is over it, so Undo doesn't go away under the click.
/// Names an operation that is still running.
private struct WorkingToast: View {
    let note: WorkingNote
    @EnvironmentObject var store: AppStore

    var body: some View {
        HStack(spacing: 9) {
            ProgressView().controlSize(.small)
            Text(L10n.ui(note.text, store.locale)).font(.system(size: 12, weight: .medium))
            if let flag = note.cancelFlag {
                Button("Cancel") { flag.cancel() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.redText)
            }
        }
        .foregroundStyle(Theme.text)
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .liquidGlass(floats: true)
        .accessibilityElement(children: note.cancelFlag == nil ? .combine : .contain)
    }
}

private struct StatusToast: View {
    let message: String
    // Given by the root view, which has it outside of the environment.
    @ObservedObject var window: WindowState
    @EnvironmentObject var store: AppStore
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            Text(L10n.ui(message, store.locale)).font(.system(size: 12, weight: .medium))
            if window.canUndo, window.undoableMessage == message {
                Button("Undo") { window.undoLast() }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.accentText)
            }
        }
        .foregroundStyle(Theme.text)
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .liquidGlass(floats: true)
        .onHover { hovering = $0 }
        .task(id: [message, String(hovering)]) {
            guard !hovering else { return }
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            if window.statusMessage == message { window.statusMessage = nil }
        }
    }
}

struct DetailView: View {
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore

    var body: some View {
        Group {
            if (window.selection ?? .home) == .home {
                PageWidthKeeper { HomeView() }
            } else {
                TabbedPage {
                    Group {
                        if window.showSearch {
                            PageWidthKeeper { InlineSearchView(embedded: false) }
                                .id(window.activeTabID)
                                .transition(.opacity)
                        } else if window.showsPanes {
                            // Folders, the computer page and tags, so that the panes stay when the active one changes.
                            BrowserContainerView()
                        } else {
                            PageWidthKeeper { page }
                        }
                    }
                    // Below the tabs, which stay in place.
                    .arrives(place, from: window.tabDirection)
                    .clipped()
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .arrives((window.selection ?? .home) == .home)
        .background(Theme.windowBG)
        .onChange(of: store.showWorkspaces) { _, show in
            if !show, case .workspace = window.selection { window.selection = .home }
        }
        .onChange(of: store.showCollections) { _, show in
            if !show, case .vault = window.selection { window.selection = .home }
        }
        .onChange(of: store.showNetwork) { _, show in
            // The server stays connected, so its folder stays open.
            if !show, case .network = window.selection {
                window.selection = window.sidebarItem(for: window.focusedBrowser.directory)
            }
        }
    }

    private enum Place: Equatable { case search(UUID?), panes, page(SidebarItem, UUID?) }

    /// What is below the tabs. The panes bring in their own folders and tabs.
    private var place: Place {
        if window.showSearch { return .search(window.activeTabID) }
        return window.showsPanes ? .panes : .page(window.selection ?? .home, window.activeTabID)
    }

    /// Every page that fills a tab.
    @ViewBuilder private var page: some View {
        switch window.selection ?? .home {
        case .smartDownloads:
            SmartDownloadsView(targetFolder: window.tidyTargetURL ?? store.downloadsURL)
                .id((window.tidyTargetURL ?? store.downloadsURL).path)
        case .smartClean:
            SmartCleanView()
        case .packages:
            PackagesView()
        case .aiAgents:
            AIAgentsView()
        case .spaceLens:
            SpaceLensView(model: window.spaceLens)
        case .sync:
            SyncView()
        case .aboutMac:
            AboutMacView()
        case .history:
            HistoryView()
        case .airDrop:
            AirDropView(tray: window.airDrop)
        case .dropArea:
            DropAreaView()
        case .sharing:
            PhoneSharingView()
        case .allTags:
            AllTagsView()
        case .vault(let id):
            if let collection = store.collections.first(where: { $0.id == id }) {
                if collection.isMemories { MemoriesView(collectionID: id).id(id) }
                else { CollectionsVaultView(collection: collection).id(id) }
            }
        case .workspace(let id):
            WorkspaceView(workspaceID: id)
        case .iphone:
            IPhoneView()
        case .markdown(let url):
            MarkdownPageView(url: url, onBack: { window.closeMarkdown() })
                .id(url)
        case .home, .folder, .location, .trash, .network, .computer, .tag:
            EmptyView() // Shown without a tab, or as panes.
        }
    }
}

/// Keeps a page at the width it needs when the window is narrower than that. The
/// page then scrolls sideways, rather than pushing the sidebar out of the window.
struct PageWidthKeeper<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        GeometryReader { geometry in
            ScrollView(.horizontal) {
                NeededWidth(available: geometry.size.width) { content }
                    .frame(height: geometry.size.height)
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        }
    }
}

/// As wide as the space there is, or as its content at its narrowest when that is more.
private struct NeededWidth: Layout {
    let available: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let height = proposal.height ?? 0
        let needed = subviews.map { $0.sizeThatFits(ProposedViewSize(width: 0, height: height)).width }.max() ?? 0
        return CGSize(width: max(available, needed), height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        for subview in subviews { subview.place(at: center, anchor: .center, proposal: ProposedViewSize(bounds.size)) }
    }
}

struct GoToFolderSheet: View {
    @EnvironmentObject var window: WindowState
    @Environment(\.dismiss) private var dismiss
    @State private var path = ""
    @State private var notFound = false
    @State private var nameMatches: [URL] = []
    @State private var completions: [String] = []
    @State private var searchTask: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "arrow.right.circle.fill")
                    .foregroundStyle(Theme.accentText)
                Text("Go to Folder")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Spacer()
                Text("Tab to complete")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.tertiary)
            }
            TextField("/path/to/folder or a folder name", text: $path)
                .textFieldStyle(.plain)
                .font(.system(size: 13.5))
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(RoundedRectangle(cornerRadius: 8).fill(Theme.subtleFill))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.accent.opacity(0.5)))
                .frame(width: 480)
                .onSubmit(go)
                .onKeyPress(.tab) {
                    autocomplete()
                    return .handled
                }
                .onChange(of: path) { _, new in
                    notFound = false
                    searchTask?.cancel()
                    nameMatches = []
                    let input = new.trimmingCharacters(in: .whitespaces)
                    if input.hasPrefix("/") || input.hasPrefix("~") {
                        nameMatches = []
                        // Listing the folder can block on a slow or offline
                        // volume, so it runs off the main thread.
                        searchTask = Task {
                            let found = await Task.detached(priority: .userInitiated) {
                                Self.pathCompletions(for: input)
                            }.value
                            if !Task.isCancelled { completions = found }
                        }
                        return
                    }
                    completions = []
                    guard !input.isEmpty else {
                        nameMatches = []
                        return
                    }
                    searchTask = Task {
                        try? await Task.sleep(nanoseconds: 260_000_000)
                        guard !Task.isCancelled else { return }
                        let matches = await Self.folders(named: input)
                        guard !Task.isCancelled else { return }
                        nameMatches = matches
                    }
                }
            if !completions.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(completions.prefix(8), id: \.self) { candidate in
                            Button {
                                path = candidate
                            } label: {
                                HStack {
                                    FolderGlyph(url: URL(fileURLWithPath: (candidate as NSString).expandingTildeInPath), size: 11)
                                    Text(candidate)
                                        .font(.system(size: 12, design: .monospaced))
                                        .foregroundStyle(Theme.text)
                                        .lineLimit(1)
                                    Spacer()
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .contentShape(Rectangle())
                                .hoverFill(RoundedRectangle(cornerRadius: 6))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 140)
            }
            if !nameMatches.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(nameMatches, id: \.path) { url in
                            Button {
                                window.openFolder(url)
                                dismiss()
                            } label: {
                                HStack(spacing: 7) {
                                    FolderGlyph(url: url, size: 12)
                                    VStack(alignment: .leading, spacing: 0) {
                                        Text(url.displayName)
                                            .font(.system(size: 12, weight: .medium))
                                            .foregroundStyle(Theme.text)
                                        Text(url.deletingLastPathComponent().shortPath)
                                            .font(.system(size: 10))
                                            .foregroundStyle(Theme.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .contentShape(Rectangle())
                                .hoverFill(RoundedRectangle(cornerRadius: 6))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 160)
            }
            if notFound {
                Text("That folder doesn’t exist.")
                    .font(.caption)
                    .foregroundStyle(Theme.redText)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Go", action: go)
                    .keyboardShortcut(.defaultAction)
                    .disabled(path.isEmpty)
            }
        }
        .padding(20)
        .background(Theme.card)
    }

    private func autocomplete() {
        let input = path.trimmingCharacters(in: .whitespaces)
        // Those listed while typing, in the background: listing the folder here
        // would hold up the window on a drive that is slow to answer.
        if (input.hasPrefix("/") || input.hasPrefix("~")), let first = completions.first {
            path = first
        } else if let first = nameMatches.first {
            path = first.path
        }
    }

    private func go() {
        let input = path.trimmingCharacters(in: .whitespacesAndNewlines)
        let expanded = (input as NSString).expandingTildeInPath
        let url = URL(fileURLWithPath: expanded, relativeTo: URL(fileURLWithPath: window.focusedBrowser.directory.path, isDirectory: true)).standardizedFileURL
        Task {
            if await Task.detached(priority: .userInitiated, operation: { url.isBrowsableDirectory }).value {
                window.openFolder(url)
                dismiss()
            } else if let first = nameMatches.first {
                window.openFolder(first)
                dismiss()
            } else {
                notFound = true
            }
        }
    }

    nonisolated static func pathCompletions(for raw: String) -> [String] {
        let expanded = (raw as NSString).expandingTildeInPath
        let fm = FileManager.default
        let isDirPrefix = expanded.hasSuffix("/")
        let parentPath = isDirPrefix ? expanded : (expanded as NSString).deletingLastPathComponent
        let prefix = isDirPrefix ? "" : (expanded as NSString).lastPathComponent.lowercased()
        guard let children = try? fm.contentsOfDirectory(atPath: parentPath) else { return [] }
        return children
            .filter { name in
                guard !name.hasPrefix(".") else { return false }
                let matches = prefix.isEmpty || name.lowercased().hasPrefix(prefix)
                guard matches else { return false }
                let full = (parentPath as NSString).appendingPathComponent(name)
                var isDir: ObjCBool = false
                return fm.fileExists(atPath: full, isDirectory: &isDir) && isDir.boolValue
            }
            .sorted()
            .map { name in
                let full = (parentPath as NSString).appendingPathComponent(name)
                return full.hasSuffix("/") ? full : full + "/"
            }
    }

    @MainActor
    static func folders(named name: String) async -> [URL] {
        await withCheckedContinuation { cont in
            let q = NSMetadataQuery()
            q.predicate = NSPredicate(format: "kMDItemDisplayName CONTAINS[cd] %@ && kMDItemContentType == 'public.folder'", name)
            // Use the default indexed search scope; setting a scope can throw.
            final class Token: @unchecked Sendable {
                var observer: NSObjectProtocol?
                var query: NSMetadataQuery?
            }
            let token = Token()
            token.query = q
            token.observer = NotificationCenter.default.addObserver(
                forName: .NSMetadataQueryDidFinishGathering, object: q, queue: .main
            ) { _ in
                if let obs = token.observer {
                    NotificationCenter.default.removeObserver(obs)
                    token.observer = nil
                }
                guard let q = token.query else {
                    cont.resume(returning: [])
                    return
                }
                token.query = nil
                q.stop()
                var urls: [URL] = []
                for i in 0..<min(q.resultCount, 24) {
                    if let item = q.result(at: i) as? NSMetadataItem,
                       let path = item.value(forAttribute: NSMetadataItemPathKey) as? String {
                        urls.append(URL(fileURLWithPath: path))
                    }
                }
                let sorted = urls.sorted { a, b in
                    let aExact = a.displayName.caseInsensitiveCompare(name) == .orderedSame
                    let bExact = b.displayName.caseInsensitiveCompare(name) == .orderedSame
                    if aExact != bExact { return aExact }
                    return a.displayName.localizedStandardCompare(b.displayName) == .orderedAscending
                }
                cont.resume(returning: sorted)
            }
            if !q.start() {
                if let obs = token.observer {
                    NotificationCenter.default.removeObserver(obs)
                    token.observer = nil
                }
                cont.resume(returning: [])
            }
        }
    }
}

struct FilesCommands: Commands {
    @FocusedObject private var window: WindowState?
    @FocusedObject private var store: AppStore?
    @FocusedObject private var shareBrowser: BrowserModel?
    @Environment(\.openWindow) private var openWindow

    /// Ticks the view on screen, as in Finder's View menu.
    private func shows(_ mode: ViewMode) -> Binding<Bool> {
        Binding(get: { window?.shownBrowser.viewMode == mode }, set: { _ in window?.shownBrowser.viewMode = mode })
    }

    var body: some Commands {
        // Commands that would do nothing are dimmed.
        let can = FileCommandState(window)
        // In the menu with the app's name, where Finder has Empty Trash.
        CommandGroup(before: .systemServices) {
            Button("Empty Trash…") { window?.confirmEmptyTrash() }
                .keyboardShortcut(.delete, modifiers: [.command, .shift])
                .disabled(window == nil)
            // Also in Go, which has the shortcut.
            Button(store?.t("sidebar.freeUpSpace") ?? "Free Up Space") { window?.closeSearch(); window?.selection = .smartClean }
                .disabled(window == nil)
            Divider()
        }
        CommandGroup(replacing: .newItem) {
            Button("New Window") { openWindow(id: "main") }
                .keyboardShortcut("n")
            Button("New Tab") { window?.newTab() }
                .keyboardShortcut("t")
            Button("New Folder…") {
                if let window { window.sheet = .newFolder(window.focusedBrowser.directory) }
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])
            .disabled(window?.canUseFolderBehind == false)
            Button("New Folder with Selection…") { window?.newFolderWithSelection(window?.selectedFiles ?? []) }
                .keyboardShortcut("n", modifiers: [.command, .control])
                .disabled(!can.actOnFiles)
            Button("New File") {
                // In the folder shown, like New Folder: inside a selected folder the
                // new file would not appear, and could not be named.
                if let window, window.folderOnScreen != nil { window.newFile(in: window.focusedBrowser.directory) }
            }
            .disabled(!can.changeFolder)
            if store?.showWorkspaces != false {
                Button("New Workspace…") { window?.showNewWorkspace = true }
                    .keyboardShortcut("n", modifiers: [.command, .option])
            }
            Divider()
            // Settings has no tabs: there `⌘W` closes the window.
            // With no tab left, `⌘W` closes the window as it does everywhere else.
            Button("Close Tab") {
                if let window, window.activeTab != nil { window.closeActiveTab() } else { NSApp.keyWindow?.performClose(nil) }
            }
            .keyboardShortcut("w")
            .disabled(window?.activeTab?.pinned == true)
            Button("Next Tab") { window?.cycleTab(by: 1) }
                .keyboardShortcut(.tab, modifiers: [.control])
            Button("Previous Tab") { window?.cycleTab(by: -1) }
                .keyboardShortcut(.tab, modifiers: [.control, .shift])
            Button("Close Window") { NSApp.keyWindow?.performClose(nil) }
                .keyboardShortcut("w", modifiers: [.command, .shift])
        }
        // Text fields keep their own editing; anywhere else these act on files.
        CommandGroup(replacing: .undoRedo) {
            Button("Undo") { EditCommand.undo.run(window) }
                .keyboardShortcut("z")
            Button("Redo") { EditCommand.redo.run(window) }
                .keyboardShortcut("z", modifiers: [.command, .shift])
            Button("Show History") { window?.closeSearch(); window?.selection = .history }
                .keyboardShortcut("z", modifiers: [.command, .option])
                .disabled(window == nil)
        }
        CommandGroup(replacing: .pasteboard) {
            Button("Cut") { EditCommand.cut.run(window) }
                .keyboardShortcut("x")
            Button("Copy") { EditCommand.copy.run(window) }
                .keyboardShortcut("c")
            Button("Paste") { EditCommand.paste.run(window) }
                .keyboardShortcut("v")
            Button("Select All") { EditCommand.selectAll.run(window) }
                .keyboardShortcut("a")
            Divider()
            Button("Find…") { window?.focusSearch() }
                .keyboardShortcut("f")
            Button("Filter") { window?.focusFilter() }
                .keyboardShortcut("k")
                .disabled(window?.isBrowsingFolder != true)
        }
        // Added to the menus macOS makes; a menu of the same name would appear twice.
        CommandGroup(before: .sidebar) {
            Button(window?.showSidebar == true ? "Hide Sidebar" : "Show Sidebar") { window?.showSidebar.toggle() }
                .keyboardShortcut("s", modifiers: [.command, .option])
            Divider()
            Button(window?.dualPane == true ? "Single Pane" : "Dual Pane") { window?.dualPane.toggle() }
                .keyboardShortcut("d")
                .disabled(window == nil)
            if window?.paneLayout.paneCount == 2 {
                Button("Swap Panes") { window?.swapPanes() }
                    .keyboardShortcut("u")
            }
            Button(window?.comparison == nil ? "Compare Folders" : "Stop Comparing") { window?.toggleComparison() }
                .keyboardShortcut("c", modifiers: [.command, .control])
                .disabled(window?.canCompareFolders != true)
            Button(window?.showPreview == true ? "Hide Preview" : "Show Preview") { window?.showPreview.toggle() }
                .keyboardShortcut("p", modifiers: [.command, .shift])
                // Home and the tools have no inspector.
                .disabled(window?.showsPanes != true)
            Menu("Layout") {
                ForEach(PaneLayout.allCases) { layout in
                    Toggle(L10n.ui(layout.label), isOn: Binding(get: { window?.paneLayout == layout },
                                                                set: { _ in window?.setPaneLayout(layout) }))
                }
                if let window, let store {
                    Divider()
                    SavedLayoutItems().environmentObject(window).environmentObject(store)
                        // They are for the panes on screen, which Home and the tools don't have.
                        .disabled(!window.showsPanes)
                }
            }
            .disabled(window == nil)
            Divider()
            Toggle("as Icons", isOn: shows(.icons))
                .keyboardShortcut("1")
                .disabled(!can.changeView)
            Toggle("as List", isOn: shows(.list))
                .keyboardShortcut("2")
                .disabled(!can.changeView)
            Toggle("as Tree", isOn: shows(.tree))
                .keyboardShortcut("5")
                .disabled(!can.changeView)
            Toggle("as Columns", isOn: shows(.columns))
                .keyboardShortcut("4")
                .disabled(!can.changeView)
            Toggle("as Gallery", isOn: shows(.gallery))
                .keyboardShortcut("3")
                .disabled(!can.changeView)
            // The same setting as in Settings › Appearance.
            Picker("File Previews", selection: Binding(get: { store?.filePreviewStyle ?? .filled },
                                                       set: { store?.filePreviewStyle = $0 })) {
                Text("Filled").tag(FilePreviewStyle.filled)
                Text("Finder").tag(FilePreviewStyle.finder)
            }
            .disabled(store == nil)
            Button(window?.focusedBrowser.showHidden == true ? "Hide Hidden Files" : "Show Hidden Files") {
                if let window { window.focusedBrowser.showHidden.toggle() }
            }
            .keyboardShortcut(".", modifiers: [.command, .shift])
            .disabled(!can.changeFolder)
            Divider()
            Button("Refresh") { window?.refresh() }
            .keyboardShortcut("r")
        }
        CommandGroup(after: .newItem) {
            Divider()
            Button("Open") {
                if let drive = window?.selectedDrive { window?.openFolder(drive) }
                else if let window { window.open(window.selectedFiles, in: window.shownBrowser) }
            }
            .keyboardShortcut("o")
            .disabled(!can.open)
            Button("Quick Look") { window?.quickLookSelection() }
                .keyboardShortcut("y")
                .disabled(window?.canQuickLook != true)
            if let window, let shareBrowser {
                FileShareMenuItem(urls: FileShareTargets.toolbar(in: window, browser: shareBrowser),
                                  title: store?.t("browser.share") ?? "Share")
            } else {
                Button(store?.t("browser.share") ?? "Share") {}.disabled(true)
            }
            // With nothing selected it opens the AirDrop screen.
            Button("AirDrop…") {
                AirDrop.start(window.map { FileShareTargets.toolbar(in: $0, browser: shareBrowser) } ?? [], in: window)
            }
            Button("Protect Selection…") {
                if let window { window.protect(window.selectedFiles) }
            }
            .disabled(!can.actOnFiles)
            Button("Unlock Protected Item…") {
                guard let window else { return }
                let selected = window.selectedFiles.filter(ProtectedArchive.isProtected)
                if !selected.isEmpty { window.unlock(selected) }
                else {
                    let panel = NSOpenPanel(); panel.canChooseFiles = true; panel.canChooseDirectories = false
                    panel.allowsMultipleSelection = true; panel.prompt = L("Unlock")
                    if panel.runModal() == .OK { window.unlock(panel.urls) }
                }
            }
            Button("Tidy This Folder…") {
                if let window { window.tidyFolder(window.focusedBrowser.directory) }
            }
            .keyboardShortcut("t", modifiers: [.command, .option])
            .disabled(window?.canUseFolderBehind == false)
            if let window, let store, FolderOperationItems.apply(to: can.files, in: window) {
                Menu(store.t("Selected Folders")) {
                    FolderOperationItems(urls: can.files).environmentObject(window).environmentObject(store)
                }
            }
            Button(window.map { $0.renamesInPlace($0.shownBrowser) } == true ? "Rename" : "Rename…") {
                if let window, let item = window.itemToRename { window.beginRename(item, in: window.shownBrowser) }
            }
            .disabled(!can.rename)
            if let window, let store {
                FileToolMenuItems(urls: can.files, window: window, store: store)
            }
            Divider()
            Button("Get Info") { window?.showInfo() }
                .keyboardShortcut("i")
                .disabled(!can.showInfo)
            Button("Duplicate") { window?.duplicate(window?.selectedFiles ?? []) }
                .keyboardShortcut("d", modifiers: [.command, .shift])
                .disabled(!can.actOnFiles)
            Button("Make Alias") { window?.makeAliases(window?.selectedFiles ?? []) }
                .keyboardShortcut("a", modifiers: [.command, .control])
                .disabled(!can.actOnFiles)
            Button("Move to Trash") { window?.trashSelection() }
                .disabled(!can.actOnFiles)
            Button("Put Back") { window?.putBack(window?.selectedFiles ?? []) }
                .disabled(!can.putBack)
            Divider()
            Button("Compress") { window?.compressSelection() }
                .disabled(!can.actOnFiles)
            Button("Extract") { window?.extractSelection() }
                .disabled(!can.extract)
            if store?.showFavorites != false {
                Button("Add Selection to Favorites") {
                    guard let window, let store else { return }
                    for url in window.favoriteTargets { store.bookmarkFolder(url) }
                }
                .keyboardShortcut("l", modifiers: [.command, .shift])
                .disabled(!can.showInfo)
            }
            Divider()
            Button("Copy to Other Pane") { window?.copyToOtherPane(move: false) }
                .keyboardShortcut(KeyEquivalent(Character(UnicodeScalar(0xF708)!)), modifiers: [])
                .disabled(!can.useOtherPane)
            Button("Move to Other Pane") { window?.copyToOtherPane(move: true) }
                .keyboardShortcut(KeyEquivalent(Character(UnicodeScalar(0xF709)!)), modifiers: [])
                .disabled(!can.useOtherPane)
        }
        CommandMenu("Go") {
            Button("Back") { window?.goBack() }
                .keyboardShortcut("[")
                .disabled(window?.canGoBack != true)
            Button("Forward") { window?.goForward() }
                .keyboardShortcut("]")
                .disabled(window?.canGoForward != true)
            Button("Enclosing Folder") { window?.goUp() }
                .keyboardShortcut(.upArrow, modifiers: .command)
                .disabled(window?.canGoUp != true)
            Divider()
            Button("Go to Folder…") { window?.showGoToFolder = true }
                .keyboardShortcut("l")
            Button("Home") { window?.closeSearch(); window?.selection = .home }
                .keyboardShortcut("h", modifiers: [.command, .shift])
            Button(ComputerInfo.displayName) { window?.closeSearch(); window?.selection = .computer }
                .keyboardShortcut("c", modifiers: [.command, .shift])
            Button("AirDrop") { AirDrop.open(in: window) }
                .keyboardShortcut("r", modifiers: [.command, .shift])
            Button(store?.t("sidebar.freeUpSpace") ?? "Free Up Space") { window?.selection = .smartClean }
                .keyboardShortcut("k", modifiers: [.command, .option])
            if store?.showNetwork != false {
                Button("Connect to Server…") { window?.showConnectServer = true }
                    .keyboardShortcut("k", modifiers: [.command, .shift])
            }
            Divider()
            Button("Open in Terminal") { window?.openInTerminal() }
                .keyboardShortcut("t", modifiers: [.command, .option, .shift])
                .disabled(window?.canOpenInTools == false)
            Button("Open in Editor") { window?.openInEditor() }
                .keyboardShortcut("e", modifiers: [.command, .option, .shift])
                .disabled(window?.canOpenInTools == false)
        }
        // Not when Workspaces is switched off in Settings › Features, which hides
        // them "in the sidebar, Home, and menus".
        if store?.showWorkspaces != false {
        CommandMenu("Workspaces") {
            // In the order of the sidebar, so ⌃1 is the first one shown there.
            let saved = store?.workspaces ?? []
            let order = store?.sidebarOrder("workspaces", ids: saved.map { $0.id.uuidString }) ?? []
            let workspaces = Array(order.compactMap { id in saved.first { $0.id.uuidString == id } }.prefix(9))
            ForEach(Array(workspaces.enumerated()), id: \.element.id) { index, ws in
                Button(ws.name) { window?.selection = .workspace(ws.id) }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .control)
            }
            if workspaces.isEmpty {
                Text("No workspaces yet")
            }
        }
        }
        CommandMenu("Git") {
            // Says what the commands below apply to.
            if let repository = window?.repository, window?.folderOnScreen != nil {
                Text(verbatim: [repository.root.labelName, repository.branch].compactMap { $0 }.joined(separator: " · "))
            } else {
                Text("Not a Git repository")
            }
            Divider()
            Button("Commit…") { window?.showCommit() }
                .disabled(window?.canUseGit != true)
            Button("Push") { window?.gitPush() }
                .disabled(window?.canUseGit != true)
            Button("Pull") { window?.gitPull() }
                .disabled(window?.canUseGit != true)
        }
    }

}
