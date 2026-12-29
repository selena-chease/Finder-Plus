import AppKit
import CryptoKit
import SwiftUI

/// Window actions, Space Lens, search, previews, sync state and helpers. Case IDs: Tests/Plans/1-unit-testing.md
@main struct FeatureUnitTests {
    static let fm = FileManager.default
    static let home = fm.homeDirectoryForCurrentUser

    @discardableResult
    static func folder(_ path: String, in parent: URL) throws -> URL {
        let url = parent.appendingPathComponent(path, isDirectory: true)
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    @discardableResult
    static func file(_ name: String, in parent: URL, _ text: String = "x") throws -> URL {
        let url = parent.appendingPathComponent(name)
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }
    static func exists(_ name: String, in parent: URL) -> Bool { fm.fileExists(atPath: parent.appendingPathComponent(name).path) }
    static func path(_ url: URL) -> String { url.standardizedFileURL.path }
    static func names(_ urls: some Sequence<URL>) -> [String] { urls.map(\.lastPathComponent).sorted() }

    @MainActor static func main() async throws {
        L10n.setActive(language: "en")
        let root = try Unit.scratch("features")
        let store = AppStore()
        // The store starts with the Mac's own language.
        store.language = "en"
        L10n.setActive(language: "en")
        try await fileActions(store, in: folder("actions", in: root))
        try await pages(store, in: folder("pages", in: root))
        try await hiddenSelection(store, in: folder("hidden", in: root))
        try await sheets(store, in: folder("sheets", in: root))
        try await renaming(store, in: folder("renaming", in: root))
        try await tidy(store, in: folder("tidy", in: root))
        sidebarShortcut()
        try await menuOrder(store, in: folder("order", in: root))
        try await unreadable(store, in: folder("unreadable", in: root))
        tabs(store, in: root)
        try await newPanes(store, in: root)
        try places(store, in: folder("places", in: root))
        try await spaceLens(in: folder("lens", in: root))
        try await search(in: folder("search", in: root))
        try await previews(in: folder("previews", in: root))
        try await sync(store, in: folder("sync", in: root))
        try protection(in: folder("protection", in: root))
        try tags(in: folder("tags", in: root))
        try await tagMenu(store, in: folder("tagmenu", in: root))
        try await tagPage(store, in: folder("tagpage", in: root))
        try await tools(in: folder("tools", in: root))
        try agents()
        gallerySize()
        small()
        try fm.removeItem(at: root)
        Unit.finish()
    }

    // MARK: Window actions. None of these sends anything to the Trash.

    @MainActor static func window(_ store: AppStore, at folder: URL) async -> WindowState {
        let w = WindowState(initialDirectory: folder, autoLoad: false)
        store.persistedTabs = []
        w.attach(store: store)
        w.openFolder(folder)
        _ = await Unit.settle { !w.focusedBrowser.items.isEmpty }
        return w
    }

    @MainActor static func fileActions(_ store: AppStore, in root: URL) async throws {
        let old = try file("old.txt", in: root)
        try file("taken.txt", in: root, "keep")
        let w = await window(store, at: root)
        func selected() -> [String] { names(w.focusedBrowser.selection) }

        store.pinnedFolders = [old.path]
        w.rename(old, to: "new.txt")
        let renamed = await Unit.settle { selected() == ["new.txt"] }
        let new = root.appendingPathComponent("new.txt")
        Unit.check("WA-01", renamed && w.statusMessage == "Renamed to “new.txt”" && w.canUndo && store.pinnedFolders == [new.path],
                   [w.statusMessage as Any, selected()])
        w.undoLast()
        let undone = await Unit.settle { w.canRedo }
        Unit.check("WA-01 undo", undone && exists("old.txt", in: root) && !exists("new.txt", in: root) && store.pinnedFolders == [old.path])

        w.rename(old, to: "taken.txt")
        let refused = await Unit.settle { w.errorMessage != nil }
        Unit.check("WA-02", try refused && !w.canUndo && exists("old.txt", in: root)
            && String(contentsOf: root.appendingPathComponent("taken.txt"), encoding: .utf8) == "keep", w.errorMessage as Any)
        w.errorMessage = nil

        for name in ["untitled.txt", "untitled 2.txt"] {
            w.sheet = nil
            w.newFile(in: root)
            let asked = await Unit.settle { if case .rename = w.sheet { return true } else { return false } }
            var item: String?
            if case .rename(let made) = w.sheet { item = made.url.lastPathComponent }
            Unit.check("WA-03 \(name)", asked && item == name && selected() == [name], [item as Any, selected()])
        }
        w.newFolder(in: root, named: "  Made ")
        let made = await Unit.settle { selected() == ["Made"] }
        Unit.check("WA-04", made && w.statusMessage == "Created “Made”", [w.statusMessage as Any, selected()])

        w.compress(urls: [old, root.appendingPathComponent("taken.txt")])
        let packed = await Unit.settle { w.statusMessage == "Created 1 archive" }
        Unit.check("WA-05", packed && exists("Archive.zip", in: root), w.statusMessage as Any)

        // The first archive is fine and the second broken: what was finished can be undone.
        let steps = w.undoSteps.count
        let broken = try file("broken.zip", in: root, "not a zip")
        w.extract([root.appendingPathComponent("Archive.zip"), old, broken])
        let failed = await Unit.settle { w.errorMessage != nil }
        Unit.check("WA-06", failed && exists("Archive/old.txt", in: root) && !exists("broken", in: root)
            && w.undoSteps.count == steps + 1 && names(w.undoSteps.last!.map(\.to)) == ["Archive"], w.errorMessage as Any)
        w.errorMessage = nil
        w.extract([old])
        let tried = await Unit.settle(0.5) { w.errorMessage != nil }
        Unit.check("WA-07", !tried && w.undoSteps.count == steps + 1, w.errorMessage as Any)

        // Copy to the other pane; in a single pane there is none.
        let other = try folder("other", in: root)
        w.focusedBrowser.selection = [old]
        w.copyToOtherPane(move: false)
        let single = w.transferProgress == nil && w.pendingConflict == nil
        w.setPaneLayout(.dualHorizontal)
        w.otherBrowser.navigate(to: other)
        w.focusedBrowser.selection = [old]
        w.copyToOtherPane(move: false)
        let copied = await Unit.settle { exists("old.txt", in: other) }
        Unit.check("WA-08", single && copied && exists("old.txt", in: root))
        w.setPaneLayout(.single)
    }

    @MainActor static func pages(_ store: AppStore, in root: URL) async throws {
        let plain = try file("a.txt", in: root), locked = try file("b.finderlock", in: root)
        store.persistedTabs = []
        let w = WindowState(initialDirectory: root, autoLoad: false)
        w.attach(store: store)

        w.selection = .packages
        w.openMarkdown(root.appendingPathComponent("1.md"))
        w.openMarkdown(root.appendingPathComponent("2.md"))
        w.closeMarkdown()
        Unit.check("PG-01", w.selection == .packages && store.recentPaths.first == root.appendingPathComponent("2.md").path, w.selection as Any)

        w.protect([locked])
        let none = w.sheet == nil
        w.protect([plain, locked, URL(string: "https://example.com/x")!])
        var chosen: [URL] = []
        if case .protect(let urls) = w.sheet { chosen = urls }
        Unit.check("PG-02", none && chosen == [plain], chosen)
        w.sheet = nil
        w.open([plain, locked])
        var asked: [URL] = []
        if case .unlock(let urls) = w.sheet { asked = urls }
        Unit.check("PG-03", asked == [locked], asked)

        // Commands act only on files the user can see.
        w.sheet = nil
        w.focusedBrowser.selection = [plain]
        w.selection = .home
        w.showInfo()
        let onHome = w.selectedFiles.isEmpty && w.sheet == nil
        w.selection = w.sidebarItem(for: root)
        let onFolder = w.selectedFiles == [plain]
        w.focusSearch()
        let searching = w.selectedFiles.isEmpty && w.searchScope == .currentFolder
        w.closeSearch()
        w.peekState = PeekState(urls: [plain], index: 0)
        let peeking = w.selectedFiles.isEmpty
        w.peekState = nil
        Unit.check("PG-04", onHome && onFolder && searching && peeking, [onHome, onFolder, searching, peeking])
        w.focusedBrowser.selection = []
        w.showInfo()
        var info: [URL] = []
        if case .info(let urls) = w.sheet { info = urls }
        Unit.check("PG-05", info.map(path) == [path(root)], info)
        w.sheet = nil
        // The menu offers only what would do something.
        let nothing = FileCommandState(w)
        w.focusedBrowser.selection = [plain]
        let one = FileCommandState(w)
        w.setPaneLayout(.dualVertical)
        let panes = FileCommandState(w)
        w.setPaneLayout(.single)
        w.selection = .home
        let home = FileCommandState(w)
        w.selection = w.sidebarItem(for: root)
        w.focusedBrowser.selection = []
        Unit.check("PG-10", !nothing.actOnFiles && nothing.changeFolder && nothing.showInfo && one.actOnFiles && !one.putBack && !one.extract && !one.useOtherPane
            && panes.useOtherPane && !home.actOnFiles && !home.changeFolder && !home.showInfo && !FileCommandState(nil).changeFolder
            && w.canPutBack([store.trashURL.appendingPathComponent("a")]), [nothing, one, panes, home])
        // Back leaves a page for the folder it was opened from, not for the one before.
        w.sheet = nil
        let inner = try folder("inner", in: root)
        w.openFolder(inner)
        var steps: [Bool] = []
        func at(_ url: URL) { steps.append(w.isBrowsingFolder && !w.showSearch && path(w.focusedBrowser.directory) == path(url)) }
        for page in [SidebarItem.markdown(plain), .packages, .home] {
            if case .markdown(let url) = page { w.openMarkdown(url) } else { w.selection = page }
            w.goBack(); at(inner)
        }
        w.focusSearch(); w.goBack(); at(inner)
        w.goBack(); at(root)
        w.selection = .packages; w.goForward(); at(inner)
        w.selection = .packages; w.goUp(); at(root)
        Unit.check("PG-07", steps.count == 7 && steps.allSatisfy { $0 }, steps)

        // Special-page navigation: All Tags -> Tag -> Back returns to All Tags, and Forward returns to Tag.
        let navWin = WindowState(initialDirectory: root, autoLoad: false)
        navWin.store = w.store
        let freshCantBack = !navWin.canGoBack && !navWin.canGoForward
        navWin.selection = .allTags
        navWin.selection = .tag("Work")
        navWin.goBack()
        let backToAllTags = navWin.selection == .allTags && navWin.canGoForward
        navWin.goForward()
        let forwardToTag = navWin.selection == .tag("Work") && !navWin.canGoForward
        navWin.selection = .smartClean
        navWin.selection = .spaceLens
        navWin.goBack()
        let backToClean = navWin.selection == .smartClean
        navWin.goBack()
        let backToTagFromClean = navWin.selection == .tag("Work")
        navWin.goBack()
        navWin.goBack()
        let backToHome = navWin.selection == .home && !navWin.canGoBack
        Unit.check("PG-07b special-page back/forward",
                   freshCantBack && backToAllTags && forwardToTag && backToClean && backToTagFromClean && backToHome,
                   [freshCantBack, backToAllTags, forwardToTag, backToClean, backToTagFromClean, backToHome])
        // Enclosing Folder: a folder above, then the computer page, and nothing above that or Home.
        let up = WindowState(initialDirectory: root, autoLoad: false)
        up.store = w.store
        up.goUp()
        let homeStays = !up.canGoUp && up.selection == .home && path(up.focusedBrowser.directory) == path(root)
        up.openFolder(inner)
        let folderCan = up.canGoUp
        up.goUp()
        let folderUp = up.isBrowsingFolder && path(up.focusedBrowser.directory) == path(root)
        w.store?.refreshSystemLocations()
        _ = await Unit.settle { w.store?.volumes.isEmpty == false }
        // Includes any other drive mounted while the test runs.
        let drives = Set((w.store?.volumes ?? []).map(\.path)).union(["/"]).sorted()
        var driveUps: [Bool] = []
        for drive in drives {
            up.openFolder(URL(fileURLWithPath: drive))
            let can = up.canGoUp
            up.goUp()
            let there = up.selection == .computer && !up.canGoUp
            up.goUp()
            let stays = up.selection == .computer
            up.goBack()
            driveUps.append(can && there && stays && up.isBrowsingFolder && up.focusedBrowser.directory.path == drive)
        }
        Unit.check("PG-11", homeStays && folderCan && folderUp && driveUps.allSatisfy { $0 }, [homeStays, folderCan, folderUp, drives, driveUps] as [Any])
        // The computer page: commands act on the selected drive, never on the folder behind.
        up.selection = .computer
        up.focusedBrowser.selection = [plain]
        let top = URL(fileURLWithPath: "/")
        let unselected = FileCommandState(up)
        up.showInfo(); up.quickLookSelection()
        let quiet = !unselected.open && !unselected.showInfo && !unselected.actOnFiles && !up.canQuickLook && !up.canOpenInTools && !up.canUseFolderBehind
            && up.sheet == nil && up.quickLookURL == nil && up.favoriteTargets.isEmpty
        up.driveSelection = PeekState(urls: [top], index: 0)
        let drive = FileCommandState(up)
        up.showInfo(); up.quickLookSelection()
        var driveInfo: [URL] = []
        if case .info(let urls) = up.sheet { driveInfo = urls }
        let onDrive = drive.open && drive.showInfo && !drive.actOnFiles && !drive.changeFolder && up.canOpenInTools
            && up.currentToolFolder == top && up.favoriteTargets == [top] && driveInfo == [top] && up.quickLookURL == top
        up.quickLookSelection()
        let closes = up.quickLookURL == nil
        up.quickPreview(url: top, among: [top])
        let previews = (up.peekState?.url ?? up.quickLookURL) == top && FileShareTargets.toolbar(in: up).isEmpty
        up.peekState = nil; up.quickLookURL = nil; up.sheet = nil
        up.focusSearch()
        let searched = up.selectedDrive == nil && !up.canQuickLook && !up.canOpenInTools
        up.closeSearch()
        up.selection = .home
        let left = up.selectedDrive == nil && !up.canQuickLook
        Unit.check("PG-12", quiet && onDrive && closes && previews && searched && left, [quiet, onDrive, closes, previews, searched, left])
        // The computer page is where a tab is, as a folder is.
        let t = WindowState(initialDirectory: root, autoLoad: false)
        t.store = w.store
        t.openFolder(inner)
        let first = t.tabs[0]
        t.selection = .computer
        let marked = t.tabs.count == 1 && first.showsComputer && first.title != inner.lastPathComponent
            && first.persisted.showsComputer == true && TabModel(persisted: first.persisted).showsComputer
        t.openInNewTab(root)
        let second = t.tabs[1]
        let folderTab = t.isBrowsingFolder && !second.showsComputer && first.showsComputer && second.persisted.showsComputer == nil
        t.activateTab(first.id)
        let returns = t.selection == .computer && first.showsComputer && !second.showsComputer
        t.cycleTab(by: 1)
        let cycles = t.isBrowsingFolder && t.activeTabID == second.id && first.showsComputer
        t.cycleTab(by: 1)
        t.newTab()
        let copies = t.tabs.count == 3 && t.selection == .computer && t.activeTab?.showsComputer == true && t.activeTabID != first.id
        t.closeTab(t.activeTabID!)
        t.activateTab(first.id)
        t.selection = .packages
        let above = !t.canGoUp && first.showsComputer
        t.goBack()
        let backOnPage = t.selection == .computer
        t.openFolder(root)
        let opened = t.activeTabID == first.id && t.isBrowsingFolder && !first.showsComputer
            && path(t.focusedBrowser.directory) == path(root) && first.title == root.lastPathComponent
        t.goBack()
        let backUp = t.selection == .computer && first.showsComputer
        t.selection = .tag("Work")
        t.selection = .computer
        let leavesTag = t.activeTab?.isTagTab == false && t.activeTab?.showsComputer == true && t.tabs.contains { $0.tagName == "Work" && !$0.showsComputer }
        Unit.check("PG-13", marked && folderTab && returns && cycles && copies && above && backOnPage && opened && backUp && leavesTag,
                   [marked, folderTab, returns, cycles, copies, above, backOnPage, opened, backUp, leavesTag])
        let bare = Workspace(name: "A", paths: [plain.path]), written = Workspace(name: "B", resources: [WorkspaceResource(kind: .note, title: "t", value: "v")])
        w.store?.workspaces = [bare, written]
        w.selection = .workspace(written.id)
        w.deleteWorkspace(bare); w.deleteWorkspace(written)
        let held = w.workspaceToDelete?.id == written.id && w.store?.workspaces.map(\.name) == ["B"] && w.selection == .workspace(written.id)
        w.deleteWorkspace(written, confirmed: true)
        Unit.check("PG-08", held && w.store?.workspaces.isEmpty == true && w.selection == .home && fm.fileExists(atPath: plain.path), held)
        Unit.check("PG-06", PeekState(urls: [plain], index: 1).url == nil && PeekState(urls: [], index: 0).url == nil && PeekState(urls: [plain], index: 0).url == plain)
    }

    /// The File menu works on every page, so its commands must not reach a selection nobody can see.
    @MainActor static func hiddenSelection(_ store: AppStore, in root: URL) async throws {
        let plain = try file("plain.txt", in: root), other = try folder("other", in: root), w = await window(store, at: root)
        // A file that isn't there: a command that reaches it fails, and nothing real can land in the Trash.
        let gone = root.appendingPathComponent("gone.txt")
        w.setPaneLayout(.dualHorizontal)
        w.otherBrowser.navigate(to: other)
        func runAll() async -> Bool {
            w.focusedBrowser.selection = [gone]
            w.compressSelection(); w.copyToOtherPane(move: true); w.quickLookSelection(); w.trashSelection()
            let acted = await Unit.settle(0.4) { !w.undoSteps.isEmpty || w.errorMessage != nil || w.quickLookURL != nil }
            return acted || w.focusedBrowser.selection != [gone] || !w.favoriteTargets.isEmpty || w.folderOnScreen != nil
        }
        w.selection = .home
        let onHome = await runAll()
        w.selection = .packages
        let onPage = await runAll()
        w.selection = w.sidebarItem(for: root)
        w.focusSearch()
        let searching = await runAll()
        w.closeSearch()
        w.peekState = PeekState(urls: [other], index: 0)
        let peeking = await runAll()
        w.peekState = nil
        w.focusedBrowser.selection = [plain]
        let kept = w.favoriteTargets == [plain]
        w.compressSelection()
        let visible = await Unit.settle { w.undoSteps.count == 1 }
        w.focusedBrowser.selection = []
        let folderOnly = w.favoriteTargets.map(path) == [path(root)]
        Unit.check("PG-09", ![onHome, onPage, searching, peeking].contains(true) && kept && visible && folderOnly,
                   [onHome, onPage, searching, peeking, kept, visible, folderOnly])
    }

    /// Builds the sheet the app shows and presses its default button.
    @MainActor static func confirm(_ sheet: BrowserSheet, in window: WindowState, _ store: AppStore) async {
        _ = NSApplication.shared
        let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.contentView = NSHostingView(rootView: BrowserSheetView(sheet: sheet, window: window).environmentObject(store))
        panel.contentView?.layoutSubtreeIfNeeded()
        try? await Task.sleep(nanoseconds: 100_000_000)
        let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber,
                                   context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!
        _ = panel.performKeyEquivalent(with: key)
        panel.contentView = nil
    }

    /// These crashed the app when the sheet wasn't given its window.
    @MainActor static func sheets(_ store: AppStore, in root: URL) async throws {
        let one = try file("one.txt", in: root), two = try file("two.txt", in: root)
        let w = await window(store, at: root)
        await confirm(.newFolder(root), in: w, store)
        let made = await Unit.settle { exists("untitled folder", in: root) }
        Unit.check("SH-01", made)
        try? fm.removeItem(at: root.appendingPathComponent("untitled folder"))
        await confirm(.newFolderWithItems([one, two]), in: w, store)
        let gathered = await Unit.settle { exists("untitled folder/one.txt", in: root) && exists("untitled folder/two.txt", in: root) }
        Unit.check("SH-02", gathered)
        let three = try file("three.txt", in: root)
        w.focusedBrowser.selection = []
        await w.focusedBrowser.reload()
        guard let item = w.focusedBrowser.items.first(where: { $0.name == three.lastPathComponent }) else { return Unit.check("SH-03", false, "not listed") }
        await confirm(.rename(item), in: w, store)
        Unit.check("SH-03", exists("three.txt", in: root))
    }

    /// Names typed under an icon, with real key presses in a window that is never shown.
    @MainActor static func renaming(_ store: AppStore, in root: URL) async throws {
        func stem(_ name: String, folder: Bool = false) -> String {
            (name as NSString).substring(with: RenameTextField.stem(of: name, isFolder: folder))
        }
        let stems = [stem("a.txt"), stem("Trip v1.2", folder: true), stem("README"), stem(".zshrc"), stem("é.tar.gz")]
        Unit.check("RN-01", stems == ["a", "Trip v1.2", "README", ".zshrc", "é.tar"], stems)

        try file("one.txt", in: root)
        let w = await window(store, at: root)
        w.focusedBrowser.viewMode = .icons
        let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.contentView = NSHostingView(rootView: BrowserPane(browser: w.focusedBrowser, paneIndex: 0)
            .environmentObject(w).environmentObject(store).environmentObject(FolderStats()))
        panel.contentView?.layoutSubtreeIfNeeded()
        func press(_ text: String, _ code: UInt16, _ modifiers: NSEvent.ModifierFlags = []) {
            panel.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: panel.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: text,
                                             isARepeat: false, keyCode: code)!)
        }
        func startRenaming() async -> NSTextView? {
            w.focusedBrowser.selection = Set(w.focusedBrowser.items.map(\.url))
            try? await Task.sleep(nanoseconds: 200_000_000)
            press("\r", 36)
            _ = await Unit.settle { panel.firstResponder is NSTextView }
            try? await Task.sleep(nanoseconds: 100_000_000)
            return panel.firstResponder as? NSTextView
        }
        let editor = await startRenaming()
        Unit.check("RN-02", editor?.string == "one.txt" && editor?.selectedRange() == NSRange(location: 0, length: 3), editor?.string as Any)
        editor?.insertText("two", replacementRange: NSRange(location: NSNotFound, length: 0))
        press("\r", 36)
        let renamed = await Unit.settle { exists("two.txt", in: root) && w.focusedBrowser.items.first?.name == "two.txt" }
        Unit.check("RN-03", renamed && !exists("one.txt", in: root), w.focusedBrowser.items.map(\.name))

