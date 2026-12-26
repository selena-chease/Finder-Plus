import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct BrowserContainerView: View {
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore
    @State private var layoutName = ""

    var body: some View {
        VStack(spacing: 0) {
            BrowserTopBar()
            if store.tabBarPosition == "under" {
                UnderToolbarTabBar()
                Divider().overlay(Theme.hairline)
            }
            if window.paneLayout == .single, let tab = window.activeTab {
                PathBarView(browser: tab.browser)
                Divider().overlay(Theme.stroke)
            }
            HStack(spacing: 0) {
                paneGrid
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if window.showPreview {
                    Divider().overlay(Theme.stroke)
                    PreviewPane(item: window.focusedBrowser.selectedItems.first, browser: window.focusedBrowser)
                        .frame(width: 268)
                }
            }
            Divider().overlay(Theme.stroke)
            StatusBar(browser: window.focusedBrowser)
            if window.paneLayout != .single {
                DualPaneActionBar()
            }
        }
        .background(Theme.windowBG)
        .sheet(item: $window.sheet) { sheet in
            switch sheet {
            case .newFolder(let parent):
                NewFolderSheet(parent: parent)
            case .rename(let item):
                RenameSheet(item: item)
            case .markdown(let url):
                MarkdownEditorSheet(url: url)
            }
        }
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
        .overlay(alignment: .bottom) {
            VStack(spacing: 8) {
                if let progress = window.transferProgress {
                    TransferProgressBanner(progress: progress)
                }
                if let message = window.statusMessage {
                    HStack(spacing: 10) {
                        Text(message)
                            .font(.system(size: 12, weight: .medium))
                        if !window.undoJournal.isEmpty {
                            Button("Undo") { window.undoLast() }
                                .buttonStyle(.plain)
                                .foregroundStyle(Theme.accent)
                                .font(.system(size: 12, weight: .semibold))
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
                        if window.statusMessage == message { window.statusMessage = nil }
                    }
                }
            }
            .padding(.bottom, window.paneLayout != .single ? 56 : 34)
        }
    }

    @ViewBuilder
    private var paneGrid: some View {
        switch window.paneLayout {
        case .single:
            if let tab = window.activeTab {
                BrowserPane(browser: tab.browser, paneIndex: 0)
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
        return VStack(spacing: 0) {
            PathBarView(browser: browser, compact: true)
            Divider().overlay(Theme.hairline)
            BrowserPane(browser: browser, paneIndex: index)
        }
    }
}

// MARK: - Top bar

struct BrowserTopBar: View {
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore

    private var browser: BrowserModel { window.focusedBrowser }

    var body: some View {
        HStack(spacing: 9) {
            HStack(spacing: 2) {
                Button { browser.goBack() } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11.5, weight: .semibold))
                        .frame(width: 26, height: 24)
                }
                .disabled(!browser.canGoBack)
                Button { browser.goForward() } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11.5, weight: .semibold))
                        .frame(width: 26, height: 24)
                }
                .disabled(!browser.canGoForward)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.secondary)
            .background(Capsule().fill(Theme.subtleFill))

            Text(window.focusedPaneIndex == 0 ? (window.activeTab?.title ?? browser.title) : browser.title)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(Theme.text)
                .lineLimit(1)

            if store.tabBarPosition == "top" {
                TabChipsStrip()
            }

            Spacer(minLength: 6)

            // Grouping pill (None / Kind / Date)
            HStack(spacing: 1) {
                ForEach(Grouping.allCases) { g in
                    let active = browser.grouping == g
                    Button(g.rawValue) {
                        browser.grouping = g
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: active ? .semibold : .medium))
                    .foregroundStyle(active ? Theme.text : Theme.secondary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(active ? Theme.strongFill : Color.clear))
                }
            }
            .padding(2)
            .background(Capsule().fill(Theme.subtleFill))

            // View mode picker (List, Icons, Columns, Gallery)
            HStack(spacing: 1) {
                ForEach(ViewMode.allCases) { mode in
                    let active = browser.viewMode == mode
                    Button {
                        browser.viewMode = mode
                    } label: {
                        Image(systemName: mode.symbol)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(active ? Theme.text : Theme.secondary)
                            .frame(width: 26, height: 22)
                            .background(RoundedRectangle(cornerRadius: 5).fill(active ? Theme.strongFill : Color.clear))
                    }
                    .buttonStyle(.plain)
                    .help(mode.label)
                }
            }
            .padding(2)
            .background(RoundedRectangle(cornerRadius: 7).fill(Theme.subtleFill))

            // Layout menu (Single, Side by Side, Stacked, 3, 4 + Saved)
            Menu {
                ForEach(PaneLayout.allCases) { layout in
                    Button {
                        window.setPaneLayout(layout)
                    } label: {
                        if window.paneLayout == layout {
                            Label(layout.label, systemImage: "checkmark")
                        } else {
                            Label(layout.label, systemImage: layout.symbol)
                        }
                    }
                }
                if window.paneLayout != .single {
                    Divider()
                    Button("Swap Panes (⌘U)") { window.swapPanes() }
                }
                Divider()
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
            } label: {
                Image(systemName: window.paneLayout.symbol)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(window.paneLayout != .single ? Theme.accent : Theme.secondary)
                    .frame(width: 28, height: 24)
                    .background(RoundedRectangle(cornerRadius: 7).fill(window.paneLayout != .single ? Theme.accentSoft : Theme.subtleFill))
            }
            .menuStyle(.borderlessButton)
            .frame(width: 30)
            .help("Pane layout (⌘D)")

            // Preview/Inspector toggle
            Button {
                window.showPreview.toggle()
            } label: {
                Image(systemName: "sidebar.right")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(window.showPreview ? Theme.accent : Theme.secondary)
                    .frame(width: 26, height: 24)
                    .background(RoundedRectangle(cornerRadius: 7).fill(window.showPreview ? Theme.accentSoft : Theme.subtleFill))
            }
            .buttonStyle(.plain)
            .help("Toggle inspector (⇧⌘P)")

            // Folder filter
            HStack(spacing: 5) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.tertiary)
                TextField(store.t("browser.filter"), text: Binding(
                    get: { browser.filter },
                    set: { browser.filter = $0 }
                ))
                .textFieldStyle(.plain)
                .font(.system(size: 11.5))
                .frame(width: 90)
                if !browser.filter.isEmpty {
                    Button { browser.filter = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4.5)
            .background(Capsule().fill(Theme.subtleFill))

            Menu {
                Button("New Folder…") { window.sheet = .newFolder(browser.directory) }
                Button("New Tab") { window.newTab() }
                Button("Tidy This Folder…") { window.tidyFolder(browser.directory) }
                Divider()
                Button("Open in Terminal") { window.openInTerminal() }
                Button("Open in Editor") { window.openInEditor() }
                Divider()
                Menu("Sort by") {
                    ForEach(SortKey.allCases) { key in
                        Button {
                            browser.sortKey = key
                        } label: {
                            if browser.sortKey == key {
                                Label(key.label, systemImage: "checkmark")
                            } else {
                                Text(key.label)
                            }
                        }
                    }
                    Divider()
                    Button(browser.sortAscending ? "Descending" : "Ascending") {
                        browser.sortAscending.toggle()
                    }
                }
                Button(browser.showHidden ? "Hide Hidden Files" : "Show Hidden Files") {
                    browser.showHidden.toggle()
                }
                Button("Refresh") { Task { await browser.reload() } }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.secondary)
                    .frame(width: 26, height: 24)
                    .background(Capsule().fill(Theme.subtleFill))
            }
            .menuStyle(.borderlessButton)
            .frame(width: 28)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Theme.sidebarBG.opacity(0.65))
    }
}

