import SwiftUI
import AppKit
import QuickLook

@main
struct FilesApp: App {
    @StateObject private var store = AppStore()
    @StateObject private var folderStats = FolderStats()

    var body: some Scene {
        WindowGroup(id: "main") {
            RootView()
                .environmentObject(store)
                .environmentObject(folderStats)
                .frame(minWidth: 1080, minHeight: 640)
        }
        .windowStyle(.hiddenTitleBar)
        .commands { FilesCommands() }
        Settings {
            SettingsView()
                .environmentObject(store)
                .environment(\.locale, store.locale)
        }
    }
}

struct RootView: View {
    @EnvironmentObject var store: AppStore
    @StateObject private var window = WindowState()
    @State private var newWorkspaceName = ""
    @State private var newWorkspaceCover = "Purple"
    @State private var sidebarWidth: CGFloat = 230
    @State private var sidebarDragStart: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            AppHeaderBar(browser: window.isBrowsingFolder ? window.focusedBrowser : (window.activeBrowser ?? window.focusedBrowser))
            HStack(spacing: 0) {
                // Keep the sidebar mounted at its normal width. Animate only the
                // clipping viewport, so rows never reflow or flash during collapse.
                SidebarView()
                    .frame(width: sidebarWidth)
                    .frame(maxHeight: .infinity)
                    .frame(width: window.showSidebar ? sidebarWidth : 0, alignment: .trailing)
                    .clipped()
                    .allowsHitTesting(window.showSidebar)
                    .accessibilityHidden(!window.showSidebar)

                Rectangle()
                    .fill(Theme.stroke)
                    .frame(width: window.showSidebar ? 1 : 0)
                    .overlay {
                        Color.clear
                            .frame(width: 8)
                            .contentShape(Rectangle())
                            .gesture(DragGesture(minimumDistance: 1)
                                .onChanged { value in
                                    let start = sidebarDragStart ?? sidebarWidth
                                    sidebarDragStart = start
                                    sidebarWidth = min(300, max(205, start + value.translation.width))
                                }
                                .onEnded { _ in sidebarDragStart = nil })
                    }
                    .allowsHitTesting(window.showSidebar)

                DetailView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.24), value: window.showSidebar)
        }
        .ignoresSafeArea(.container, edges: .top)
        .environmentObject(window)
        .focusedObject(window)
        .focusedObject(store)
        .tint(Theme.accent)
        .preferredColorScheme(store.colorScheme)
        .environment(\.locale, store.locale)
        .onAppear {
            store.applyAppIcon()
            window.attach(store: store)
            ShelfController.shared.attach(store: store)
            if store.openLastFolderOnLaunch, !window.isBrowsingFolder, let last = store.lastFolder, FileManager.default.fileExists(atPath: last) {
                window.openFolder(URL(fileURLWithPath: last))
            }
            refreshSidebarHints()
        }
        .onOpenURL { url in if ProtectedArchive.isProtected(url) { window.unlock([url]) } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in store.flushState() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            // Finder may have changed a file's tags while this app was inactive.
            switch window.selection {
            case .folder, .location, .trash, .network:
                Task { await window.reloadAllPanes() }
            default:
                break
            }
        }
        .sheet(item: $window.sheet) { sheet in
            switch sheet {
            case .newFolder(let parent): NewFolderSheet(parent: parent)
            case .rename(let item): RenameSheet(item: item)
            case .markdown(let url): MarkdownEditorSheet(url: url)
            case .protect(let urls): ProtectionActionSheet(urls: urls, action: .protect)
            case .unlock(let urls): ProtectionActionSheet(urls: urls, action: .unlock)
            }
        }
        .overlay(alignment: .bottom) {
            VStack(spacing: 8) {
                if let progress = window.transferProgress { TransferProgressBanner(progress: progress) }
                if let message = window.statusMessage {
                    HStack(spacing: 10) {
                        Text(message).font(.system(size: 12, weight: .medium))
                        if !window.undoJournal.isEmpty {
                            Button("Undo") { window.undoLast() }
                                .buttonStyle(.plain)
                                .foregroundStyle(Theme.accent)
                        }
                    }
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(Capsule().fill(Theme.elevated))
                    .overlay(Capsule().strokeBorder(Theme.stroke))
                    .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
                    .task(id: message) {
                        try? await Task.sleep(nanoseconds: 4_000_000_000)
                        guard !Task.isCancelled else { return }
                        if window.statusMessage == message { window.statusMessage = nil }
                    }
                }
            }
            .padding(.bottom, 30)
        }
        .overlay {
            if window.peekState != nil {
                PeekView()
                    .environmentObject(window)
                    .environmentObject(store)
            }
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
            Button("OK", role: .cancel) {}
        } message: {
            Text(window.errorMessage ?? "")
        }
        .quickLookPreview($window.quickLookURL)
    }

    private func refreshSidebarHints() {
        Task.detached(priority: .background) {
            let fm = FileManager.default
            let home = fm.homeDirectoryForCurrentUser
            let derived = home.appendingPathComponent("Library/Developer/Xcode/DerivedData")
            let caches = home.appendingPathComponent("Library/Caches")
            var quickFreeable: Int64 = 0
            for dir in [derived, caches] {
                if let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
                    quickFreeable += items.prefix(40).reduce(Int64(0)) { $0 + FileOps.directorySize($1, maxFiles: 2_000) }
                }
            }
            var pkgCount = 0
            if let brew = ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"].first(where: { fm.isExecutableFile(atPath: $0) }),
               let list = Shell.run(brew, ["list", "--formula", "-1"]) {
                pkgCount += list.split(separator: "\n").count
            }
            let finalFreeable = quickFreeable
            let finalPkg = pkgCount > 0 ? pkgCount : nil
            await MainActor.run {
                if store.freeableHint == nil && finalFreeable > 0 { store.freeableHint = finalFreeable }
                if store.packageCountHint == nil { store.packageCountHint = finalPkg }
            }
        }
    }

    private var errorPresented: Binding<Bool> {
        Binding(
            get: { window.errorMessage != nil },
            set: { if !$0 { window.errorMessage = nil } }
        )
    }
}

