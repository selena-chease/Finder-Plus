import SwiftUI
import AppKit

// MARK: - Clipboard

/// Files on the system clipboard, shared with Finder, other apps and other
/// Finder Plus windows.
enum FileClipboard {
    /// Marks files that Paste should move. Other apps ignore it and copy.
    private static let cutType = NSPasteboard.PasteboardType("com.kristof.finderplus.cut")
    /// Tests use one of their own, and leave the user's alone.
    static var shared = NSPasteboard.general

    static func write(_ urls: [URL], cut: Bool, to board: NSPasteboard = shared) {
        let files = urls.filter(\.isFileURL)
        guard !files.isEmpty else { return }
        board.clearContents()
        board.writeObjects(files as [NSURL])
        if cut {
            board.addTypes([cutType], owner: nil)
            board.setString("1", forType: cutType)
        }
    }

    static func read(from board: NSPasteboard = shared) -> (urls: [URL], cut: Bool)? {
        let found = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        // Finder may hand over references by file number instead of by path.
        let urls = found.compactMap { ($0 as NSURL).filePathURL }
        guard !urls.isEmpty else { return nil }
        return (urls, board.string(forType: cutType) != nil)
    }

    /// Cut files that have been moved can't be pasted a second time.
    static func clearCut(_ moved: [URL], in board: NSPasteboard = shared) {
        guard let clip = read(from: board), clip.cut,
              Set(clip.urls.map(\.standardizedFileURL.path)) == Set(moved.map(\.standardizedFileURL.path)) else { return }
        board.clearContents()
    }
}

// MARK: - Edit menu

/// The Edit menu acts on text while the user is typing, and on files otherwise.
@MainActor
enum EditCommand {
    case undo, redo, cut, copy, paste, selectAll

    private var textAction: Selector {
        switch self {
        case .undo: return Selector(("undo:"))
        case .redo: return Selector(("redo:"))
        case .cut: return #selector(NSText.cut(_:))
        case .copy: return #selector(NSText.copy(_:))
        case .paste: return #selector(NSText.paste(_:))
        case .selectAll: return #selector(NSText.selectAll(_:))
        }
    }

    func run(_ window: WindowState?) {
        let key = NSApp.keyWindow
        if self == .copy, let window, key?.attachedSheet == nil, key?.sheetParent == nil,
           window.copiesSearchResult(with: key?.firstResponder) {
            window.searchAction = SearchAction(kind: .copy)
            return
        }
        guard !(key?.firstResponder is NSText), key?.attachedSheet == nil, key?.sheetParent == nil,
              let window, window.handlesFileCommands, window.isBrowsingFolder || self == .undo || self == .redo
                || self == .selectAll && window.showsTag
                || (self == .cut || self == .copy) && !window.selectedFiles.isEmpty else {
            NSApp.sendAction(textAction, to: nil, from: nil)
            return
        }
        switch self {
        case .undo: window.undoLast()
        case .redo: window.redoLast()
        case .cut: window.cutSelection()
        case .copy: window.copySelection()
        case .paste: window.paste()
        case .selectAll: window.shownBrowser.selectAll()
        }
    }
}

extension BrowserModel {
    /// Selects as a click on an icon does: `⌘` adds or removes it, `⇧` selects everything up to it.
    func click(_ item: FileItem, flags: NSEvent.ModifierFlags) {
        let shown = flags.contains(.shift) ? visibleItems : []
        if flags.contains(.command) {
            if selection.contains(item.url) {
                selection.remove(item.url)
            } else {
                selection.insert(item.url)
            }
        } else if flags.contains(.shift), let anchor,
                  let i = shown.firstIndex(of: item),
                  let j = shown.firstIndex(where: { $0.url == anchor }) {
            selection = extended(selection, from: j, to: i, in: shown)
            cursor = (item.url, 0)
            return
        } else {
            selection = [item.url]
        }
        anchor = item.url
        cursor = (item.url, 0)
    }

    /// The selection with the range from the anchor moved to end at `end`, so that it can
    /// also get shorter, as in Finder. What was added with `⌘` stays.
    func extended(_ selection: Set<URL>, from start: Int, to end: Int, in shown: [FileItem]) -> Set<URL> {
        var picked = selection
        if let last = shown.firstIndex(where: { $0.url == cursor?.url }) {
            let before = shown[min(start, last)...max(start, last)].map(\.url)
            if picked.isSuperset(of: before) { picked.subtract(before) }
        }
        return picked.union(shown[min(start, end)...max(start, end)].map(\.url))
    }