struct UnderToolbarTabBar: View {
    @EnvironmentObject var window: WindowState

    var body: some View {
        HStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(window.orderedTabs) { tab in
                        TabChip(tab: tab)
                            .onDrag {
                                window.draggedTabID = tab.id
                                return NSItemProvider(object: tab.id.uuidString as NSString)
                            }
                            .dropDestination(for: String.self) { _, _ in
                                window.moveTab(dragged: window.draggedTabID, before: tab.id)
                                return true
                            }
                    }
                }
            }
            Button { window.newTab() } label: {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.secondary)
                    .frame(width: 24, height: 24)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Theme.subtleFill))
            }
            .buttonStyle(.plain)
            .help("New Tab (⌘T)")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(Theme.sidebarBG.opacity(0.45))
    }
}

struct TabChipsStrip: View {
    @EnvironmentObject var window: WindowState

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                ForEach(window.orderedTabs) { tab in
                    TabChip(tab: tab)
                        .onDrag {
                            window.draggedTabID = tab.id
                            return NSItemProvider(object: tab.id.uuidString as NSString)
                        }
                        .dropDestination(for: String.self) { _, _ in
                            window.moveTab(dragged: window.draggedTabID, before: tab.id)
                            return true
                        }
                }
                Button { window.newTab() } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.secondary)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help("New Tab (⌘T)")
            }
        }
        .frame(maxWidth: 360)
    }
}

struct TabChip: View {
    @ObservedObject var tab: TabModel
    @ObservedObject var browser: BrowserModel
    @EnvironmentObject var window: WindowState
    @State private var showRename = false
    @State private var renameText = ""

    init(tab: TabModel) {
        self.tab = tab
        self.browser = tab.browser
    }