        let second = await startRenaming()
        second?.insertText("three", replacementRange: NSRange(location: NSNotFound, length: 0))
        press("\u{1b}", 53)
        let ended = await Unit.settle { !(panel.firstResponder is NSTextView) }
        Unit.check("RN-04", second != nil && ended && exists("two.txt", in: root) && !exists("three.txt", in: root))
        panel.contentView = nil
    }

    @MainActor static func tidy(_ store: AppStore, in root: URL) async throws {
        try file("early.txt", in: root)
        let w = await window(store, at: root)
        w.rename(root.appendingPathComponent("early.txt"), to: "notes.txt")
        _ = await Unit.settle { w.undoSteps.count == 1 }
        try file("photo.jpg", in: root)
        let plans = DownloadClassifier.plan(for: root)
        w.performRecorded { (try DownloadClassifier.apply(plans), "Sorted") }
        _ = await Unit.settle { w.undoSteps.count == 2 }
        let sorted = exists("Documents/notes.txt", in: root) && exists("Images/photo.jpg", in: root)
        let marked = w.undoSteps.map { DownloadClassifier.isSort($0, of: root) }
        Unit.check("TD-01", sorted && marked == [false, true], [sorted] + marked)
        w.undoLast()
        _ = await Unit.settle { w.undoSteps.count == 1 && exists("photo.jpg", in: root) && exists("notes.txt", in: root) }
        Unit.check("TD-02", exists("photo.jpg", in: root) && exists("notes.txt", in: root) && !exists("early.txt", in: root))

        // A name taken since the plan was made stops the rest, and the finished part can be undone.
        try file("photo.jpg", in: folder("Images", in: root), "new")
        let error = Unit.error { _ = try DownloadClassifier.apply(plans.sorted { $0.category < $1.category }) } as? TransferBatchError
        let kept = try String(contentsOf: root.appendingPathComponent("Images/photo.jpg"), encoding: .utf8)
        Unit.check("TD-03", error?.journal.map(\.from.lastPathComponent) == ["notes.txt"] && kept == "new" && exists("photo.jpg", in: root), error as Any)
    }

    @MainActor static func unreadable(_ store: AppStore, in root: URL) async throws {
        try file("one.txt", in: root)
        let locked = try folder("locked", in: root), empty = try folder("empty", in: root)
        try file("hidden.txt", in: locked)
        try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: locked.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path) }
        let gone = root.appendingPathComponent("gone")
        let found = [locked, gone, empty, root].map(DirectoryLoader.obstacle)
        Unit.check("OB-01", found == [.noAccess, .missing, nil, nil], found)

        let browser = await window(store, at: root).focusedBrowser
        browser.navigate(to: locked)
        let closed = await Unit.settle { browser.obstacle == .noAccess && browser.items.isEmpty }
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path)
        await browser.reload()
        Unit.check("OB-02", closed && browser.obstacle == nil && browser.items.count == 1, [closed, browser.items.count] as [Any])
        let texts = AppLanguage.allCases.flatMap { language in ["browser.noAccess", "browser.missing"].map { L10n.t($0, language: language.rawValue) } }
        Unit.check("OB-03", !texts.contains { $0.isEmpty || $0.hasPrefix("browser.") } && Set(texts).count >= 20, Set(texts).count)
    }

    @MainActor static func menuOrder(_ store: AppStore, in root: URL) async throws {
        let names = (1...12).map { "item \($0)" }
        for name in names { try folder(name, in: root) }
        let browser = await window(store, at: root).focusedBrowser
        browser.sortKey = .name
        browser.sortAscending = false
        _ = await Unit.settle { browser.items.first?.name == "item 12" }
        let all = Set(browser.items.map(\.url))
        let list = browser.inOrder(all).map(\.lastPathComponent)
        // Items the listing doesn't hold, such as those of a deeper column, go by name.
        let other = browser.inOrder(Set(names.map { root.appendingPathComponent("gone/" + $0) })).map(\.lastPathComponent)
        Unit.check("MO-01", list == names.reversed() && other == names, [list, other])
    }

    @MainActor static func sidebarShortcut() {
        func panel() -> NSWindow {
            let panel = NSWindow(contentRect: .init(x: 0, y: 0, width: 100, height: 100), styleMask: [.titled], backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            return panel
        }
        let main = panel(), other = panel(), view = SidebarShortcut.KeyView()
        var toggled = 0
        view.toggle = { toggled += 1 }
        main.contentView?.addSubview(view)
        func press(_ key: String, _ modifiers: NSEvent.ModifierFlags, in window: NSWindow, again: Bool = false) -> Bool {
            view.handles(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: window.windowNumber,
                                          context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: again, keyCode: 1)!)
        }
        let used = [press("s", [.command, .option], in: main), press("s", [.command, .option], in: main, again: true),
                    press("s", .command, in: main), press("s", [.command, .option, .shift], in: main),
                    press("k", [.command, .option], in: main), press("s", [.command, .option], in: other)]
        Unit.check("SB-01", used == [true, true, false, false, false, false] && toggled == 1, [used, toggled] as [Any])
        view.removeFromSuperview()
    }

    @MainActor static func tabs(_ store: AppStore, in root: URL) {
        let odd = TabModel(persisted: PersistedTab(path: "/tmp", paneLayout: "seven", focusedPaneIndex: 9))
        let high = TabModel(persisted: PersistedTab(path: "/tmp", paneLayout: "three", panePaths: ["/usr"], focusedPaneIndex: 9))
        let low = TabModel(persisted: PersistedTab(path: "/tmp", paneLayout: "four", focusedPaneIndex: -4))
        Unit.check("TB-01", odd.paneLayout == .single && odd.focusedPaneIndex == 0 && high.focusedPaneIndex == 2 && low.focusedPaneIndex == 0,
                   [odd.focusedPaneIndex, high.focusedPaneIndex, low.focusedPaneIndex])
        Unit.check("TB-02", high.extraPanes.map(\.directory.path) == ["/usr", "/tmp", "/tmp"], high.extraPanes.map(\.directory.path))

        // A damaged entry is left out, and a wrong active index doesn't matter.
        store.restoreTabs = true
        store.persistedTabs = [PersistedTab(path: "relative"), PersistedTab(path: "/usr"), PersistedTab(path: "/tmp", title: "T")]
        store.activeTabIndex = 40
        let w = WindowState(initialDirectory: root, autoLoad: false)
        w.attach(store: store)
        Unit.check("TB-03", w.tabs.map(\.browser.directory.path) == ["/usr", "/tmp"] && w.activeTab?.title == "T", w.tabs.map(\.browser.directory.path))

        w.setPaneLayout(.three)
        var focus: [Int] = []
        for _ in 0..<4 { w.cyclePaneFocus(); focus.append(w.focusedPaneIndex) }
        w.focusedPaneIndex = 99
        focus.append(w.focusedPaneIndex)
        w.setPaneLayout(.dualVertical)
        focus.append(w.focusedPaneIndex)
        w.setPaneLayout(.single)
        w.cyclePaneFocus()
        focus.append(w.focusedPaneIndex)
        Unit.check("TB-04", focus == [1, 2, 0, 1, 2, 0, 0], focus)
        store.persistedTabs = []
    }

    @MainActor static func newPanes(_ store: AppStore, in root: URL) async throws {
        let first = try folder("first", in: root), now = try folder("now", in: root), later = try folder("later", in: root)
        store.refreshSystemLocations()
        _ = await Unit.settle { !store.volumes.isEmpty }
        func split(_ location: NewPaneLocation) -> WindowState {
            store.newPaneLocation = location
            let w = WindowState(initialDirectory: first, autoLoad: false)
            w.store = store
            for pane in [w.tabs[0].browser] + w.tabs[0].extraPanes { pane.store = store }
            w.openFolder(now)
            w.focusedBrowser.viewMode = .list
            store.recentPaths = []
            w.setPaneLayout(.dualHorizontal)
            return w
        }
        func shown(_ w: WindowState) -> [String] {
            (0..<w.paneLayout.paneCount).map { w.browser(at: $0).showsComputer ? "computer" : path(w.browser(at: $0).directory) }
        }
        let copy = split(.duplicate)
        let copied = shown(copy) == [path(now), path(now)] && copy.browser(at: 1).viewMode == .list && !copy.browser(at: 1).canGoBack
            && copy.focusedPaneIndex == 0 && store.recentPaths.isEmpty
        copy.focusedPaneIndex = 1
        copy.openFolder(later)
        copy.setPaneLayout(.three)
        let third = shown(copy) == [path(now), path(later), path(later)]
        copy.setPaneLayout(.dualVertical)
        let kept = shown(copy) == [path(now), path(later)]
        let drives = split(.drives), page = shown(drives) == [path(now), "computer"] && drives.isBrowsingFolder
        let top = split(.driveRoot), rooted = shown(top) == [path(now), path(store.driveRoot(of: now))] && store.isDriveRoot(top.browser(at: 1).directory)
        let own = split(.tab)
        let original = shown(own) == [path(now), path(first)]
        own.focusedPaneIndex = 1
        own.openFolder(later)
        own.setPaneLayout(.single)
        own.setPaneLayout(.dualHorizontal)
        let last = shown(own) == [path(now), path(later)]
        var state = PersistedState()
        state.newPaneLocation = "elsewhere"
        let unknown = state.newPaneLocation.flatMap(NewPaneLocation.init) == nil
        Unit.check("TB-05", copied && third && kept && page && rooted && original && last && unknown,
                   [copied, third, kept, page, rooted, original, last, unknown])

        // The computer page in one of two panes.
        let w = split(.drives)
        w.focusedBrowser.selection = [later]
        let blocked = !w.canUseOtherPane && !FileCommandState(w).useOtherPane
        w.focusedPaneIndex = 1
        let focused = w.selection == .computer && w.showsPanes && w.folderOnScreen == nil && w.selectedFiles.isEmpty && !w.canGoUp && !w.canUseFolderBehind
        let onlyThere = shown(w) == [path(now), "computer"] && w.activeTab?.title == now.lastPathComponent
        let saved = w.activeTab?.persisted
        let restored = saved.map(TabModel.init(persisted:))
        let restores = restored?.showsComputer == true && restored?.browser.showsComputer == false && restored?.extraPanes[0].showsComputer == true
        w.saveCurrentLayout(named: "drives")
        w.swapPanes()
        let swapped = shown(w) == ["computer", path(now)] && w.isBrowsingFolder
        w.swapPanes()
        let back = shown(w) == [path(now), "computer"] && w.selection == .computer
        w.openFolder(later)
        let opened = shown(w) == [path(now), path(later)] && w.isBrowsingFolder && w.focusedPaneIndex == 1
        w.goBack()
        let returned = shown(w) == [path(now), "computer"] && w.selection == .computer
        w.openFolder(URL(fileURLWithPath: "/"))
        w.goUp()
        let above = shown(w) == [path(now), "computer"] && w.selection == .computer
        w.focusedPaneIndex = 0
        let left = w.isBrowsingFolder && shown(w) == [path(now), "computer"]
        w.focusedPaneIndex = 1
        w.setPaneLayout(.single)
        let one = w.isBrowsingFolder && shown(w) == [path(now)]
        if let layout = store.savedLayouts.last { w.applySavedLayout(layout) }
        let applied = await Unit.settle { shown(w) == [path(now), "computer"] }
        Unit.check("TB-06", blocked && focused && onlyThere && restores && swapped && back && opened && returned && above && left && one && applied,
                   [blocked, focused, onlyThere, restores, swapped, back, opened, returned, above, left, one, applied])

        // New Tab has a choice of its own.
        store.newPaneLocation = .drives
        let n = split(.drives)
        n.focusedPaneIndex = 0
        n.newTab()
        let same = shown(n) == [path(now)] && n.isBrowsingFolder && n.focusedBrowser.viewMode == .list && n.tabs.count == 2
        store.newTabLocation = .drives
        n.newTab()
        let atDrives = shown(n) == ["computer"] && n.selection == .computer && n.tabs.count == 3
        n.openInNewTab(later)
        let named = shown(n) == [path(later)] && n.isBrowsingFolder
        for tab in n.tabs { n.closeTab(tab.id) }
        n.setPaneLayout(.single)
        let fallback = n.tabs.count == 1 && n.activeTab?.showsComputer == false
        Unit.check("TB-07", same && atDrives && named && fallback, [same, atDrives, named, fallback])
        store.newTabLocation = .duplicate
        store.newPaneLocation = .tab
        store.savedLayouts = []
        store.recentPaths = []
        store.persistedTabs = []
    }

    // MARK: Favorites, locations and tags in the store

    @MainActor static func places(_ store: AppStore, in root: URL) throws {
        store.folderBookmarks = []
        let twisted = URL(fileURLWithPath: root.path + "/x/../")
        store.toggleBookmark(root)
        let known = store.isBookmarked(twisted)
        store.bookmarkFolder(twisted)
        store.bookmarkFolder(URL(string: "https://example.com")!)
        let count = store.folderBookmarks.count
        store.toggleBookmark(twisted)
        Unit.check("PL-01", known && count == 1 && store.folderBookmarks.isEmpty, count)

        store.customLocationPaths = []
        for url in [root, twisted, try file("f", in: root), root.appendingPathComponent("missing"), URL(string: "https://example.com")!] { store.addLocation(url) }
        Unit.check("PL-02", store.customLocationPaths == [path(root)], store.customLocationPaths)

        let w = WindowState(initialDirectory: root, autoLoad: false)
        w.store = store
        let items = [root, store.trashURL, URL(fileURLWithPath: "/usr")].map(w.sidebarItem)
        Unit.check("PL-03", items == [.location(path(root)), .trash, .folder("/usr")], items)

        let before = store.downloadsFolder
        store.downloadsFolder = nil
        let standard = store.downloadsURL
        store.downloadsFolder = "/elsewhere"
        Unit.check("PL-04", standard.path == home.path + "/Downloads" && store.downloadsURL.path == "/elsewhere", standard)
        store.downloadsFolder = before

        // Renaming a tag to one that exists joins the two; the existing one keeps its colour.
        store.tagColors = ["Old": 1, "New": 2]
        store.sidebarGroupOrders["tags"] = ["Old", "A", "New"]
        store.hiddenSidebarItems = ["tags/Old"]
        store.deletedTags = ["New"]
        store.tagRenamed("Old", to: "New")
        Unit.check("PL-05", store.tagColors == ["New": 2] && store.sidebarGroupOrders["tags"] == ["A", "New"]
            && store.hiddenSidebarItems == ["tags/New"] && store.deletedTags == ["Old"], [store.tagColors, store.hiddenSidebarItems, store.deletedTags] as [Any])
        store.tagRenamed("New", to: nil)
        Unit.check("PL-06", store.tagColors.isEmpty && store.sidebarGroupOrders["tags"] == ["A"] && store.hiddenSidebarItems.isEmpty
            && Set(store.deletedTags) == ["Old", "New"], store.deletedTags)
    }

    // MARK: Space Lens

    @MainActor static func spaceLens(in root: URL) async throws {
        let a = try folder("a", in: root), b = try folder("b", in: root)
        try Data(count: 300_000).write(to: a.appendingPathComponent("big"))
        try Data(count: 40_000).write(to: root.appendingPathComponent("small.bin"))
        try file("inside", in: folder("P.photoslibrary", in: root), "private")
        try fm.createSymbolicLink(at: root.appendingPathComponent("link"), withDestinationURL: a)

        let library = SpaceScanner.entry(for: root.appendingPathComponent("P.photoslibrary"), atRoot: false)
        let link = SpaceScanner.entry(for: root.appendingPathComponent("link"), atRoot: false)
        Unit.check("SM-01", library.skipped && library.size == 0 && !link.skipped && link.size == 0 && !link.isDirectory)

        let model = SpaceLensModel(start: root)
        func ready() async -> Bool { await Unit.settle { !model.isScanning } }
        let scanned = await ready()
        Unit.check("SM-02 largest first", scanned && model.entries.count == 5 && model.entries.prefix(2).map(\.url.lastPathComponent) == ["a", "small.bin"]
            && model.totalSize >= 340_000, model.entries.map(\.url.lastPathComponent))

        model.selectAll()
        let all = model.selection.count
        model.selectFolders()
        let folders = names(model.selectedEntries.map(\.url))
        model.selectFiles()
        let files = names(model.selectedEntries.map(\.url))
        model.selectNone()
        model.toggle(model.entries[0])
        let one = model.selectedSize == model.entries[0].size
        model.toggle(model.entries[0])
        Unit.check("SM-03", all == 4 && folders == ["a", "b"] && files == ["link", "small.bin"] && one && model.selection.isEmpty, [all, folders, files] as [Any])

        model.open(root)
        let ignored = !model.canGoBack
        model.open(a); _ = await ready()
        model.goBack(); _ = await ready()
        let back = path(model.current) == path(root) && model.canGoForward
        model.goForward(); _ = await ready()
        let forward = path(model.current) == path(a)
        model.goUp(); _ = await ready()
        let up = path(model.current) == path(root)
        model.goBack(); _ = await ready()
        model.open(b); _ = await ready()
        Unit.check("SM-04", ignored && back && forward && up && !model.canGoForward && path(model.current) == path(b), [ignored, back, forward, up])
        model.open(URL(fileURLWithPath: "/")); model.goUp()
        Unit.check("SM-05", !model.canGoUp && model.current.path == "/")

        model.open(root); _ = await ready()
        model.selectAll()
        model.removeEntries([a, root.appendingPathComponent("small.bin")])
        Unit.check("SM-06", names(model.entries.map(\.url)) == ["P.photoslibrary", "b", "link"], names(model.entries.map(\.url)))
        // The test folder is below /private, where the two spellings of a path differ.
        Unit.check("SM-08", model.selection == Set(model.entries.filter { !$0.skipped }.map(\.id)), model.selection.sorted())
        try file("late", in: root)
        model.rescan()
        let again = await ready()
        Unit.check("SM-07", again && model.entries.count == 6, model.entries.count)
    }

    // MARK: Search inside a folder

    @MainActor static func search(in root: URL) async throws {
        let deep = try folder("deep", in: root)
        try file("needle z.txt", in: root)
        try file("a needle.txt", in: deep)
        try file("body.txt", in: root, "first line\n  the NEEDLE is here  \nlast")
        try file("body.bin", in: root, "needle")
        try file(".needle", in: root)
        _ = try folder("needles", in: root)
        try file("needle inside", in: folder("Tool.app/Contents", in: root))
        func found(_ contents: Bool) -> [String] { SearchModel.scan(root, for: "Needle", contents: contents).compactMap { $0.url?.lastPathComponent } }
        Unit.check("SE-01", found(false) == ["needles", "needle z.txt", "a needle.txt"], found(false))
        Unit.check("SE-02", found(true) == ["needles", "body.txt", "needle z.txt", "a needle.txt"], found(true))

        let model = SearchModel()
        model.search(" needle ", includeContents: true, workspaces: [], bookmarks: [], scope: .currentFolder, currentFolder: root)
        let done = await Unit.settle { !model.isSearching }
        Unit.check("SE-03", done && model.results.count == 4 && model.counts == [.folder: 1, .document: 3], model.counts)
        let body = model.results.first { $0.url?.lastPathComponent == "body.txt" }
        let line = body == nil ? nil : await model.snippet(for: body!)
        Unit.check("SE-04", line == "the NEEDLE is here", line as Any)
        model.search("needle", includeContents: false, workspaces: [], bookmarks: [], scope: .currentFolder, currentFolder: root)
        _ = await Unit.settle { !model.isSearching }
        let noLine = body == nil ? nil : await model.snippet(for: body!)
        model.search("  ", includeContents: false, workspaces: [], bookmarks: [], scope: .currentFolder, currentFolder: root)
        Unit.check("SE-05", noLine == nil && model.results.isEmpty && model.counts.isEmpty && !model.isSearching)
        let many = try folder("many", in: root)
        for i in 1...SearchModel.maxMatches { try file("pin \(i)", in: many) }
        func isCut(_ term: String) async -> Bool {
            model.search(term, includeContents: false, workspaces: [], bookmarks: [], scope: .currentFolder, currentFolder: many)
            _ = await Unit.settle { !model.isSearching }
            return model.isCut
        }
        let cut = [await isCut("pin"), await isCut("pin 2"), await isCut("")]
        Unit.check("SE-07", cut == [true, false, false], cut)
        Unit.check("SE-06", SearchScope.currentFolder.title(for: "Trip") == "In “Trip”" && SearchScope.currentFolder.title(for: "") == "Current folder"
            && SearchScope.all.title(for: "Trip") == "All files")
    }

    // MARK: Previews

    static func png(_ side: Int) -> Data {
        NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                         isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!.representation(using: .png, properties: [:])!
    }

    static func previews(in root: URL) async throws {
        func text(_ data: Data) throws -> String? {
            let url = root.appendingPathComponent("t.txt")
            try data.write(to: url)
            return FilePreviewPayload.boundedText(url)
        }
        let utf16 = Data([0xFF, 0xFE]) + "Árvíz".data(using: .utf16LittleEndian)!
        let wide = [try text(utf16), try text(utf16 + Data([0x41]))]
        Unit.check("PV-01", wide.allSatisfy { $0?.contains("Árvíz") == true }, wide)
        Unit.check("PV-02", try text(Data([0x41, 0, 0x42])) == nil)
        // The limit falls in the middle of a two-byte letter.
        let limit = FilePreviewPayload.maximumTextBytes
        let exact = try text(Data(repeating: 0x61, count: limit))
        let cut = try text(Data(repeating: 0x61, count: limit - 1) + Data("áb".utf8))
        Unit.check("PV-03", exact?.count == limit && cut?.hasPrefix("aaa") == true && cut?.hasSuffix("… Preview limited to the first 512 KB.") == true, cut?.suffix(60) as Any)

        func isUnavailable(_ url: URL) -> Bool { if case .unavailable = FilePreviewPayload.read(url).content { return true } else { return false } }
        func isLocked(_ url: URL) -> Bool { if case .protectedItem = FilePreviewPayload.read(url).content { return true } else { return false } }
        Unit.check("PV-04", try isUnavailable(root.appendingPathComponent("gone.txt")) && isLocked(file("a.finderlock", in: root)))

        // A picture that was saved again is shown again, not taken from memory.
        let picture = root.appendingPathComponent("p.png")
        try png(8).write(to: picture)
        let first = ImageFileCache.image(atPath: picture.path)?.size.width
        try png(20).write(to: picture)
        let second = ImageFileCache.image(atPath: picture.path)?.size.width
        Unit.check("PV-05", first == 8 && second == 20 && ImageFileCache.recent(atPath: picture.path)?.size.width == 20
            && ImageFileCache.image(atPath: root.path + "/none.png") == nil, [first, second] as [Any?])
    }

    // MARK: Sync

    @MainActor static func sync(_ store: AppStore, in root: URL) async throws {
        let source = try folder("source", in: root), target = try folder("target", in: root)
        for name in ["1", "2"] { try file(name, in: source) }
        let good = SyncAutomation(name: "good", source: source.path, target: target.path)
        let bad = SyncAutomation(name: "bad", source: root.path + "/gone", target: target.path)
        store.syncAutomations = [good, bad]
        let runner = SyncRunner.shared
        runner.run(good, store: store)
        runner.run(good, store: store)
        runner.run(bad, store: store)
        let running = runner.isRunning(good.id) && runner.isRunning(bad.id)
        let done = await Unit.settle { !runner.isRunning(good.id) && !runner.isRunning(bad.id) }
        let results = store.syncAutomations.map(\.lastResult)
        Unit.check("SY-08", running && done && results[0]?.copied == 2 && results[0]?.error == nil && results[0]?.tagged == nil && exists("source/2", in: target), results)
        Unit.check("SY-09", results[1]?.copied == 0 && results[1]?.error?.contains("gone") == true, results[1] as Any)
        store.syncAutomations = []

        let job = SyncJob()
        job.cancel()
        try file("3", in: source)
        Unit.check("SY-10", Unit.error { _ = try job.run(good) } is CancellationError && !exists("source/3", in: target))
        let lines = [">f+++++++ a/b c.txt", "cd+++++++ dir/", ".f..t.... odd\\#012name", "cL+++++++ link -> x", "short", ">f+++++++"]
        let listed = lines.map { SyncJob.listedPath(Data($0.utf8)) }
        Unit.check("SY-11", listed == ["a/b c.txt", "dir/", "odd\nname", nil, nil, nil], listed)
    }

    // MARK: Protection and vault

    static func protection(in root: URL) throws {
        func isInvalid(_ body: () throws -> Void) -> Bool { if case .invalidRecord? = Unit.error(body) as? ProtectionError { return true } else { return false } }
        let store = ProtectionKeyStore(recordURL: root.appendingPathComponent("key/master.json"))
        var none = false, unsafe = false, empty = false
        if case .noMaster? = Unit.error({ _ = try store.unlock(password: "p") }) as? ProtectionError { none = true }
        if case .emptyPassword? = Unit.error({ try store.create(password: "") }) as? ProtectionError { empty = true }
        Unit.check("PR-01", none && empty && !store.isConfigured)
        try store.create(password: "right")
        let saved = try Data(contentsOf: store.recordURL)
        if case .unsafeOutput? = Unit.error({ try store.backup(to: store.recordURL) }) as? ProtectionError { unsafe = true }
        let mode = (try fm.attributesOfItem(atPath: store.recordURL.path)[.posixPermissions] as? NSNumber)?.intValue
        Unit.check("PR-02", try unsafe && Data(contentsOf: store.recordURL) == saved && mode == 0o600, mode as Any)

        // Records asking for too little or too much work are refused before any of it is done.
        let record = try JSONDecoder().decode(ProtectionMasterRecord.self, from: saved)
        let started = Date()
        let refused = [1, 599_999, 2_000_001, UInt32.max].allSatisfy { rounds in
            isInvalid { _ = try ProtectionMasterRecord(version: 1, salt: record.salt, rounds: rounds, wrappedKey: record.wrappedKey).unwrap(password: "right") }
        }
        let version = isInvalid { _ = try ProtectionMasterRecord(version: 2, salt: record.salt, rounds: record.rounds, wrappedKey: record.wrappedKey).unwrap(password: "right") }
        Unit.check("PR-03", refused && version && Date().timeIntervalSince(started) < 1)
        let other = ProtectionKeyStore(recordURL: root.appendingPathComponent("other/master.json"))
        // A valid record, but padded to more than a record can be.
        let large = try file("large.json", in: root, String(decoding: saved, as: UTF8.self) + String(repeating: " ", count: 20_000)), junk = try file("junk.json", in: root, "{}")
        Unit.check("PR-04", isInvalid { try other.restore(from: large, password: "right") } && isInvalid { try other.restore(from: junk, password: "right") } && !other.isConfigured)

        func due(_ days: Double?) -> Bool { VaultEntry(kind: .passport, expiry: days.map { Date().addingTimeInterval($0 * 86_400) }).due }
        Unit.check("VS-03", [due(-1), due(29), due(31), due(nil)] == [true, true, false, false])
        let sealed = FileCollection(id: UUID(), name: "S", encrypted: true), open = FileCollection(id: UUID(), name: "O", encrypted: false)
        let entry = VaultEntry(kind: .note, title: "Hidden title")
        let key = SymmetricKey(size: .bits256), data = try sealed.encode([entry], key: key), plain = try open.encode([entry], key: nil)
        Unit.check("VS-04", try Unit.error { _ = try sealed.encode([entry], key: nil) } != nil && Unit.error { _ = try sealed.decode(data, key: nil) } != nil
            && Unit.error { _ = try sealed.decode(plain, key: key) } != nil && data.range(of: Data("Hidden title".utf8)) == nil
            && sealed.decode(data, key: key).first?.title == "Hidden title" && open.decode(plain, key: nil).first?.id == entry.id)
    }

    // MARK: Gallery

    static func gallerySize() {
        typealias Size = GalleryPreviewSize
        Unit.check("GV-01", Size.height(share: Size.defaultShare, in: 600) == 420, Size.height(share: Size.defaultShare, in: 600) as Any)
        // Dragged past either end, both parts stay visible.
        let ends = [-50, 5000].map { Size.share(forHeight: $0, in: 600).flatMap { Size.height(share: $0, in: 600) } }
        Unit.check("GV-02", ends == [180, 469], ends)
        let kept = Size.share(forHeight: 300, in: 600).flatMap { Size.height(share: $0, in: 600) }
        Unit.check("GV-03", kept == 300, kept as Any)
        Unit.check("GV-04", Size.height(share: Size.defaultShare, in: 250) == nil && Size.share(forHeight: 200, in: 0) == nil)
    }

    // MARK: Finder tags

    /// Keys on the page of a tag, with real key presses in a window that is never shown.
    @MainActor static func tagPage(_ store: AppStore, in root: URL) async throws {
        let tag = "fp-\(UUID().uuidString)"
        let urls = try (1...5).map { try file("item \($0).txt", in: root).standardizedFileURL }
        for url in urls { try FinderTag.set(FinderTagDefinition(name: tag, colorIndex: nil), enabled: true, on: url) }
        await FinderTagCatalog.shared.registerURLs(urls)
        let w = await window(store, at: root), names = urls.map(\.lastPathComponent)
        w.selection = .tag(tag)
        func press(_ text: String, _ code: UInt16, _ modifiers: NSEvent.ModifierFlags = [], in panel: NSWindow) async {
            panel.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: panel.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: text,
                                             isARepeat: false, keyCode: code)!)
            try? await Task.sleep(nanoseconds: 80_000_000)
        }
        let left = ("\u{F702}", UInt16(123)), right = ("\u{F703}", UInt16(124)), down = ("\u{F701}", UInt16(125)), up = ("\u{F700}", UInt16(126))
        let end = ("\u{F72B}", UInt16(119))
        // 420 points hold two cards in a row.
        let expected: [(TagViewMode, [(String, UInt16)], [String])] = [
            (.list, [down, down, up, right, end], ["item 1.txt", "item 2.txt", "item 1.txt", "item 1.txt", "item 5.txt"]),
            (.detailedList, [down, down, up], ["item 1.txt", "item 2.txt", "item 1.txt"]),
            (.icons, [right, right, down, left, up], ["item 1.txt", "item 2.txt", "item 4.txt", "item 3.txt", "item 1.txt"]),
            (.standardIcons, [right, right, left, end], ["item 1.txt", "item 2.txt", "item 1.txt", "item 5.txt"]),
            (.gallery, [right, down, right, left], ["item 2.txt", "item 2.txt", "item 3.txt", "item 2.txt"]),
        ]
        let native = store.nativeQuickPreview
        defer { store.nativeQuickPreview = native; UserDefaults.standard.removeObject(forKey: "tagResultsViewMode") }
        for (mode, keys, wanted) in expected {
            UserDefaults.standard.set(mode.rawValue, forKey: "tagResultsViewMode")
            store.nativeQuickPreview = false
            let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            panel.contentView = NSHostingView(rootView: TagResultsView(tagName: tag)
                .environmentObject(w).environmentObject(store).environmentObject(FolderStats()))
            panel.contentView?.layoutSubtreeIfNeeded()
            try? await Task.sleep(nanoseconds: 600_000_000)
            var reached: [String] = []
            for key in keys {
                await press(key.0, key.1, in: panel)
                reached.append(w.tagSelection?.url?.lastPathComponent ?? "-")
            }
            Unit.check("TV-01 \(mode.rawValue)", reached == wanted, reached)

            await press(" ", 49, in: panel)
            let peek = w.peekState
            Unit.check("TV-02 \(mode.rawValue)", peek?.url?.lastPathComponent == wanted.last && peek?.urls.map(\.lastPathComponent) == names, peek as Any)
            w.peekState = nil
            try? await Task.sleep(nanoseconds: 150_000_000)
            store.nativeQuickPreview = true
            await press(" ", 49, in: panel)
            let opened = w.quickLookURL?.lastPathComponent == wanted.last && w.quickLookItems.count == names.count
            await press(" ", 49, in: panel)
            let closed = w.quickLookURL == nil
            w.quickLookSelection()
            let menu = w.canQuickLook && w.quickLookURL?.lastPathComponent == wanted.last
            w.quickLookURL = nil
            Unit.check("TV-03 \(mode.rawValue)", opened && closed && menu, [opened, closed, menu])
            // A click gives the keyboard to the table itself.
            func table(in view: NSView?) -> NSTableView? { view as? NSTableView ?? view?.subviews.lazy.compactMap { table(in: $0) }.first }
            if mode == .detailedList, let table = table(in: panel.contentView) {
                let focused = panel.makeFirstResponder(table)
                await press(down.0, down.1, in: panel)
                await press(" ", 49, in: panel)
                let got = w.quickLookURL?.lastPathComponent
                w.quickLookURL = nil
                Unit.check("TV-05", focused && got == "item 2.txt", [focused, got as Any])
            }
            panel.contentView = nil
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        w.tagSelection = PeekState(urls: urls, index: 0)
        w.selection = .home
        Unit.check("TV-04", !w.canQuickLook)
    }

    static func tags(in root: URL) throws {
        let url = try file("t", in: root)
        for tag in ["One\n6", "Two"] { try FinderTag.set(FinderTag.decode(tag), enabled: true, on: url) }
        try FinderTag.set(FinderTagDefinition(name: "One", colorIndex: 2), enabled: true, on: url)
        Unit.check("TG-01", try FinderTag.rawTags(on: url) == ["One\n6", "Two\n0"], (try? FinderTag.rawTags(on: url)) as Any)
        let absent = try FinderTag.replace("Nine", with: "Ten", on: url), joined = try FinderTag.replace("One", with: "Two", on: url)
        Unit.check("TG-02", !absent && joined && FinderTag.names(on: url) == ["Two"], FinderTag.names(on: url))
        try FinderTag.removeAll(on: url)
        Unit.check("TG-03", FinderTag.names(on: url).isEmpty && FinderTag.decode("a\n9").name == "a\n9" && FinderTag.decode("a\nb\n3") == FinderTagDefinition(name: "a\nb", colorIndex: 3))

        // Finder's synchronised database: the newest usable record counts.
        func list(_ tags: [[String: Any]]) throws -> String {
            let inner = try PropertyListSerialization.data(fromPropertyList: ["FinderTags": tags], format: .binary, options: 0)
            return try PropertyListSerialization.data(fromPropertyList: ["value": inner], format: .binary, options: 0).map { String(format: "%02x", $0) }.joined()
        }
        let old = try list([["n": "Old", "l": 1]])
        let new = try list([["n": "Red", "l": 6], ["n": "Text", "l": "3"], ["n": "Bad", "l": 8], ["n": "", "l": 1], ["l": 2]])
        let db = root.appendingPathComponent("tags.sqlite")
        let sql = "CREATE TABLE ZSYDMANAGEDKEYVALUE(Z_PK INTEGER PRIMARY KEY, ZKEY TEXT, ZPLISTDATAVALUE BLOB);"
            + [("FinderTagDict", old), ("FinderTagDict", new), ("Other", old), ("FinderTagDict", "00")].map { "INSERT INTO ZSYDMANAGEDKEYVALUE(ZKEY,ZPLISTDATAVALUE) VALUES('\($0.0)',x'\($0.1)');" }.joined()
        let made = Shell.run("/usr/bin/sqlite3", [db.path, sql]) != nil
        let read = FinderTagPreferences.readDatabase(db)
        Unit.check("TG-04", made && read == [FinderTagDefinition(name: "Red", colorIndex: 6), FinderTagDefinition(name: "Text", colorIndex: 3)], read)
        Unit.check("TG-05", FinderTagPreferences.readDatabase(url).isEmpty && FinderTagPreferences.readDatabase(root.appendingPathComponent("none")).isEmpty && !exists("none", in: root))
    }

    @MainActor static func tagMenu(_ store: AppStore, in root: URL) async throws {
        guard #available(macOS 14.4, *) else { return }
        let a = try file("a", in: root), b = try file("b", in: root), plain = try file("plain", in: root), other = try file("other", in: root)
        for (name, urls) in [("QA all", [a, b]), ("QA some", [a]), ("QA none", [other])] {
            for url in urls { try FinderTag.set(FinderTagDefinition(name: name, colorIndex: 4), enabled: true, on: url) }
        }
        let w = await window(store, at: root)
        _ = await Unit.settle { Set(["QA all", "QA some", "QA none"]).isSubset(of: FinderTagCatalog.shared.tags.map(\.name)) }
        func menu(_ urls: [URL]) -> NSMenu {
            let menu = NSHostingMenu(rootView: FinderTagMenuItems(urls: urls).environmentObject(w).environmentObject(store))
            menu.update()
            return menu
        }
        func item(_ name: String, _ urls: [URL]) -> NSMenuItem? { menu(urls).items.first { $0.title == name } }
        let states = ["QA all", "QA some", "QA none"].map { item($0, [a, b])?.state }
        var pictures = menu([a, b]).items.filter { $0.title.hasPrefix("QA ") }.allSatisfy { $0.image?.isTemplate == false }
        if #available(macOS 27, *) { pictures = pictures && item("QA all", [a, b])?.preferredImageVisibility == .visible }
        Unit.check("TG-06", states == [.on, .mixed, .off] && pictures, states)
        Unit.check("TG-07", item("Remove All Tags", [a, b]) != nil && item("Remove All Tags", [plain]) == nil && item("QA all", [plain])?.state == .off)

        func choose(_ name: String) {
            let shown = menu([a, b])
            if let index = shown.items.firstIndex(where: { $0.title == name }) { shown.performActionForItem(at: index) }
        }
        choose("QA some")
        let added = await Unit.settle { FinderTag.names(on: b).contains("QA some") }
        choose("QA all")
        let removed = await Unit.settle { FinderTag.names(on: a) == ["QA some"] && FinderTag.names(on: b) == ["QA some"] }
        Unit.check("TG-08", added && removed, [FinderTag.names(on: a), FinderTag.names(on: b)])
    }

    // MARK: Shell, Git, disk

    static func tools(in root: URL) async throws {
        Unit.check("UT-01", Shell.run("/bin/echo", ["a b", "$HOME"]) == "a b $HOME\n" && Shell.run("/no/such/tool", []) == nil)
        let fail = ["-c", "echo out; exit 3"]
        Unit.check("UT-02", Shell.run("/bin/sh", fail) == nil && Shell.run("/bin/sh", fail, requireSuccess: false) == "out\n")
        let started = Date(), stuck = Shell.run("/bin/sleep", ["30"], timeout: 0.3)
        Unit.check("UT-03", stuck == nil && Date().timeIntervalSince(started) < 10)
        let large = Shell.run("/usr/bin/head", ["-c", "300000", "/dev/zero"])
        Unit.check("UT-04", large?.utf8.count == 300_000, large?.utf8.count as Any)

        let repo = try folder("repo", in: root)
        _ = Shell.run("/usr/bin/git", ["-C", repo.path, "init", "-q"])
        _ = Shell.run("/usr/bin/git", ["-C", repo.path, "symbolic-ref", "HEAD", "refs/heads/qa/branch"])
        let branch = GitStatus.localBranch(for: repo)
        Unit.check("GI-01", branch == "qa/branch", branch as Any)
        // Detaching needs a commit to point at.
        _ = Shell.run("/usr/bin/git", ["-C", repo.path, "-c", "user.name=t", "-c", "user.email=t@example.invalid", "-c", "commit.gpgsign=false",
                                       "-c", "core.hooksPath=/dev/null", "commit", "-q", "--allow-empty", "-m", "x"])
        _ = Shell.run("/usr/bin/git", ["-C", repo.path, "checkout", "-q", "--detach"])
        let pointer = try folder("pointer", in: root)
        try file(".git", in: pointer, "gitdir: \(repo.path)/.git")
        Unit.check("GI-02", GitStatus.localBranch(for: repo) == nil && GitStatus.localBranch(for: pointer) == nil && GitStatus.localBranch(for: root) == nil)

        let disk = await DiskSpace.read(root), missing = await DiskSpace.read(root.appendingPathComponent("missing"))
        Unit.check("UT-05", disk.map { $0.total > 0 && $0.free > 0 && $0.free <= $0.total } == true && missing == nil, disk as Any)
    }

    // MARK: AI Agents

    static func agents() throws {
        let app = try folder("qa-app", in: home)
        func port(_ cwd: String) -> String? {
            let server = LocalServer(pid: 1, command: "node", port: "3000", address: "*", cwd: cwd)
            return AgentScanner.projects(customPaths: [app.path], servers: [server]).first { $0.path == app.path }?.activePort
        }
        Unit.check("AG-06", port(app.path) == "3000" && port(app.path + "/web") == "3000" && port("") == nil && port("/elsewhere") == nil)
        Unit.check("AG-07", port(app.path + "-old") == nil)
    }

    // MARK: Small rules

    static func small() {
        var reports: [Int64] = []
        let meter = TransferMeter(total: 100) { done, _, _ in reports.append(done) }
        for bytes: Int64 in [10, 5, 60, 900] { meter.advance(to: bytes, name: "f") }
        TransferMeter(total: 0) { _, _, _ in reports.append(-1) }.advance(to: 5, name: "f")
        Unit.check("TP-01", reports == [10, 10, 60, 100], reports)
        func fraction(_ current: Int, _ total: Int, _ bytes: Int64, _ all: Int64) -> Double? {
            TransferProgress(label: "", current: current, total: total, fileName: "", bytes: bytes, totalBytes: all, cancelFlag: CancellationFlag()).fraction
        }
        Unit.check("TP-02", fraction(1, 4, 0, 0) == 0.25 && fraction(1, 4, 50, 100) == 0.5 && fraction(0, 0, 0, 0) == nil)

        let item = FileJournalEntry(from: URL(fileURLWithPath: "/a"), to: URL(fileURLWithPath: "/b"))
        func message(_ count: Int, _ cause: Error = FileOpsError.invalidName) -> TransferBatchError { TransferBatchError(journal: Array(repeating: item, count: count), cause: cause) }
        let texts = [0, 1, 2].map { message($0).localizedDescription }, reason = FileOpsError.invalidName.localizedDescription
        Unit.check("ER-01", texts == [reason, "1 item finished before stopping. Undo is available. " + reason, "2 items finished before stopping. Undo is available. " + reason], texts)
        Unit.check("ER-02", message(1, FileOpsError.cancelled).isCancellation && !message(1).isCancellation)

        // Disks other than the startup disk give no figure with purgeable space.
        Unit.check("DS-01", DiskSpace.free(plain: 5, withPurgeable: 9) == 9 && DiskSpace.free(plain: 5, withPurgeable: 0) == 5
            && DiskSpace.free(plain: 5, withPurgeable: nil) == 5 && DiskSpace.free(plain: nil, withPurgeable: nil) == 0)
        let home = DiskSpace.measure(home)
        Unit.check("DS-02", home.map { $0.free > 0 && $0.free <= $0.total } == true && DiskSpace.measure(URL(fileURLWithPath: "/no/such/folder")) == nil, home as Any)

        func bar(_ values: [Double], total: Double) -> [CGFloat] { SegmentedStorageBar.widths(of: values, total: total, in: 103) }
        let full = bar([1, 899, 100], total: 1000), part = bar([250], total: 1000)
        Unit.check("BW-01", full.first == 4 && abs(full.reduce(0, +) - 100) < 0.1 && full[1] > full[2] && part == [25.75]
            && bar([], total: 1) == [] && bar(Array(repeating: 1, count: 40), total: 40).reduce(0, +) <= 103, full)

        let tints: [UInt32] = [0x7C6AF2, 0x30D158, 0xFFD60A, 0xFF9F0A, 0xFF453A, 0x0A84FF, 0xFF375F, 0x64D2FF, 0x000000, 0xFFFFFF]
        let surfaces = LightWindowBackground.allCases.flatMap { [$0.windowBG, $0.sidebarBG, $0.card] } + DarkWindowBackground.allCases.flatMap { [$0.windowBG, $0.sidebarBG, $0.card] }
        let weak = surfaces.flatMap { surface in tints.filter { Contrast.ratio(Contrast.readable($0, on: surface), surface) < 4.5 } }
        Unit.check("CT-01", abs(Contrast.ratio(0, 0xFFFFFF) - 21) < 0.01 && weak.isEmpty && Contrast.readable(0x18181D, on: 0xFFFFFF) == 0x18181D, weak)
        Unit.check("CT-02", Contrast.text(onFill: 0x7C6AF2) == 0xFFFFFF && Contrast.text(onFill: 0xFFD60A) == 0x18181D
            && tints.allSatisfy { Contrast.ratio(Contrast.text(onFill: $0), $0) >= 3 } && Color(hex: 0x12AB9F).hex == 0x12AB9F)
        Unit.check("RM-01", Theme.motion(.linear, reduce: true) == nil && Theme.motion(.linear, reduce: false) == .linear)

        let area = IconHitArea(iconWidth: 60, topGap: 10)
        Unit.check("IC-01", area.area(in: CGRect(x: 10, y: 0, width: 100, height: 100)) == CGRect(x: 30, y: 22, width: 60, height: 66)
            && area.area(in: CGRect(x: 0, y: 0, width: 40, height: 20)) == CGRect(x: 0, y: 22, width: 40, height: 0))
        // What the key itself sends, as an event carries it.
        Unit.check("KN-21", BrowserPane.deleteKeys.contains(KeyEquivalent(Character(UnicodeScalar(NSDeleteCharacter)!))))
        let keys: [KeyEquivalent] = [.leftArrow, .rightArrow, .upArrow, .downArrow, .home, .end]
        Unit.check("KN-20", keys.compactMap(KeyMove.init) == [.left, .right, .up, .down, .first, .last] && KeyMove(.tab) == nil
            && keys.compactMap(KeyMove.init).map(\.isBackward) == [true, false, true, false, true, false])
    }
}