    /// What a command on an item applies to: the whole selection when the item
    /// is part of it, otherwise that item alone. In the order shown.
    func targets(clicked url: URL) -> [URL] {
        guard selection.count > 1, selection.contains(url) else { return [url] }
        return inOrder(selection)
    }

    /// The selection on the computer page; empty as long as a drive is part of it.
    var selectedFilesInDrives: [URL] {
        // Just after a rename the listing doesn't have the drive's new path yet.
        guard listsDrives, !selection.contains(where: { item(for: $0)?.drive != nil || $0.path == "/" || $0.deletingLastPathComponent().path == "/Volumes" }) else { return [] }
        return inOrder(selection)
    }

    func selectAll() {
        // In column view the selection can be in a deeper folder than this listing.
        if viewMode == .columns, let first = selection.first, item(for: first) == nil { return }
        selection = Set(visibleItems.map(\.url))
    }
}

// MARK: - Actions

/// Which file commands of the menu bar would do something now.
@MainActor struct FileCommandState {
    let files: [URL]
    let changeFolder: Bool
    let putBack: Bool
    let extract: Bool
    let useOtherPane: Bool
    let drive: URL?
    let rename: Bool

    /// The computer page and the pages of tags can be shown in every view as well.
    let changeView: Bool

    init(_ window: WindowState?) {
        files = window?.selectedFiles ?? []
        changeView = window.map { $0.showsPanes && $0.handlesFileCommands } ?? false
        changeFolder = window?.folderOnScreen != nil
        putBack = window?.canPutBack(files) == true
        extract = files.contains(where: ArchiveFormat.isArchive)
        useOtherPane = !files.isEmpty && window?.canUseOtherPane == true
        drive = window?.selectedDrive
        rename = window?.itemToRename != nil
    }

    var actOnFiles: Bool { !files.isEmpty }
    /// These fall back to the folder on screen, or act on the selected drive.
    var showInfo: Bool { actOnFiles || changeFolder || drive != nil }
    var open: Bool { actOnFiles || drive != nil }
}

extension WindowState {
    /// Whether file commands act on a folder the user can see.
    var handlesFileCommands: Bool { !showSearch && peekState == nil }

    /// Whether Copy is for the selected search result. The search field keeps the
    /// keyboard while ↑ and ↓ move through the results, so only text selected in it
    /// is copied as text. Any other text keeps the command to itself.
    func copiesSearchResult(with responder: NSResponder?) -> Bool {
        guard showSearch, peekState == nil else { return false }
        guard let text = responder as? NSText else { return true }
        return focusedSearchField != nil && text.selectedRange.length == 0
    }

    /// The selection of the folder or tag on screen; empty when another page is shown.
    var selectedFiles: [URL] {
        guard handlesFileCommands else { return [] }
        // The tree and the columns of the computer page reach into the drives.
        // File commands act on what is in there, never on a drive.
        if selection == .computer { return focusedBrowser.drives.selectedFilesInDrives }
        guard isBrowsingFolder || showsTag else { return [] }
        let browser = shownBrowser
        return browser.selection.first.map(browser.targets(clicked:)) ?? []
    }

    /// The folder on screen; `nil` when another page is shown.
    var folderOnScreen: URL? { isBrowsingFolder && handlesFileCommands ? focusedBrowser.directory : nil }

    /// What Add Selection to Favorites applies to: the selection, or the folder on screen.
    var favoriteTargets: [URL] {
        if !selectedDrives.isEmpty { return selectedDrives }
        return selectedFiles.isEmpty ? folderOnScreen.map { [$0] } ?? [] : selectedFiles
    }

    /// Whether anything among these can be put back from the Trash.
    /// Each folder is checked once: the menus ask on every change of the selection,
    /// and thousands of selected items are nearly always in one folder.
    func canPutBack(_ urls: [URL]) -> Bool {
        var checked: Set<String> = []
        for url in urls {
            let folder = (url.path as NSString).deletingLastPathComponent
            if checked.insert(folder).inserted, isTrash(URL(fileURLWithPath: folder, isDirectory: true)) { return true }
        }
        return false
    }

    func isTrash(_ folder: URL) -> Bool {
        let path = folder.standardizedFileURL.path
        if path == store?.trashURL.standardizedFileURL.path { return true }
        return path.hasSuffix("/com~apple~CloudDocs/.Trash") || (path.hasPrefix("/Volumes/") && path.hasSuffix("/.Trashes/\(getuid())"))
    }