    private var isActive: Bool { window.activeTabID == tab.id && window.focusedPaneIndex == 0 }
    private var tint: Color { TabColor.color(tab.colorName) ?? Theme.accent }

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "folder.fill")
                .font(.system(size: 10))
                .foregroundStyle(tint)
            Text(tab.title)
                .font(.system(size: 11.5, weight: isActive ? .semibold : .regular))
                .foregroundStyle(isActive ? Theme.text : Theme.secondary)
                .lineLimit(1)
            if tab.pinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 8))
                    .foregroundStyle(Theme.tertiary)
            } else {
                Button { window.closeTab(tab.id) } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(Theme.tertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4.5)
        .frame(maxWidth: 185)
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(isActive ? tint.opacity(0.24) : Theme.subtleFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7)
                .strokeBorder(isActive ? tint.opacity(0.65) : Theme.hairline, lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 7))
        .onTapGesture {
            window.activeTabID = tab.id
            window.focusedPaneIndex = 0
            window.showBrowser()
        }
        .contextMenu {
            Button(tab.pinned ? "Unpin Tab" : "Pin Tab") {
                tab.pinned.toggle()
                window.persistTabs()
            }
            Button("Rename Tab…") {
                renameText = tab.title
                showRename = true
            }
            Menu("Color") {
                Button("None") { tab.colorName = nil; window.persistTabs() }
                ForEach(TabColor.names, id: \.self) { name in
                    Button(name) { tab.colorName = name; window.persistTabs() }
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

// MARK: - Path bar

struct PathBarView: View {
    @ObservedObject var browser: BrowserModel
    var compact = false
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var window: WindowState
    @State private var gitInfo: GitInfo?
    @State private var showNote = false

    private var crumbs: [URL] {
        let components = browser.directory.standardizedFileURL.pathComponents
        var chain: [URL] = []
        var current = URL(fileURLWithPath: "/")
        for (idx, comp) in components.enumerated() {
            if idx == 0 && comp == "/" {
                chain.append(current)
            } else {
                current = current.appendingPathComponent(comp, isDirectory: true)
                chain.append(current)
            }
        }
        return chain.isEmpty ? [URL(fileURLWithPath: "/")] : chain
    }

    var body: some View {
        HStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 3) {
                    ForEach(Array(crumbs.enumerated()), id: \.element.path) { index, url in
                        if index > 0 {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 8, weight: .semibold))
                                .foregroundStyle(Theme.tertiary)
                        }
                        Button(url.displayName) { browser.navigate(to: url) }
                            .buttonStyle(.plain)
                            .font(.system(size: compact ? 10.5 : 11.5, weight: index == crumbs.count - 1 ? .semibold : .regular))
                            .foregroundStyle(index == crumbs.count - 1 ? Theme.text : Theme.secondary)
                    }
                }
            }
            Spacer(minLength: 6)
            if let noteText = store.note(for: browser.directory) {
                let note = FolderNote(text: noteText)
                Button { showNote = true } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "note.text")
                            .font(.system(size: 9))
                        Text(note.chipText)
                            .font(.system(size: 10.5, weight: .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(Color(hex: 0x4A3B00))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Theme.yellow.opacity(0.92)))
                }
                .buttonStyle(.plain)
                .help("Folder note")
            }
            if !compact, let git = gitInfo {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.triangle.branch")
                        .font(.system(size: 9))
                    Text(git.branch)
                        .font(.system(size: 10.5, weight: .medium))
                    if git.changes > 0 {
                        Text("\(git.changes) changes")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Theme.orange)
                    }
                }
                .foregroundStyle(Theme.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(Theme.subtleFill))
            }
            if !compact {
                Button { showNote = true } label: {
                    Image(systemName: "note.text.badge.plus")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.tertiary)
                }
                .buttonStyle(.plain)
                .help("Add a folder note")
                Text("⌘L to type a path")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.tertiary)
            }
        }
        .padding(.horizontal, compact ? 10 : 12)
        .padding(.vertical, compact ? 4 : 5)
        .popover(isPresented: $showNote) {
            FolderNoteEditor(directory: browser.directory)
                .environmentObject(store)
        }
        .task(id: browser.directory) {
            gitInfo = await GitStatus.info(for: browser.directory)
        }
    }
}

struct FolderNoteEditor: View {
    let directory: URL
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    private var note: FolderNote { FolderNote(text: text) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Note for “\(directory.displayName)”")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.text)
            if !note.todos.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(note.todos.enumerated()), id: \.offset) { index, todo in
                        Button {
                            toggleTodo(index)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: todo.done ? "checkmark.square.fill" : "square")
                                    .foregroundStyle(todo.done ? Theme.green : Theme.secondary)
                                Text(todo.title)
                                    .strikethrough(todo.done)
                                    .foregroundStyle(todo.done ? Theme.secondary : Theme.text)
                                Spacer()
                            }
                            .font(.system(size: 12))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            TextEditor(text: $text)
                .font(.system(size: 12, design: .monospaced))
                .frame(width: 300, height: 140)
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.stroke))
            Text("Use “- [ ] task” lines for to-dos. The note follows renames and moves.")
                .font(.system(size: 10.5))
                .foregroundStyle(Theme.secondary)
            HStack {
                Button("Remove") {
                    store.setNote("", for: directory)
                    dismiss()
                }
                Spacer()
                Button("Save") {
                    store.setNote(text, for: directory)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .onAppear { text = store.note(for: directory) ?? "" }
    }

    private func toggleTodo(_ index: Int) {
        var lines = text.components(separatedBy: "\n")
        var todoIndex = 0
        for i in lines.indices {
            let t = lines[i].trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("- [ ]") || t.hasPrefix("- [x]") || t.hasPrefix("- [X]") {
                if todoIndex == index {
                    if t.hasPrefix("- [ ]") {
                        lines[i] = lines[i].replacingOccurrences(of: "- [ ]", with: "- [x]")
                    } else {
                        lines[i] = lines[i].replacingOccurrences(of: "- [x]", with: "- [ ]")
                            .replacingOccurrences(of: "- [X]", with: "- [ ]")
                    }
                    break
                }
                todoIndex += 1
            }
        }
        text = lines.joined(separator: "\n")
        store.setNote(text, for: directory)
    }
}

// MARK: - Status bar & Dual Pane bar

struct StatusBar: View {
    @ObservedObject var browser: BrowserModel
    @EnvironmentObject var store: AppStore
    @State private var freeSpace: String?

