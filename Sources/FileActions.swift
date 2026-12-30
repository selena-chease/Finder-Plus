import SwiftUI
import AppKit

// MARK: - Clipboard

/// Files on the system clipboard, shared with Finder, other apps and other
/// Finder Plus windows.
enum FileClipboard {
    /// Marks files that Paste should move. Other apps ignore it and copy.
    private static let cutType = NSPasteboard.PasteboardType("com.kristof.finderplus.cut")

    static func write(_ urls: [URL], cut: Bool, to board: NSPasteboard = .general) {
        let files = urls.filter(\.isFileURL)
        guard !files.isEmpty else { return }
        board.clearContents()
        board.writeObjects(files as [NSURL])
        if cut {
            board.addTypes([cutType], owner: nil)
            board.setString("1", forType: cutType)
        }
    }

    static func read(from board: NSPasteboard = .general) -> (urls: [URL], cut: Bool)? {
        let found = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        // Finder may hand over references by file number instead of by path.
        let urls = found.compactMap { ($0 as NSURL).filePathURL }
        guard !urls.isEmpty else { return nil }
        return (urls, board.string(forType: cutType) != nil)
    }

    /// Cut files that have been moved can't be pasted a second time.
    static func clearCut(_ moved: [URL], in board: NSPasteboard = .general) {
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
        guard !(key?.firstResponder is NSText), key?.attachedSheet == nil, key?.sheetParent == nil,
              let window, window.handlesFileCommands, window.isBrowsingFolder || self == .undo || self == .redo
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
        case .selectAll: window.focusedBrowser.selectAll()
        }
    }
}

extension BrowserModel {
    /// What a command on an item applies to: the whole selection when the item
    /// is part of it, otherwise that item alone. In the order shown.
    func targets(clicked url: URL) -> [URL] {
        guard selection.count > 1, selection.contains(url) else { return [url] }
        return inOrder(selection)
    }

    /// The selection on the computer page; empty as long as a drive is part of it.
    var selectedFilesInDrives: [URL] {
        guard listsDrives, !selection.contains(where: { item(for: $0)?.drive != nil }) else { return [] }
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

    /// The computer page can be shown in every view as well.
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

    /// The selection of the folder on screen; empty when another page is shown.
    var selectedFiles: [URL] {
        guard handlesFileCommands else { return [] }
        // The tree and the columns of the computer page reach into the drives.
        // File commands act on what is in there, never on a drive.
        if selection == .computer { return focusedBrowser.drives.selectedFilesInDrives }
        guard isBrowsingFolder else { return [] }
        let browser = focusedBrowser
        return browser.selection.first.map(browser.targets(clicked:)) ?? []
    }

    /// The folder on screen; `nil` when another page is shown.
    var folderOnScreen: URL? { isBrowsingFolder && handlesFileCommands ? focusedBrowser.directory : nil }

    /// What Add Selection to Favorites applies to: the selection, or the folder on screen.
    var favoriteTargets: [URL] {
        if let selectedDrive { return [selectedDrive] }
        return selectedFiles.isEmpty ? folderOnScreen.map { [$0] } ?? [] : selectedFiles
    }

    /// Whether anything among these can be put back from the Trash.
    func canPutBack(_ urls: [URL]) -> Bool { urls.contains { isTrash($0.deletingLastPathComponent()) } }

    func isTrash(_ folder: URL) -> Bool {
        let path = folder.standardizedFileURL.path
        if path == store?.trashURL.standardizedFileURL.path { return true }
        return path.hasSuffix("/com~apple~CloudDocs/.Trash") || (path.hasPrefix("/Volumes/") && path.hasSuffix("/.Trashes/\(getuid())"))
    }

    /// Runs a file operation in the background and adds it to the Undo history,
    /// including the finished part of one that failed. Items named in `select`
    /// are selected afterwards.
    func performRecorded(select: @escaping ([FileJournalEntry]) -> [URL] = { _ in [] },
                         then: @escaping @MainActor ([URL]) -> Void = { _ in },
                         _ operation: @escaping () throws -> ([FileJournalEntry], String)) {
        Task {
            let result = await Task.detached(priority: .userInitiated) { Result { try operation() } }.value
            switch result {
            case .success(let (journal, message)):
                moveNotes(journal)
                recordUndo(journal, message: message)
                statusMessage = message
                await reloadAllPanes()
                // Compared by path: a listing writes folders with a trailing slash.
                let paths = Set(select(journal).map(\.standardizedFileURL.path))
                let made = paths.isEmpty ? [] : focusedBrowser.visibleItems.map(\.url).filter { paths.contains($0.standardizedFileURL.path) }
                if !made.isEmpty { focusedBrowser.selection = Set(made) }
                then(made)
            case .failure(let error):
                let finished = (error as? TransferBatchError)?.journal ?? (error as? TrashBatchError)?.journal ?? []
                moveNotes(finished)
                recordUndo(finished)
                errorMessage = error.localizedDescription
                await reloadAllPanes()
            }
        }
    }

    func duplicate(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        performRecorded(select: { $0.map(\.to) }) {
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
            if let url = made.first, let item = self.focusedBrowser.item(for: url) { self.sheet = .rename(item) }
        }) {
            let entry = try FileOps.newFile(in: folder, named: L("untitled") + ".txt")
            return ([entry], L("Created “\(entry.to.displayName)”"))
        }
    }