    /// Runs a file operation in the background and adds it to the Undo history,
    /// including the finished part of one that failed. Items named in `select`
    /// are selected afterwards.
    func performRecorded(working: String? = nil,
                         select: @escaping ([FileJournalEntry]) -> [URL] = { _ in [] },
                         then: @escaping @MainActor ([URL]) -> Void = { _ in },
                         failed: @escaping @MainActor (Error) -> Bool = { _ in false },
                         _ operation: @escaping () throws -> ([FileJournalEntry], String)) {
        Task {
            // Said only of work that takes a while: a large archive runs for
            // minutes, and the window used to show nothing until it was done.
            let note = working.map { WorkingNote(text: $0) }
            let announce = note.map { note in
                Task {
                    try? await Task.sleep(nanoseconds: 600_000_000)
                    if !Task.isCancelled { workingNotes.append(note) }
                }
            }
            let result = await Task.detached(priority: .userInitiated) { Result { try operation() } }.value
            announce?.cancel()
            if let note { workingNotes.removeAll { $0.id == note.id } }
            switch result {
            case .success(let (journal, message)):
                moveNotes(journal)
                recordUndo(journal, message: message)
                statusMessage = message
                await reloadAllPanes()
                // Compared by path: a listing writes folders with a trailing slash.
                let paths = Set(select(journal).map(\.standardizedFileURL.path))
                let listing = shownBrowser
                // A file renamed in its folder may leave the filtered list; the filter stays for the next one.
                let renamed = journal.allSatisfy { $0.kind == .moved && $0.from.deletingLastPathComponent().path == $0.to.deletingLastPathComponent().path }
                if !renamed { await listing.endFilter(hiding: paths) }
                let made = paths.isEmpty ? [] : listing.visibleItems.map(\.url).filter { paths.contains($0.standardizedFileURL.path) }
                if !made.isEmpty { listing.selection = Set(made) }
                then(made)
            case .failure(let error):
                let finished = (error as? TransferBatchError)?.journal ?? (error as? TrashBatchError)?.journal ?? []
                moveNotes(finished)
                recordUndo(finished)
                if !failed(error) { errorMessage = error.localizedDescription }
                await reloadAllPanes()
            }
        }
    }

    func duplicate(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        performRecorded(working: L("Duplicating…"), select: { $0.map(\.to) }) {
            let journal = try FileOps.duplicate(urls)
            return (journal, L("Duplicated \(journal.count) item\(L10n.s(journal.count))"))
        }
    }

    func makeAliases(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        performRecorded(select: { $0.map(\.to) }) {
            let journal = try FileOps.makeAliases(urls)
            return (journal, L("Created \(journal.count) alias\(["en"].contains(L10n.active) && journal.count != 1 ? "es" : "")"))
        }
    }

    func rename(_ url: URL, to name: String) {
        performRecorded(select: { $0.map(\.to) }) {
            let renamed = try FileOps.rename(url, to: name)
            return (renamed == url ? [] : [FileJournalEntry(from: url, to: renamed)], L("Renamed to “\(renamed.displayName)”"))
        }
    }

    /// Icons have room for a name field under them. Other views ask in a sheet.
    func renamesInPlace(_ browser: BrowserModel) -> Bool {
        guard !showSearch, !browser.listsDrives, browser.viewMode == .icons else { return false }
        return showsPanes
    }

    func beginRename(_ item: FileItem, in browser: BrowserModel?) {
        if let browser, item.drive == nil, renamesInPlace(browser), browser.item(for: item.url) != nil { browser.renameRequest = item.url }
        else { sheet = .rename(item) }
    }

    func newFolderWithSelection(_ urls: [URL]) {
        let urls = FileOps.withoutNested(urls)
        guard !urls.isEmpty else { return }
        sheet = .newFolderWithItems(urls)
    }

    func newFolder(in parent: URL, named name: String, containing items: [URL] = []) {
        performRecorded(select: { $0.first.map { [$0.to] } ?? [] }) {
            if items.isEmpty {
                let url = try FileOps.newFolder(in: parent, named: name)
                return ([FileJournalEntry(from: url, to: url, kind: .created)], L("Created “\(url.displayName)”"))
            }
            let journal = try FileOps.newFolder(containing: items, named: name)
            return (journal, L("Moved \(journal.itemCount) item\(L10n.s(journal.itemCount)) to \(journal[0].to.displayName)"))
        }
    }