    var body: some View {
        HStack(spacing: 8) {
            Text("\(browser.items.count) \(store.t("browser.items"))")
            if !browser.selection.isEmpty {
                let selected = browser.selectedItems
                let total = selected.reduce(Int64(0)) { $0 + $1.size }
                Text("· \(selected.count) \(store.t("browser.selected"))" + (total > 0 ? " (\(ByteCountFormatter.string(fromByteCount: total, countStyle: .file)))" : ""))
            }
            if let free = freeSpace {
                Text("· \(free) \(store.t("browser.available"))")
            }
            Spacer()
            HStack(spacing: 3) {
                ForEach(["small", "medium", "large"], id: \.self) { size in
                    Button {
                        store.iconDensity = size
                    } label: {
                        Circle()
                            .fill(store.iconDensity == size ? Theme.accent : Theme.tertiary.opacity(0.5))
                            .frame(width: size == "small" ? 5 : size == "medium" ? 7 : 9,
                                   height: size == "small" ? 5 : size == "medium" ? 7 : 9)
                            .frame(width: 16, height: 16)
                    }
                    .buttonStyle(.plain)
                    .help("\(size.capitalized) icons (⌘+ / ⌘−)")
                }
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(Theme.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(Theme.sidebarBG.opacity(0.5))
        .task(id: browser.directory) {
            let dir = browser.directory
            freeSpace = await Task.detached(priority: .utility) {
                guard let rv = try? dir.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
                      let free = rv.volumeAvailableCapacityForImportantUsage else { return nil }
                return ByteCountFormatter.string(fromByteCount: free, countStyle: .file)
            }.value
        }
    }
}

struct DualPaneActionBar: View {
    @EnvironmentObject var window: WindowState

    var body: some View {
        HStack(spacing: 10) {
            Button {
                window.copyToOtherPane(move: false)
            } label: {
                HStack(spacing: 6) {
                    Text("Copy to “\(window.otherBrowser.title)”")
                        .font(.system(size: 11.5, weight: .semibold))
                    Text("F5")
                        .font(.system(size: 10, weight: .bold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.22)))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(Theme.accent))
            }
            .buttonStyle(.plain)
            .disabled(window.focusedBrowser.selection.isEmpty)

            Button {
                window.copyToOtherPane(move: true)
            } label: {
                HStack(spacing: 6) {
                    Text("Move")
                        .font(.system(size: 11.5, weight: .medium))
                    Image(systemName: "arrow.right")
                        .font(.system(size: 9, weight: .bold))
                    Text("F6")
                        .font(.system(size: 10, weight: .bold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Theme.strongFill))
                }
                .foregroundStyle(Theme.text)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(Theme.subtleFill))
            }
            .buttonStyle(.plain)
            .disabled(window.focusedBrowser.selection.isEmpty)

            Spacer()
            Text("Tab switches pane · drag to move, ⌥-drag to copy")
                .font(.system(size: 10.5))
                .foregroundStyle(Theme.tertiary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Theme.sidebarBG.opacity(0.7))
    }
}

struct TransferProgressBanner: View {
    let progress: TransferProgress

    var body: some View {
        HStack(spacing: 10) {
            ProgressView(value: Double(max(1, progress.current)), total: Double(max(1, progress.total)))
                .frame(width: 110)
            VStack(alignment: .leading, spacing: 1) {
                Text("\(progress.label) (\(progress.current)/\(progress.total))")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Theme.text)
                if !progress.fileName.isEmpty {
                    Text(progress.fileName)
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                }
            }
            Button("Cancel") {
                progress.cancelFlag.cancel()
            }
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Theme.red)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Capsule().fill(Theme.elevated))
        .overlay(Capsule().strokeBorder(Theme.stroke))
        .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
    }
}

struct FileConflictSheet: View {
    let prompt: FileConflictPrompt
    @EnvironmentObject var window: WindowState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(Theme.orange)
                    .font(.system(size: 18))
                Text(prompt.conflicts.count == 1
                     ? "“\(prompt.conflicts[0].displayName)” already exists"
                     : "\(prompt.conflicts.count) items already exist")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Theme.text)
            }
            Text("A file or folder with the same name is already in “\(prompt.destination.displayName)”. What would you like to do?")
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
                Button("Replace") {
                    resolve(.replace)
                }
                .tint(Theme.red)
            }
        }
        .padding(20)
        .frame(width: 440)
        .background(Theme.card)
    }

    private func resolve(_ resolution: ConflictResolution) {
        let p = prompt
        dismiss()
        window.transfer(p.urls, to: p.destination, copy: p.copy, resolution: resolution)
    }
}

// MARK: - Pane

struct BrowserPane: View {
    @ObservedObject var browser: BrowserModel
    let paneIndex: Int
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore
    @State private var anchor: URL?
    @State private var renamingURL: URL?
    @State private var renameText = ""

    private var isFocused: Bool {
        window.focusedPaneIndex == paneIndex
    }