    func extract(_ urls: [URL]) {
        let archives = urls.filter(ArchiveFormat.isArchive)
        guard !archives.isEmpty else { return }
        performRecorded(select: { $0.map(\.to) }) {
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
        else if let selectedDrive { showInfo([selectedDrive]) }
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
    let url: URL
    let browser: BrowserModel
    let hitArea: IconHitArea?
    let select: () -> Void
    @State private var source = DragSourceView()

    func body(content: Content) -> some View {
        content
            .background(DragSourceHost(view: source, url: url, browser: browser, hitArea: hitArea))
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

extension View {
    /// Makes an item of a folder view selectable and draggable. `hitArea` is the
    /// part a dragged selection rectangle has to touch; without it, all of the item.
    func fileDragSource(_ url: URL, in browser: BrowserModel, hitArea: IconHitArea? = nil, select: @escaping () -> Void) -> some View {
        modifier(FileDragSource(url: url, browser: browser, hitArea: hitArea, select: select))
    }

    /// Lets a folder's cell in a table take files. Beside a folder, also on a
    /// file's row, a drop belongs to the pane.
    @ViewBuilder func folderDrop(_ item: FileItem, in window: WindowState) -> some View {
        if item.isBrowsable, item.drive == nil {
            // The whole cell, not only the icon and the name.
            frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                .dropDestination(for: URL.self) { urls, _ in
                    window.drop(urls, onto: item.url, copy: NSEvent.modifierFlags.contains(.option))
                    return true
                }
        } else { self }
    }

    /// Selects on the first click without waiting for a possible second one.
    func onClick(select: @escaping () -> Void, open: @escaping () -> Void) -> some View {
        onTapGesture(count: 2, perform: open)
            .simultaneousGesture(TapGesture().onEnded(select))
    }
}

private struct DragSourceHost: NSViewRepresentable {
    let view: DragSourceView
    let url: URL
    let browser: BrowserModel
    let hitArea: IconHitArea?
    func makeNSView(context: Context) -> DragSourceView { view }
    func updateNSView(_ view: DragSourceView, context: Context) {
        view.url = url
        view.browser = browser
        view.hitArea = hitArea
    }
}

/// Sits behind an item, with the same frame. Dragging over an area reads these frames.
final class DragSourceView: NSView, NSDraggingSource {
    static let live = NSHashTable<DragSourceView>.weakObjects()
    var url: URL?
    weak var browser: BrowserModel?
    var hitArea: IconHitArea?
    var pressTime: TimeInterval = 0
    var dragging = false
    var selectsOnRelease = false

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { Self.live.remove(self) } else { Self.live.add(self) }
    }

    private var ended: (() -> Void)?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func beginDrag(of urls: [URL], ended: @escaping () -> Void) {
        guard let window, let event = NSApp.currentEvent,
              event.type == .leftMouseDragged || event.type == .leftMouseDown else { ended(); return }
        self.ended = ended
        let start = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        let items = urls.enumerated().map { index, url in
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            // Only the first few are drawn; the badge shows how many there are.
            let offset = CGFloat(min(index, 4)) * 4
            let frame = NSRect(x: start.x - 24 + offset, y: start.y - 24 - offset, width: 48, height: 48)
            item.setDraggingFrame(frame, contents: index < 5 ? NSWorkspace.shared.icon(forFile: url.path) : nil)
            return item
        }
        let session = beginDraggingSession(with: items, event: event, source: self)
        session.draggingFormation = .none
        session.animatesToStartingPositionsOnCancelOrFail = true
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        [.copy, .move, .link, .generic]
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        ended?()
        ended = nil
    }
}