    /// Creates an empty text file and asks for its name.
    func newFile(in folder: URL) {
        performRecorded(select: { $0.map(\.to) }, then: { made in
            if let url = made.first, let item = self.shownBrowser.visibleItems.first(where: { $0.url == url }) { self.sheet = .rename(item) }
        }) {
            let entry = try FileOps.newFile(in: folder, named: L("untitled") + ".txt")
            return ([entry], L("Created “\(entry.to.displayName)”"))
        }
    }

    func extract(_ urls: [URL]) {
        let archives = urls.filter(ArchiveFormat.isArchive)
        guard !archives.isEmpty else { return }
        performRecorded(working: L("Extracting…"), select: { $0.map(\.to) }) {
            var journal: [FileJournalEntry] = []
            for url in archives {
                do {
                    let output = try FileOps.extract(url)
                    journal.append(FileJournalEntry(from: output, to: output, kind: .created))
                } catch { throw TransferBatchError(journal: journal, cause: error) }
            }
            let name = archives[0].lastPathComponent
            return (journal, archives.count == 1 ? L("Extracted \(name)") : L("Extracted \(archives.count) archive\(L10n.s(archives.count))"))
        }
    }

    func showInfo() {
        let urls = selectedFiles
        if !urls.isEmpty { showInfo(urls) }
        else if !selectedDrives.isEmpty { showInfo(selectedDrives) }
        else if isBrowsingFolder, handlesFileCommands { showInfo([focusedBrowser.directory]) }
    }

    /// Get Info, in the window chosen in Settings.
    func showInfo(_ urls: [URL]) {
        if store?.finderInfoWindow == true, urls.count <= FinderInfo.limit, FinderInfo.show(urls) { return }
        sheet = .info(urls)
    }

    /// An alias to a folder opens here rather than in Finder.
    func openFile(_ url: URL) {
        Task {
            let folder = await Task.detached(priority: .userInitiated) {
                FileOps.aliasTarget(url).flatMap { $0.isBrowsableDirectory ? $0 : nil }
            }.value
            if let folder { openFolder(folder) } else { NSWorkspace.shared.openInBackground(url) }
        }
    }

    // MARK: Trash

    func putBack(_ urls: [URL]) {
        let trashed = urls.filter { isTrash($0.deletingLastPathComponent()) }
        guard !trashed.isEmpty else { return }
        performRecorded {
            let journal = try FileOps.putBack(trashed)
            return (journal, L("Put back \(journal.count) item\(L10n.s(journal.count))"))
        }
    }

    func confirmEmptyTrash() {
        let folders = SearchModel.trashFolders(volumes: store?.volumes ?? [])
        Task {
            let items = await Task.detached(priority: .userInitiated) { FileOps.trashContents(folders) }.value
            if let items {
                if items.isEmpty { statusMessage = L("The Trash is already empty") } else { emptyTrashItems = items }
            } else {
                errorMessage = L("macOS doesn’t let Finder Plus look into the Trash. Allow it under System Settings → Privacy & Security → Full Disk Access.")
            }
        }
    }

    func emptyTrash(_ items: [URL]) {
        Task {
            statusMessage = L("Emptying the Trash…")
            let result = await Task.detached(priority: .userInitiated) { FileOps.deleteForever(items) }.value
            await forgetMissingUndoSteps()
            statusMessage = L("Deleted \(result.deleted) item\(L10n.s(result.deleted)) from the Trash")
            if !result.failed.isEmpty {
                let names = result.failed.prefix(5).joined(separator: "\n") + (result.failed.count > 5 ? "\n… +\(result.failed.count - 5)" : "")
                errorMessage = L("Some items could not be deleted. They may be locked or in use:") + "\n" + names
            }
            await reloadAllPanes()
        }
    }
}

struct EmptyTrashAlert: ViewModifier {
    @ObservedObject var window: WindowState

    func body(content: Content) -> some View {
        let count = window.emptyTrashItems?.count ?? 0
        content.alert("Permanently delete everything in the Trash?", isPresented: Binding(
            get: { window.emptyTrashItems != nil }, set: { if !$0 { window.emptyTrashItems = nil } }
        ), presenting: window.emptyTrashItems) { items in
            Button("Empty Trash", role: .destructive) { window.emptyTrash(items) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("\(count) item\(L10n.s(count)) will be deleted, including those on connected drives. This can’t be undone.")
        }
    }
}

struct DeleteWorkspaceAlert: ViewModifier {
    @ObservedObject var window: WindowState