    var body: some View {
        ZStack {
            Theme.windowBG
                .onTapGesture {
                    browser.selection = []
                    window.focusedPaneIndex = paneIndex
                }
            switch browser.viewMode {
            case .icons:
                CardGridView(browser: browser, select: select, renamingURL: $renamingURL, renameText: $renameText, commitRename: commitRename)
            case .list:
                FileListView(browser: browser)
            case .columns:
                ColumnBrowserView(browser: browser, paneIndex: paneIndex)
            case .gallery:
                GalleryView(browser: browser)
            }
            if browser.isLoading && browser.items.isEmpty {
                ProgressView().controlSize(.small)
            } else if browser.items.isEmpty && !browser.isLoading {
                VStack(spacing: 8) {
                    Image(systemName: "folder")
                        .font(.system(size: 34))
                        .foregroundStyle(Theme.tertiary)
                    Text(browser.filter.isEmpty ? store.t("browser.emptyFolder") : store.t("browser.noMatches"))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.secondary)
                }
            }
        }
        .overlay(alignment: .top) {
            if window.paneLayout != .single && isFocused {
                Rectangle().fill(Theme.accent).frame(height: 2)
            }
        }
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.space) {
            guard let url = browser.selection.first else { return .ignored }
            window.peek(url: url, in: browser)
            return .handled
        }
        .onKeyPress(.return) {
            guard browser.selection.count == 1, let url = browser.selection.first,
                  let item = browser.items.first(where: { $0.url == url }) else { return .ignored }
            renameText = item.name
            renamingURL = url
            return .handled
        }
        .onKeyPress(.escape) {
            if renamingURL != nil {
                renamingURL = nil
            } else {
                browser.selection = []
            }
            return .handled
        }
        .onKeyPress(keys: [.delete]) { press in
            guard press.modifiers.contains(.command) else { return .ignored }
            window.trash(urls: Array(browser.selection))
            return .handled
        }
        .onKeyPress(.tab) {
            if window.paneLayout != .single {
                window.cyclePaneFocus()
                return .handled
            }
            return .ignored
        }
        .onChange(of: browser.selection) { _, _ in
            if window.focusedPaneIndex != paneIndex {
                window.focusedPaneIndex = paneIndex
            }
        }
        .onChange(of: browser.directory) { _, new in
            window.persistLayout()
            guard paneIndex == 0 else { return }
            let target: SidebarItem = new.standardizedFileURL == store.trashURL.standardizedFileURL ? .trash : .folder(new.path)
            if window.selection != target {
                window.selection = target
            }
            window.persistTabs()
        }
        .dropDestination(for: URL.self) { urls, _ in
            let copy = NSEvent.modifierFlags.contains(.option)
            window.drop(urls, onto: browser.directory, copy: copy)
            return true
        }
    }

    private func commitRename() {
        guard let url = renamingURL else { return }
        let newName = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        renamingURL = nil
        guard !newName.isEmpty, newName != url.displayName else { return }
        let oldPath = url.path
        window.perform {
            let newURL = try FileOps.rename(url, to: newName)
            await MainActor.run {
                store.moveNote(from: oldPath, to: newURL.path)
            }
            return "Renamed to “\(newURL.displayName)”"
        }
    }

    private func select(_ item: FileItem) {
        let flags = NSEvent.modifierFlags
        if flags.contains(.command) {
            if browser.selection.contains(item.url) {
                browser.selection.remove(item.url)
            } else {
                browser.selection.insert(item.url)
            }
        } else if flags.contains(.shift),
                  let anchor,
                  let i = browser.items.firstIndex(of: item),
                  let j = browser.items.firstIndex(where: { $0.url == anchor }) {
            let range = min(i, j)...max(i, j)
            browser.selection.formUnion(browser.items[range].map(\.url))
        } else {
            browser.selection = [item.url]
        }
        anchor = item.url
        window.focusedPaneIndex = paneIndex
    }
}

// MARK: - Miller Column View