struct DetailView: View {
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if window.showSearch && window.selection != .home {
                InlineSearchView(embedded: false)
                    .transition(.opacity)
            } else {
                switch window.selection ?? .home {
                case .home:
                    HomeView()
                case .bookmarks:
                    FileBookmarksView()
                case .webBookmarks:
                    WebBookmarksView(favouritesOnly: false)
                case .webBookmarksFavourites:
                    WebBookmarksView(favouritesOnly: true)
                case .smartDownloads:
                    SmartDownloadsView(targetFolder: window.tidyTargetURL ?? store.downloadsURL)
                        .id((window.tidyTargetURL ?? store.downloadsURL).path)
                case .smartClean:
                    SmartCleanView()
                case .packages:
                    PackagesView()
                case .aiAgents:
                    AIAgentsView()
                case .aboutMac:
                    AboutMacView()
                case .tag(let name):
                    TagResultsView(tagName: name)
                case .workspace(let id):
                    WorkspaceView(workspaceID: id)
                case .iphone:
                    IPhoneView()
                case .markdown(let url):
                    MarkdownPageView(url: url, onBack: { window.closeMarkdown() })
                        .id(url)
                case .folder, .location, .trash, .network:
                    BrowserContainerView()
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.windowBG)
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
                    .foregroundStyle(Theme.accent)
                Text("Go to Folder or Run Command")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Spacer()
                Text("Tab to complete")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.tertiary)
            }
            TextField("/path/to/folder, a folder name, or `code .` / `cursor .` / `zed`", text: $path)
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
                    let input = new.trimmingCharacters(in: .whitespaces)
                    if input.hasPrefix("/") || input.hasPrefix("~") {
                        nameMatches = []
                        completions = Self.pathCompletions(for: input)
                        return
                    }
                    completions = []
                    guard !input.isEmpty, !input.contains(" ") else {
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
                                    Image(systemName: "folder.fill")
                                        .font(.system(size: 11))
                                        .foregroundStyle(Theme.accent)
                                    Text(candidate)
                                        .font(.system(size: 12, design: .monospaced))
                                        .foregroundStyle(Theme.text)
                                        .lineLimit(1)
                                    Spacer()
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .contentShape(Rectangle())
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
                                    Image(systemName: "folder.fill")
                                        .foregroundStyle(Theme.accent)
                                        .font(.system(size: 12))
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
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 160)
            }
            if notFound {
                Text("That folder doesn’t exist and the command couldn’t be run.")
                    .font(.caption)
                    .foregroundStyle(Theme.red)
            }
            Text("Commands in current folder: code ., cursor ., xed ., zed, warp, terminal, open .")
                .font(.system(size: 11))
                .foregroundStyle(Theme.tertiary)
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
        if let first = Self.pathCompletions(for: input).first {
            path = first
        } else if let first = nameMatches.first {
            path = first.path
        }
    }

    private func go() {
        let input = path.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowered = input.lowercased()
        let dir = window.focusedBrowser.directory

        // Quick developer shortcuts
        if lowered == "terminal" || lowered == "warp" {
            if lowered == "warp", let warpURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "dev.warp.Warp-Stable") {
                NSWorkspace.shared.open([dir], withApplicationAt: warpURL, configuration: NSWorkspace.OpenConfiguration())
            } else {
                window.openInTerminal(directory: dir)
            }
            dismiss()
            return
        }
        if lowered == "zed" || lowered == "zed ." {
            if let zedURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "dev.zed.Zed") {
                NSWorkspace.shared.open([dir], withApplicationAt: zedURL, configuration: NSWorkspace.OpenConfiguration())
                dismiss()
                return
            }
        }

        let expanded = (input as NSString).expandingTildeInPath
        let url = URL(fileURLWithPath: expanded)
        if url.isBrowsableDirectory {
            window.openFolder(url)
            dismiss()
            return
        }
        if let first = nameMatches.first {
            window.openFolder(first)
            dismiss()
            return
        }
        let firstWord = input.split(separator: " ").first.map(String.init) ?? ""
        let looksLikeCommand = input.contains(" ")
            && !input.hasPrefix("/") && !input.hasPrefix("~")
            && Shell.run("/bin/zsh", ["-lc", "command -v \(firstWord)"]) != nil
        if looksLikeCommand {
            Task.detached(priority: .userInitiated) {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/bin/zsh")
                process.arguments = ["-lc", input]
                process.currentDirectoryURL = dir
                try? process.run()
            }
            dismiss()
        } else {
            notFound = true
        }
    }

    static func pathCompletions(for raw: String) -> [String] {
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
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Window") { openWindow(id: "main") }
                .keyboardShortcut("n")
            Button("New Tab") { window?.newTab() }
                .keyboardShortcut("t")
            Button("New Folder…") {
                if let window { window.sheet = .newFolder(window.focusedBrowser.directory) }
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])
            Button("New Workspace…") { window?.showNewWorkspace = true }
                .keyboardShortcut("n", modifiers: [.command, .option])
            Divider()
            Button("Close Tab") { window?.closeActiveTab() }
                .keyboardShortcut("w")
                .disabled(window?.activeTab == nil || window?.activeTab?.pinned == true)
            Button("Next Tab") { window?.cycleTab(by: 1) }
                .keyboardShortcut(.tab, modifiers: [.control])
            Button("Previous Tab") { window?.cycleTab(by: -1) }
                .keyboardShortcut(.tab, modifiers: [.control, .shift])
            Button("Close Window") { NSApp.keyWindow?.performClose(nil) }
                .keyboardShortcut("w", modifiers: [.command, .shift])
        }
        CommandMenu("Go") {
            Button("Back") { window?.focusedBrowser.goBack() }
                .keyboardShortcut("[")
            Button("Forward") { window?.focusedBrowser.goForward() }
                .keyboardShortcut("]")
            Button("Enclosing Folder") { window?.focusedBrowser.goUp() }
                .keyboardShortcut(.upArrow, modifiers: .command)
            Divider()
            Button("Go to Folder…") { window?.showGoToFolder = true }
                .keyboardShortcut("l")
            Button("Search") { window?.focusSearch() }
                .keyboardShortcut("k")
            Button("Home") { window?.closeSearch(); window?.selection = .home }
                .keyboardShortcut("h", modifiers: [.command, .shift])
            Button("Smart Clean") { window?.selection = .smartClean }
                .keyboardShortcut("k", modifiers: [.command, .option])
            Button("Connect to Server…") { window?.showConnectServer = true }
                .keyboardShortcut("k", modifiers: [.command, .shift])
            Divider()
            Button("Open in Terminal") { window?.openInTerminal() }
                .keyboardShortcut("t", modifiers: [.command, .option, .shift])
            Button("Open in Editor") { window?.openInEditor() }
                .keyboardShortcut("e", modifiers: [.command, .option, .shift])
        }
        CommandMenu("View") {
            Button(window?.showSidebar == true ? "Hide Sidebar" : "Show Sidebar") { window?.showSidebar.toggle() }
                .keyboardShortcut("s", modifiers: [.command, .option])
            Divider()
            Button(window?.dualPane == true ? "Single Pane" : "Dual Pane") { window?.dualPane.toggle() }
                .keyboardShortcut("d")
            Button("Swap Panes") { window?.swapPanes() }
                .keyboardShortcut("u")
            Button(window?.showPreview == true ? "Hide Preview" : "Show Preview") { window?.showPreview.toggle() }
                .keyboardShortcut("p", modifiers: [.command, .shift])
            Menu("Layout") {
                ForEach(PaneLayout.allCases) { layout in
                    Button(layout.label) { window?.setPaneLayout(layout) }
                }
            }
            Divider()
            Button("as Icons") { window?.focusedBrowser.viewMode = .icons }
                .keyboardShortcut("1")
            Button("as List") { window?.focusedBrowser.viewMode = .list }
                .keyboardShortcut("2")
            Button("as Columns") { window?.focusedBrowser.viewMode = .columns }
                .keyboardShortcut("4")
            Button("as Gallery") { window?.focusedBrowser.viewMode = .gallery }
                .keyboardShortcut("3")
            Button("Toggle Hidden Files") {
                if let window { window.focusedBrowser.showHidden.toggle() }
            }
            .keyboardShortcut(".", modifiers: [.command, .shift])
            Divider()
            Button("Refresh") {
                if let window { Task { await window.focusedBrowser.reload() } }
            }
            .keyboardShortcut("r")
        }
        CommandMenu("File") {
            Button("Open") {
                if let window { window.open(Array(window.focusedBrowser.selection)) }
            }
            .keyboardShortcut("o")
            Button("Quick Look") { window?.quickLookSelection() }
                .keyboardShortcut("y")
            Button("Protect Selection…") {
                if let window { window.protect(Array(window.focusedBrowser.selection)) }
            }
            .disabled(window?.focusedBrowser.selection.isEmpty != false)
            Button("Unlock Protected Item…") {
                guard let window else { return }
                let selected = window.focusedBrowser.selection.filter(ProtectedArchive.isProtected)
                if !selected.isEmpty { window.unlock(Array(selected)) }
                else {
                    let panel = NSOpenPanel(); panel.canChooseFiles = true; panel.canChooseDirectories = false
                    panel.allowsMultipleSelection = true; panel.prompt = "Unlock"
                    if panel.runModal() == .OK { window.unlock(panel.urls) }
                }
            }
            Button("Tidy This Folder…") {
                if let window { window.tidyFolder(window.focusedBrowser.directory) }
            }
            .keyboardShortcut("t", modifiers: [.command, .option])
            Button("Rename…") {
                if let window, let item = window.focusedBrowser.selectedItems.first {
                    window.sheet = .rename(item)
                }
            }
            Divider()
            Button("Copy") { window?.copySelection() }
                .keyboardShortcut("c", modifiers: [.command, .shift])
            Button("Cut") { window?.cutSelection() }
                .keyboardShortcut("x", modifiers: [.command, .shift])
            Button("Paste") { window?.paste() }
                .keyboardShortcut("v", modifiers: [.command, .shift])
            Button("Move to Trash") { window?.trashSelection() }
            Button("Undo") { window?.undoLast() }
                .keyboardShortcut("z")
            Divider()
            Button("Compress") { window?.compressSelection() }
            Button("Extract") { window?.extractSelection() }
            Button("Bookmark Selection") {
                guard let window, let store else { return }
                let targets = window.focusedBrowser.selection.isEmpty ? [window.focusedBrowser.directory] : Array(window.focusedBrowser.selection)
                for url in targets { store.bookmarkFolder(url) }
            }
            .keyboardShortcut("l", modifiers: [.command, .shift])
            Divider()
            Button("Copy to Other Pane") { window?.copyToOtherPane(move: false) }
                .keyboardShortcut(KeyEquivalent(Character(UnicodeScalar(0xF708)!)), modifiers: [])
            Button("Move to Other Pane") { window?.copyToOtherPane(move: true) }
                .keyboardShortcut(KeyEquivalent(Character(UnicodeScalar(0xF709)!)), modifiers: [])
        }
        CommandMenu("Workspaces") {
            let workspaces = Array((store?.workspaces ?? []).prefix(9))
            ForEach(Array(workspaces.enumerated()), id: \.element.id) { index, ws in
                Button(ws.name) { window?.selection = .workspace(ws.id) }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .control)
            }
            if workspaces.isEmpty {
                Text("No workspaces yet")
            }
        }
    }

}