    func body(content: Content) -> some View {
        content.alert(Text("Delete the workspace “\(window.workspaceToDelete?.name ?? "")”?"), isPresented: Binding(
            get: { window.workspaceToDelete != nil }, set: { if !$0 { window.workspaceToDelete = nil } }
        ), presenting: window.workspaceToDelete) { workspace in
            Button("Delete Workspace", role: .destructive) { window.deleteWorkspace(workspace, confirmed: true) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Its notes, webpages and description will be lost. Files and folders stay where they are. This can’t be undone.")
        }
    }
}

/// The strip above the Trash, as in Finder.
struct TrashBar: View {
    let isEmpty: Bool
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore

    var body: some View {
        HStack {
            Text(store.t("sidebar.trash"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.text)
            Spacer()
            FileOSPillButton(title: "Empty Trash…", symbol: "trash") { window.confirmEmptyTrash() }
                .disabled(isEmpty)
                .opacity(isEmpty ? 0.5 : 1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(Theme.sidebarBG)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.stroke).frame(height: 1) }
    }
}

// MARK: - Dragging several items

/// SwiftUI's `draggable` carries one item. This starts a system drag with every
/// selected file, so Finder, Mail and other apps receive all of them.
private struct FileDragSource: ViewModifier {
    let item: FileItem
    let browser: BrowserModel
    let hitArea: IconHitArea?
    let look: DragLook
    let select: () -> Void
    @State private var source = DragSourceView()
    private var url: URL { item.url }

    func body(content: Content) -> some View {
        content
            .background(DragSourceHost(view: source, item: item, browser: browser, hitArea: hitArea, look: look))
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { [source] value in
                        press()
                        // A whole drive can't be moved.
                        guard !source.dragging, browser.item(for: url)?.drive == nil, hypot(value.translation.width, value.translation.height) >= 5 else { return }
                        source.dragging = true
                        source.selectsOnRelease = false
                        source.beginDrag(of: browser.targets(clicked: url)) { [weak source] in source?.dragging = false }
                    }
                    .onEnded { _ in
                        source.dragging = false
                        if source.selectsOnRelease { select() }
                        source.selectsOnRelease = false
                    }
            )
    }

    /// Selects as soon as the button goes down; a tap gesture would first wait
    /// for a possible double click.
    private func press() {
        guard let event = NSApp.currentEvent, event.type == .leftMouseDown, event.timestamp != source.pressTime else { return }
        source.pressTime = event.timestamp
        source.dragging = false
        source.selectsOnRelease = false
        guard event.clickCount < 2, !event.modifierFlags.contains(.control) else { return }
        // A press on a selected item may start a drag of the whole selection.
        if browser.selection.contains(url), !event.modifierFlags.contains(.shift) { source.selectsOnRelease = true }
        else { select() }
    }
}

private struct FileElement: ViewModifier {
    let item: FileItem
    /// Observed for the mark of a comparison, which the icons don't redraw for.
    @ObservedObject var browser: BrowserModel
    let selected: Bool, editing: Bool
    let select: () -> Void, open: () -> Void

    private var details: String {
        ([L10n.ui(item.kind), item.isBrowsable ? "" : Formatters.size(item.size), browser.mark(for: item.url)?.label ?? ""] + item.tags)
            .filter { !$0.isEmpty }.joined(separator: ", ")
    }

    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: editing ? .contain : .ignore)
            .accessibilityLabel(item.name)
            .accessibilityValue(details)
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction(.default, select)
            .accessibilityAction(named: Text("Open"), open)
    }
}

extension View {
    /// Makes an item of a folder view selectable and draggable. `hitArea` is the
    /// part a dragged selection rectangle has to touch; without it, all of the item.
    /// `look` is where the item's icon is, so that it can be dragged as it is drawn.
    func fileDragSource(_ item: FileItem, in browser: BrowserModel, hitArea: IconHitArea? = nil, look: DragLook,
                        select: @escaping () -> Void) -> some View {
        modifier(FileDragSource(item: item, browser: browser, hitArea: hitArea, look: look, select: select))
    }