struct ColumnBrowserView: View {
    @ObservedObject var browser: BrowserModel
    let paneIndex: Int
    @EnvironmentObject var window: WindowState
    @State private var columnChain: [URL] = []
    @State private var columnItems: [URL: [FileItem]] = [:]

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: true) {
                HStack(spacing: 0) {
                    ForEach(Array(columnChain.enumerated()), id: \.element.path) { idx, dirURL in
                        let items = idx == 0 ? browser.items : (columnItems[dirURL] ?? [])
                        VStack(spacing: 0) {
                            ScrollView {
                                LazyVStack(spacing: 1) {
                                    ForEach(items) { item in
                                        let isNextDir = idx + 1 < columnChain.count && columnChain[idx + 1] == item.url
                                        let isSelected = browser.selection.contains(item.url) || isNextDir
                                        HStack(spacing: 7) {
                                            if item.isBrowsable {
                                                Image(systemName: "folder.fill")
                                                    .font(.system(size: 12.5))
                                                    .foregroundStyle(isSelected ? Color.white : Theme.accent)
                                            } else {
                                                Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
                                                    .resizable()
                                                    .frame(width: 15, height: 15)
                                            }
                                            Text(item.name)
                                                .font(.system(size: 12))
                                                .foregroundStyle(isSelected ? Color.white : Theme.text)
                                                .lineLimit(1)
                                            Spacer()
                                            if item.isBrowsable {
                                                Image(systemName: "chevron.right")
                                                    .font(.system(size: 9, weight: .semibold))
                                                    .foregroundStyle(isSelected ? Color.white.opacity(0.8) : Theme.tertiary)
                                            }
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(RoundedRectangle(cornerRadius: 6).fill(isSelected ? Theme.accent : Color.clear))
                                        .padding(.horizontal, 5)
                                        .contentShape(Rectangle())
                                        .onTapGesture(count: 2) { window.open([item.url]) }
                                        .onTapGesture {
                                            select(item, atColumn: idx)
                                            if item.isBrowsable {
                                                withAnimation(.easeOut(duration: 0.15)) {
                                                    proxy.scrollTo(item.url.path, anchor: .trailing)
                                                }
                                            }
                                        }
                                        .contextMenu { ItemContextMenu(urls: [item.url]) }
                                    }
                                }
                                .padding(.vertical, 6)
                            }
                        }
                        .frame(width: 235)
                        .id(dirURL.path)
                        Divider().overlay(Theme.stroke)
                    }
                }
                .frame(maxHeight: .infinity, alignment: .leading)
            }
        }
        .onAppear { resetChain() }
        .onChange(of: browser.directory) { _, _ in resetChain() }
    }

    private func resetChain() {
        columnChain = [browser.directory]
        columnItems = [:]
    }

    private func select(_ item: FileItem, atColumn idx: Int) {
        window.focusedPaneIndex = paneIndex
        browser.selection = [item.url]
        columnChain = Array(columnChain.prefix(idx + 1))
        if item.isBrowsable {
            let url = item.url
            columnChain.append(url)
            Task {
                let loaded = await Task.detached(priority: .userInitiated) {
                    DirectoryLoader.sort(DirectoryLoader.load(url, showHidden: false), by: .name, ascending: true)
                }.value
                columnItems[url] = loaded
            }
        }
    }
}

// MARK: - Card grid (FileOS icons view)

struct CardGridView: View {
    @ObservedObject var browser: BrowserModel
    let select: (FileItem) -> Void
    @Binding var renamingURL: URL?
    @Binding var renameText: String
    let commitRename: () -> Void
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var folderStats: FolderStats

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: store.iconGridMin), spacing: 14)]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let kind = browser.kindFilter {
                    HStack(spacing: 8) {
                        Chip(label: kind.rawValue, count: browser.files.filter { $0.group == kind }.count, active: true, color: kind.color) {}
                        Button {
                            browser.kindFilter = nil
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(Theme.tertiary)
                        }
                        .buttonStyle(.plain)
                        Spacer()
                    }
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(browser.files.filter { $0.group == kind }) { item in
                            fileCell(item)
                        }
                    }
                } else {
                    switch browser.grouping {
                    case .none:
                        if !browser.folders.isEmpty {
                            SectionHeader(title: store.t("browser.folders"), count: browser.folders.count)
                            LazyVGrid(columns: columns, spacing: 14) {
                                ForEach(browser.folders) { item in
                                    folderCell(item)
                                }
                            }
                        }
                        if !browser.files.isEmpty {
                            SectionHeader(title: store.t("browser.files"), count: browser.files.count)
                            LazyVGrid(columns: columns, spacing: 14) {
                                ForEach(browser.files) { item in
                                    fileCell(item)
                                }
                            }
                        }
                    case .kind:
                        if !browser.folders.isEmpty {
                            SectionHeader(title: store.t("browser.folders"), count: browser.folders.count)
                            LazyVGrid(columns: columns, spacing: 14) {
                                ForEach(browser.folders) { item in
                                    folderCell(item)
                                }
                            }
                        }
                        if !browser.kindGroups.isEmpty {
                            SectionHeader(title: store.t("browser.byKind"), count: browser.kindGroups.count)
                            LazyVGrid(columns: columns, spacing: 14) {
                                ForEach(browser.kindGroups, id: \.kind) { group in
                                    KindFolderCard(kind: group.kind, items: group.items) {
                                        browser.kindFilter = group.kind
                                    }
                                }
                            }
                        }
                    case .date:
                        ForEach(browser.dateGroups, id: \.label) { group in
                            SectionHeader(title: group.label, count: group.items.count)
                            LazyVGrid(columns: columns, spacing: 14) {
                                ForEach(group.items) { item in
                                    if item.isBrowsable {
                                        folderCell(item)
                                    } else {
                                        fileCell(item)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
    }

    @ViewBuilder
    private func folderCell(_ item: FileItem) -> some View {
        FolderCard(
            item: item,
            selected: browser.selection.contains(item.url),
            width: store.iconPx,
            stat: folderStats.stats[item.url],
            renaming: renamingURL == item.url,
            renameText: $renameText,
            commitRename: commitRename
        )
        .task(id: item.url) { folderStats.request(item.url) }
        .onTapGesture(count: 2) { window.open([item.url]) }
        .onTapGesture { select(item) }
        .draggable(item.url)
        .dropDestination(for: URL.self) { urls, _ in
            let copy = NSEvent.modifierFlags.contains(.option)
            window.drop(urls, onto: item.url, copy: copy)
            folderStats.invalidate(item.url)
            return true
        }
        .contextMenu { ItemContextMenu(urls: [item.url]) }
    }

    @ViewBuilder
    private func fileCell(_ item: FileItem) -> some View {
        FileCard(
            item: item,
            selected: browser.selection.contains(item.url),
            width: store.iconPx,
            renaming: renamingURL == item.url,
            renameText: $renameText,
            commitRename: commitRename
        )
        .onTapGesture(count: 2) { window.open([item.url]) }
        .onTapGesture { select(item) }
        .draggable(item.url)
        .contextMenu { ItemContextMenu(urls: [item.url]) }
    }
}

struct FolderCard: View {
    let item: FileItem
    let selected: Bool
    let width: CGFloat
    let stat: FolderStats.Stat?
    var subtitle: String?
    var renaming: Bool = false
    @Binding var renameText: String
    var commitRename: () -> Void = {}
    @FocusState private var renameFocused: Bool

    private var tint: Color { stat?.dominant.color ?? Theme.accent }
    private var symbol: String { stat?.symbol ?? "folder.fill" }

    var body: some View {
        VStack(spacing: 8) {
            GlassFolderIcon(
                color: tint,
                symbol: symbol,
                countText: stat.map { "\($0.count) items" },
                sizeText: stat.map { ByteCountFormatter.string(fromByteCount: $0.size, countStyle: .file) },
                showInfo: true,
                width: width
            )
            if renaming {
                TextField("", text: $renameText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Theme.elevated))
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Theme.accent))
                    .focused($renameFocused)
                    .onSubmit(commitRename)
                    .onExitCommand(perform: commitRename)
                    .onAppear { renameFocused = true }
                    .frame(maxWidth: width + 20)
            } else {
                Text(item.name)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                } else if let stat {
                    Text("\(stat.count) items · \(ByteCountFormatter.string(fromByteCount: stat.size, countStyle: .file))")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .padding(.horizontal, 8)
        .fileOSCard(selected: selected)
        .opacity(item.isHidden ? 0.55 : 1)
        .contentShape(Rectangle())
    }
}

struct KindFolderCard: View {
    let kind: FileKindGroup
    let items: [FileItem]
    let open: () -> Void

    private var totalSize: Int64 { items.reduce(0) { $0 + $1.size } }

    var body: some View {
        VStack(spacing: 8) {
            GlassFolderIcon(
                color: kind.color,
                symbol: kind.symbol,
                countText: "\(items.count) files",
                sizeText: ByteCountFormatter.string(fromByteCount: totalSize, countStyle: .file),
                width: 138
            )
            Text(kind.rawValue)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.text)
            Text("\(items.count) files · \(ByteCountFormatter.string(fromByteCount: totalSize, countStyle: .file))")
                .font(.system(size: 10.5))
                .foregroundStyle(Theme.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .padding(.horizontal, 8)
        .fileOSCard()
        .contentShape(Rectangle())
        .onTapGesture(count: 2, perform: open)
    }
}

struct FileCard: View {
    let item: FileItem
    let selected: Bool
    let width: CGFloat
    var renaming: Bool = false
    @Binding var renameText: String
    var commitRename: () -> Void = {}
    @State private var duration: String?
    @FocusState private var renameFocused: Bool

    private var badge: String {
        item.ext.isEmpty ? item.group.badge : item.ext.uppercased()
    }

    var body: some View {
        VStack(spacing: 8) {
            ZStack(alignment: .topLeading) {
                FileThumbnail(url: item.url, size: width, corner: 8)
                Text(badge)
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2.5)
                    .background(RoundedRectangle(cornerRadius: 5).fill(item.group.color.opacity(0.92)))
                    .padding(6)
                if let duration {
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
                if let first = item.tags.first, let color = FinderTag.color(for: first) {
                    Circle()
                        .fill(color)
                        .frame(width: 9, height: 9)
                        .overlay(Circle().stroke(Color.white.opacity(0.85), lineWidth: 1))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .padding(8)
                }
            }
            .frame(width: width, height: width)
            if renaming {
                TextField("", text: $renameText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Theme.elevated))
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Theme.accent))
                    .focused($renameFocused)
                    .onSubmit(commitRename)
                    .onExitCommand(perform: commitRename)
                    .onAppear { renameFocused = true }
                    .frame(maxWidth: width + 20)
            } else {
                Text(item.name)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                Text("\(item.kind) · \(Formatters.size(item.size))")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .padding(.horizontal, 8)
        .fileOSCard(selected: selected)
        .opacity(item.isHidden ? 0.55 : 1)
        .contentShape(Rectangle())
        .task(id: item.url) {
            if item.group == .videos {
                duration = await ThumbnailCache.shared.duration(for: item.url)
            }
        }
    }
}

// MARK: - List view

struct FileListView: View {
    @ObservedObject var browser: BrowserModel
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var folderStats: FolderStats

    var body: some View {
        Table(browser.items, selection: $browser.selection) {
            TableColumn("Name") { item in
                NameCell(item: item)
                    .onDrag { NSItemProvider(object: item.url as NSURL) }
                    .dropDestination(for: URL.self) { urls, _ in
                        guard item.isBrowsable else { return false }
                        let copy = NSEvent.modifierFlags.contains(.option)
                        window.drop(urls, onto: item.url, copy: copy)
                        return true
                    }
            }
            .width(min: 220, ideal: 320)
            TableColumn("Date Modified") { item in
                Text(item.modified.map(RelativeDate.string) ?? "—")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.secondary)
            }
            .width(min: 120, ideal: 150)
            TableColumn("Size") { item in
                if item.isBrowsable {
                    Text(folderStats.stats[item.url].map { "\($0.count) items" } ?? "—")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.secondary)
                        .task(id: item.url) { folderStats.request(item.url) }
                } else {
                    Text(Formatters.size(item.size))
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.secondary)
                }
            }
            .width(min: 70, ideal: 90)
            TableColumn("Kind") { item in
                Text(item.kind)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.secondary)
            }
            .width(min: 90, ideal: 130)
        }
        .scrollContentBackground(.hidden)
        .background(Theme.windowBG)
        .contextMenu(forSelectionType: URL.self) { urls in
            ItemContextMenu(urls: Array(urls))
        } primaryAction: { urls in
            window.open(Array(urls))
        }
    }
}