    /// One item for VoiceOver instead of a picture and loose texts. It says whether
    /// it is selected, and opens without a mouse. An edited name stays reachable.
    func fileElement(_ item: FileItem, in browser: BrowserModel, selected: Bool, editing: Bool = false,
                     select: @escaping () -> Void, open: @escaping () -> Void) -> some View {
        modifier(FileElement(item: item, browser: browser, selected: selected, editing: editing, select: select, open: open))
    }

    /// Lets a folder's cell in a table take files. Beside a folder, also on a
    /// file's row, a drop belongs to the pane.
    @ViewBuilder func folderDrop(_ item: FileItem, in browser: BrowserModel, _ window: WindowState, open: (@MainActor () -> Void)?) -> some View {
        if item.isBrowsable {
            // The whole cell, not only the icon and the name.
            frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                .takesFiles(into: item, RoundedRectangle(cornerRadius: 5), in: browser, window, open: open)
        } else { self }
    }
    func folderDrop(_ item: FileItem, in browser: BrowserModel, _ window: WindowState) -> some View {
        folderDrop(item, in: browser, window) { window.springOpen(item.url, in: browser) }
    }

    /// Selects on the first click without waiting for a possible second one.
    func onClick(select: @escaping () -> Void, open: @escaping () -> Void) -> some View {
        onTapGesture(count: 2, perform: open)
            .simultaneousGesture(TapGesture().onEnded(select))
    }
}

/// Where an item's icon is in its cell, and how large.
struct DragLook {
    let width: CGFloat
    /// From the top of the cell to the icon, which is centred. Not used in a row.
    var top: CGFloat = 0
    /// From the left edge of a row to the icon, which has the name next to it.
    var leading: CGFloat?
    var nameSize: CGFloat = 12
    var corner: CGFloat = 8
    /// The colour of a folder; without one, it depends on what the folder holds.
    var tint: Color?

    /// In the strip of the gallery, where a folder sits in the middle of a taller frame.
    static func gallery(_ item: FileItem, tint: Color? = Theme.accent) -> DragLook {
        item.isBrowsable ? DragLook(width: 58, top: 10, nameSize: 10.5, tint: tint)
            : DragLook(width: 54, top: 6, nameSize: 10.5, corner: 7)
    }

    /// The icon in a cell of this size, measured from its top left corner.
    func iconFrame(in size: CGSize, isFolder: Bool) -> CGRect {
        // A folder is 0.72 as high as it is wide.
        let height = isFolder ? width * 0.72 : width
        if let leading { return CGRect(x: leading, y: (size.height - height) / 2, width: width, height: height) }
        return CGRect(x: (size.width - width) / 2, y: top, width: width, height: height)
    }
}

/// An item while it is dragged: the icon as large as in the view, with its name.
private struct DragPicture: View {
    /// Room for the shadow of a folder and the edge of the name's background.
    static let margin: CGFloat = 8
    let item: FileItem
    let look: DragLook
    let stat: FolderStats.Stat?
    let previews: FilePreviewStyle

    var body: some View {
        Group {
            if look.leading != nil {
                HStack(spacing: 10) { icon; name.lineLimit(1).fixedSize() }
            } else {
                VStack(spacing: 8) { icon; name.lineLimit(2).frame(maxWidth: look.width + 24) }
            }
        }
        .padding(Self.margin)
    }

    @ViewBuilder private var icon: some View {
        if !item.isBrowsable {
            FileThumbnail(url: item.url, size: look.width, corner: look.corner, previews: previews, still: true)
        } else if look.width < 20 {
            FolderGlyph(url: item.url, size: look.width * 0.84).frame(width: look.width, height: look.width * 0.72)
        } else {
            let measured = look.tint == nil && look.leading == nil ? stat : nil
            FolderIcon(url: item.url, color: look.tint ?? measured?.dominant.color ?? Theme.accent,
                       symbol: measured?.symbol ?? "folder.fill",
                       countText: measured.flatMap { $0.readable ? L("\($0.count) items") : nil },
                       sizeText: measured.flatMap { $0.readable ? Formatters.short($0.size) : nil }, width: look.width)
        }
    }

    private var name: some View {
        Text(item.name)
            .font(.system(size: look.nameSize, weight: .medium))
            .multilineTextAlignment(.center)
            .selectedNameHighlight(true)
    }
}

private struct DragSourceHost: NSViewRepresentable {
    let view: DragSourceView
    let item: FileItem
    let browser: BrowserModel
    let hitArea: IconHitArea?
    let look: DragLook
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var folderStats: FolderStats