struct NameCell: View {
    let item: FileItem

    var body: some View {
        HStack(spacing: 7) {
            if item.isBrowsable {
                Image(systemName: "folder.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.accent)
            } else {
                Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
                    .resizable()
                    .frame(width: 16, height: 16)
            }
            Text(item.name)
                .font(.system(size: 12))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .opacity(item.isHidden ? 0.55 : 1)
            if let first = item.tags.first, let color = FinderTag.color(for: first) {
                Circle()
                    .fill(color)
                    .frame(width: 7, height: 7)
            }
        }
    }
}

// MARK: - Context menu

struct ItemContextMenu: View {
    let urls: [URL]
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore

    var body: some View {
        Button("Open") { window.open(urls) }
        Button("Peek") {
            if let url = urls.first { window.peek(url: url, in: window.focusedBrowser) }
        }
        Button("Quick Look") { window.quickLookURL = urls.first }
        Divider()
        Button("Copy") { window.copyToClipboard(urls: urls, cut: false) }
        Button("Cut") { window.copyToClipboard(urls: urls, cut: true) }
        Button("Paste into Folder") { window.paste() }
            .disabled(urls.first?.isBrowsableDirectory != true)
        Button("Move to Trash") { window.trash(urls: urls) }
        Menu("Tags") {
            ForEach(FinderTag.colors, id: \.name) { tag in
                Button {
                    window.perform {
                        for url in urls { try FinderTag.toggle(tag.name, on: url) }
                        return "Updated tags on \(urls.count) item\(urls.count == 1 ? "" : "s")"
                    }
                } label: {
                    Label(tag.name, systemImage: "circle.fill")
                }
            }
            Divider()
            Button("Remove All Tags") {
                window.perform {
                    for url in urls { try FinderTag.removeAll(on: url) }
                    return "Removed tags"
                }
            }
        }
        Divider()
        if urls.count == 1, let url = urls.first {
            Button("Rename…") {
                if let item = window.focusedBrowser.items.first(where: { $0.url == url }) {
                    window.sheet = .rename(item)
                }
            }
            if url.isBrowsableDirectory {
                Button("Add to Sidebar") { store.bookmarkFolder(url) }
                Button(store.isPinned(url) ? "Unpin from Home" : "Pin to Home") { store.togglePin(url) }
                Button("Tidy This Folder…") { window.tidyFolder(url) }
                if !store.workspaces.isEmpty {
                    Menu("Add to Workspace") {
                        ForEach(store.workspaces) { ws in
                            Button(ws.name) {
                                if let idx = store.workspaces.firstIndex(where: { $0.id == ws.id }),
                                   !store.workspaces[idx].paths.contains(url.path) {
                                    store.workspaces[idx].paths.append(url.path)
                                    window.statusMessage = "Added to \(ws.name)"
                                }
                            }
                        }
                    }
                }
                Button("Open in Terminal") { window.openInTerminal(directory: url) }
                Button("Open in Editor") { window.openInEditor(directory: url) }
            }
            if url.pathExtension.lowercased() == "zip" {
                Button("Extract") {
                    window.perform {
                        _ = try FileOps.extract(url)
                        return "Extracted \(url.lastPathComponent)"
                    }
                }
            }
            Button("Copy Path") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(url.path, forType: .string)
            }
        }
        Button("Compress") { window.compress(urls: urls) }
        Divider()
        Button("Show in Finder") {
            NSWorkspace.shared.activateFileViewerSelecting(urls)
        }
    }
}

// MARK: - Sheets

struct NewFolderSheet: View {
    let parent: URL
    @EnvironmentObject var window: WindowState
    @Environment(\.dismiss) private var dismiss
    @State private var name = "untitled folder"

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("New Folder in “\(parent.displayName)”").font(.headline)
            TextField("Name", text: $name)
                .textFieldStyle(.roundedBorder)
                .frame(width: 340)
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
    }

    private func create() {
        let folderName = name
        window.perform {
            let url = try FileOps.newFolder(in: parent, named: folderName)
            return "Created “\(url.displayName)”"
        }
        dismiss()
    }
}

struct RenameSheet: View {
    let item: FileItem
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var name: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Rename “\(item.name)”").font(.headline)
            TextField("New name", text: $name)
                .textFieldStyle(.roundedBorder)
                .frame(width: 340)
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
        .onAppear { name = item.name }
    }

    private func rename() {
        let newName = name
        let old = item.url
        window.perform {
            let url = try FileOps.rename(old, to: newName)
            await MainActor.run {
                store.moveNote(from: old.path, to: url.path)
            }
            return "Renamed to “\(url.displayName)”"
        }
        dismiss()
    }
}