    func makeNSView(context: Context) -> DragSourceView { view }
    func updateNSView(_ view: DragSourceView, context: Context) {
        view.url = item.url
        view.browser = browser
        view.hitArea = hitArea
        let (item, look, previews, stat) = (item, look, store.filePreviewStyle, folderStats.stats[item.url])
        view.iconFrame = { look.iconFrame(in: $0, isFolder: item.isBrowsable) }
        view.isRow = look.leading != nil
        view.picture = { AnyView(DragPicture(item: item, look: look, stat: stat, previews: previews)) }
    }
}

/// Sits behind an item, with the same frame. Dragging over an area reads these frames.
final class DragSourceView: NSView, NSDraggingSource {
    static let live = NSHashTable<DragSourceView>.weakObjects()
    var url: URL?
    weak var browser: BrowserModel?
    var hitArea: IconHitArea?
    fileprivate var iconFrame: ((CGSize) -> CGRect)?
    fileprivate var isRow = false
    fileprivate var picture: (() -> AnyView)?
    var pressTime: TimeInterval = 0
    var dragging = false
    var selectsOnRelease = false

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { Self.live.remove(self) } else { Self.live.add(self) }
    }

    private var ended: (() -> Void)?
    /// The view the drag began in: opening a folder on the way takes it off the screen.
    private static var active: DragSourceView?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func beginDrag(of urls: [URL], ended: @escaping () -> Void) {
        guard let window, let event = NSApp.currentEvent,
              event.type == .leftMouseDragged || event.type == .leftMouseDown else { ended(); return }
        self.ended = ended
        Self.active = self
        let start = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        let session = beginDraggingSession(with: draggingItems(urls, from: start), event: event, source: self)
        session.draggingFormation = .none
        session.animatesToStartingPositionsOnCancelOrFail = true
    }

    /// How many items are drawn; the badge shows how many there are.
    static let mostDrawn = 40

    /// Every item lifts off from where it is in the view, as large as it is there.
    /// Those out of sight travel along without a picture.
    func draggingItems(_ urls: [URL], from start: CGPoint) -> [NSDraggingItem] {
        let dragged = Set(urls)
        var sources: [URL: DragSourceView] = [:]
        for view in Self.live.allObjects where view.browser === browser && view.window === window {
            // Under Tags an item can be listed twice; the one that was pressed counts.
            guard let url = view.url, dragged.contains(url), sources[url] !== self else { continue }
            sources[url] = view
        }
        func distance(_ view: DragSourceView) -> CGFloat {
            let frame = view.convert(view.bounds, to: self)
            return hypot(frame.midX - start.x, frame.midY - start.y)
        }
        if sources.count > Self.mostDrawn {
            let near = sources.map { ($0.key, $0.value, distance($0.value)) }.sorted { $0.2 < $1.2 }.prefix(Self.mostDrawn)
            sources = Dictionary(uniqueKeysWithValues: near.map { ($0.0, $0.1) })
        }
        return urls.map { url in
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            if let view = sources[url], let (image, frame) = view.dragPicture() {
                item.setDraggingFrame(view.convert(frame, to: self), contents: image)
            } else {
                item.setDraggingFrame(NSRect(x: start.x - 1, y: start.y - 1, width: 2, height: 2), contents: nil)
            }
            return item
        }
    }

    /// The picture of this item and its place in this view.
    private func dragPicture() -> (NSImage, NSRect)? {
        guard let window, let picture, let icon = iconFrame?(bounds.size) else { return nil }
        let dark = window.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let renderer = ImageRenderer(content: picture()
            .environment(\.colorScheme, dark ? .dark : .light)
            .environment(\.controlActiveState, .key))
        renderer.scale = window.backingScaleFactor
        var image: NSImage?
        window.effectiveAppearance.performAsCurrentDrawingAppearance { image = renderer.nsImage }
        guard let image else { return nil }
        let size = image.size
        let x = isRow ? icon.minX - DragPicture.margin : icon.midX - size.width / 2
        let y = isRow ? icon.midY - size.height / 2 : icon.minY - DragPicture.margin
        // Measured from the top so far, while this view counts from the bottom.
        return (image, NSRect(x: x, y: bounds.height - y - size.height, width: size.width, height: size.height))
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        [.copy, .move, .link, .generic]
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        ended?()
        ended = nil
        Self.active = nil
    }
}
