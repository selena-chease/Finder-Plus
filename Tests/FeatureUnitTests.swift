import AppKit
import CryptoKit
import ImageIO
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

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
        try await liveBrowsing(in: folder("basic-browsing", in: root))
        try await sharing(in: folder("basic-sharing", in: root))
        try partialCopy(in: folder("basic-copy", in: root))
        try await searchBoundaries(in: folder("basic-search", in: root))
        try await previewBoundaries(in: folder("basic-preview", in: root))
        volumeScanning()
        // A focused run is useful when an unrelated Feature regression crashes.
        if ProcessInfo.processInfo.environment["FINDER_PLUS_BASIC_ONLY"] == "1" {
            try fm.removeItem(at: root)
            Unit.finish()
        }

        let store = AppStore()
        // The store starts with the Mac's own language.
        store.language = "en"
        L10n.setActive(language: "en")
        try await fileActions(store, in: folder("actions", in: root))
        try await pages(store, in: folder("pages", in: root))
        try await airDrop(store, in: folder("airdrop", in: root))
        try await git(store, in: folder("git", in: root))
        try await hiddenSelection(store, in: folder("hidden", in: root))
        try await sheets(store, in: folder("sheets", in: root))
        try await renaming(store, in: folder("renaming", in: root))
        try await tidy(store, in: folder("tidy", in: root))
        sidebarShortcut()
        try await menuOrder(store, in: folder("order", in: root))
        try await unreadable(store, in: folder("unreadable", in: root))
        tabs(store, in: root)
        try await newPanes(store, in: root)
        try await pageTabs(store, in: folder("pagetabs", in: root))
        try await listColumns(store, in: folder("columns", in: root))
        try await columnView(store, in: folder("columnview", in: root))
        try places(store, in: folder("places", in: root))
        try await spaceLens(in: folder("lens", in: root))
        try await search(in: folder("search", in: root))
        try await previews(in: folder("previews", in: root))
        try await sync(store, in: folder("sync", in: root))
        try protection(in: folder("protection", in: root))
        try tags(in: folder("tags", in: root))
        try await tagMenu(store, in: folder("tagmenu", in: root))
        try await openWith(store, in: folder("openwith", in: root))
        try await quickActions(store, in: folder("quickactions", in: root))
        try await tabDrags(store, in: folder("tabdrags", in: root))
        try await sidebarDrops(store, in: folder("sidebardrops", in: root))
        try await springLoading(store, in: folder("spring", in: root))
        try await contextMenu(store, in: folder("contextmenu", in: root))
        try await contextClick(store, in: folder("contextclick", in: root))
        try await tagPage(store, in: folder("tagpage", in: root))
        try await tagFiles(store, in: folder("tagfiles", in: root))
        try await tagDrops(store, in: folder("tagdrops", in: root))
        try await allTagsPage(store, in: folder("alltags", in: root))
        try await dragPictures(store, in: folder("drag", in: root))
        try await tools(in: folder("tools", in: root))
        try agents()
        gallerySize()
        inspector()
        try await galleryKeys(store, in: folder("gallerykeys", in: root))
        try await computerPage(store, in: folder("computer", in: root))
        small()
        try fm.removeItem(at: root)
        Unit.finish()
    }

    // MARK: Basic workflow extensions (Tests/Plans/4-basic-functionality-testing.md)

    @MainActor static func liveBrowsing(in root: URL) async throws {
        let a = try folder("A", in: root), b = try folder("B", in: root), c = try folder("C", in: root)
        let keep = try file("keep.txt", in: a)
        let remove = try file("remove.txt", in: a)
        try file("other.txt", in: b)
        try file("final 2.txt", in: c)
        try file("final 10.txt", in: c)
        try file("ignore.md", in: c)
        let browser = BrowserModel(directory: a, autoLoad: false)
        browser.ensureLoaded()
        func shown() -> [String] { browser.items.map(\.name) }
        let loaded = await Unit.settle { shown() == ["keep.txt", "remove.txt"] && !browser.isLoading }
        Unit.check("BF-01 first load", loaded, ["listing": shown().joined(separator: ", "),
            "resource error": Unit.error { _ = try keep.resourceValues(forKeys: DirectoryLoader.keys) }?.localizedDescription ?? "none"])
        // As a click does: the listing says /private/var where the test's own URLs say /var.
        browser.selection = Set(browser.items.map(\.url))
        // These are external filesystem edits, not BrowserModel operations.
        let added = try file("added.txt", in: a)
        let addedShown = await Unit.settle { shown() == ["added.txt", "keep.txt", "remove.txt"] }
        Unit.check("BF-02 watcher adds file without manual refresh", addedShown, shown())
        try fm.moveItem(at: added, to: a.appendingPathComponent("renamed.txt"))
        try fm.removeItem(at: remove)
        let changesShown = await Unit.settle {
            shown() == ["keep.txt", "renamed.txt"] && names(browser.selection) == ["keep.txt"]
        }
        Unit.check("BF-03 watcher renames and prunes selection", changesShown, [shown(), names(browser.selection)])
        // Queue multiple navigation requests before the main actor yields.
        browser.navigate(to: b)
        browser.navigate(to: a)
        browser.navigate(to: c)
        browser.filter = "ignore"
        browser.filter = "FINAL"
        browser.sortAscending = false
        let latest = await Unit.settle { shown() == ["final 10.txt", "final 2.txt"] && !browser.isLoading }
        Unit.check("BF-04 latest navigation, filter and sort win", latest && path(browser.directory) == path(c)
            && browser.selection.isEmpty, shown())
        // An event in the old folder must not bring its items back.
        try file("final old.txt", in: a)
        try file("final 20.txt", in: c)
        let refreshed = await Unit.settle { shown() == ["final 20.txt", "final 10.txt", "final 2.txt"] }
        Unit.check("BF-05 watcher follows the last directory", refreshed && path(browser.directory) == path(c), shown())
        browser.selectAll()
        Unit.check("BF-06 select all respects the visible filter", names(browser.selection) == ["final 10.txt", "final 2.txt", "final 20.txt"], names(browser.selection))
        if let clicked = browser.items.first?.url {
            Unit.check("BF-07 context action follows display order", browser.targets(clicked: clicked).map(\.lastPathComponent) == shown())
        } else {
            Unit.check("BF-07 context action follows display order", false, "no listed items")
        }
        // A file that arrives after the listing and before the folder is watched.
        BrowserModel.watchDelay = .milliseconds(700)
        defer { BrowserModel.watchDelay = .zero }
        browser.navigate(to: b)
        let opened = await Unit.settle { shown() == ["other.txt"] && !browser.isLoading }
        try file("between.txt", in: b)
        let caught = await Unit.settle(4) { shown() == ["other.txt", "between.txt"] }
        Unit.check("BF-29 a change before watching begins is shown", opened && caught, [opened, caught, shown()] as [Any])
    }

    @MainActor static func sharing(in root: URL) async throws {
        _ = try folder("sub", in: root)
        let a = try file("a.txt", in: root)
        let z = try file("z.txt", in: root)
        let link = root.appendingPathComponent("link.txt")
        try fm.createSymbolicLink(at: link, withDestinationURL: a)
        let alternate = URL(fileURLWithPath: root.path + "/sub/../a.txt")
        let web = URL(string: "https://example.invalid/a.txt")!
        let files = FileShareTargets.files([z, a, alternate, link, web, z])
        Unit.check("BF-08 share targets deduplicate, reject web URLs and sort", files.map(\.lastPathComponent) == ["a.txt", "link.txt", "z.txt"], files)
        Unit.check("BF-09 share keeps selected symlink rather than resolving it", files.contains(link) && files.contains(a))
        let context = FileShareTargets.context(clicked: alternate, selection: [a, z])
        Unit.check("BF-10 equivalent context-click uses entire selection", context == [a, z], context)

        let browser = BrowserModel(directory: root, autoLoad: false)
        await browser.reload()
        browser.selection = [a, link]
        Unit.check("BF-11 share cache initially reflects selection", browser.shareTargets == [a, link], browser.shareTargets)
        browser.selection = [z]
        Unit.check("BF-12 share cache invalidates when selection changes", browser.shareTargets == [z], browser.shareTargets)
        browser.selection = []
        Unit.check("BF-13 clearing selection clears share cache", browser.shareTargets.isEmpty, browser.shareTargets)
    }

    static func partialCopy(in root: URL) throws {
        let source = try folder("source", in: root), target = try folder("target", in: root)
        let bin = try folder("fake-trash", in: root)
        let first = try file("first.txt", in: source, "first")
        let missing = source.appendingPathComponent("missing.txt")
        let last = try file("last.txt", in: source, "last")
        let copied = target.appendingPathComponent("first.txt")
        func text(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }
        func fakeTrash(_ url: URL) throws -> URL {
            let dest = bin.appendingPathComponent(UUID().uuidString)
            try fm.moveItem(at: url, to: dest)
            return dest
        }
        var journal: [FileJournalEntry] = []
        do {
            _ = try FileOps.copy([first, missing, last], to: target, moveToTrash: fakeTrash)
            Unit.check("BF-14 copy reports partial failure", false, "copy succeeded despite missing source")
        } catch let error as TransferBatchError {
            journal = error.journal
            Unit.check("BF-14 copy reports partial failure", journal.count == 1 && journal.first?.kind == .copied
                && journal.first?.from.path == first.path && journal.first?.to.path == copied.path, journal)
        } catch {
            Unit.check("BF-14 copy reports partial failure", false, error)
        }
        Unit.check("BF-15 partial copy preserves originals and stops before next file",
                   text(first) == "first" && text(last) == "last" && text(copied) == "first"
                   && !exists("missing.txt", in: target) && !exists("last.txt", in: target))
        let redo = try FileOps.undo(journal, moveToTrash: fakeTrash)
        Unit.check("BF-16 undo restores pre-copy tree", redo.count == 1 && !exists("first.txt", in: target)
                   && text(first) == "first" && text(last) == "last")
        let redone = try FileOps.redo(redo, moveToTrash: fakeTrash)
        Unit.check("BF-17 redo restores only the completed copy", redone.count == 1 && text(copied) == "first"
                   && !exists("last.txt", in: target) && text(first) == "first" && text(last) == "last")
    }

    @MainActor static func searchBoundaries(in root: URL) async throws {
        let local = try folder("local", in: root), outside = try folder("outside", in: root)
        try file("outside-needle.txt", in: outside)
        try fm.createSymbolicLink(at: local.appendingPathComponent("linked-folder"), withDestinationURL: outside)
        try file("needle hidden.txt", in: folder(".private", in: local))
        try file("needle photo.txt", in: folder("Photos.photoslibrary", in: local))
        try file("needle inside.txt", in: folder("nested", in: local))
        try file("early.txt", in: local, "needle " + String(repeating: "x", count: 100_000))
        try file("late.txt", in: local, String(repeating: "x", count: 100_001) + "needle")
        try file("final.txt", in: local)
        let nameHits = SearchModel.scan(local, for: "needle", contents: false).compactMap { $0.url?.lastPathComponent }
        Unit.check("BF-18 local search skips hidden folders, photo libraries and linked directories",
                   nameHits == ["needle inside.txt"], nameHits)
        let contentHits = SearchModel.scan(local, for: "needle", contents: true).compactMap { $0.url?.lastPathComponent }
        Unit.check("BF-19 content search is bounded", Set(contentHits) == ["early.txt", "needle inside.txt"]
                   && contentHits.count == 2, contentHits)
        let model = SearchModel()
        model.search("needle", includeContents: true, workspaces: [], bookmarks: [], scope: .currentFolder, currentFolder: local)
        await Task.yield()
        model.search("final", includeContents: false, workspaces: [], bookmarks: [], scope: .currentFolder, currentFolder: local)
        let done = await Unit.settle { !model.isSearching }
        Unit.check("BF-20 superseded search cannot overwrite results", done && model.results.compactMap { $0.url?.lastPathComponent } == ["final.txt"]
                   && model.counts == [.document: 1], model.results.map(\.title))
        model.search("needle", includeContents: true, workspaces: [], bookmarks: [], scope: .currentFolder, currentFolder: local)
        model.prepareForSearch(pending: false)
        Unit.check("BF-21 closing search clears pending work and results", !model.isSearching && model.results.isEmpty
                   && model.counts.isEmpty && !model.isCut)
    }

    static func previewBoundaries(in root: URL) async throws {
        let many = try folder("many", in: root)
        for i in 1...85 { try file("file \(i).txt", in: many) }
        try file(".secret", in: many)
        let folderPreview = await FilePreviewPayload.load(many)
        if case .folder(let children, let count) = folderPreview.content {
            Unit.check("BF-22 folder preview has true count and bounded natural order",
                       count == 85 && children.map(\.lastPathComponent) == (1...80).map { "file \($0).txt" },
                       [count, children.count, children.last?.lastPathComponent ?? ""] as [Any])
        } else { Unit.check("BF-22 folder preview has true count and bounded natural order", false) }

        let image = root.appendingPathComponent("wide.png")
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 3000, pixelsHigh: 100,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        // Initialize pixels rather than relying on allocator contents.
        if let bytes = bitmap.bitmapData { memset(bytes, 0xFF, bitmap.bytesPerRow * bitmap.pixelsHigh) }
        try bitmap.representation(using: .png, properties: [:])!.write(to: image)
        let payload = await FilePreviewPayload.load(image)
        if case .image(let thumb) = payload.content {
            let limit = CGFloat(FilePreviewPayload.maximumImageDimension)
            Unit.check("BF-23 image preview downsamples but retains original dimensions",
                       payload.dimensions == "3000 × 100" && thumb.size.width == limit && thumb.size.height == 80,
                       [payload.dimensions ?? "", NSStringFromSize(thumb.size)])
        } else { Unit.check("BF-23 image preview downsamples but retains original dimensions", false) }

        let long = String(repeating: "字", count: 2001)
        let plain = try file("long.txt", in: root, long)
        let markdown = try file("long.md", in: root, long)
        let plainPayload = FilePreviewPayload.read(plain), markdownPayload = FilePreviewPayload.read(markdown)
        if case .text(let plainText) = plainPayload.content, case .text(let markdownText) = markdownPayload.content {
            Unit.check("BF-24 long plain text wraps without losing characters; Markdown stays intact",
                       plainText == String(long.prefix(2000)) + "\n字" && markdownText == long)
        } else { Unit.check("BF-24 long plain text wraps without losing characters; Markdown stays intact", false) }
        let unsupported = try file("document.rtf", in: root, "{\\rtf1 hello}")
        let media = try file("clip.mp4", in: root)
        // These exercise routing only; neither opens a native preview panel nor plays media.
        if case .quickLook = FilePreviewPayload.read(unsupported).content { Unit.check("BF-25 RTF routes to Quick Look", true) }
        else { Unit.check("BF-25 RTF routes to Quick Look", false) }
        if case .media = FilePreviewPayload.read(media).content { Unit.check("BF-26 video routes to media preview", true) }
        else { Unit.check("BF-26 video routes to media preview", false) }
    }

    static func volumeScanning() {
        let startup = URL(fileURLWithPath: "/", isDirectory: true)
        let supplied = ComputerVolumeItem.scan(volumes: [startup, startup])
        let synthesized = ComputerVolumeItem.scan(volumes: [])
        Unit.check("BF-27 computer page always includes startup disk exactly once",
                   supplied.count == 1 && synthesized.count == 1 && supplied.first?.id == "/"
                   && synthesized.first?.id == "/", supplied)
        if let drive = supplied.first {
            Unit.check("BF-28 startup disk cannot be ejected and has valid capacity",
                       drive.category == .startup && !drive.canEject && !drive.name.isEmpty
                       && drive.total > 0 && drive.free >= 0 && drive.free <= drive.total,
                       [drive.name, drive.total, drive.free] as [Any])
        } else { Unit.check("BF-28 startup disk cannot be ejected and has valid capacity", false) }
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
        // Get Info in Finder's window, when Settings says so.
        let ownInfo = store.finderInfoWindow, realFinder = FinderInfo.show
        var sent: [[URL]] = [], accepts = true
        FinderInfo.show = { sent.append($0); return accepts }
        store.finderInfoWindow = false
        w.showInfo([plain])
        let inApp = sent.isEmpty && w.sheet != nil
        w.sheet = nil
        store.finderInfoWindow = true
        w.showInfo([plain]); w.showInfo()
        let inFinder = sent.map { $0.map(path) } == [[path(plain)], [path(root)]] && w.sheet == nil
        w.showInfo(Array(repeating: plain, count: FinderInfo.limit + 1))
        let many = sent.count == 2 && w.sheet != nil
        w.sheet = nil
        accepts = false
        w.showInfo([plain])
        let refused = sent.count == 3 && w.sheet != nil
        w.sheet = nil
        FinderInfo.show = realFinder
        store.finderInfoWindow = ownInfo
        Unit.check("PG-14", inApp && inFinder && many && refused, [inApp, inFinder, many, refused])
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
        let leavesTag = t.activeTab === first && first.tagName == nil && first.showsComputer && !t.tabs.contains(where: { $0.tagName != nil })
        Unit.check("PG-13", marked && folderTab && returns && cycles && copies && above && backOnPage && opened && backUp && leavesTag,
                   [marked, folderTab, returns, cycles, copies, above, backOnPage, opened, backUp, leavesTag])

        // What is chosen in the sidebar opens in the active tab and pane, also when another tab shows it already.
        let s = WindowState(initialDirectory: root, autoLoad: false)
        s.store = w.store
        s.openFolder(root)
        let tabA = s.tabs[0]
        s.selection = .tag("Work")
        s.newTab(directory: inner)
        let tabB = s.activeTab!
        s.selection = .tag("Work")
        let tagHere = s.activeTab === tabB && tabB.tagName == "Work" && tabA.tagName == "Work" && s.tabs.count == 2
        s.goBack()
        let backInFolder = s.activeTab === tabB && tabB.tagName == nil && s.isBrowsingFolder && path(s.focusedBrowser.directory) == path(inner)
        s.goForward()
        s.openFolder(root)
        let folderHere = s.activeTab === tabB && tabB.tagName == nil && path(tabB.browser.directory) == path(root) && tabA.tagName == "Work"
        s.setPaneLayout(.dualHorizontal)
        s.focusedPaneIndex = 1
        s.openFolder(inner)
        let paneHere = path(tabB.browser.directory) == path(root) && path(tabB.extraPanes[0].directory) == path(inner)
        s.selection = .tag("Work")
        s.otherBrowser.selection = []
        let covered = s.canUseOtherPane && s.tagPaneIndex == 1
        let kept = tabB.paneLayout == .dualHorizontal && tabB.title == root.lastPathComponent
        s.activateTab(tabA.id)
        let otherTag = s.selection == .tag("Work")
        s.selection = .computer
        let computerHere = s.activeTab === tabA && tabA.showsComputer && tabA.tagName == nil && tabB.tagName == "Work"
        s.activateTab(tabB.id); s.openFolder(inner)
        let panesBack = s.paneLayout == .dualHorizontal && s.focusedPaneIndex == 1 && tabB.tagName == nil
        // From Home a tag leaves the folders of the tabs alone.
        s.selection = .home
        s.openTagInOwnTab("Work")
        let fromHome = s.tabs.count == 3 && s.activeTab?.tagName == "Work" && tabB.tagName == nil
        s.selection = .home
        s.openTagInOwnTab("Work")
        let again = s.tabs.count == 3 && s.selection == .tag("Work")
        let tabSteps = [tagHere, backInFolder, folderHere, paneHere, covered, kept, otherTag, computerHere, panesBack, fromHome, again]
        Unit.check("PG-15", tabSteps.allSatisfy { $0 }, tabSteps)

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
    /// Nothing is sent: both ways out to macOS are replaced.
    /// With real repositories, a folder as the server, and none of the user's Git settings.
    @MainActor static func git(_ store: AppStore, in root: URL) async throws {
        let person = "[user]\n name = QA\n email = qa@example.com\n[init]\n defaultBranch = main\n"
        let settings = try file("gitconfig", in: root, person), nobody = try file("nobody", in: root, "")
        let usual = ["GIT_CONFIG_GLOBAL": settings.path, "GIT_CONFIG_NOSYSTEM": "1", "HOME": root.path]
        let realAsk = GitPermission.ask
        Git.environment = usual
        defer { Git.environment = [:]; GitPermission.ask = realAsk }
        guard let program = Git.program() else { return Unit.check("GT-01", false, "Git is not installed") }
        @discardableResult func git(_ arguments: String..., at folder: URL) -> String {
            let process = Process(), out = Pipe()
            process.executableURL = URL(fileURLWithPath: program)
            process.arguments = ["-C", folder.path] + arguments
            process.environment = ProcessInfo.processInfo.environment.merging(usual) { $1 }
            process.standardOutput = out
            process.standardError = FileHandle.nullDevice
            try? process.run()
            let data = out.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        func problem(_ work: () throws -> Void) -> GitError? { Unit.error(work) as? GitError }
        func read(_ name: String, in folder: URL) -> String? { try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8) }
        func hook(_ text: String, in repository: URL) throws {
            let hook = try file("pre-commit", in: folder(".git/hooks", in: repository), "#!/bin/sh\n" + text + "\n")
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: hook.path)
        }

        let server = try folder("server.git", in: root), mine = try folder("mine", in: root)
        git("init", "--bare", at: server)
        git("init", at: mine)
        let deep = try folder("sub/deeper", in: mine), me = Git(root: mine)
        let found = GitRepository.containing(deep)
        Unit.check("GT-01", found.map { path($0.root) } == path(mine) && found?.branch == "main"
            && GitRepository.containing(root) == nil && GitRepository.containing(mine.appendingPathComponent(".git/hooks")) == nil, found as Any)

        // Nothing committed yet, then a first commit of everything.
        let empty = problem { try me.commit("x", all: true) }, unborn = problem { _ = try me.push() }
        try file("a b.txt", in: mine, "one\ntwo\nthree\n"); try file("gone.txt", in: mine); try file("old name.txt", in: mine, "a longer text that stays the same\n")
        try file("skip.log", in: mine); try file(".gitignore", in: mine, "*.log\n")
        let first = try me.commit("First", all: true)
        Unit.check("GT-02", empty == .nothingToCommit && unborn == .noCommits && first == 4 && git("log", "--format=%s %an", at: mine) == "First QA"
            && !git("ls-files", at: mine).contains("skip.log"), [empty as Any, unborn as Any, first])

        // Every kind of change, and a repository inside this one, which stays out.
        try file("a b.txt", in: mine, "one\n2\nthree\n"); try fm.removeItem(at: mine.appendingPathComponent("gone.txt"))
        git("mv", "old name.txt", "new name.txt", at: mine)
        try file("ő new.txt", in: mine)
        git("init", "inner", at: mine); try file("x.txt", in: mine.appendingPathComponent("inner"))
        let state = try me.state()
        let kinds = Dictionary(uniqueKeysWithValues: state.changes.map { ($0.path, $0.kind) })
        Unit.check("GT-03", kinds == ["a b.txt": .changed, "gone.txt": .deleted, "new name.txt": .renamed, "ő new.txt": .added]
            && state.changes.first { $0.kind == .renamed }?.oldPath == "old name.txt" && state.hasStaged && state.branch == "main", state)
        let single = state.changes.map { Git.standardMessage(for: [$0]) }.sorted()
        Unit.check("GT-04", single == ["Add ő new.txt", "Delete gone.txt", "Rename old name.txt to new name.txt", "Update a b.txt"]
            && Git.standardMessage(for: state.changes) == "Update 4 files" && Git.standardMessage(for: []) == ""
            && Git.standardMessage(for: [1, 2].map { GitChange(path: "\($0)", staged: "?", unstaged: "?") }) == "Add 2 files", single)

        // Only what is staged, then a hook that refuses, then the rest.
        let staged = try me.commit("Staged", all: false), left = try me.state().changes.map(\.path).sorted()
        git("add", "a b.txt", at: mine)
        let index = git("diff", "--cached", "--name-only", at: mine)
        try hook("echo not today >&2; exit 1", in: mine)
        let refused = problem { try me.commit("Refused", all: true) }
        let kept = git("diff", "--cached", "--name-only", at: mine) == index && git("log", "-1", "--format=%s", at: mine) == "Staged"
        Unit.check("GT-05", staged == 1 && left == ["a b.txt", "gone.txt", "ő new.txt"] && refused == .failed("not today") && kept, [staged, left, refused as Any, kept])
        // Cancel while the hook runs.
        try hook("sleep 20", in: mine)
        let slow = Git(root: mine), begun = Date()
        DispatchQueue.global().asyncAfter(deadline: .now() + 1.5) { slow.cancel.cancel() }
        let stopped = Unit.error { try slow.commit("Slow", all: true) } is CancellationError
        Unit.check("GT-06", stopped && Date().timeIntervalSince(begun) < 12 && git("diff", "--cached", "--name-only", at: mine) == index
            && !exists(".git/index.lock", in: mine), [stopped, Date().timeIntervalSince(begun)])
        try fm.removeItem(at: mine.appendingPathComponent(".git/hooks/pre-commit"))
        Git.environment["GIT_CONFIG_GLOBAL"] = nobody.path
        let unknown = problem { try me.commit("Who", all: true) }
        Git.environment = usual
        let rest = try me.commit("-Rest\n\n# kept", all: true)
        Unit.check("GT-07", unknown == .noIdentity && rest == 3 && git("log", "-1", "--format=%B", at: mine) == "-Rest\n\n# kept"
            && git("ls-files", "inner", at: mine).isEmpty && git("status", "--porcelain", "-uno", at: mine).isEmpty, [unknown as Any, rest])

        // The server: a new branch, nothing to send, one commit, and newer commits there.
        let alone = problem { _ = try me.push() }, aloneToo = problem { _ = try me.pull() }
        git("remote", "add", "origin", server.path, at: mine)
        let early = problem { _ = try me.pull() }
        let new = try me.push(), again = try me.push()
        git("clone", server.path, root.appendingPathComponent("theirs").path, at: root)
        let theirs = root.appendingPathComponent("theirs"), them = Git(root: theirs)
        try file("c.txt", in: mine); try me.commit("C", all: true)
        let sent = try me.push()
        Unit.check("GT-08", alone == .noRemote && aloneToo == .noRemote && early == .notOnServer("main") && new == .init(commits: 0, branch: "origin/main", isNew: true)
            && again == .init(commits: 0, branch: "origin/main") && sent == .init(commits: 1, branch: "origin/main"), [alone as Any, early as Any, new, again, sent])
        try file("d.txt", in: theirs); try them.commit("D", all: true)
        let behind = problem { _ = try them.push() }
        // Both sides have a commit: merged, and sent together with the merge.
        let merged = try them.pull(), both = try them.push(), got = try me.pull(), nothing = try me.pull()
        Unit.check("GT-09", behind == .behind("main") && merged.commits == 1 && exists("c.txt", in: theirs) && both.commits == 2
            && got.commits == 2 && exists("d.txt", in: mine) && nothing.commits == 0, [behind as Any, merged, both, got, nothing])

        // The same line on both sides, with another change that isn't committed: all stays as it was.
        try file("a b.txt", in: theirs, "one\ntheirs\nthree\n"); try them.commit("Theirs", all: true); _ = try them.push()
        try file("c.txt", in: mine, "not committed")
        let over = try me.pull()
        try file("a b.txt", in: theirs, "one\ntheirs again\nthree\n"); try them.commit("Theirs again", all: true); _ = try them.push()
        try file("a b.txt", in: mine, "one\nunsaved\nthree\n")
        let local = problem { _ = try me.pull() }, untouched = read("a b.txt", in: mine) == "one\nunsaved\nthree\n"
        Unit.check("GT-10", over.commits == 1 && local == .localChanges && untouched && read("c.txt", in: mine) == "not committed", [over, local as Any, untouched])
        git("commit", "-m", "Mine", "a b.txt", at: mine)
        let head = git("rev-parse", "HEAD", at: mine)
        func asBefore() -> Bool {
            git("rev-parse", "HEAD", at: mine) == head && git("branch", "--show-current", at: mine) == "main" && read("a b.txt", in: mine) == "one\nunsaved\nthree\n"
                && read("c.txt", in: mine) == "not committed" && git("status", "--porcelain", "-uno", at: mine) == "M c.txt" && !exists(".git/MERGE_HEAD", in: mine) && !exists(".git/rebase-merge", in: mine)
        }
        let clash = problem { _ = try me.pull() }, mergeUndone = asBefore()
        git("config", "pull.rebase", "true", at: mine); git("config", "rebase.autoStash", "true", at: mine)
        let clashToo = problem { _ = try me.pull() }, rebaseUndone = asBefore()
        Unit.check("GT-11", clash == .conflicts(["a b.txt"]) && mergeUndone && clashToo == .conflicts(["a b.txt"]) && rebaseUndone,
                   [clash as Any, mergeUndone, clashToo as Any, rebaseUndone, git("status", at: mine)])

        // A merge started elsewhere is left alone, and its conflicts are not committed.
        git("config", "--unset", "pull.rebase", at: mine); git("merge", "origin/main", at: mine)
        let open = problem { try me.commit("Marks", all: true) }, openToo = problem { _ = try me.pull() }
        Unit.check("GT-12", open == .unresolved(["a b.txt"]) && openToo == .unresolved(["a b.txt"]) && exists(".git/MERGE_HEAD", in: mine), [open as Any, openToo as Any])
        git("merge", "--abort", at: mine)
        git("worktree", "add", "-b", "side", root.appendingPathComponent("side").path, at: mine)
        let side = GitRepository.containing(root.appendingPathComponent("side"))
        git("checkout", "--detach", at: mine)
        let loose = [problem { try me.commit("x", all: true) }, problem { _ = try me.push() }, problem { _ = try me.pull() }]
        Unit.check("GT-13", side?.branch == "side" && GitRepository.containing(mine)?.branch == nil && loose == [.noBranch, .noBranch, .noBranch], [side as Any, loose])
        git("checkout", "main", at: mine)

        // The window: asks once, and only acts in a repository.
        var asked = 0, answer = false
        GitPermission.ask = { _ in asked += 1; return answer }
        let w = await window(store, at: theirs)
        w.lookForRepository()
        let ready = await Unit.settle { w.canUseGit }
        w.showCommit()
        let declined = asked == 1 && w.sheet == nil
        answer = true
        w.showCommit()
        var offered = false
        if case .commit(let repository)? = w.sheet { offered = path(repository.root) == path(theirs) }
        w.sheet = nil
        try file("e.txt", in: theirs); try them.commit("E", all: true)
        w.gitPush()
        let busy = !w.canUseGit && w.workingNotes.count == 1
        let pushed = await Unit.settle { w.statusMessage == "Pushed 1 commits to origin/main" || w.statusMessage == "Pushed 1 commit to origin/main" }
        let free = await Unit.settle { w.canUseGit && w.workingNotes.isEmpty }
        w.openFolder(root)
        let outside = await Unit.settle { w.repository == nil && !w.canUseGit }
        w.gitPull()
        Unit.check("GT-14", ready && declined && offered && busy && pushed && free && outside && asked == 2 && w.errorMessage == nil,
                   [ready, declined, offered, busy, pushed, free, outside, asked, w.statusMessage as Any, w.errorMessage as Any] as [Any])
    }

    @MainActor static func airDrop(_ store: AppStore, in root: URL) async throws {
        let realDeliver = AirDrop.deliver, realFinder = AirDrop.openFinderWindow, chosen = store.finderAirDrop
        defer { AirDrop.deliver = realDeliver; AirDrop.openFinderWindow = realFinder; store.finderAirDrop = chosen }
        var sent: [[URL]] = [], finder = 0, accepts = true
        AirDrop.deliver = { urls, _ in
            guard !urls.isEmpty, accepts else { return false }
            sent.append(urls)
            return true
        }
        AirDrop.openFinderWindow = { finder += 1 }
        let a = try file("a.txt", in: root), b = try file("b.txt", in: root)
        let w = await window(store, at: root)

        store.finderAirDrop = false
        w.showSearch = true
        AirDrop.start([], in: w)
        let page = w.selection == .airDrop && !w.showSearch && finder == 0
        w.openFolder(root)
        store.finderAirDrop = true
        AirDrop.start([], in: w)
        let builtIn = w.selection != .airDrop && finder == 1
        store.finderAirDrop = false
        AirDrop.start([], in: nil)
        Unit.check("AD-01", page && builtIn && finder == 2, [page, builtIn, finder == 2])
        AirDrop.start([a], in: w)
        let direct = sent == [[a]] && w.selection != .airDrop
        accepts = false
        AirDrop.start([a], in: w)
        Unit.check("AD-02", direct && w.selection == .airDrop, direct)

        let tray = w.airDrop
        let link = URL(string: "https://example.com")!
        let refusedLink = !tray.add([link])
        tray.add([b, a, a]); tray.add([a])
        Unit.check("AD-03", refusedLink && names(tray.files) == ["a.txt", "b.txt"], tray.files)
        tray.send()
        let unavailable = tray.note == .unavailable && tray.files.count == 2
        accepts = true; sent = []
        tray.send()
        let asked = sent.map(names) == [["a.txt", "b.txt"]] && tray.note == nil && tray.files.count == 2
        Unit.check("AD-04", unavailable && asked, [unavailable, asked])
        tray.failed(CocoaError(.userCancelled))
        let cancelled = tray.note == nil && tray.files.count == 2
        tray.failed(CocoaError(.fileReadNoPermission))
        let failed = tray.note?.isError == true && tray.files.count == 2
        Unit.check("AD-05", cancelled && failed, [cancelled, failed])
        // One more was added while the two were on their way.
        let c = try file("c.txt", in: root)
        tray.add([c])
        tray.finished([a as NSURL, b as NSURL])
        Unit.check("AD-06", names(tray.files) == ["c.txt"] && tray.note == .sent && exists("a.txt", in: root), tray.files)
        tray.add([a])
        try fm.removeItem(at: c)
        sent = []
        tray.send()
        let held = sent.isEmpty && tray.note == .missing && names(tray.files) == ["a.txt"]
        tray.send()
        Unit.check("AD-07", held && sent.map(names) == [["a.txt"]], held)
        tray.clear()
        // Files dropped on the row in the sidebar.
        sent = []
        w.openFolder(root)
        AirDrop.take([b], in: w)
        let collected = w.selection == .airDrop && names(tray.files) == ["b.txt"] && sent.isEmpty
        tray.clear(); w.openFolder(root)
        store.finderAirDrop = true
        AirDrop.take([b], in: w)
        store.finderAirDrop = false
        Unit.check("AD-09", collected && sent == [[b]] && tray.files.isEmpty && w.selection != .airDrop, [collected, sent == [[b]]])

        func arrive(_ url: URL, from agent: String) throws {
            var url = url, values = URLResourceValues()
            values.quarantineProperties = [kLSQuarantineAgentNameKey as String: agent]
            try url.setResourceValues(values)
        }
        let downloads = try folder("downloads", in: root)
        try arrive(file("photo.heic", in: downloads), from: AirDropArrival.agent)
        try arrive(file("web.zip", in: downloads), from: "Safari")
        _ = try file("plain.txt", in: downloads)
        let received = try folder("trip", in: downloads)
        try arrive(file("inside.txt", in: received), from: AirDropArrival.agent)
        try arrive(received, from: AirDropArrival.agent)
        let found = AirDropArrival.recent(in: downloads)
        Unit.check("AD-08", names(found.map(\.url)) == ["photo.heic", "trip"] && found.first { $0.isFolder }?.url.lastPathComponent == "trip"
            && AirDropArrival.recent(in: downloads, limit: 1).count == 1 && AirDropArrival.recent(in: root.appendingPathComponent("none")).isEmpty, found)
    }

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
    @MainActor static func confirm(_ sheet: BrowserSheet, in window: WindowState, _ store: AppStore, after seconds: Double = 0.1) async {
        _ = NSApplication.shared
        let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.contentView = NSHostingView(rootView: BrowserSheetView(sheet: sheet, window: window).environmentObject(store))
        panel.contentView?.layoutSubtreeIfNeeded()
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9))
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
        // With the usual name taken, the sheet proposes the next free one.
        try folder("Taken/untitled folder", in: root)
        let taken = root.appendingPathComponent("Taken")
        await confirm(.newFolder(taken), in: w, store, after: 0.6)
        let next = await Unit.settle { exists("Taken/untitled folder 2", in: root) }
        Unit.check("SH-04", next && w.errorMessage == nil, w.errorMessage as Any)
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

        // Rename in a menu edits an icon's name in place, and asks in a sheet in the other views.
        guard let item = w.focusedBrowser.items.first else { return Unit.check("RN-05", false, "not listed") }
        w.beginRename(item, in: w.focusedBrowser)
        let inPlace = await Unit.settle { (panel.firstResponder as? NSTextView)?.string == "two.txt" }
        let noSheet = w.sheet == nil && w.focusedBrowser.renameRequest == nil
        press("\u{1b}", 53)
        _ = await Unit.settle { !(panel.firstResponder is NSTextView) }
        w.focusedBrowser.viewMode = .list
        w.beginRename(item, in: w.focusedBrowser)
        var asked = false
        if case .rename(let named) = w.sheet { asked = named.url == item.url }
        w.sheet = nil
        Unit.check("RN-05", inPlace && noSheet && asked, [inPlace, noSheet, asked])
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

    // MARK: - Pages and searches in tabs

    @MainActor static func pageTabs(_ store: AppStore, in root: URL) async throws {
        let sub = try folder("Sub", in: root), note = try file("note.md", in: root), second = try file("second.md", in: root)
        let workspace = Workspace(name: "Thesis", cover: "Purple")
        let saved = (store.workspaces, store.restoreTabs, store.showWorkspaces)
        store.workspaces = [workspace]
        store.persistedTabs = []
        defer {
            (store.workspaces, store.restoreTabs, store.showWorkspaces) = saved
            store.persistedTabs = []
        }
        func fresh(restoring: Bool = false) -> WindowState {
            if !restoring { store.persistedTabs = [] }
            let w = WindowState(initialDirectory: root, autoLoad: false)
            w.attach(store: store)
            return w
        }

        // Every page but Home names the tab it opens in, and closing it leaves the folder.
        let w = fresh()
        w.openFolder(root)
        let pages: [SidebarItem] = [.smartDownloads, .smartClean, .packages, .aiAgents, .spaceLens, .sync, .aboutMac, .history, .airDrop, .dropArea, .sharing,
                                    .workspace(workspace.id), .allTags, .markdown(note)]
        var wrong: [String] = []
        for page in pages {
            w.selection = page
            guard let tab = w.activeTab, w.tabs.count == 1, tab.page == page, tab.title == store.title(of: page), tab.symbol == store.symbol(of: page),
                  page.pageID.flatMap(SidebarItem.init(pageID:)) == page else { wrong.append("\(page)"); continue }
        }
        w.selection = .home
        let keptAtHome = w.activeTab?.page == .markdown(note)
        w.openFolder(root)
        Unit.check("TB-09", wrong.isEmpty && keptAtHome && w.activeTab?.page == nil && w.activeTab?.title == root.lastPathComponent
            && SidebarItem.home.pageID == nil && SidebarItem(pageID: "workspace:x") == nil && SidebarItem(pageID: "markdown:relative") == nil
            && SidebarItem(pageID: "later") == nil, [wrong, keptAtHome, w.activeTab?.title as Any])

        // Another tab keeps its page, and Back finds the tab a page was in.
        let first = w.activeTab!
        w.selection = .packages
        w.newTab()
        let newIsFolder = w.isBrowsingFolder && w.activeTab?.page == nil && w.tabs.count == 2
        let other = w.activeTab!
        w.selection = .history
        w.activateTab(first.id)
        let back = w.selection == .packages
        w.goBack()
        let history = w.activeTabID == other.id && w.selection == .history
        w.goBack()
        let folder = w.activeTabID == other.id && w.isBrowsingFolder && other.page == nil && first.page == .packages
        w.closeTab(other.id)
        let closed = w.selection == .packages
        w.closeTab(first.id)
        let none = w.selection == .home && w.tabs.isEmpty
        w.selection = .sync
        Unit.check("TB-10", newIsFolder && back && history && folder && closed && none && w.tabs.count == 1 && w.activeTab?.page == .sync,
                   [newIsFolder, back, history, folder, closed, none, w.tabs.count])

        // A search belongs to its tab.
        let s = fresh()
        s.openFolder(root)
        let searched = s.activeTab!
        s.focusSearch()
        let empty = searched.title == L("Search") && searched.symbol == "magnifyingglass"
        s.searchTerm = "thesis"
        s.search.includesContents = true
        s.searchScope = .all
        s.newTab(directory: sub)
        let clean = !s.showSearch && s.searchTerm.isEmpty && s.searchScope == .currentFolder && searched.title == L("Search “\("thesis")”")
        let request = s.searchFocusRequest
        s.activateTab(searched.id)
        let again = s.showSearch && s.searchTerm == "thesis" && s.searchScope == .all && s.search.includesContents && s.searchFocusRequest != request
        s.duplicateTab(searched.id)
        let copied = s.tabs.count == 3 && s.activeTabID != searched.id && s.searchTerm == "thesis"
        s.closeSearch()
        let apart = s.isBrowsingFolder && s.activeTab?.title == root.lastPathComponent && searched.search.isShown
        s.activateTab(searched.id)
        // Home has a search of its own.
        s.selection = .home
        let home = !s.showSearch && s.searchTerm.isEmpty
        s.focusSearch(); s.searchTerm = "at home"
        s.activateTab(searched.id)
        let kept = s.searchTerm == "thesis"
        s.selection = .home
        let homeEnded = !s.showSearch
        s.activateTab(searched.id)
        // Back to the tab brings its search back; once more closes it.
        s.selection = .packages
        s.focusSearch(); s.searchTerm = "packages"
        s.newTab(directory: sub)
        s.goBack()
        let backWithSearch = s.activeTabID == searched.id && s.selection == .packages && s.searchTerm == "packages"
        s.goBack()
        let backWithout = s.selection == .packages && !s.showSearch
        // Opening something ends the search of that tab, and only that one.
        s.openFolder(sub)
        Unit.check("TB-11", empty && clean && again && copied && apart && home && kept && homeEnded && backWithSearch && backWithout && !s.showSearch && !searched.search.isShown,
                   [empty, clean, again, copied, apart, home, kept, homeEnded, backWithSearch, backWithout])

        // Each tab has its own way back from a document, and its own folder to tidy.
        let d = fresh()
        d.openFolder(root)
        let one = d.activeTab!
        d.openMarkdown(note)
        d.newTab(directory: sub)
        let two = d.activeTab!
        d.openMarkdown(second)
        d.activateTab(one.id)
        d.closeMarkdown()
        let toRoot = d.isBrowsingFolder && path(d.focusedBrowser.directory) == path(root) && d.selection == d.sidebarItem(for: root) && two.page == .markdown(second)
        d.tidyFolder(root)
        d.activateTab(two.id)
        d.tidyFolder(sub)
        let tidied = d.tidyTargetURL == sub && one.tidyFolder == root && one.title == L("Tidy \(root.displayName)")
        Unit.check("TB-12", toRoot && tidied, [toRoot, tidied])

        // From Home a page gets its own tab, once.
        let h = fresh()
        h.openFolder(root)
        h.selection = .home
        h.openInOwnTab(.smartClean)
        let own = h.tabs.count == 2 && h.tabs[0].page == nil && h.selection == .smartClean
        h.selection = .home
        h.openInOwnTab(.smartClean)
        let once = h.tabs.count == 2 && h.activeTabID == h.tabs[1].id
        h.selection = .home
        h.tidyFolder(sub)
        h.selection = .home
        h.tidyFolder(sub)
        let tidyOnce = h.tabs.count == 3 && h.tabs[1].page == .smartClean
        // The sidebar uses the selected tab, also from Home.
        h.selection = .home
        h.selection = .packages
        Unit.check("TB-13", own && once && tidyOnce && h.tabs.count == 3 && h.tabs[2].page == .packages, [own, once, tidyOnce, h.tabs.count])

        // Pages are restored with their tabs, a split one too. A workspace that is gone leaves the folder.
        store.restoreTabs = true
        let r = fresh()
        r.openFolder(root)
        r.setPaneLayout(.dualHorizontal)
        r.selection = .workspace(workspace.id)
        r.newTab(directory: sub)
        r.tidyFolder(sub)
        r.newTab(directory: sub)
        r.focusSearch(); r.searchTerm = "private"
        r.persistTabs()
        let stored = try JSONEncoder().encode(store.persistedTabs)
        store.persistedTabs = try JSONDecoder().decode([PersistedTab].self, from: stored)
        let q = fresh(restoring: true)
        let restored = q.tabs.map(\.title) == ["Thesis", L("Tidy \(sub.displayName)"), "Sub"] && q.tabs[0].paneLayout == .dualHorizontal
        let noTerm = !String(decoding: stored, as: UTF8.self).contains("private")
        q.activateTab(q.tabs[0].id)
        let shown = q.selection == .workspace(workspace.id)
        q.goUp()
        let panes = q.paneLayout == .dualHorizontal && q.isBrowsingFolder
        q.selection = .workspace(workspace.id)
        q.activateTab(q.tabs[1].id)
        store.showWorkspaces = false
        let hidden = q.tabs[0].title != "Thesis"
        store.showWorkspaces = true
        store.workspaces = []
        q.activateTab(q.tabs[0].id)
        Unit.check("TB-14", restored && noTerm && shown && panes && hidden && q.isBrowsingFolder && q.tabs[0].page == nil,
                   [q.tabs.map(\.title), restored, noTerm, shown, panes, hidden])

        // The tabs and the results are drawn, and a search that comes back keeps its filter.
        store.restoreTabs = false
        store.persistedTabs = []
        let v = fresh()
        v.openFolder(root)
        v.focusSearch(); v.searchTerm = "zzz-nothing"; v.search.kind = .folder
        let view = TabbedPage { SearchHost() }.environmentObject(v).environmentObject(store).environmentObject(FolderStats())
        let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.contentView = NSHostingView(rootView: view)
        panel.contentView?.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(200))
        let mine = v.activeTab!
        v.newTab(directory: sub)
        v.focusSearch(); v.searchTerm = "another"; v.search.kind = .tag
        try await Task.sleep(for: .milliseconds(200))
        v.activateTab(mine.id)
        try await Task.sleep(for: .milliseconds(200))
        let filters = [v.tabs[0].search.kind, v.tabs[1].search.kind]
        v.searchTerm = "zzz-other"
        let reset = await Unit.settle { v.search.kind == nil }
        panel.close()
        Unit.check("TB-15", filters == [.folder, .tag] && reset && v.tabs[1].search.kind == .tag, [filters, reset])
    }

    private struct SearchHost: View {
        @EnvironmentObject var window: WindowState
        var body: some View {
            if window.showSearch { InlineSearchView(embedded: false).id(window.activeTabID) }
        }
    }

    // MARK: - Columns of the list and the tree

    @MainActor static func listColumns(_ store: AppStore, in root: URL) async throws {
        func table(in view: NSView?) -> NSTableView? {
            guard let view else { return nil }
            return (view as? NSTableView) ?? view.subviews.lazy.compactMap { table(in: $0) }.first
        }
        ListColumns.files.reset(); ListColumns.drives.reset()
        let old = try file("old.txt", in: root, "xx"), new = try file("new.txt", in: root, String(repeating: "x", count: 50_000))
        try fm.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -86_400 * 30)], ofItemAtPath: old.path)
        let sub = try folder("Sub", in: root)
        try file("inner.txt", in: sub)
        let comment = try PropertyListSerialization.data(fromPropertyList: "Final version", format: .binary, options: 0)
        _ = comment.withUnsafeBytes { setxattr(new.path, "com.apple.metadata:kMDItemFinderComment", $0.baseAddress, comment.count, 0, 0) }

        let w = await window(store, at: root)
        func open(_ browser: BrowserModel, _ mode: ViewMode) async -> (NSWindow, NSTableView)? {
            browser.viewMode = mode
            let view = mode == .tree ? AnyView(FileTreeView(browser: browser))
                : AnyView(FileListView(browser: browser, select: { browser.click($0, flags: []) }, pressEmptySpace: { _ in }))
            let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            panel.contentView = NSHostingView(rootView: view.environmentObject(w).environmentObject(store).environmentObject(FolderStats()))
            panel.contentView?.layoutSubtreeIfNeeded()
            _ = await Unit.settle { table(in: panel.contentView)?.numberOfRows ?? 0 > 0 }
            return table(in: panel.contentView).map { (panel, $0) }
        }
        func titles(_ table: NSTableView) -> [String] { table.tableColumns.filter { !$0.isHidden }.map(\.title) }
        // What a click on the title sends.
        func click(_ title: String, in table: NSTableView) {
            guard let next = table.tableColumns.first(where: { $0.title == title })?.sortDescriptorPrototype else { return }
            let current = table.sortDescriptors.first
            table.sortDescriptors = [current?.key == next.key ? current?.reversedSortDescriptor as? NSSortDescriptor ?? next : next]
        }
        // What a right-click on the header opens.
        func headerMenu(of table: NSTableView) -> NSMenu? {
            guard let header = table.headerView, let window = table.window else { return nil }
            let point = header.convert(NSPoint(x: header.bounds.midX, y: header.bounds.midY), to: nil)
            guard let event = NSEvent.mouseEvent(with: .rightMouseDown, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                 windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1),
                  let menu = header.menu(for: event) else { return nil }
            menu.delegate?.menuNeedsUpdate?(menu)
            return menu
        }
        func choose(_ title: String, in table: NSTableView) {
            guard let menu = headerMenu(of: table) else { return }
            if let index = menu.items.firstIndex(where: { $0.title == title }) { menu.performActionForItem(at: index) }
        }

        let browser = w.focusedBrowser
        for (id, mode) in [("LC-02", ViewMode.tree)] {
            browser.sort(by: .name, ascending: true)
            await browser.reload()
            guard let (panel, table) = await open(browser, mode) else { Unit.check(id, false, "no table"); continue }
            func shown() -> [String] { browser.visibleItems.map(\.name) }
            var got: [[String]] = []
            for (title, expected) in [("Date Modified", ["new.txt", "old.txt"]), ("Date Modified", ["old.txt", "new.txt"]),
                                      ("Size", ["new.txt", "old.txt"]), ("Size", ["old.txt", "new.txt"]),
                                      ("Name", ["new.txt", "old.txt"]), ("Name", ["old.txt", "new.txt"])] {
                click(title, in: table)
                _ = await Unit.settle(3) { shown().filter { $0 != "Sub" } == expected }
                got.append(shown().filter { $0 != "Sub" })
            }
            let toggles = got == [["new.txt", "old.txt"], ["old.txt", "new.txt"], ["new.txt", "old.txt"], ["old.txt", "new.txt"],
                                  ["new.txt", "old.txt"], ["old.txt", "new.txt"]]
            // The Sort by menu moves the arrow too.
            browser.sort(by: .kind, ascending: true)
            let arrow = await Unit.settle(3) {
                table.sortDescriptors.first?.key == table.tableColumns.first { $0.title == "Kind" }?.sortDescriptorPrototype?.key
            }
            Unit.check(id, toggles && arrow, [got, arrow])
            // Sorted by name, AppKit would draw a line before the first column of an inset table.
            browser.sort(by: .name, ascending: true)
            try? await Task.sleep(for: .milliseconds(200))
            let height = table.rect(ofRow: 0).height, edge = table.convert(table.rect(ofColumn: 0), to: nil).minX
            Unit.check("LC-07 \(mode.rawValue)", abs(edge) < 1 && height < 30, [edge, height])
            panel.close()
        }

        let second = BrowserModel(directory: root, autoLoad: false)
        await second.reload()
        browser.sort(by: .name, ascending: true)
        guard let (list, listTable) = await open(browser, .tree), let (tree, treeTable) = await open(second, .tree) else {
            return Unit.check("LC-03", false, "no table")
        }
        let first = titles(listTable)
        let menu = headerMenu(of: listTable)
        let entries = menu?.items.map(\.title) ?? []
        let offered = ["Name", "Date Modified", "Date Created", "Date Last Opened", "Date Added", "Size", "Kind", "Version", "Comments", "Tags"]
        let fixed = menu?.items.first { $0.title == "Name" }?.isEnabled == false
        Unit.check("LC-03", first == ["Name", "Date Modified", "Size", "Kind"] && entries.filter(offered.contains) == offered && fixed, [first, entries, fixed])

        let unread = browser.item(for: browser.items.first { $0.name == "new.txt" }!.url)?.comments == nil
        choose("Comments", in: listTable)
        choose("Kind", in: listTable)
        let wanted = ["Name", "Date Modified", "Size", "Comments"]
        let both = await Unit.settle(3) { titles(listTable) == wanted && titles(treeTable) == wanted }
        let read = await Unit.settle(3) { [browser, second].allSatisfy { $0.items.first { $0.name == "new.txt" }?.comments == "Final version" } }
        Unit.check("LC-04", both && unread && read, [titles(listTable), titles(treeTable), unread, read])

        let saved = ListColumns(key: "listColumns", offered: ListColumns.files.offered).shown == [.date, .size, .comments]
        let apart = ListColumns.drives.shown == ListColumns.standard
        list.close(); tree.close()
        ListColumns.files.reset()
        let reset = ListColumns.files.shown == ListColumns.standard && UserDefaults.standard.data(forKey: "listColumns") == nil
        Unit.check("LC-05", saved && apart && reset, [saved, apart, reset])

        // Sorting by something no column shows reads it as well.
        let icons = BrowserModel(directory: root, autoLoad: false)
        await icons.reload()
        icons.sort(by: .comments, ascending: false)
        let sorted = await Unit.settle(3) { icons.items.first?.comments == "Final version" }
        Unit.check("LC-06", sorted, icons.items.map(\.name))
    }

    /// Widths and preview of the column view.
    @MainActor static func columnView(_ store: AppStore, in root: URL) async throws {
        UserDefaults.standard.removeObject(forKey: ColumnWidths.key)
        defer { UserDefaults.standard.removeObject(forKey: ColumnWidths.key) }
        var widths = ColumnWidths.saved
        widths[0] = 50; widths[2] = 5000
        ColumnWidths.saved = widths
        let read = ColumnWidths.saved
        Unit.check("CV-01", [read[0], read[1], read[2]] == [140, 235, 600] && read == widths, [read[0], read[1], read[2]])
        Unit.check("CV-02", read.preview(beside: 2, in: 1000) == 1000 - 140 - 235 - 2 && read.preview(beside: 3, in: 1000) == 300, read.preview(beside: 2, in: 1000))

        let sub = try folder("Sub", in: root)
        try file("a.txt", in: root); try file("b.txt", in: root); try file("inner.txt", in: sub)
        let w = await window(store, at: root), browser = w.focusedBrowser, chain = ColumnChain()
        browser.viewMode = .columns
        chain.reset(to: browser.directory)
        func shown() -> String? { browser.previewedInColumns?.url.lastPathComponent }
        let none = shown() == nil
        chain.select(browser.items.first { $0.name == "a.txt" }!, atColumn: 0, in: browser)
        let one = shown() == "a.txt"
        chain.select(browser.items.first { $0.name == "b.txt" }!, atColumn: 0, in: browser, flags: .command)
        let two = shown() == nil
        chain.select(browser.items.first(where: \.isBrowsable)!, atColumn: 0, in: browser)
        let onFolder = shown() == nil
        _ = await Unit.settle(3) { !chain.items(1, of: browser).isEmpty }
        chain.select(chain.items(1, of: browser)[0], atColumn: 1, in: browser)
        Unit.check("CV-03", none && one && two && onFolder && shown() == "inner.txt", [none, one, two, onFolder, shown() as Any])
        browser.viewMode = .icons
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

        // A new window has one too. The store opens the last folder in its first window only.
        store.openLastFolderOnLaunch = false
        store.restoreTabs = false
        func window(_ location: NewWindowLocation, _ folder: URL? = nil) -> WindowState {
            store.newWindowLocation = location
            store.newWindowFolder = folder?.path
            let w = WindowState(initialDirectory: first, autoLoad: false)
            w.attach(store: store)
            return w
        }
        let atHome = window(.home).selection == .home
        let page2 = window(.drives)
        let computer = page2.selection == .computer && page2.tabs.count == 1 && !page2.canGoBack
        let chosen = window(.folder, now)
        let folder = await Unit.settle { chosen.isBrowsingFolder } && shown(chosen) == [path(now)] && chosen.tabs.count == 1 && !chosen.canGoBack
        let gone = window(.folder, root.appendingPathComponent("missing"))
        try await Task.sleep(for: .milliseconds(300))
        let stays = gone.selection == .home
        // Restored tabs keep their folders, and the page doesn't get another tab each time.
        store.restoreTabs = true
        store.persistedTabs = [PersistedTab(path: later.path)]
        let beside = window(.folder, now)
        let added = await Unit.settle { beside.isBrowsingFolder } && beside.tabs.map { path($0.browser.directory) } == [path(later), path(now)] && shown(beside) == [path(now)]
        let again = window(.folder, now)
        let reused = await Unit.settle { again.isBrowsingFolder } && again.tabs.count == 2 && shown(again) == [path(now)]
        // The last folder comes first at launch, and not in the windows after it.
        store.restoreTabs = false
        store.openLastFolderOnLaunch = true
        store.lastFolder = later.path
        store.hasOpenedWindow = false
        let launched = window(.folder, now)
        let lastOne = await Unit.settle { launched.isBrowsingFolder } && shown(launched) == [path(later)]
        let second = window(.folder, now)
        let next = await Unit.settle { second.isBrowsingFolder } && shown(second) == [path(now)]
        Unit.check("TB-08", atHome && computer && folder && stays && added && reused && lastOne && next,
                   [atHome, computer, folder, stays, added, reused, lastOne, next])
        store.openLastFolderOnLaunch = false
        store.restoreTabs = true
        store.newWindowLocation = .home
        store.newWindowFolder = nil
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

        // The filter of a sync follows a new name, and keeps a deleted tag: without it everything would be copied.
        store.syncAutomations = [SyncAutomation(name: "n", source: "/a", target: "/b", filter: SyncFilter(tags: ["One", "Two"]))]
        store.tagRenamed("One", to: "Three")
        let followed = store.syncAutomations[0].filter.tags
        store.tagRenamed("Three", to: "Two")
        store.tagRenamed("Two", to: nil)
        Unit.check("PL-07", followed == ["Three", "Two"] && store.syncAutomations[0].filter.tags == ["Two"], [followed, store.syncAutomations[0].filter.tags])
        store.syncAutomations = []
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

        // A file with two names takes its space once.
        let twice = try folder("twice", in: b)
        try Data(count: 200_000).write(to: twice.appendingPathComponent("one"))
        try fm.linkItem(at: twice.appendingPathComponent("one"), to: twice.appendingPathComponent("two"))
        let measured = SpaceScanner.measure(twice)
        Unit.check("SM-09", measured.size >= 200_000 && measured.size < 300_000 && measured.count == 2, [measured.size, measured.count])

        // Trashed while the folder is still being measured: the unfinished scan must not bring it back.
        model.rescan()
        model.removeEntries([root.appendingPathComponent("late")])
        let after = await ready()
        Unit.check("SM-10", after && !names(model.entries.map(\.url)).contains("late") && model.entries.count == 5, names(model.entries.map(\.url)))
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
        try await copyFromSearch(in: root)
        try await showFromSearch(in: root)
        try await filterField(in: folder("filter", in: root))
    }

    @MainActor static func filterField(in root: URL) async throws {
        let sub = try folder("Résumés", in: root)
        for name in ["resume old.txt", "Résumé.txt", "photo.png"] { try file(name, in: root) }
        for name in ["deep resume.txt", "deep photo.png"] { try file(name, in: sub) }
        let store = AppStore()
        let w = await window(store, at: root), b = w.focusedBrowser
        b.viewMode = .list
        _ = await Unit.settle { b.items.count == 4 }
        func listed() -> [String] { names(b.items.map(\.url)) }

        // Search stays the default; the filter takes its text and gives it back.
        let first = !w.isFiltering
        w.focusSearch()
        w.searchTerm = "resume"
        w.focusFilter()
        await b.settled()
        let taken = w.isFiltering && !w.showSearch && w.searchTerm.isEmpty && b.filter == "resume"
        Unit.check("FI-01", first && taken, [first, taken])
        Unit.check("FI-02", listed() == ["resume old.txt", "Résumé.txt", "Résumés"].sorted() && b.filterCount?.shown == 3 && b.filterCount?.total == 4, listed())
        w.focusSearch()
        await b.settled()
        Unit.check("FI-03", w.showSearch && w.searchTerm == "resume" && !b.isFiltering && b.items.count == 4, [w.searchTerm, "\(b.items.count)"])
        w.closeSearch()

        // Without a text, the button only changes what the field does.
        w.switchSearchField()
        let empty = w.isFiltering && !w.showSearch
        w.switchSearchField()
        Unit.check("FI-04", empty && !w.isFiltering && !w.showSearch)

        // What is hidden can't stay selected.
        let photo = b.items.first { $0.name.hasPrefix("photo") }!.url, old = b.items.first { $0.name.hasPrefix("resume") }!.url
        b.selection = [photo, old]
        w.focusFilter()
        b.filter = "resume"
        await b.settled()
        Unit.check("FI-05", b.selection == [old], b.selection)

        // Something new is shown even if the filter would hide it.
        w.newFolder(in: root, named: "zz new")
        let shown = await Unit.settle { names(b.selection) == ["zz new"] }
        Unit.check("FI-06", shown && !b.isFiltering && b.items.count == 5, listed())

        // A rename keeps the filter.
        w.focusFilter()
        b.filter = "resume"
        await b.settled()
        w.rename(old, to: "other.txt")
        let gone = await Unit.settle { b.items.count == 2 }
        Unit.check("FI-07", gone && b.filter == "resume", listed())

        // Another folder is not filtered, nor the first one on the way back.
        w.openFolder(sub)
        let opened = !b.isFiltering && b.filter.isEmpty
        w.focusFilter()
        b.filter = "photo"
        w.goBack()
        Unit.check("FI-08", opened && !b.isFiltering && b.filter.isEmpty)
        w.selection = .home
        w.focusFilter()
        Unit.check("FI-09", !w.isFiltering && !b.isFiltering)

        // Columns: the one with the selection is filtered.
        w.openFolder(root)
        _ = await Unit.settle { b.items.count == 5 }
        b.viewMode = .columns
        let chain = ColumnChain()
        b.columns = chain
        chain.reset(to: b.directory)
        let parent = b.items.first { $0.name == "Résumés" }!
        chain.select(parent, atColumn: 0, in: b)
        _ = await Unit.settle { chain.items(1, of: b).count == 2 }
        chain.select(chain.items(1, of: b).first { $0.name.contains("photo") }!, atColumn: 1, in: b)
        b.startFilter("resume")
        await b.settled()
        let deeper = names(chain.items(1, of: b).map(\.url))
        Unit.check("FI-10", b.items.count == 5 && deeper == ["deep resume.txt"] && b.selection.isEmpty, deeper)
        b.endFilter()
        chain.select(parent, atColumn: 0, in: b)
        b.startFilter("other")
        await b.settled()
        Unit.check("FI-11", names(b.items.map(\.url)) == ["other.txt"] && chain.folders.count == 1 && b.selection.isEmpty, chain.folders)
        b.startFilter("")
        b.viewMode = .list
    }

    /// Search covers the folder, as in the window, until a result is shown in it.
    private struct SearchOrFolder: View {
        @EnvironmentObject var window: WindowState
        var body: some View {
            if window.showSearch { InlineSearchView(embedded: false) }
            else { BrowserPane(browser: window.focusedBrowser, paneIndex: 0) }
        }
    }

    @MainActor static func showFromSearch(in root: URL) async throws {
        let open = try folder("show", in: root), other = try folder("other", in: open)
        for place in [open, other] {
            for i in 1...200 { try file("file \(i).txt", in: place) }
        }
        try file("zz here.txt", in: open)
        try file("zz there.txt", in: other)
        _ = try folder("zz folder", in: other)
        let store = AppStore()
        for mode in ViewMode.allCases {
            let w = await window(store, at: open)
            w.focusedBrowser.viewMode = mode
            let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 800, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            panel.contentView = NSHostingView(rootView: SearchOrFolder().environmentObject(w).environmentObject(store).environmentObject(FolderStats()))
            panel.orderBack(nil)
            func scrolled(_ view: NSView?) -> Bool {
                guard let view else { return false }
                if let scroll = view as? NSScrollView {
                    let at = scroll.contentView.bounds.origin
                    if (mode == .gallery ? at.x : at.y) > 100 { return true }
                }
                return view.subviews.contains(where: scrolled)
            }
            /// Nothing if it worked.
            func show(_ term: String, filter: String = "") async -> String? {
                w.focusedBrowser.filter = filter
                w.focusSearch()
                w.searchTerm = term
                try? await Task.sleep(nanoseconds: 700_000_000)
                w.searchAction = SearchAction(kind: .reveal)
                let selected = await Unit.settle(4) { !w.showSearch && names(w.focusedBrowser.selectedItems.map(\.url)) == [term] }
                let moved = await Unit.settle(4) { scrolled(panel.contentView) }
                return selected && moved ? nil : "\(mode) \(term): selected \(selected), scrolled \(moved)"
            }
            var failed = [await show("zz here.txt"), await show("zz there.txt")]
            w.openFolder(open)
            _ = await Unit.settle { w.focusedBrowser.items.count > 200 }
            failed.append(await show("zz here.txt", filter: "file 1"))
            // Folders are listed first, so this one needs no scrolling where it is.
            w.openFolder(other)
            _ = await Unit.settle { w.focusedBrowser.items.count > 200 }
            w.focusSearch()
            w.searchTerm = "zz folder"
            try await Task.sleep(nanoseconds: 700_000_000)
            w.searchAction = SearchAction(kind: .reveal)
            if !(await Unit.settle(4) { names(w.focusedBrowser.selectedItems.map(\.url)) == ["zz folder"] }) { failed.append("\(mode) folder") }
            Unit.check("SE-10 \(mode)", failed.allSatisfy { $0 == nil }, failed.compactMap { $0 })
            panel.contentView = nil
            panel.close()
        }
    }

    @MainActor static func copyFromSearch(in root: URL) async throws {
        let board = NSPasteboard(name: .init("FinderPlusTests-\(UUID().uuidString)")), real = FileClipboard.shared
        FileClipboard.shared = board
        defer { FileClipboard.shared = real; board.releaseGlobally() }
        let folder = try folder("copy", in: root)
        try file("pick.txt", in: folder)
        _ = try self.folder("pick folder", in: folder)
        let store = AppStore(), w = WindowState(initialDirectory: folder)
        w.store = store
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        panel.contentView = NSHostingView(rootView: InlineSearchView(embedded: false).environmentObject(w).environmentObject(store))
        panel.orderBack(nil)
        defer { panel.close() }
        w.openFolder(folder)
        w.focusSearch()
        w.searchTerm = "pick"
        func copied() -> [String] { (FileClipboard.read()?.urls ?? []).map(\.lastPathComponent) }
        func copies(_ name: String) async -> Bool {
            await Unit.settle { EditCommand.copy.run(w); return copied() == [name] }
        }
        // The first result is selected by itself.
        let first = await copies("pick folder")
        w.searchAction = SearchAction(kind: .next)
        // Two actions at once would count as one; key presses come one by one.
        try await Task.sleep(nanoseconds: 100_000_000)
        let second = await copies("pick.txt")
        Unit.check("SE-08", first && second && FileClipboard.read()?.cut == false, copied())

        let text = NSTextView()
        text.string = "pick"
        text.setSelectedRange(NSRange(location: 4, length: 0))
        let elsewhere = w.copiesSearchResult(with: text)
        w.focusedSearchField = UUID()
        let caret = w.copiesSearchResult(with: text)
        text.selectAll(nil)
        let marked = w.copiesSearchResult(with: text)
        w.closeSearch()
        Unit.check("SE-09", !elsewhere && caret && !marked && !w.copiesSearchResult(with: nil), [elsewhere, caret, marked])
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

        // By the clock: "owed" and "away" have missed a time, the schedule of "fresh" was only just set up.
        let missed = SyncSchedule(since: .distantPast), later = SyncSchedule()
        let owed = SyncAutomation(name: "owed", source: source.path, target: target.path, schedule: missed)
        let away = SyncAutomation(name: "away", source: source.path, target: root.path + "/drive", contentsOnly: true, schedule: missed)
        let fresh = SyncAutomation(name: "fresh", source: source.path, target: target.path, schedule: later)
        store.syncAutomations = [owed, away, fresh, good]
        await runner.runDue(store: store)
        let only = runner.isRunning(owed.id) && ![away, fresh, good].contains { runner.isRunning($0.id) } && runner.waiting == [away.id]
        _ = await Unit.settle { !runner.isRunning(owed.id) }
        await runner.runDue(store: store)
        Unit.check("SY-24", only && !runner.isRunning(owed.id) && store.syncAutomations[0].lastResult?.error == nil && store.syncAutomations[0].lastResult != nil
            && store.syncAutomations[1...].allSatisfy { $0.lastResult == nil }, store.syncAutomations.map(\.lastResult))
        let drive = try folder("drive", in: root)
        await runner.runDue(store: store)
        let resumed = runner.isRunning(away.id) && runner.waiting.isEmpty
        _ = await Unit.settle { !runner.isRunning(away.id) }
        Unit.check("SY-25", resumed && exists("2", in: drive) && store.syncAutomations[1].lastResult?.copied == 2, store.syncAutomations[1].lastResult as Any)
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

    // MARK: The Computer page

    @MainActor static func computerPage(_ store: AppStore, in root: URL) async throws {
        func drive(_ name: String, _ category: ComputerVolumeItem.Category, _ total: Int64) -> FileItem {
            let url = URL(fileURLWithPath: "/Volumes/" + name, isDirectory: true)
            let volume = ComputerVolumeItem(url: url, name: name, total: total, free: total / 2, category: category, canEject: false)
            return FileItem(url: url, name: name, isDirectory: category != .network, isPackage: false, isHidden: false, size: total,
                            modified: nil, created: nil, kind: category.kind, tags: [], drive: volume)
        }
        let made = [drive("Network", .network, 0), drive("NAS", .remote, 4_000_000_000_000), drive("Stick", .removable, 8_000_000_000),
                    drive("Mac", .startup, 494_000_000_000), drive("Backup", .removable, 2_000_000_000_000)]
        func layout(_ grouping: Grouping, _ key: SortKey = .name) -> [String] {
            BrowserModel.sections(DirectoryLoader.sort(made, by: key, ascending: true), by: grouping)
                .map { $0.label + ": " + $0.items.map(\.name).joined(separator: ", ") }
        }
        let kinds = layout(.kind), sizes = layout(.size, .size)
        Unit.check("CP-01", kinds == ["Startup Disk: Mac", "Removable Volumes: Backup, Stick", "Remote Volumes: NAS, Network"], kinds)
        Unit.check("CP-02", sizes == ["Over 1 TB: Backup, NAS", "100 GB – 1 TB: Mac", "Under 10 GB: Stick", "Unknown size: Network"], sizes)
        let byKind = DirectoryLoader.sort(made, by: .kind, ascending: true).map(\.name)
        Unit.check("CP-03", byKind == ["Mac", "Backup", "Stick", "NAS", "Network"], byKind)

        // A view of its own, apart from the folder behind the page.
        let w = await window(store, at: root)
        w.selection = .computer
        let model = w.focusedBrowser.drives
        await model.reload()
        let starts = model.viewMode == .icons && model.grouping == .kind && w.shownBrowser === model
        let listed = model.items.contains { $0.url.path == "/" && $0.drive?.category == .startup } && model.items.last?.isNetwork == store.showNetwork
        w.shownBrowser.viewMode = .list
        let list = model.grouping == .none && w.focusedBrowser.viewMode == .icons
        w.shownBrowser.viewMode = .icons
        let regrouped = model.grouping == .kind
        model.sortKey = .size; model.viewMode = .tree
        let copy = BrowserModel(directory: root, autoLoad: false)
        copy.copyViewOptions(from: w.focusedBrowser)
        let copied = copy.drives.viewMode == .tree && copy.drives.sortKey == .size && copy.viewMode == .icons
        Unit.check("CP-04", starts && listed && list && regrouped && copied, [starts, listed, list, regrouped, copied])

        // File commands reach what is inside a drive, but never a drive.
        let top = URL(fileURLWithPath: "/", isDirectory: true)
        guard let startup = model.items.first(where: { $0.url.path == top.path })?.url else { return Unit.check("CP-05", false) }
        model.selection = [startup]
        let onDrive = FileCommandState(w)
        let safe = !onDrive.actOnFiles && onDrive.changeView && !onDrive.changeFolder && w.selectedFiles.isEmpty
        model.setExpanded(startup, true)
        let opened = await Unit.settle { model.treeRows.contains { $0.item.url.path == "/Users" } }
        guard let inside = model.treeRows.first(where: { $0.item.url.path == "/Users" })?.item.url else { return Unit.check("CP-05", false, "tree") }
        model.selection = [startup, inside]
        let mixed = w.selectedFiles.isEmpty
        model.selection = [inside]
        let onFile = FileCommandState(w)
        let reaches = onFile.files.map(\.path) == ["/Users"] && onFile.drive == nil && w.canOpenInTools && w.currentToolFolder.path == "/Users"
        Unit.check("CP-05", safe && opened && mixed && reaches, [safe, opened, mixed, reaches])
        // With a drive and a file, drive commands don't take the file for a drive.
        model.selection = [inside, startup]
        w.driveSelection = PeekState(urls: [inside, startup], index: 0)
        let neither = w.selectedDrive == nil && w.selectedDrives.isEmpty && w.selectedFiles.isEmpty
        model.selection = [inside]
        w.driveSelection = PeekState(urls: [inside], index: 0)
        let shares = FileShareTargets.toolbar(in: w).map(\.path)
        // A drive with a new path that the page hasn't listed yet.
        model.selection = [URL(fileURLWithPath: "/Volumes/Just Renamed")]
        let renamedDrive = w.selectedFiles.isEmpty
        model.selection = [inside]
        w.driveSelection = nil
        Unit.check("CP-10", neither && renamedDrive && shares == FileShareTargets.files([inside]).map(\.path), [neither, renamedDrive, shares] as [Any])

        if let network = model.items.first(where: \.isNetwork)?.url {
            w.open([network], in: model)
            Unit.check("CP-06", w.showConnectServer && w.selection == .computer && !BrowserModel.previewable(model.items).contains(network))
            w.showConnectServer = false
        }

        // The page on screen, in each view: End selects the last entry, Home the first, and Quick Look follows.
        for mode in ViewMode.allCases {
            model.selection = []; model.sortKey = .name; model.viewMode = mode
            let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            panel.contentView = NSHostingView(rootView: ComputerDrivesView(model: model, paneIndex: 0)
                .environmentObject(w).environmentObject(store).environmentObject(FolderStats()))
            panel.contentView?.layoutSubtreeIfNeeded()
            try? await Task.sleep(nanoseconds: 500_000_000)
            func press(_ text: String, _ code: UInt16) async {
                panel.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                 windowNumber: panel.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: text,
                                                 isARepeat: false, keyCode: code)!)
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            await press("\u{F72B}", 119)
            let last = model.selection == Set(model.visibleItems.suffix(1).map(\.url))
            await press("\u{F729}", 115)
            let first = model.selection == Set(model.visibleItems.prefix(1).map(\.url)) && w.driveSelection?.url == model.visibleItems.first?.url
            Unit.check("CP-07 \(mode.rawValue)", last && first, [last, first, model.selection.map(\.path)] as [Any])
            panel.contentView = nil
            try? await Task.sleep(nanoseconds: 50_000_000)
        }

        // The icons have the size set for folders, up to the largest.
        model.viewMode = .icons
        let sizeBefore = store.iconSizeStep
        var heights: [CGFloat] = []
        for size in [0, 3, 5, 6] {
            store.iconSizeStep = size
            let page = NSHostingView(rootView: VStack(spacing: 0) { ComputerDrivesView(model: model, paneIndex: 0); ComputerStatusBar(model: model) }
                .environmentObject(w).environmentObject(store).environmentObject(FolderStats()))
            let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            panel.contentView = page
            page.layoutSubtreeIfNeeded()
            try? await Task.sleep(nanoseconds: 500_000_000)
            func scroll(_ view: NSView) -> NSScrollView? { view as? NSScrollView ?? view.subviews.lazy.compactMap(scroll).first }
            heights.append(scroll(page)?.documentView?.frame.height ?? 0)
            panel.contentView = nil
        }
        store.iconSizeStep = sizeBefore
        Unit.check("CP-12", heights[0] > 0 && zip(heights, heights.dropFirst()).allSatisfy { $0 < $1 }, heights)

        // Renaming: a drive that allows it, or one item inside a drive.
        model.viewMode = .tree
        await model.reload()
        _ = await Unit.settle { model.treeRows.contains { $0.item.url == inside } }
        let listedDrive = model.items.first { $0.url == startup }?.drive
        model.selection = [startup]
        let asked = w.itemToRename?.drive == (listedDrive?.canRename == true ? listedDrive : nil) && FileCommandState(w).rename == listedDrive?.canRename
        model.selection = [inside]
        let single = w.itemToRename?.url.path == "/Users"
        model.selection = [startup, inside]
        let several = w.itemToRename == nil
        model.selection = Set(model.items.filter(\.isNetwork).map(\.url))
        let network = w.itemToRename == nil
        let badNames = ["", "  ", "a/b", "a:b"].allSatisfy { name in
            // A folder that isn't there, so that nothing could be renamed.
            Unit.error { try ComputerVolumeItem.rename(root.appendingPathComponent("no drive"), to: name) }.map { "\($0)" } == "\(FileOpsError.invalidName)"
        }
        // Never call `rename` here: without this check it would rename a real drive.
        let known = [ComputerVolumeItem.isDrive(startup, uuid: listedDrive?.uuid), ComputerVolumeItem.isDrive(startup, uuid: "another drive"),
                     ComputerVolumeItem.isDrive(root, uuid: nil), ComputerVolumeItem.isDrive(root.appendingPathComponent("gone"), uuid: nil)]
        Unit.check("CP-11", known == [true, false, false, false], known)
        Unit.check("CP-08", asked && single && several && network && badNames, [asked, single, several, network, badNames])
        w.selection = .home

        // A renamed drive has another path. Two folders stand in for it here.
        let before = try folder("Old Drive", in: root), after = try folder("New Drive", in: root)
        for drive in [before, after] { try file("doc.txt", in: folder("Sub", in: drive)) }
        let sub = before.appendingPathComponent("Sub"), newSub = after.appendingPathComponent("Sub")
        w.openFolder(before); w.openFolder(sub)
        _ = await Unit.settle { !w.focusedBrowser.items.isEmpty }
        w.focusedBrowser.selection = Set(w.focusedBrowser.items.map(\.url))
        w.recordUndo([FileJournalEntry(from: sub.appendingPathComponent("a.txt"), to: sub.appendingPathComponent("doc.txt"))], message: "")
        store.toggleBookmark(before)
        store.driveMoved(from: before, to: after)
        // The new listing drops what it doesn't have from the selection, so wait for it.
        _ = await Unit.settle { w.focusedBrowser.items.map { path($0.url) } == [path(newSub.appendingPathComponent("doc.txt"))] }
        await w.focusedBrowser.reload()
        let tab = path(w.focusedBrowser.directory) == path(newSub) && w.focusedBrowser.backStack.last.map(path) == path(after)
        let chosen = w.focusedBrowser.selection.map(path) == [path(newSub.appendingPathComponent("doc.txt"))]
        let undo = w.undoSteps.last?.first.map { path($0.from) } == path(newSub.appendingPathComponent("a.txt"))
        let saved = store.isBookmarked(after) && !store.isBookmarked(before) && store.persistedTabs.contains { $0.path == newSub.standardizedFileURL.path }
        let similar = URL(fileURLWithPath: "/Volumes/Old 2/a").moved(from: "/Volumes/Old", to: "/Volumes/New").path == "/Volumes/Old 2/a"
        store.toggleBookmark(after)
        Unit.check("CP-09", tab && chosen && undo && saved && similar, [tab, chosen, undo, saved, similar])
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

    static func inspector() {
        typealias Width = InspectorWidth
        let ends = [100, 300, 5000].map { Width.clamp($0) }
        Unit.check("IW-01", ends == [240, 300, 560], ends)
        // The files keep 360 points, but the usual width always fits.
        let limits = [420, 800, 2000].map { Width.limit(in: $0) }
        Unit.check("IW-02", limits == [268, 440, 560] && Width.clamp(500, limit: limits[1]) == 440, limits)

        var status = MacStatus()
        status.battery = nil
        status.memoryUsed = 8 << 30
        status.uptime = 90_000
        let desktop = ComputerInspector.rows(status)
        status.battery = 80
        let laptop = ComputerInspector.rows(status)
        Unit.check("IW-03", !desktop.contains { $0.label == "Battery" } && laptop.first { $0.label == "Battery" }?.value.hasPrefix("80%") == true
            && desktop.contains { $0.label == "Uptime" } && desktop.contains { $0.label == "Model identifier" }, laptop.map { "\($0.label): \($0.value)" })
        Unit.check("IW-04", !ComputerInspector.rows(nil).contains { ["Memory in use", "Battery", "Uptime"].contains($0.label) })
    }

    /// The arrows go on working in the gallery, whatever had the keyboard before.
    @MainActor static func galleryKeys(_ store: AppStore, in root: URL) async throws {
        let tag = "fp-\(UUID().uuidString)"
        // Quick Look shows the first three, in views that take the keyboard along when they are replaced.
        for name in ["1.rtf", "2.rtf", "3.rtf"] { try file(name, in: root, "{\\rtf1 text}") }
        for name in ["4.txt", "5.txt"] { try file(name, in: root) }
        let w = await window(store, at: root), front = Keyboard.window
        defer { Keyboard.window = front; UserDefaults.standard.removeObject(forKey: "tagResultsViewMode") }
        func pause(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }
        func show(_ view: some View) async -> NSWindow {
            let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            panel.contentView = NSHostingView(rootView: view.environmentObject(w).environmentObject(store).environmentObject(FolderStats()))
            panel.contentView?.layoutSubtreeIfNeeded()
            Keyboard.window = { [weak panel] in panel }
            await pause(0.5)
            return panel
        }
        func press(_ text: String, _ code: UInt16, _ modifiers: NSEvent.ModifierFlags = [], in panel: NSWindow) async {
            panel.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: panel.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: text,
                                             isARepeat: false, keyCode: code)!)
            await pause(0.3)
        }
        func right(_ panel: NSWindow) async { await press("\u{F703}", 124, in: panel) }
        func find(_ view: NSView?, _ matches: @escaping (NSView) -> Bool) -> NSView? {
            guard let view else { return nil }
            return matches(view) ? view : view.subviews.lazy.compactMap { find($0, matches) }.first
        }
        func selected(_ browser: BrowserModel) -> [String] { names(browser.selection) }
        /// Selects the first item, gives the keyboard to its preview, and presses the right arrow twice.
        func leavePreview(_ browser: BrowserModel, _ panel: NSWindow) async -> (Bool, [String]) {
            browser.selection = [browser.items[0].url]
            // Not the text of the item shown before, which is about to go.
            await pause(0.5)
            let isText = { (view: NSView) in (view as? NSTextView)?.isEditable == false }
            _ = await Unit.settle { find(panel.contentView, isText) != nil }
            let took = find(panel.contentView, isText).map { panel.makeFirstResponder($0) } ?? false
            await pause(0.2)
            await right(panel)
            let first = selected(browser)
            await right(panel)
            return (took, first + selected(browser))
        }

        // The table had the keyboard and is gone.
        let browser = w.focusedBrowser
        for mode in [ViewMode.tree] {
            browser.viewMode = mode
            let panel = await show(BrowserPane(browser: browser, paneIndex: 0))
            browser.selection = [browser.items[0].url]
            let took = find(panel.contentView) { $0 is NSTableView }.map { panel.makeFirstResponder($0) } ?? false
            browser.viewMode = .gallery
            await pause(0.4)
            await right(panel)
            Unit.check("GV-05 \(mode)", took && selected(browser) == ["2.rtf"], [took, selected(browser)] as [Any])
            panel.contentView = nil
        }

        // The list has cards, and the keyboard stays with the pane.
        browser.viewMode = .list
        browser.selection = []
        let cards = await show(BrowserPane(browser: browser, paneIndex: 0))
        await press("\u{F701}", 125, in: cards)
        await press("\u{F701}", 125, in: cards)
        Unit.check("LC-01", find(cards.contentView) { $0 is NSTableView } == nil && selected(browser) == ["2.rtf"], selected(browser))
        cards.contentView = nil
        browser.viewMode = .gallery

        // So is the preview that was clicked.
        var panel = await show(BrowserPane(browser: browser, paneIndex: 0))
        let (took, reached) = await leavePreview(browser, panel)
        Unit.check("GV-06", took && reached == ["2.rtf", "3.rtf"], [took, reached] as [Any])

        // The tag field keeps what is typed in it; Escape gives the keyboard back.
        browser.selection = [browser.items[0].url]
        await pause(0.5)
        let isField = { (view: NSView) in (view as? NSTextField)?.isEditable == true }
        _ = await Unit.settle { find(panel.contentView, isField) != nil }
        let field = find(panel.contentView, isField) as? NSTextField
        let typing = field.map { panel.makeFirstResponder($0) } ?? false
        await pause(0.2)
        await press("5", 23, in: panel)
        await press(" ", 49, in: panel)
        let text = field?.stringValue
        await press("\u{7F}", 51, .command, in: panel)
        let kept = selected(browser) == ["1.rtf"] && exists("1.rtf", in: root) && w.peekState == nil && w.sheet == nil
        await press("\u{1B}", 53, in: panel)
        await right(panel)
        Unit.check("GV-07", typing && text == "5 " && kept && selected(browser) == ["2.rtf"], [typing, text as Any, kept, selected(browser)] as [Any])
        panel.contentView = nil

        // The gallery of a tag page as well.
        let urls = browser.items.map(\.url)
        for url in urls { try FinderTag.set(FinderTagDefinition(name: tag, colorIndex: nil), enabled: true, on: url) }
        await FinderTagCatalog.shared.registerURLs(urls)
        UserDefaults.standard.set(ViewMode.gallery.rawValue, forKey: "tagResultsViewMode")
        w.selection = .tag(tag)
        panel = await show(TagResultsView(tagName: tag))
        _ = await Unit.settle { w.tagged.items.count == 5 }
        let (tookTagged, tagged) = await leavePreview(w.tagged, panel)
        Unit.check("GV-08", tookTagged && tagged == ["2.rtf", "3.rtf"], [tookTagged, tagged] as [Any])
        panel.contentView = nil
        w.selection = .home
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
        let expected: [(ViewMode, [(String, UInt16)], [String])] = [
            (.list, [down, down, up], ["item 1.txt", "item 2.txt", "item 1.txt"]),
            (.tree, [down, down, up], ["item 1.txt", "item 2.txt", "item 1.txt"]),
            (.columns, [down, down, up, end], ["item 1.txt", "item 2.txt", "item 1.txt", "item 5.txt"]),
            (.icons, [right, right, left, end], ["item 1.txt", "item 2.txt", "item 1.txt", "item 5.txt"]),
            (.gallery, [right, down, right, left], ["item 2.txt", "item 2.txt", "item 3.txt", "item 2.txt"]),
        ]
        let native = store.nativeQuickPreview
        defer { store.nativeQuickPreview = native; UserDefaults.standard.removeObject(forKey: "tagResultsViewMode") }
        for (mode, keys, wanted) in expected {
            UserDefaults.standard.set(mode.rawValue, forKey: "tagResultsViewMode")
            store.nativeQuickPreview = false
            w.tagged.selection = []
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
            if mode == .list { Unit.check("TV-27", table(in: panel.contentView) == nil) }
            if mode == .tree, let table = table(in: panel.contentView) {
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
        try await tagColumns(w, store, in: root)
        try await tagFolders(w, store, in: root)
        try await tagPanes(store, in: folder("panes", in: root))
        w.tagSelection = PeekState(urls: urls, index: 0)
        w.selection = .home
        Unit.check("TV-04", !w.canQuickLook)
    }

    /// The tree of a tag sorts and chooses its columns like the tree of a folder.
    @MainActor static func tagColumns(_ w: WindowState, _ store: AppStore, in root: URL) async throws {
        ListColumns.tagged.reset()
        defer { ListColumns.tagged.reset() }
        let tag = "fp-\(UUID().uuidString)"
        let big = try file("big.txt", in: folder("place a", in: root), String(repeating: "x", count: 50_000))
        let small = try file("small.txt", in: folder("place b", in: root), "x")
        let comment = try PropertyListSerialization.data(fromPropertyList: "Final version", format: .binary, options: 0)
        _ = comment.withUnsafeBytes { setxattr(small.path, "com.apple.metadata:kMDItemFinderComment", $0.baseAddress, comment.count, 0, 0) }
        for url in [big, small] { try FinderTag.set(FinderTagDefinition(name: tag, colorIndex: nil), enabled: true, on: url) }
        await FinderTagCatalog.shared.registerURLs([big, small])
        let panel = await tagPanel(tag, .tree, w, store), page = w.tagged
        page.sort(by: .name, ascending: true)
        func table(in view: NSView?) -> NSTableView? { view as? NSTableView ?? view?.subviews.lazy.compactMap { table(in: $0) }.first }
        guard let table = table(in: panel.contentView) else { return Unit.check("TV-22", false, "no table") }
        func titles() -> [String] { table.tableColumns.filter { !$0.isHidden }.map(\.title) }
        let first = titles()
        var got: [Bool] = []
        for (title, key, order) in [("Size", SortKey.size, ["big.txt", "small.txt"]), ("Size", .size, ["small.txt", "big.txt"]),
                                    ("Location", .location, ["big.txt", "small.txt"]), ("Location", .location, ["small.txt", "big.txt"])] {
            if let next = table.tableColumns.first(where: { $0.title == title })?.sortDescriptorPrototype {
                let current = table.sortDescriptors.first
                table.sortDescriptors = [current?.key == next.key ? current?.reversedSortDescriptor as? NSSortDescriptor ?? next : next]
            }
            got.append(await Unit.settle(3) { page.sortKey == key && page.items.map(\.url.lastPathComponent) == order })
        }
        Unit.check("TV-22", first == ["Name", "Location", "Kind", "Date Modified", "Size"] && got == [true, true, true, true], [first, got] as [Any])

        if let header = table.headerView,
           let event = NSEvent.mouseEvent(with: .rightMouseDown, location: header.convert(NSPoint(x: header.bounds.midX, y: header.bounds.midY), to: nil),
                                          modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                                          context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
            for title in ["Comments", "Kind"] {
                guard let menu = header.menu(for: event) else { continue }
                menu.delegate?.menuNeedsUpdate?(menu)
                if let index = menu.items.firstIndex(where: { $0.title == title }) { menu.performActionForItem(at: index) }
            }
        }
        let chosen = await Unit.settle(3) { titles() == ["Name", "Location", "Date Modified", "Size", "Comments"] }
        let read = await Unit.settle(3) { page.items.contains { $0.comments == "Final version" } }
        let apart = ListColumns.files.shown == ListColumns.standard
        Unit.check("TV-23", chosen && read && apart, [titles(), read, apart] as [Any])
        page.sort(by: .name, ascending: true)
        panel.contentView = nil
    }

    /// The tree and the columns of a tag page lead into its folders.
    @MainActor static func tagFolders(_ w: WindowState, _ store: AppStore, in root: URL) async throws {
        let tag = "fp-\(UUID().uuidString)"
        let box = try folder("box", in: root).standardizedFileURL
        let inner = try file("inner.txt", in: box).standardizedFileURL, plain = try file("plain.txt", in: box).standardizedFileURL
        let other = try file("other.txt", in: root).standardizedFileURL
        for url in [box, inner, other] { try FinderTag.set(FinderTagDefinition(name: tag, colorIndex: nil), enabled: true, on: url) }
        await FinderTagCatalog.shared.registerURLs([box, inner, other])
        var panel = await tagPanel(tag, .tree, w, store)
        let page = w.tagged
        func rows() -> [String] { page.treeRows.map { "\($0.depth) \($0.item.url.lastPathComponent)" } }
        let closed = await Unit.settle(3) { rows() == ["0 box", "0 inner.txt", "0 other.txt"] }
        guard let listedBox = page.items.first(where: \.isBrowsable)?.url else { return Unit.check("TV-24", false, rows()) }
        page.setExpanded(listedBox, true)
        // A tagged item inside an open folder has one line, not two.
        let open = await Unit.settle(3) { rows() == ["0 box", "1 inner.txt", "1 plain.txt", "0 other.txt"] }, opened = rows()
        page.setExpanded(listedBox, false)
        let again = await Unit.settle(3) { rows() == ["0 box", "0 inner.txt", "0 other.txt"] }
        Unit.check("TV-24", closed && open && again, [closed, open, again, opened] as [Any])
        panel.contentView = nil

        panel = await tagPanel(tag, .columns, w, store)
        func press(_ text: String, _ code: UInt16) async {
            panel.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: panel.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: text,
                                             isARepeat: false, keyCode: code)!)
            try? await Task.sleep(nanoseconds: 400_000_000)
        }
        await press("\u{F701}", 125); await press("\u{F703}", 124); await press("\u{F701}", 125)
        let deeper = w.selectedFiles.map(\.lastPathComponent) == ["plain.txt"] && w.tagSelection?.urls.map(\.lastPathComponent) == ["inner.txt", "plain.txt"]
        await page.reload()
        let kept = w.selectedFiles.map(\.lastPathComponent) == ["plain.txt"]
        Unit.check("TV-25", deeper && kept && !page.lists(plain) && page.lists(inner), [w.selectedFiles, w.tagSelection as Any, kept] as [Any])

        page.viewMode = .gallery
        let saved = await Unit.settle(3) { UserDefaults.standard.string(forKey: "tagResultsViewMode") == "gallery" }
        let old = ["standardIcons", "icons", "list", "detailedList", "gallery", "tree"].map { ViewMode(savedForTags: $0) }
        Unit.check("TV-26", saved && old == [.icons, .icons, .list, .list, .gallery, .tree] && FileCommandState(w).changeView, [saved, old] as [Any])
        panel.contentView = nil
    }

    /// A tag in one of several panes, with folders and the inspector beside it.
    @MainActor static func tagPanes(_ store: AppStore, in root: URL) async throws {
        let tag = "fp-\(UUID().uuidString)", other = "fp-\(UUID().uuidString)"
        let left = try folder("left", in: root), right = try folder("right", in: root)
        let marked = try file("marked.txt", in: left).standardizedFileURL
        try file("plain.txt", in: right)
        try FinderTag.set(FinderTagDefinition(name: tag, colorIndex: nil), enabled: true, on: marked)
        await FinderTagCatalog.shared.registerURLs([marked])
        UserDefaults.standard.set(ViewMode.list.rawValue, forKey: "tagResultsViewMode")
        let layouts = store.savedLayouts
        defer { store.savedLayouts = layouts; store.persistedTabs = [] }
        func shown(_ w: WindowState) -> [String] {
            (0..<w.paneLayout.paneCount).map { w.tagPaneIndex == $0 ? w.activeTab?.tagName ?? "" : w.browser(at: $0).showsComputer ? "computer" : path(w.browser(at: $0).directory) }
        }
        let w = await window(store, at: left), tab = w.activeTab!
        w.selection = .tag(tag)
        w.setPaneLayout(.dualHorizontal)
        let split = w.showsTag && shown(w) == [tag, path(left)] && tab.title == tag
        w.focusedPaneIndex = 1
        let folder = w.isBrowsingFolder && !w.showsTag && w.tagPaneIndex == 0 && w.shownBrowser === tab.extraPanes[0]
        w.openFolder(right)
        w.focusedBrowser.selection = [right.appendingPathComponent("plain.txt")]
        // A tag is no folder: nothing is copied to it, or compared with it.
        let blocked = !w.canUseOtherPane && !w.canCompareFolders && shown(w) == [tag, path(right)]
        w.focusedPaneIndex = 0
        let focused = w.selection == .tag(tag) && w.shownBrowser === w.tagged && !w.canCompareFolders
        let restored = TabModel(persisted: tab.persisted)
        let restores = restored.tagName == tag && restored.tagPane == 0 && restored.focusedTag == tag
        Unit.check("TGP-01", split && folder && blocked && focused && restores, [split, folder, blocked, focused, restores])

        w.saveCurrentLayout(named: "tag")
        w.swapPanes()
        let swapped = shown(w) == [path(right), tag] && w.isBrowsingFolder && w.focusedPaneIndex == 0
        w.focusedPaneIndex = 1
        w.selection = .tag(other)
        let replaced = shown(w) == [path(right), other]
        w.focusedPaneIndex = 0
        w.selection = .tag(other)
        let goesThere = w.focusedPaneIndex == 1 && shown(w) == [path(right), other]
        w.focusedPaneIndex = 0
        w.selection = .tag(tag)
        let moved = shown(w) == [tag, path(left)] && w.focusedPaneIndex == 0
        w.openFolder(right)
        let closed = shown(w) == [path(right), path(left)] && tab.tagName == nil
        w.goBack()
        let back = shown(w) == [tag, path(left)] && w.selection == .tag(tag)
        w.selection = .computer
        let computer = shown(w) == ["computer", path(left)]
        w.openFolder(right)
        w.toggleComparison()
        let comparing = w.comparison != nil
        w.selection = .tag(tag)
        let ended = comparing && w.comparison == nil
        w.setPaneLayout(.single)
        let one = shown(w) == [tag] && w.showsTag
        w.openFolder(left)
        if let layout = store.savedLayouts.last { w.applySavedLayout(layout) }
        let applied = await Unit.settle(3) { shown(w) == [tag, path(right)] && w.showsTag }
        let steps = [swapped, replaced, goesThere, moved, closed, back, computer, ended, one, applied]
        Unit.check("TGP-02", steps.allSatisfy { $0 }, steps)

        // On screen: both panes and the inspector. Tree has a table to measure, unlike the list.
        UserDefaults.standard.set(ViewMode.tree.rawValue, forKey: "tagResultsViewMode")
        defer { UserDefaults.standard.removeObject(forKey: "tagResultsViewMode") }
        w.setPaneLayout(.single)
        let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.contentView = NSHostingView(rootView: BrowserContainerView().environmentObject(w).environmentObject(store).environmentObject(FolderStats()))
        func tables(_ view: NSView?) -> [NSTableView] {
            guard let view else { return [] }
            return (view as? NSTableView).map { [$0] } ?? view.subviews.flatMap(tables)
        }
        w.browser(at: 1).viewMode = .tree
        let alone = await Unit.settle(4) { tables(panel.contentView).map(\.numberOfRows) == [1] }
        w.tagged.selection = [w.tagged.items.first?.url ?? marked]
        w.setPaneLayout(.dualHorizontal)
        let both = await Unit.settle(4) { tables(panel.contentView).map(\.numberOfRows) == [1, 1] && w.browser(at: 1).items.map(\.name) == ["plain.txt"] }
        try? await Task.sleep(for: .milliseconds(300))
        let selected = w.selectedFiles.map(\.lastPathComponent) == ["marked.txt"] && w.tagSelection?.url?.lastPathComponent == "marked.txt" && w.canUseOtherPane
        let wide = tables(panel.contentView).first?.enclosingScrollView?.frame.width ?? 0
        w.showPreview = true
        let inspector = await Unit.settle(4) { (tables(panel.contentView).first?.enclosingScrollView?.frame.width ?? wide) < wide - 60 }
        w.copyToOtherPane(move: false)
        let copied = await Unit.settle(4) { exists("marked.txt", in: right) }
        Unit.check("TGP-03", alone && both && selected && inspector && copied, [alone, both, selected, inspector, copied])
        w.showPreview = false
        w.selection = .home
        w.tagged.selection = []
        panel.contentView = nil
    }

    /// What a right-click does to the selection, in each view, as measured in Finder.
    @MainActor static func contextClick(_ store: AppStore, in root: URL) async throws {
        for name in ["a.txt", "b.txt", "c.txt", "d.txt"] { try file(name, in: root) }
        try folder("sub", in: root)
        let w = await window(store, at: root), browser = w.focusedBrowser
        let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.contentView = NSHostingView(rootView: BrowserContainerView().environmentObject(w).environmentObject(store).environmentObject(FolderStats()))
        defer { panel.contentView = nil }
        func url(_ name: String) -> URL { browser.items.first { $0.name == name }!.url }
        func selected() -> [String] { browser.selection.map(\.lastPathComponent).sorted() }
        func source(_ name: String) -> DragSourceView? {
            DragSourceView.live.allObjects.first { $0.window === panel && $0.browser === browser && $0.url == url(name) && $0.bounds.width > 0 }
        }
        func picture() -> Data? {
            guard let view = panel.contentView, let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
            view.cacheDisplay(in: view.bounds, to: image)
            return image.tiffRepresentation
        }
        /// The selection while the menu of the item is open.
        func open(_ name: String, _ flags: NSEvent.ModifierFlags = [], type: NSEvent.EventType = .rightMouseDown) async -> [String] {
            guard let source = source(name),
                  let event = NSEvent.mouseEvent(with: type, location: source.convert(NSPoint(x: source.bounds.midX, y: source.bounds.midY), to: nil),
                                                 modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                                                 context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return ["no event"] }
            ContextClickView.menuOpened(by: event)
            try? await Task.sleep(for: .milliseconds(150))
            return selected()
        }
        func select(_ names: [String]) async {
            browser.selection = Set(names.map(url))
            browser.anchor = names.last.map(url)
            try? await Task.sleep(for: .milliseconds(400))
        }
        for (id, mode) in [("CC-01", ViewMode.icons), ("CC-02", .gallery)] {
            browser.viewMode = mode
            guard await Unit.settle(4, { source("d.txt") != nil && source("sub") != nil }) else { Unit.check(id, false, "no items"); continue }
            try? await Task.sleep(for: .milliseconds(300))
            await select([])
            var got = [await open("a.txt")]
            ContextClickView.menuClosed()
            got.append(selected())
            await select(["b.txt", "c.txt"])
            got.append(await open("c.txt"))
            got.append(await open("d.txt", .command))
            got.append(await open("sub", .control, type: .leftMouseDown))
            await select(["a.txt", "b.txt"])
            got.append(await open("d.txt", .shift))
            await select(["a.txt", "b.txt"])
            // A plain click opens no menu of an item.
            got.append(await open("d.txt", type: .leftMouseDown))
            ContextClickView.menuClosed()
            Unit.check(id, got == [["a.txt"], ["a.txt"], ["b.txt", "c.txt"], ["b.txt", "c.txt"], ["sub"], ["d.txt"], ["a.txt", "b.txt"]], got)
        }
        for (id, mode) in [("CC-03", ViewMode.list), ("CC-04", .columns)] {
            browser.viewMode = mode
            guard await Unit.settle(4, { source("d.txt") != nil && source("sub") != nil }) else { Unit.check(id, false, "no items"); continue }
            await select(["b.txt", "c.txt"])
            try? await Task.sleep(for: .milliseconds(500))
            let before = picture()
            let other = await open("d.txt"), outlined = picture()
            ContextClickView.menuClosed()
            try? await Task.sleep(for: .milliseconds(150))
            let after = picture()
            let inside = await open("c.txt"), plain = picture()
            ContextClickView.menuClosed()
            let kept = other == ["b.txt", "c.txt"] && inside == other && selected() == other
            let marks = before != nil && outlined != before && after == before && plain == before
            Unit.check(id, kept && marks, [other, inside, [outlined != before, after == before, plain == before]] as [Any])
        }
    }

    /// A tag page in a window that is never shown.
    @MainActor static func tagPanel(_ tag: String, _ mode: ViewMode, _ w: WindowState, _ store: AppStore) async -> NSWindow {
        UserDefaults.standard.set(mode.rawValue, forKey: "tagResultsViewMode")
        w.selection = .tag(tag)
        // Kept by the page, as in a folder.
        w.tagged.selection = []
        let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.contentView = NSHostingView(rootView: VStack(spacing: 0) { TagResultsView(tagName: tag); TagStatusBar(browser: w.tagged) }
            .environmentObject(w).environmentObject(store).environmentObject(FolderStats()))
        panel.contentView?.layoutSubtreeIfNeeded()
        _ = await Unit.settle { !w.tagged.items.isEmpty }
        try? await Task.sleep(nanoseconds: 300_000_000)
        return panel
    }

    /// Selecting and changing the files of a tag page, as in a folder.
    @MainActor static func tagFiles(_ store: AppStore, in root: URL) async throws {
        let tag = "fp-\(UUID().uuidString)", second = "fp-second-\(UUID().uuidString)"
        let one = try folder("one", in: root), two = try folder("two", in: root)
        let sub = try folder("sub", in: one), a = try file("a.txt", in: one), b = try file("b.txt", in: two), c = try file("c.txt", in: two)
        let plain = try file("plain.txt", in: one)
        for url in [sub, a, b, c] { try FinderTag.set(FinderTagDefinition(name: tag, colorIndex: nil), enabled: true, on: url) }
        try FinderTag.set(FinderTagDefinition(name: second, colorIndex: 3), enabled: true, on: a)
        await FinderTagCatalog.shared.registerURLs([sub, a, b, c])
        let w = await window(store, at: one)
        defer { UserDefaults.standard.removeObject(forKey: "tagResultsViewMode") }
        let panel = await tagPanel(tag, .list, w, store)
        let page = w.tagged
        func names(_ urls: [URL]) -> [String] { urls.map(\.lastPathComponent) }
        func listed() -> [String] { page.items.map(\.url.lastPathComponent) }
        func item(_ name: String) -> FileItem { page.items.first { $0.url.lastPathComponent == name }! }
        Unit.check("TV-06", listed() == ["sub", "a.txt", "b.txt", "c.txt"] && Set(item("a.txt").tags) == [tag, second] && item("b.txt").tags == [tag],
                   [listed(), page.items.map(\.tags)] as [Any])

        page.click(item("a.txt"), flags: [])
        page.click(item("c.txt"), flags: .shift)
        let range = names(w.selectedFiles)
        page.click(item("sub"), flags: .command)
        page.click(item("a.txt"), flags: .command)
        page.click(item("a.txt"), flags: .command)
        page.click(item("c.txt"), flags: .shift)
        page.click(item("b.txt"), flags: .shift)
        let shorter = names(w.selectedFiles)
        page.click(item("a.txt"), flags: [])
        page.click(item("c.txt"), flags: .shift)
        page.click(item("b.txt"), flags: .command)
        let removed = names(w.selectedFiles)
        page.click(item("sub"), flags: .command)
        let added = names(w.selectedFiles)
        page.click(item("b.txt"), flags: [])
        let alone = names(w.selectedFiles)
        Unit.check("TV-07", range == ["a.txt", "b.txt", "c.txt"] && shorter == ["sub", "a.txt", "b.txt"] && removed == ["a.txt", "c.txt"] && added == ["sub", "a.txt", "c.txt"] && alone == ["b.txt"],
                   [range, shorter, removed, added, alone])

        func press(_ text: String, _ code: UInt16, _ modifiers: NSEvent.ModifierFlags = []) async {
            panel.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: panel.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: text,
                                             isARepeat: false, keyCode: code)!)
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        await press("\u{F701}", 125, .shift)
        let extended = names(w.selectedFiles)
        await press("\u{1B}", 53)
        let cleared = w.selectedFiles.isEmpty && w.tagSelection == nil && !FileCommandState(w).actOnFiles
        await press("a", 0)
        let typed = names(w.selectedFiles)
        EditCommand.selectAll.run(w)
        try? await Task.sleep(nanoseconds: 100_000_000)
        let all = names(w.selectedFiles), can = FileCommandState(w)
        await press("\r", 36)
        var batch = false
        if case .batchRename(let urls) = w.sheet { batch = urls.count == 4 }
        w.sheet = nil
        Unit.check("TV-08", extended == ["b.txt", "c.txt"] && cleared && typed == ["a.txt"] && all == listed() && can.actOnFiles && !can.changeFolder && batch,
                   [extended, cleared, typed, all, batch] as [Any])
        let share = FileShareTargets.toolbar(in: w)
        w.showSearch = true
        let hidden = w.selectedFiles.isEmpty && FileShareTargets.toolbar(in: w).isEmpty
        w.showSearch = false
        Unit.check("TV-09", share.count == 4 && hidden, [share, hidden] as [Any])

        // The page follows renaming and copying at once, without waiting for Spotlight.
        w.rename(b, to: "z.txt")
        let renamed = await Unit.settle { listed() == ["sub", "a.txt", "c.txt", "z.txt"] && names(w.selectedFiles) == ["z.txt"] }
        w.undoLast()
        let undone = await Unit.settle { listed() == ["sub", "a.txt", "b.txt", "c.txt"] }
        w.duplicate([a])
        let copied = await Unit.settle { listed().count == 5 && w.selectedFiles.count == 1 && w.selectedFiles[0].lastPathComponent != "a.txt" }
        w.duplicate([plain])
        try? await Task.sleep(nanoseconds: 500_000_000)
        Unit.check("TV-10", renamed && undone && copied && listed().count == 5, [renamed, undone, copied, listed()] as [Any])

        // What is inside a tagged folder follows it at once; a page behind a tag has no say in the order.
        let nested = try file("nested.txt", in: sub)
        try FinderTag.set(FinderTagDefinition(name: tag, colorIndex: nil), enabled: true, on: nested)
        page.showTagged(tag, [nested])
        _ = await Unit.settle { listed().contains("nested.txt") }
        w.rename(sub, to: "sub 2")
        let along = await Unit.settle { page.items.contains { $0.url.path.hasSuffix("/sub 2/nested.txt") } }
        w.undoLast()
        _ = await Unit.settle { listed().contains("sub") }
        try fm.removeItem(at: nested)
        await page.reload()
        page.sortAscending = false
        _ = await Unit.settle { listed().last != "c.txt" }
        let files = page.items.filter { !$0.isBrowsable }.map(\.url), ordered = w.shownOrder(files.shuffled()) == files
        page.sortAscending = true
        _ = await Unit.settle { listed().last == "c.txt" }
        Unit.check("TV-15", along && ordered, [along, ordered, listed()] as [Any])

        if #available(macOS 14.4, *) {
            func menu(_ urls: [URL], _ browser: BrowserModel) -> NSMenu {
                let menu = NSHostingMenu(rootView: ItemContextMenu(urls: urls, browser: browser).environmentObject(w).environmentObject(store))
                menu.update()
                return menu
            }
            func same(_ urls: [URL], _ extra: [String]) -> Bool {
                let folder = menu(urls, w.focusedBrowser).items.map(\.title), tagged = menu(urls, page).items.map(\.title)
                return tagged == folder + extra
            }
            let remove = "Remove “\(tag)” Tag"
            // Icons are renamed in place, without the dots after the command.
            w.focusedBrowser.viewMode = page.viewMode
            Unit.check("TV-11", same([a], ["Show in Folder", remove]) && same([sub], ["Show in Folder", remove]) && same([a, b], [remove]),
                       menu([a], page).items.map(\.title))
            let shown = menu([a, b], page)
            if let index = shown.items.firstIndex(where: { $0.title == remove }) { shown.performActionForItem(at: index) }
            let left = await Unit.settle { !listed().contains("a.txt") && !listed().contains("b.txt") }
            Unit.check("TV-12", left && listed().count == 3 && FinderTag.names(on: a) == [second] && FinderTag.names(on: b).isEmpty, [listed(), FinderTag.names(on: a)] as [Any])
        }

        w.openInNewPanel(sub)
        Unit.check("TV-13", w.isBrowsingFolder && w.activeTab?.tagName == tag && w.tagPaneIndex == 0 && w.paneLayout.paneCount == 2 && w.focusedBrowser.directory.lastPathComponent == "sub",
                   [w.paneLayout, w.focusedBrowser.directory])
        w.selection = .home
        w.tagged.selection = []
        panel.contentView = nil
        Unit.check("TV-14", w.selectedFiles.isEmpty && w.tagged.selection.isEmpty)
    }

    /// The views of the All Tags page, told apart by the size of a tag's dot.
    @MainActor static func allTagsPage(_ store: AppStore, in root: URL) async throws {
        let key = AllTagsViewMode.key, w = await window(store, at: root), tag = "QA only"
        let saved = (store.sidebarGroupOrders["tags"], store.createdTags, store.tagColors)
        defer {
            UserDefaults.standard.removeObject(forKey: key)
            (store.sidebarGroupOrders["tags"], store.createdTags, store.tagColors) = saved
            w.selection = .home
        }
        store.tagColors = [:]
        store.createTag(tag, color: 0x00FF00)
        store.sidebarGroupOrders["tags"] = [tag]
        w.selection = .allTags
        func dot() async -> Int {
            let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            let view = NSHostingView(rootView: AllTagsView().environmentObject(w).environmentObject(store))
            panel.contentView = view
            view.layoutSubtreeIfNeeded()
            defer { panel.contentView = nil }
            try? await Task.sleep(for: .milliseconds(400))
            guard let picture = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return 0 }
            view.cacheDisplay(in: view.bounds, to: picture)
            let scale = CGFloat(picture.pixelsWide) / view.bounds.width
            // The first tag is at the top left.
            let columns = (0..<Int(70 * scale)).filter { x in
                (Int(90 * scale)..<Int(160 * scale)).contains { y in
                    guard let color = picture.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return false }
                    // Screens show the same green differently.
                    return color.greenComponent - max(color.redComponent, color.blueComponent) > 0.2
                }
            }
            return Int((CGFloat(columns.count) / scale).rounded())
        }
        let mixed = ["b10", "Gray", "red 2", "b2", "Blue", "Red 1", "Pink"]
        let colors = ["Gray": 0x8E8E93, "red 2": 0xFF5A54, "Red 1": 0xFF5A54, "Blue": 0x0A84FF, "Pink": 0xFF6FB5]
        func sorted(_ sort: AllTagsSort, _ descending: Bool = false) -> [String] { sort.apply(mixed, colors: colors, descending: descending) }
        Unit.check("TV-20 custom", sorted(.custom) == mixed && sorted(.custom, true) == mixed)
        Unit.check("TV-20 name", sorted(.name) == ["b2", "b10", "Blue", "Gray", "Pink", "Red 1", "red 2"] && sorted(.name, true) == sorted(.name).reversed(), sorted(.name))
        Unit.check("TV-20 color", sorted(.color) == ["Red 1", "red 2", "Blue", "Pink", "Gray", "b2", "b10"]
            && sorted(.color, true) == ["Gray", "Pink", "Blue", "Red 1", "red 2", "b2", "b10"], [sorted(.color), sorted(.color, true)])

        UserDefaults.standard.removeObject(forKey: key)
        let usual = await dot()
        Unit.check("TV-19 default", abs(usual - 16) <= 1, usual)
        for (mode, size) in [(AllTagsViewMode.cards, 16), (.compact, 10), (.list, 13)] {
            UserDefaults.standard.set(mode.rawValue, forKey: key)
            let found = await dot()
            Unit.check("TV-19 \(mode.rawValue)", abs(found - size) <= 1, found)
        }
    }

    /// Files dropped on the page of a tag get it, those dropped on a folder there go into that.
    @MainActor static func tagDrops(_ store: AppStore, in root: URL) async throws {
        let tag = "fp-\(UUID().uuidString)", source = try folder("source", in: root), w = await window(store, at: root), page = w.tagged
        defer { UserDefaults.standard.removeObject(forKey: "tagResultsViewMode"); w.selection = .home }
        func names() -> [String] { page.items.map(\.url.lastPathComponent) }
        func drop(_ file: URL, _ panel: NSWindow, _ x: CGFloat, _ y: CGFloat) async -> Bool {
            let info = FakeDrag(file as NSURL, in: panel)
            info.draggingLocation = NSPoint(x: x, y: panel.contentView!.bounds.height - y)
            func find(_ view: NSView) -> NSView? {
                guard !view.isHidden, view.convert(view.bounds, to: nil).contains(info.draggingLocation) else { return nil }
                return view.subviews.reversed().lazy.compactMap(find).first ?? (view.registeredDraggedTypes.isEmpty ? nil : view)
            }
            guard let view = panel.contentView.flatMap(find) else { return false }
            _ = view.draggingEntered(info)
            guard !view.draggingUpdated(info).isEmpty, view.prepareForDragOperation(info) else { return false }
            let taken = view.performDragOperation(info)
            view.concludeDragOperation(info)
            return taken
        }
        // The first one goes to an empty page.
        w.selection = .tag(tag)
        var panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.contentView = NSHostingView(rootView: TagResultsView(tagName: tag)
            .environmentObject(w).environmentObject(store).environmentObject(FolderStats()))
        panel.contentView?.layoutSubtreeIfNeeded()
        // The page is empty once its search ends.
        try? await Task.sleep(for: .seconds(1))
        let first = try file("0.txt", in: source), taken = await drop(first, panel, 350, 500)
        let shown = await Unit.settle(3) { names() == ["0.txt"] }
        Unit.check("TV-16 empty", taken && shown && FinderTag.names(on: first) == [tag] && exists("0.txt", in: source), [taken, shown, names()] as [Any])
        panel.contentView = nil
        for (index, mode) in ViewMode.allCases.enumerated() {
            panel = await tagPanel(tag, mode, w, store)
            let next = try file("\(index + 1).txt", in: source)
            let taken = await drop(next, panel, 350, 560), listed = await Unit.settle(3) { names().contains(next.lastPathComponent) }
            Unit.check("TV-16 \(mode.rawValue)", taken && listed && FinderTag.names(on: next) == [tag] && exists(next.lastPathComponent, in: source), [taken, listed, names()] as [Any])
            panel.contentView = nil
        }
        let sub = try folder("A folder", in: root)
        w.addTag(tag, to: [sub])
        _ = await Unit.settle(3) { FinderTag.names(on: sub) == [tag] }
        panel = await tagPanel(tag, .columns, w, store)
        _ = await Unit.settle(3) { names().first == "A folder" }
        // Its row is drawn a moment after it is listed.
        try? await Task.sleep(for: .milliseconds(300))
        // The list doesn't always start at the same height.
        let row = DragSourceView.live.allObjects.first { $0.window === panel && $0.url?.lastPathComponent == "A folder" }
        let spot = row.map { $0.convert($0.bounds, to: nil) } ?? .zero
        let inner = try file("inner.txt", in: source), given = await drop(inner, panel, spot.midX, panel.contentView!.bounds.height - spot.midY)
        let moved = await Unit.settle(3) { exists("inner.txt", in: sub) }
        Unit.check("TV-17", given && moved && FinderTag.names(on: sub.appendingPathComponent("inner.txt")).isEmpty, [given, moved, names()] as [Any])
        // One that can't be changed is reported and doesn't stop the rest.
        let last = try file("last.txt", in: source)
        w.addTag(tag, to: [source.appendingPathComponent("gone"), first, last])
        let rest = await Unit.settle(3) { w.errorMessage != nil && FinderTag.names(on: last) == [tag] }
        w.errorMessage = nil
        Unit.check("TV-18", rest && FinderTag.names(on: first) == [tag], [rest, FinderTag.names(on: first)] as [Any])
        panel.contentView = nil
    }

    /// Dragged items keep the size and place of their icon.
    @MainActor static func dragPictures(_ store: AppStore, in root: URL) async throws {
        let tag = "fp-\(UUID().uuidString)"
        let sub = try folder("Folder", in: root), text = try file("Text.txt", in: root), image = try picture("Picture.png", in: root)
        let urls = [sub, image, text]
        for url in urls { try FinderTag.set(FinderTagDefinition(name: tag, colorIndex: nil), enabled: true, on: url) }
        await FinderTagCatalog.shared.registerURLs(urls)
        let w = await window(store, at: root)
        defer { UserDefaults.standard.removeObject(forKey: "tagResultsViewMode") }
        for (mode, wide) in [(ViewMode.icons, store.iconPx), (.columns, 15), (.gallery, 54)] {
            let panel = await tagPanel(tag, mode, w, store)
            let views = DragSourceView.live.allObjects.filter { $0.window === panel }
            let listed = w.tagged.items.map(\.url)
            guard views.count == 3, let source = views.first(where: { $0.url == listed[2] }) else {
                Unit.check("DR-01 \(mode.rawValue)", false, views.count); panel.contentView = nil; continue
            }
            let items = source.draggingItems(listed + [root.appendingPathComponent("gone")], from: .zero)
            var fits: [Bool] = []
            for (url, item) in zip(listed, items) {
                let view = views.first { $0.url == url }!, cell = view.convert(view.bounds, to: source), frame = item.draggingFrame
                // As wide as the icon at least, drawn, and over its own cell.
                let drawn = (item.imageComponents?.first?.contents as? NSImage).map { abs($0.size.width - frame.width) < 1 && abs($0.size.height - frame.height) < 1 && $0.tiffRepresentation != nil } ?? false
                let place = mode == .columns ? abs(frame.midY - cell.midY) < 1 : abs(frame.midX - cell.midX) < 1
                fits.append(drawn && place && frame.width >= wide && frame.height >= (mode == .columns ? wide : wide * 0.72) && cell.intersects(frame))
            }
            Unit.check("DR-01 \(mode.rawValue)", fits == [true, true, true] && items[3].draggingFrame.width == 2, [fits, items.map(\.draggingFrame)] as [Any])
            if let out = ProcessInfo.processInfo.environment["FP_DRAG_PICTURES"] {
                for (index, item) in items.enumerated() {
                    guard let image = item.imageComponents?.first?.contents as? NSImage, let data = image.tiffRepresentation else { continue }
                    try? data.write(to: URL(fileURLWithPath: out).appendingPathComponent("\(mode.rawValue)-\(index).tiff"))
                }
            }
            panel.contentView = nil
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        // The standard icons and the slider at the bottom right follow the size set for folders.
        let sizeBefore = store.iconSizeStep
        store.iconSizeStep = 0
        let page = await tagPanel(tag, .icons, w, store)
        func iconWidth() -> CGFloat {
            let source = DragSourceView.live.allObjects.first { $0.window === page && $0.url == text }
            return source?.draggingItems([text], from: .zero).first?.draggingFrame.width ?? 0
        }
        func slider() -> Data? {
            guard let view = page.contentView else { return nil }
            let corner = NSRect(x: 585, y: view.isFlipped ? view.bounds.height - 21 : 0, width: 85, height: 21)
            guard let picture = view.bitmapImageRepForCachingDisplay(in: corner) else { return nil }
            view.cacheDisplay(in: corner, to: picture)
            return picture.tiffRepresentation
        }
        let small = iconWidth(), before = slider(), steady = slider() == before
        store.iconSizeStep = 2
        let larger = await Unit.settle(3) { iconWidth() > small && slider() != before }
        Unit.check("TV-21", small >= 72 && before != nil && steady && larger, [small, iconWidth(), steady, slider() != before] as [Any])
        page.contentView = nil
        store.iconSizeStep = sizeBefore
        w.selection = .home
        let file = DragLook(width: 100, top: 12).iconFrame(in: CGSize(width: 160, height: 180), isFolder: false)
        let folder = DragLook(width: 100, top: 26).iconFrame(in: CGSize(width: 160, height: 180), isFolder: true)
        let row = DragLook(width: 20, leading: 12).iconFrame(in: CGSize(width: 400, height: 40), isFolder: false)
        Unit.check("DR-02", file == CGRect(x: 30, y: 12, width: 100, height: 100) && folder == CGRect(x: 30, y: 26, width: 100, height: 72)
            && row == CGRect(x: 12, y: 10, width: 20, height: 20), [file, folder, row])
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

        // The order of the All Tags page; hidden tags only under Show All.
        let saved = (store.sidebarGroupOrders["tags"], store.hiddenSidebarItems)
        defer { store.sidebarGroupOrders["tags"] = saved.0; store.hiddenSidebarItems = saved.1 }
        func titles(_ menu: NSMenu?) -> [String] { menu?.items.map(\.title).filter { $0.hasPrefix("QA ") } ?? [] }
        func every(_ menu: NSMenu) -> NSMenu? {
            let all = menu.items.first { $0.title == "Show All" }?.submenu
            all?.update()
            return all
        }
        store.hiddenSidebarItems = []
        store.sidebarGroupOrders["tags"] = ["QA some", "QA none", "QA all"]
        let whole = menu([a, b])
        Unit.check("TG-09 order", titles(whole) == ["QA some", "QA none", "QA all"] && every(whole) == nil, titles(whole))
        store.hideSidebarItem("tags", "QA none")
        store.hideSidebarItem("tags", "QA some")
        let short = menu([a, b]), all = every(short)
        Unit.check("TG-09 hidden", titles(short) == ["QA all"] && titles(all) == ["QA some", "QA none", "QA all"]
            && all?.items.first { $0.title == "QA some" }?.state == .on, [titles(short), titles(all)])
        if let all, let index = all.items.firstIndex(where: { $0.title == "QA none" }) { all.performActionForItem(at: index) }
        let given = await Unit.settle { [a, b].allSatisfy { FinderTag.names(on: $0).contains("QA none") } }
        Unit.check("TG-09 chosen", given, FinderTag.names(on: a))
    }

    // MARK: Open With

    @MainActor static func openWith(_ store: AppStore, in root: URL) async throws {
        func app(_ path: String) -> URL { URL(fileURLWithPath: "/QA/\(path).app") }
        func combine(_ found: [(URL?, [URL])], _ versions: [String: String] = [:]) -> (String?, [String]) {
            let apps = OpenWithApps.combine(found.map { (preferred: $0.0, all: $0.1) }) { versions[$0.path] }
            return (apps.preferred?.name, apps.others.map(\.name))
        }
        let a = app("Alpha"), b = app("Beta"), c = app("Gamma")
        let one = combine([(b, [c, b, a])]), unlisted = combine([(c, [a])]), none = combine([(nil, [])])
        Unit.check("OW-01", one == ("Beta", ["Alpha", "Gamma"]) && unlisted == ("Gamma", ["Alpha"]) && none == (nil, []), [one, unlisted, none])
        let same = combine([(a, [a, b, c]), (a, [a, c])]), differ = combine([(a, [a, b]), (b, [a, b])]), apart = combine([(a, [a]), (b, [b])])
        Unit.check("OW-02", same == ("Alpha", ["Gamma"]) && differ == (nil, ["Alpha", "Beta"]) && apart == (nil, []), [same, differ, apart])
        let old = app("old/Alpha"), copy = app("copy/Alpha")
        let copies = combine([(a, [old, copy, a])], [a.path: "2.0", copy.path: "2.0", old.path: "1.0"])
        Unit.check("OW-03", copies == ("Alpha (2.0)", ["Alpha (1.0)"]), copies)

        // A file can have an app of its own, so one file per extension isn't enough.
        let apps = NSWorkspace.shared.urlsForApplications(toOpen: UTType.plainText)
        let usual = try file("a.txt", in: root), special = try file("b.txt", in: root)
        let normal = NSWorkspace.shared.urlForApplication(toOpen: usual)
        if let other = apps.first(where: { $0.path != normal?.path }) {
            try await NSWorkspace.shared.setDefaultApplication(at: other, toOpenFileAt: special)
            let own = NSWorkspace.shared.urlForApplication(toOpen: special)?.path == other.path
            Unit.check("OW-07", !own || (OpenWithApps.find(for: [usual, special]).preferred == nil && OpenWithApps.find(for: [usual]).preferred != nil), own)
        }

        guard #available(macOS 14.4, *) else { return }
        let text = try file("note.txt", in: root), sub = try folder("sub", in: root)
        let locked = try file("secret.txt.finderlock", in: root)
        let w = await window(store, at: root)
        func submenu(_ urls: [URL]) -> NSMenu? {
            let menu = NSHostingMenu(rootView: ItemContextMenu(urls: urls).environmentObject(w).environmentObject(store))
            menu.update()
            let found = menu.items.first { $0.title == "Open With" }?.submenu
            found?.update()
            return found
        }
        let shown = submenu([text])?.items ?? []
        Unit.check("OW-04", shown.first?.title.hasSuffix(" (default)") == true && shown.first?.image != nil && shown.last?.title == "Other…", shown.map(\.title))
        Unit.check("OW-05", submenu([sub]) == nil && submenu([text, sub]) == nil && submenu([locked]) == nil
            && submenu([store.trashURL.appendingPathComponent("gone.txt")]) == nil)
        w.errorMessage = nil
        w.open([text], with: root.appendingPathComponent("Missing.app"))
        let told = await Unit.settle { w.errorMessage != nil }
        Unit.check("OW-06", told && !store.recentPaths.contains(text.path))
        w.errorMessage = nil
    }

    // MARK: Quick Actions

    @available(macOS 14.4, *)
    @MainActor static func itemMenu(_ urls: [URL], _ w: WindowState, _ store: AppStore) -> NSMenu {
        let menu = NSHostingMenu(rootView: ItemContextMenu(urls: urls, browser: w.focusedBrowser).environmentObject(w).environmentObject(store))
        menu.update()
        return menu
    }
    @MainActor static func submenu(_ name: String, of menu: NSMenu) -> NSMenu? {
        let found = menu.items.first { $0.title == name }?.submenu
        found?.update()
        return found
    }
    @MainActor static func titles(_ menu: NSMenu?) -> [String] { menu?.items.filter { !$0.isSeparatorItem }.map(\.title) ?? [] }

    /// A picture 40 × 20 whose left half is red and right half blue, stored with an orientation.
    static func picture(_ name: String, in parent: URL, type: UTType = .png, orientation: Int = 1) throws -> URL {
        let url = parent.appendingPathComponent(name)
        let context = CGContext(data: nil, width: 40, height: 20, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1)); context.fill(CGRect(x: 0, y: 0, width: 20, height: 20))
        context.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1)); context.fill(CGRect(x: 20, y: 0, width: 20, height: 20))
        context.setFillColor(CGColor(red: 0, green: 1, blue: 0, alpha: 1)); context.fill(CGRect(x: 0, y: 10, width: 10, height: 10))
        let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, [kCGImagePropertyOrientation: orientation, kCGImageDestinationLossyCompressionQuality: 1] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw ImageToolError.unwritable }
        return url
    }

    /// The colours of a picture as it is shown, sampled in a 4 × 4 grid from the top left.
    static func colours(_ url: URL) -> [[Character]] {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 40] as CFDictionary) else { return [] }
        let bitmap = NSBitmapImageRep(cgImage: image)
        return (0..<4).map { row in (0..<4).map { column in
            guard let colour = bitmap.colorAt(x: (2 * column + 1) * image.width / 8, y: (2 * row + 1) * image.height / 8) else { return "?" }
            let parts = [colour.redComponent, colour.greenComponent, colour.blueComponent]
            return Array("rgb")[parts.firstIndex(of: parts.max()!)!]
        } }
    }
    static func turnedLeft(_ grid: [[Character]]) -> [[Character]] { (0..<4).map { row in (0..<4).map { grid[$0][3 - row] } } }

    @MainActor static func quickActions(_ store: AppStore, in root: URL) async throws {
        // Workflows as Automator installs them.
        let services = try folder("Services", in: root), shared = try folder("Shared", in: root)
        func workflow(_ file: String, _ name: String, in parent: URL? = nil, message: String = "runWorkflowAsService", types: [String]? = ["public.item"], app: String? = nil) throws {
            let contents = try folder("\(file).workflow/Contents", in: parent ?? services)
            var service: [String: Any] = ["NSMenuItem": ["default": name], "NSMessage": message]
            service["NSSendFileTypes"] = types
            if types == nil { service["NSSendTypes"] = ["public.utf8-plain-text"] }
            if let app { service["NSRequiredContext"] = ["NSApplicationIdentifier": app] }
            try PropertyListSerialization.data(fromPropertyList: ["NSServices": [service]], format: .xml, options: 0).write(to: contents.appendingPathComponent("Info.plist"))
        }
        try workflow("b", "Any File"); try workflow("a", "Folders", types: ["public.folder"], app: "com.apple.finder")
        try workflow("c", "Pictures", types: ["public.image", "com.adobe.pdf"]); try workflow("d", "Text", types: nil)
        try workflow("e", "Safari Only", app: "com.apple.Safari"); try workflow("f", "Not a Workflow", message: "other")
        try workflow("g", "Off"); try workflow("h", "Old Off"); try workflow("i", "Menu Off, Preview On")
        try workflow("j", "Any File", in: shared); try folder("broken.workflow", in: services)
        let status: [String: Any] = [
            "(null) - Off - runWorkflowAsService": ["presentation_modes": ["ContextMenu": false, "FinderPreview": false, "ServicesMenu": true]],
            "(null) - Old Off - runWorkflowAsService": ["enabled_context_menu": false],
            "(null) - Menu Off, Preview On - runWorkflowAsService": ["presentation_modes": ["ContextMenu": false, "FinderPreview": true]],
        ]
        let found = WorkflowAction.installed(in: [services, shared, root.appendingPathComponent("none")], status: status)
        Unit.check("QK-01", found.map(\.title) == ["Any File", "Folders", "Menu Off, Preview On", "Pictures"], found.map(\.title))
        let text = try file("note.txt", in: root), plain = try file("plain", in: root), sub = try folder("sub", in: root)
        let photo = try picture("photo.png", in: root), second = try picture("second.jpg", in: root, type: .jpeg)
        func takers(_ urls: [URL]) -> [String] { found.filter { $0.takes(WorkflowAction.kinds(of: urls)) }.map(\.service) }
        let any = ["Any File", "Menu Off, Preview On"]
        let taken = [takers([text]), takers([plain, text]), takers([sub]), takers([photo, second]), takers([photo, sub])]
        Unit.check("QK-02", taken == [any, any, ["Any File", "Folders", "Menu Off, Preview On"], any + ["Pictures"], any], taken)

        let pdf = root.appendingPathComponent("doc.pdf")
        func builtIn(_ urls: [URL], _ active: [String: Any] = [:]) -> [String] { BuiltInQuickAction.available(for: urls, active: active).map(\.rawValue) }
        let offered = [builtIn([photo]), builtIn([photo, pdf]), builtIn([pdf]), builtIn([text]), builtIn([photo, text]), builtIn([sub]), builtIn([]),
                       builtIn([photo], ["APPEXTENSION-com.apple.finder.RotateQuickAction": false, "is.workflow.actions.image.removebackground": true])]
        Unit.check("QK-03", offered == [["Rotate Left", "Rotate Right", "Create PDF", "Remove Background"], ["Create PDF"], [], [], [], [], [], ["Create PDF", "Remove Background"]], offered)

        // Turning keeps the tags and is undone from the Trash.
        let trash = try folder("trash", in: root), turning = try folder("turning", in: root)
        let bin: (URL) throws -> URL = { url in
            let to = trash.appendingPathComponent(UUID().uuidString + "-" + url.lastPathComponent)
            try fm.moveItem(at: url, to: to)
            return to
        }
        var wrong: [String] = []
        for (type, ext) in [(UTType.png, "png"), (.jpeg, "jpg"), (.tiff, "tiff"), (.heic, "heic")] {
            for orientation in 1...8 {
                let url = try picture("\(orientation).\(ext)", in: turning, type: type, orientation: orientation)
                try FinderTag.set(FinderTagDefinition(name: "QA keep", colorIndex: 4), enabled: true, on: url)
                let before = colours(url), original = try Data(contentsOf: url)
                let result = ImageTools.rotate([url], right: false, trash: { try FileOps.trash($0, moveToTrash: bin) })
                let turned = colours(url) == turnedLeft(before) && FinderTag.names(on: url) == ["QA keep"] && result.failures.isEmpty
                try FileOps.undo(result.journal, moveToTrash: bin)
                if !turned || (try? Data(contentsOf: url)) != original { wrong.append(url.lastPathComponent) }
                // A quarter to the right, and then one to the left, is where it was.
                let other = ImageTools.rotate([url], right: true, trash: { try FileOps.trash($0, moveToTrash: bin) })
                let right = colours(url)
                try FileOps.undo(other.journal, moveToTrash: bin)
                if !other.failures.isEmpty || right == before || turnedLeft(right) != before || (try? Data(contentsOf: url)) != original {
                    wrong.append("right " + url.lastPathComponent)
                }
            }
        }
        let kept = try fm.contentsOfDirectory(atPath: turning.path).count
        Unit.check("QK-04", wrong.isEmpty && kept == 32, wrong)
        let fake = try file("fake.png", in: root)
        let failed = ImageTools.rotate([fake], right: false, trash: { try FileOps.trash($0, moveToTrash: bin) })
        let stuck = ImageTools.rotate([photo], right: false, trash: { _ in throw CocoaError(.fileWriteNoPermission) })
        let left = try fm.contentsOfDirectory(atPath: root.path), untouched = try String(contentsOf: fake, encoding: .utf8) == "x"
        Unit.check("QK-05", failed.failures.count == 1 && failed.journal.isEmpty && untouched
            && stuck.failures.count == 1 && exists("photo.png", in: root) && !left.contains { $0.hasPrefix(".finderplus") })

        // Locked pictures are refused before anything is written; read-only ones turn and stay read-only.
        let shut = try picture("shut.png", in: turning, type: .png), readOnly = try picture("read.png", in: turning, type: .png)
        try fm.setAttributes([.immutable: true], ofItemAtPath: shut.path)
        try fm.setAttributes([.posixPermissions: 0o444], ofItemAtPath: readOnly.path)
        let refused = ImageTools.rotate([shut], right: false, trash: { try FileOps.trash($0, moveToTrash: bin) })
        let turnedReadOnly = ImageTools.rotate([readOnly], right: false, trash: { try FileOps.trash($0, moveToTrash: bin) })
        try fm.setAttributes([.immutable: false], ofItemAtPath: shut.path)
        let mode = try fm.attributesOfItem(atPath: readOnly.path)[.posixPermissions] as? Int
        let remains = try fm.contentsOfDirectory(atPath: turning.path).filter { $0.hasPrefix(".") }
        Unit.check("QK-09", refused.failures.first?.error.localizedDescription.contains("shut.png") == true && turnedReadOnly.failures.isEmpty && mode == 0o444 && remains.isEmpty,
                   [refused.failures, turnedReadOnly.failures, mode as Any, remains] as [Any])

        // Every page of a scan is turned and gets into a PDF.
        let scan = root.appendingPathComponent("scan.tiff")
        let pages = CGImageDestinationCreateWithURL(scan as CFURL, UTType.tiff.identifier as CFString, 3, nil)!
        for size in [(40, 20), (60, 20), (80, 20)] {
            let context = CGContext(data: nil, width: size.0, height: size.1, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            CGImageDestinationAddImage(pages, context.makeImage()!, [kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFCompression: 5]] as CFDictionary)
        }
        CGImageDestinationFinalize(pages)
        func scanPages(_ key: CFString) -> [Int] {
            guard let source = CGImageSourceCreateWithURL(scan as CFURL, nil) else { return [] }
            return (0..<CGImageSourceGetCount(source)).map { index in
                let found = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
                return found?[key] as? Int ?? (found?[kCGImagePropertyTIFFDictionary] as? [CFString: Any])?[key] as? Int ?? 1
            }
        }
        let scanned = ImageTools.createPDF([scan]).journal.first.flatMap { PDFDocument(url: $0.to) }
        _ = ImageTools.rotate([scan], right: false, trash: { try FileOps.trash($0, moveToTrash: bin) })
        Unit.check("QK-10", scanned?.pageCount == 3 && scanPages(kCGImagePropertyOrientation) == [8, 8, 8] && scanPages(kCGImagePropertyPixelWidth) == [40, 60, 80]
            && scanPages(kCGImagePropertyTIFFCompression) == [5, 5, 5], [scanned?.pageCount as Any, scanPages(kCGImagePropertyOrientation), scanPages(kCGImagePropertyTIFFCompression)])

        // A PDF with a password or restrictions doesn't lose them in a new file.
        let closed = root.appendingPathComponent("closed.pdf"), blank = PDFDocument()
        blank.insert(PDFPage(image: NSImage(contentsOf: photo)!)!, at: 0)
        blank.write(to: closed, withOptions: [.ownerPasswordOption: "owner"])
        let guarded = ImageTools.createPDF([photo, closed])
        Unit.check("QK-11", guarded.journal.isEmpty && guarded.failures.map { "\($0.error)" } == ["protectedPDF"], guarded.failures)

        // One workflow's name can end like another's.
        try workflow("j", "Resize", in: folder("Alike", in: root)); try workflow("k", "Image - Resize", in: root.appendingPathComponent("Alike"))
        let alike = WorkflowAction.installed(in: [root.appendingPathComponent("Alike")],
                                             status: ["(null) - Image - Resize - runWorkflowAsService": ["enabled_context_menu": false]])
        Unit.check("QK-12", alike.map(\.title) == ["Resize"], alike.map(\.title))

        let one = ImageTools.createPDF([photo]), made = one.journal.first?.to
        let both = ImageTools.createPDF([second, made ?? photo, photo]), joined = both.journal.first?.to
        let bad = ImageTools.createPDF([second, fake])
        Unit.check("QK-06", made?.lastPathComponent == "photo.pdf" && made.flatMap(PDFDocument.init)?.pageCount == 1
            && joined?.lastPathComponent == "second.pdf" && joined.flatMap(PDFDocument.init)?.pageCount == 3
            && bad.failures.count == 1 && bad.journal.isEmpty && !exists("second 2.pdf", in: root), [one.journal, both.journal, bad.journal])

        guard #available(macOS 14.4, *) else { return }
        let w = await window(store, at: root)
        let locked = try file("secret.txt.finderlock", in: root)
        let shown = titles(submenu("Quick Actions", of: itemMenu([photo], w, store)))
        let convert = submenu("Convert", of: itemMenu([photo], w, store))
        Unit.check("QK-13", titles(convert) == ["Convert Images…", "Reduce File Size…"] && convert?.items.allSatisfy(\.isEnabled) == true, titles(convert))
        let without = [[locked], [store.trashURL.appendingPathComponent("gone.txt")]].map { titles(itemMenu($0, w, store)).contains("Quick Actions") }
        Unit.check("QK-07", Array(shown.prefix(4)) == ["Rotate Left", "Rotate Right", "Create PDF", "Remove Background"] && without == [false, false]
            && titles(submenu("Quick Actions", of: itemMenu([sub], w, store))).isEmpty == false, [shown])
        let real = WorkflowAction.run
        var sent: [String] = [], accepts = true
        WorkflowAction.run = { action, urls in sent += [action.service] + urls.map(\.lastPathComponent); return accepts }
        w.errorMessage = nil
        w.run(found[0], on: [text, photo], store: store)
        let told = w.statusMessage == "Started “Any File”" && w.errorMessage == nil
        accepts = false
        w.run(found[0], on: [text], store: store)
        Unit.check("QK-08", told && sent == ["Any File", "note.txt", "photo.png", "Any File", "note.txt"] && w.errorMessage == "“Any File” could not be started.", sent)
        w.errorMessage = nil
        WorkflowAction.run = real
    }

    // MARK: Dragging over tabs

    /// What AppKit passes on while something is dragged over a window.
    final class FakeDrag: NSObject, NSDraggingInfo {
        let board: NSPasteboard
        var draggingLocation: NSPoint = .zero
        var numberOfValidItemsForDrop = 1, draggingFormation = NSDraggingFormation.default, animatesToDestination = false
        weak var window: NSWindow?
        init(_ writing: NSPasteboardWriting, in window: NSWindow) {
            board = NSPasteboard(name: .init("FinderPlusTests-\(UUID().uuidString)"))
            board.clearContents(); board.writeObjects([writing])
            self.window = window
        }
        var draggingDestinationWindow: NSWindow? { window }
        var draggingSourceOperationMask: NSDragOperation { [.copy, .move, .generic] }
        var draggedImageLocation: NSPoint { draggingLocation }
        var draggedImage: NSImage? { nil }
        var draggingPasteboard: NSPasteboard { board }
        var draggingSource: Any? { nil }
        var draggingSequenceNumber: Int { 7 }
        var springLoadingHighlight: NSSpringLoadingHighlight { .none }
        func slideDraggedImage(to screenPoint: NSPoint) {}
        func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any],
                                    using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
        func resetSpringLoading() {}
    }

    @MainActor static func tabDrags(_ store: AppStore, in root: URL) async throws {
        let one = try folder("one", in: root), two = try folder("two", in: root), dragged = try file("drag.txt", in: one)
        try file("x", in: two)
        let w = await window(store, at: one)
        let first = w.tabs[0].id
        w.openInNewTab(two)
        let second = w.activeTabID!
        w.activateTab(first)
        let delay = WindowState.springDelay, style = store.tabStyle
        defer { WindowState.springDelay = delay; store.tabStyle = style }
        WindowState.springDelay = .milliseconds(150)
        // Only passing over a tab doesn't open it.
        w.filesEntered(tab: second); w.filesLeft(tab: second)
        try? await Task.sleep(nanoseconds: 300_000_000)
        let passed = w.activeTabID == first && w.springTab == nil
        w.filesEntered(tab: second)
        let waits = w.activeTabID == first
        let opens = await Unit.settle(2) { w.activeTabID == second }
        w.filesEntered(tab: first); w.filesLeft(tab: second)
        let moves = await Unit.settle(2) { w.activeTabID == first }
        w.filesLeft(tab: first)
        Unit.check("TS-01", passed && waits && opens && moves && w.springTab == nil, [passed, waits, opens, moves])

        // The real tab bar, in each of its styles.
        for bar in TabStyle.allCases {
            store.tabStyle = bar
            w.activateTab(first)
            let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 60), styleMask: [.titled], backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            let host = NSHostingView(rootView: BrowserTabBar().environmentObject(w).environmentObject(store))
            panel.contentView = host
            host.layoutSubtreeIfNeeded()
            try? await Task.sleep(nanoseconds: 300_000_000)
            func views(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(views) }
            func drag(_ writing: NSPasteboardWriting, atX x: CGFloat, drop: Bool, until done: () -> Bool) async -> (Bool, Int) {
                let info = FakeDrag(writing, in: panel)
                info.draggingLocation = NSPoint(x: x, y: host.bounds.midY)
                let targets = views(host).filter { !$0.registeredDraggedTypes.isEmpty && $0.convert($0.bounds, to: nil).contains(info.draggingLocation) }
                guard let target = targets.last else { return (false, 0) }
                _ = target.draggingEntered(info)
                _ = target.draggingUpdated(info)
                if drop { if target.prepareForDragOperation(info) { _ = target.performDragOperation(info) }; target.concludeDragOperation(info) }
                let reached = await Unit.settle(2, done)
                if !drop { target.draggingExited(info) }
                info.board.releaseGlobally()
                return (reached, targets.count)
            }
            let x: CGFloat = bar == .glass ? 270 : 420
            let opened = await drag(dragged as NSURL, atX: x, drop: false) { w.activeTabID == second }
            try? await Task.sleep(nanoseconds: 100_000_000)
            let order = w.orderedTabs.map(\.id)
            // Behind the second tab: the half that is dropped on decides the side.
            let far: CGFloat = bar == .glass ? 300 : 520
            // As when a drag of the tab starts.
            w.draggedTab = first
            let other = await drag("some text" as NSString, atX: far, drop: true) { w.draggedTab == nil }
            try? await Task.sleep(nanoseconds: 200_000_000)
            Unit.check("TS-03 \(bar.rawValue)", other.0 && w.orderedTabs.map(\.id) == order, other)
            w.draggedTab = first
            let moved = await drag(first.uuidString as NSString, atX: far, drop: true) { w.orderedTabs.map(\.id) == [second, first] }
            w.moveTab(dragged: first, target: w.orderedTabs[0].id, edge: .before)
            Unit.check("TS-02 \(bar.rawValue)", opened.0 && moved.0 && w.springTab == nil && fm.fileExists(atPath: dragged.path), [opened, moved, w.springTab as Any] as [Any])
            panel.contentView = nil
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
    }

    /// Files dropped on the real sidebar: into a location, but between the favourites.
    @MainActor static func sidebarDrops(_ store: AppStore, in root: URL) async throws {
        let place = try folder("Place", in: root), one = try folder("One", in: root), two = try folder("Two", in: root), source = try folder("source", in: root)
        let saved = (store.folderBookmarks, store.sidebarGroupOrders, store.customLocationPaths, store.hiddenSidebarItems)
        let shown = (store.showWorkspaces, store.showCollections, store.showFavorites, store.tabBarPosition)
        defer {
            (store.folderBookmarks, store.sidebarGroupOrders, store.customLocationPaths, store.hiddenSidebarItems) = saved
            (store.showWorkspaces, store.showCollections, store.showFavorites, store.tabBarPosition) = shown
        }
        (store.folderBookmarks, store.sidebarGroupOrders, store.customLocationPaths, store.hiddenSidebarItems) = ([], [:], [], [])
        (store.showWorkspaces, store.showCollections, store.showFavorites, store.tabBarPosition) = (false, false, true, "top")
        store.addLocation(place)
        store.bookmarkFolder(one); store.bookmarkFolder(two)
        let w = await window(store, at: root), delay = WindowState.springDelay
        WindowState.springDelay = .seconds(30)
        defer { WindowState.springDelay = delay }
        let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 260, height: 1000), styleMask: [.titled], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.contentView = NSHostingView(rootView: SidebarView().environmentObject(w).environmentObject(store).environmentObject(FolderStats()))
        panel.contentView?.layoutSubtreeIfNeeded()
        defer { panel.contentView = nil }
        func find(_ view: NSView) -> NSTableView? { view as? NSTableView ?? view.subviews.lazy.compactMap(find).first }
        _ = await Unit.settle(3) { panel.contentView.flatMap(find).map { $0.draggingDestinationFeedbackStyle == .none } == true }
        guard let table = panel.contentView.flatMap(find) else { return Unit.check("TS-04", false, "no table") }
        Unit.check("TS-04", table.draggingDestinationFeedbackStyle == .none, table.draggingDestinationFeedbackStyle.rawValue)

        // Home and its empty header, then a header and the rows of each group.
        let locations = store.locationRows(phoneConnected: false).count
        let location = 3 + locations - 1, favorites = 3 + locations + 1 + 1 + store.volumes.count
        /// Drops a file on the upper or lower part of a row.
        func drop(_ name: String, row: Int, lower: Bool = false) async throws -> Bool {
            let info = FakeDrag(try file(name, in: source) as NSURL, in: panel), area = table.rect(ofRow: row)
            info.draggingLocation = table.convert(NSPoint(x: area.midX, y: area.midY + (lower ? 6 : -6)), to: nil)
            // Headers take drops themselves, the table those on its rows.
            func target(_ view: NSView) -> NSView? {
                guard !view.isHidden, view.convert(view.bounds, to: nil).contains(info.draggingLocation) else { return nil }
                return view.subviews.reversed().lazy.compactMap(target).first ?? (view.registeredDraggedTypes.isEmpty ? nil : view)
            }
            guard let view = target(table) else { return false }
            _ = view.draggingEntered(info)
            try? await Task.sleep(for: .milliseconds(100))
            guard !view.draggingUpdated(info).isEmpty, view.prepareForDragOperation(info) else { return false }
            let taken = view.performDragOperation(info)
            view.concludeDragOperation(info)
            return taken
        }
        func order() -> [String] {
            store.sidebarOrder("favorites", ids: store.folderBookmarks.map { "bookmark:" + $0.id.uuidString })
                .compactMap { id in store.folderBookmarks.first { "bookmark:" + $0.id.uuidString == id }.map { ($0.path as NSString).lastPathComponent } }
        }
        let taken = try await drop("a.txt", row: location)
        let inside = await Unit.settle(3) { exists("a.txt", in: place) }
        Unit.check("TS-05", taken && inside && order() == ["One", "Two"], [taken, inside, order()] as [Any])

        let added = try await drop("b.txt", row: favorites + 2)
        let between = await Unit.settle(3) { order() == ["One", "b.txt", "Two"] }
        try? await Task.sleep(for: .milliseconds(300))
        let first = try await drop("c.txt", row: favorites)
        let top = await Unit.settle(3) { order() == ["c.txt", "One", "b.txt", "Two"] }
        try? await Task.sleep(for: .milliseconds(300))
        let last = try await drop("d.txt", row: favorites + 4, lower: true)
        let end = await Unit.settle(3) { order() == ["c.txt", "One", "b.txt", "Two", "d.txt"] }
        let stays = ["b.txt", "c.txt", "d.txt"].allSatisfy { exists($0, in: source) }
        defer { w.selection = .home }
        Unit.check("TS-06", added && between && first && top && last && end && stays, [added, between, first, top, last, end, stays, order()] as [Any])

        // The first tag, below the five favorites and its header.
        let tag = "fp-\(UUID().uuidString)", row = favorites + 5 + 2
        store.createTag(tag, color: nil)
        store.sidebarGroupOrders["tags"] = [tag]
        try? await Task.sleep(for: .milliseconds(500))
        let given = try await drop("e.txt", row: row), e = source.appendingPathComponent("e.txt")
        let tagged = await Unit.settle(3) { FinderTag.names(on: e) == [tag] }
        Unit.check("TS-07", given && tagged && exists("e.txt", in: source) && w.selection != .tag(tag), [given, tagged, w.selection as Any] as [Any])
        WindowState.springDelay = .milliseconds(250)
        let info = FakeDrag(e as NSURL, in: panel), area = table.rect(ofRow: row)
        info.draggingLocation = table.convert(NSPoint(x: area.midX, y: area.midY), to: nil)
        _ = table.draggingEntered(info)
        try? await Task.sleep(for: .milliseconds(100))
        let waits = w.selection != .tag(tag)
        let opens = await Unit.settle(3) { w.selection == .tag(tag) }
        table.draggingExited(info)
        Unit.check("TS-08", waits && opens, [waits, opens])
    }

    /// Files held over a folder or a drive open it, in the real views.
    @MainActor static func springLoading(_ store: AppStore, in root: URL) async throws {
        let outer = try folder("Alpha", in: root), inner = try folder("Alpha/Inner", in: root), deep = try folder("Alpha/Inner/Deep", in: root)
        let source = try folder("source", in: root.deletingLastPathComponent())
        let w = await window(store, at: root), delay = WindowState.springDelay
        let real = (SpringLoading.pointer, SpringLoading.pasteboard), board = NSPasteboard(name: .init("FinderPlusTests-\(UUID().uuidString)"))
        board.clearContents()
        var mouse = NSPoint.zero
        SpringLoading.pointer = { mouse }
        SpringLoading.pasteboard = board
        WindowState.springDelay = .milliseconds(250)
        defer {
            (SpringLoading.pointer, SpringLoading.pasteboard) = real
            WindowState.springDelay = delay
            board.releaseGlobally()
        }
        func pause(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }
        func show(_ view: some View) async -> NSWindow {
            let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            panel.contentView = NSHostingView(rootView: view.environmentObject(w).environmentObject(store).environmentObject(FolderStats()))
            panel.contentView?.layoutSubtreeIfNeeded()
            await pause(0.5)
            return panel
        }
        /// A place in the panel, from its top left corner.
        func enter(_ file: URL, _ panel: NSWindow, _ x: CGFloat, _ y: CGFloat) -> (NSView, FakeDrag)? {
            let info = FakeDrag(file as NSURL, in: panel)
            info.draggingLocation = NSPoint(x: x, y: 500 - y)
            func find(_ view: NSView) -> NSView? {
                guard !view.isHidden, view.convert(view.bounds, to: nil).contains(info.draggingLocation) else { return nil }
                return view.subviews.reversed().lazy.compactMap(find).first ?? (view.registeredDraggedTypes.isEmpty ? nil : view)
            }
            guard let view = panel.contentView.flatMap(find) else { return nil }
            mouse.x += 20
            _ = view.draggingEntered(info)
            _ = view.draggingUpdated(info)
            return (view, info)
        }
        func leave(_ drag: (NSView, FakeDrag)?) { drag?.0.draggingExited(drag!.1); drag?.1.board.releaseGlobally() }
        func drop(_ drag: (NSView, FakeDrag)?) -> Bool {
            guard let (view, info) = drag, view.prepareForDragOperation(info) else { return false }
            let taken = view.performDragOperation(info)
            view.concludeDragOperation(info)
            return taken
        }
        func here() -> String { w.focusedBrowser.directory.lastPathComponent }

        // Icons: over it only briefly, held, then on into the folder that comes up under the pointer.
        w.focusedBrowser.viewMode = .icons
        let first = try file("first.txt", in: source)
        var panel = await show(BrowserPane(browser: w.focusedBrowser, paneIndex: 0))
        var drag = enter(first, panel, 80, 100)
        await pause(0.1)
        leave(drag)
        await pause(0.8)
        let passed = here() == root.lastPathComponent
        drag = enter(first, panel, 80, 100)
        await pause(0.1)
        let waits = here() == root.lastPathComponent
        let opens = await Unit.settle(3) { here() == "Alpha" && w.focusedBrowser.items.map(\.name) == ["Inner"] }
        Unit.check("SL-01", passed && waits && opens, [passed, waits, opens, here()] as [Any])
        leave(drag)
        await pause(0.3)
        let still = mouse
        drag = enter(first, panel, 80, 100)
        mouse = still
        await pause(1)
        let rests = here() == "Alpha"
        mouse.x += 20
        let further = await Unit.settle(3) { here() == "Inner" && w.focusedBrowser.items.map(\.name) == ["Deep"] }
        Unit.check("SL-02", rests && further, [rests, further, here()] as [Any])
        leave(drag)
        await pause(0.3)
        let taken = drop(enter(first, panel, 80, 100))
        let arrived = await Unit.settle(3) { exists("first.txt", in: deep) }
        Unit.check("SL-03", taken && arrived && !exists("first.txt", in: source) && here() == "Inner", [taken, arrived, here()] as [Any])

        // A folder being dragged doesn't open under itself.
        w.openFolder(root)
        _ = await Unit.settle { w.focusedBrowser.items.first?.name == "Alpha" }
        await pause(0.3)
        board.clearContents(); board.writeObjects([outer as NSURL])
        drag = enter(outer, panel, 80, 100)
        await pause(1)
        Unit.check("SL-04", drag != nil && here() == root.lastPathComponent, here())
        leave(drag)
        board.clearContents()
        panel.contentView = nil

        // The tree opens it in place, the columns beside it. Below the folders of a column a drop goes to that column.
        w.focusedBrowser.viewMode = .tree
        panel = await show(BrowserPane(browser: w.focusedBrowser, paneIndex: 0))
        drag = enter(first, panel, 120, 45)
        let expands = await Unit.settle(3) { w.focusedBrowser.treeRows.map(\.item.name) == ["Alpha", "Inner"] }
        Unit.check("SL-05", expands && here() == root.lastPathComponent, w.focusedBrowser.treeRows.map(\.item.name))
        leave(drag)
        panel.contentView = nil
        w.focusedBrowser.viewMode = .columns
        panel = await show(BrowserPane(browser: w.focusedBrowser, paneIndex: 0))
        drag = enter(first, panel, 80, 18)
        let column = await Unit.settle(3) { w.focusedBrowser.columnFolder?.lastPathComponent == "Alpha" }
        leave(drag)
        await pause(0.5)
        let second = try file("second.txt", in: source)
        let below = drop(enter(second, panel, 330, 300)), sorted = await Unit.settle(3) { exists("second.txt", in: outer) }
        Unit.check("SL-06", column && below && sorted && here() == root.lastPathComponent, [column, below, sorted])
        panel.contentView = nil

        // Drives: the startup disk opens but takes nothing, another one does both.
        w.selection = .computer
        let drives = w.focusedBrowser.drives
        drives.viewMode = .icons
        await drives.reload()
        panel = await show(ComputerDrivesView(model: drives, paneIndex: 0))
        let third = try file("third.txt", in: source)
        drag = enter(third, panel, 100, 110)
        let refused = drag.map { $0.0.draggingUpdated($0.1).isEmpty } == true && !drop(drag)
        await pause(0.3)
        drag = enter(third, panel, 100, 110)
        let opened = await Unit.settle(3) { !w.focusedBrowser.showsComputer && w.focusedBrowser.directory.path == "/" }
        Unit.check("SL-07", refused && opened && exists("third.txt", in: source) && drives.items.first?.drive?.takesFiles == false, [refused, opened])
        leave(drag)
        panel.contentView = nil
        let disk = ComputerVolumeItem(url: inner, name: "Disk", total: 1, free: 1, category: .removable, canEject: true, takesFiles: true)
        let item = FileItem(url: inner, name: "Disk", isDirectory: true, isPackage: false, isHidden: false, size: 1, modified: nil, created: nil,
                            kind: disk.category.kind, tags: [], drive: disk)
        panel = await show(Color.clear.frame(width: 700, height: 500).takesFiles(into: item, in: drives, w))
        let given = drop(enter(third, panel, 100, 100)), stored = await Unit.settle(3) { exists("third.txt", in: inner) }
        Unit.check("SL-08", given && stored, [given, stored])
        panel.contentView = nil
        w.selection = .home
    }

    // MARK: Context menu

    @MainActor static func contextMenu(_ store: AppStore, in root: URL) async throws {
        guard #available(macOS 14.4, *) else { return }
        let a = try folder("a", in: root), b = try folder("b", in: root), text = try file("note.txt", in: root)
        let w = await window(store, at: root)
        func check(_ urls: [URL]) -> (top: [String], advanced: [String], places: [String]) {
            let menu = itemMenu(urls, w, store)
            return (titles(menu), titles(submenu("Advanced Operations", of: menu)), titles(submenu("Open in", of: menu)))
        }
        let one = check([a]), two = check([a, b]), single = check([text]), mixed = check([a, text])
        Unit.check("CM-01", one.places == ["New Window", "New Tab", "New Panel"] && two.places == one.places
            && !single.top.contains("Open in") && !mixed.top.contains("Open in"), [one.top, one.places, single.top])
        let always = ["New Folder with Selection…", "Password Protect…"]
        func basic(_ names: [String]) -> [String] { names.filter { !$0.isEmpty } }
        Unit.check("CM-03", basic(single.advanced) == always && one.advanced.isEmpty && two.advanced.isEmpty
            && basic(mixed.advanced) == ["Flat Copy (Files Only)", always[0]] + always.dropFirst(), [single.advanced, mixed.advanced])

        // The menu of folders. The row of tags has no title of its own.
        try FinderTag.set(FinderTagDefinition(name: "CM tag", colorIndex: 4), enabled: true, on: a)
        await w.focusedBrowser.reload()
        store.sidebarGroupOrders["tags"] = ["CM tag"]
        let catalogued = await Unit.settle { FinderTagCatalog.shared.tags.contains { $0.name == "CM tag" } }
        func layout(_ menu: NSMenu) -> [String] { menu.items.map { $0.isSeparatorItem ? "-" : $0.submenu.map(TagDotsRow.isRow) == true ? "tags" : $0.title == "Rename…" ? "Rename" : $0.title } }
        let customize = FolderBadge.isSupported ? ["Customize Folder…"] : []
        let whole = layout(itemMenu([a], w, store))
        let expected = ["Open", "Open in", "-", "Copy", "Cut", "Rename", "Duplicate", "Make Alias", "Compress", "Paste", "Move to Trash", "-", "Peek", "Quick Look", "Show Info", "Copy Path", "-",
                        store.t("browser.share"), "-", "tags", "All Tags"] + customize + ["-", "Open in Terminal", "Open in Editor", "-", "Quick Actions", "Add to", "-", "Open in Finder"]
        Unit.check("CM-09", catalogued && whole.map { $0.hasPrefix("Share") ? store.t("browser.share") : $0 } == expected
            && layout(itemMenu([a, b], w, store)) == whole.map { $0 == "Rename" ? "Rename 2 Items…" : $0 }, whole)
        let plain = itemMenu([text], w, store), ofFile = layout(plain)
        Unit.check("CM-02", ofFile.map { $0.hasPrefix("Share") ? store.t("browser.share") : $0 }
            == ["Open", "Open With", "-", "Copy", "Cut", "Rename", "Duplicate", "Make Alias", "Compress", "Move to Trash", "-", "Peek", "Quick Look", "Show Info", "Copy Path", "-",
                store.t("browser.share"), "-", "tags", "All Tags", "-", "Advanced Operations", "Convert", "-", "Quick Actions", "Add to", "-", "Open in Finder"]
            && submenu("Convert", of: plain)?.items.map(\.isEnabled) == [false, false], ofFile)
        func dots(_ urls: [URL]) -> NSMenu? {
            let menu = itemMenu(urls, w, store).items.first { $0.submenu.map(TagDotsRow.isRow) == true }?.submenu
            menu?.update()
            return menu
        }
        func dot(_ urls: [URL]) -> NSMenuItem? { dots(urls)?.items.first { $0.title == "CM tag" } }
        let before = [dot([a])?.state, dot([b])?.state, dot([a, b])?.state] == [.on, .off, .off] && dot([a])?.image?.isTemplate == false
        if let menu = dots([a, b]), let index = menu.items.firstIndex(where: { $0.title == "CM tag" }) { menu.performActionForItem(at: index) }
        let given = await Unit.settle { FinderTag.names(on: b) == ["CM tag"] && dot([a, b])?.state == .on }
        if let menu = dots([a, b]), let index = menu.items.firstIndex(where: { $0.title == "CM tag" }) { menu.performActionForItem(at: index) }
        let taken = await Unit.settle { FinderTag.names(on: a).isEmpty && FinderTag.names(on: b).isEmpty }
        Unit.check("CM-10", before && given && taken && (dots([a])?.items.count ?? 0) <= TagDotsMenuItem.limit, [before, given, taken])

        // The row that takes the place of the submenu, and the menu with all of the tags.
        do {
            let opened = itemMenu([a, b], w, store)
            TagDotsRow.replaceTags(in: opened)
            let row = opened.items.compactMap { $0.view as? TagDotsRow }.first
            let first = row?.index(at: NSPoint(x: 24, y: 17)), rest = row?.shownName
            let elements = row?.accessibilityChildren()?.compactMap { $0 as? NSAccessibilityElement } ?? []
            Unit.check("CM-16 row", first == 0 && rest == "Tags" && elements.first?.accessibilityLabel() == "CM tag"
                && !opened.items.contains { $0.submenu.map(TagDotsRow.isRow) == true }, [first as Any, rest as Any, elements.count])
            func hover(_ x: CGFloat) -> String? {
                guard let event = NSEvent.mouseEvent(with: .mouseMoved, location: row?.convert(NSPoint(x: x, y: 17), to: nil) ?? .zero, modifierFlags: [],
                                                     timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 0, pressure: 0) else { return nil }
                row?.mouseMoved(with: event)
                return row?.shownName
            }
            let names = [hover(24), hover(5)]
            Unit.check("CM-16 name", names == ["CM tag", "Tags"], names)
            // SwiftUI makes the items again when the right-click changes the selection.
            TagDotsRow.install()
            let changing = itemMenu([a, b], w, store)
            func rows() -> Int { changing.items.filter { $0.view is TagDotsRow && $0.submenu == nil }.count }
            NotificationCenter.default.post(name: NSMenu.didBeginTrackingNotification, object: changing)
            let atFirst = rows()
            for item in itemMenu([a, b], w, store).items where item.submenu.map(TagDotsRow.isRow) == true {
                let again = NSMenuItem(), tags = item.submenu
                item.submenu = nil
                again.submenu = tags
                changing.addItem(again)
            }
            let later = rows()
            NotificationCenter.default.post(name: NSMenu.didEndTrackingNotification, object: changing)
            Unit.check("CM-18", atFirst == 1 && later == 2, [atFirst, later])
            row?.choose(0)
            let dotted = await Unit.settle { FinderTag.names(on: a) == ["CM tag"] && FinderTag.names(on: b) == ["CM tag"] }
            Unit.check("CM-16 chosen", dotted, [FinderTag.names(on: a), FinderTag.names(on: b)])
            store.hideSidebarItem("tags", "CM tag")
            let full = itemMenu([a, b], w, store), every = submenu("All Tags", of: full)
            every?.update()
            let listedAll = every?.items.first { $0.title == "CM tag" }?.state == .on && every?.items.contains { $0.title == "Show All" } == false
            Unit.check("CM-17", listedAll && dot([a, b]) == nil, every?.items.map(\.title) as Any)
            store.showSidebarItem("tags", "CM tag")
        }
        for url in [a, b] { try FinderTag.removeAll(on: url) }
        await w.focusedBrowser.reload()
        store.sidebarGroupOrders["tags"] = nil
        func paste(_ urls: [URL]) -> (NSMenu, Int)? {
            let menu = itemMenu(urls, w, store)
            return menu.items.firstIndex { $0.title == "Paste" }.map { (menu, $0) }
        }
        w.copyToClipboard(urls: [text], cut: false)
        if let (menu, index) = paste([a]) { menu.performActionForItem(at: index) }
        let pasted = await Unit.settle { exists("note.txt", in: a) }
        Unit.check("CM-11", pasted && exists("note.txt", in: root) && paste([a, b]).map { $0.0.items[$0.1].isEnabled } == false, pasted)

        // Customize Folder, and the commands that are only in the File menu.
        let none = FolderBadge.read(on: b)
        try FolderBadge.set(.emoji("🚀"), on: b)
        let rocket = FolderBadge.read(on: b)
        try FolderBadge.set(.symbol("star"), on: b)
        let star = FolderBadge.read(on: b)
        try FolderBadge.set(nil, on: b)
        try FolderBadge.set(nil, on: b)
        Unit.check("CM-12", none == nil && rocket == .emoji("🚀") && star == .symbol("star") && FolderBadge.read(on: b) == nil
            && ["a", "1", "", "a🚀", "🚀👨‍👩‍👧", "❤️"].map(FolderBadge.lastEmoji) == [nil, nil, nil, "🚀", "👨‍👩‍👧", "❤️"], [rocket, star] as [Any])
        func fileMenu(_ urls: [URL]) -> [String] {
            let menu = NSHostingMenu(rootView: FolderOperationItems(urls: urls).environmentObject(w).environmentObject(store))
            menu.update()
            return menu.items.filter { !$0.isSeparatorItem }.map(\.title)
        }
        Unit.check("CM-13", fileMenu([a]) == ["Flat Copy (Files Only)", "Tidy This Folder…"]
            && fileMenu([a, b]) == ["Flat Copy (Files Only)", "Set Operations"]
            && FolderOperationItems.apply(to: [a, b], in: w) && !FolderOperationItems.apply(to: [a, text], in: w) && !FolderOperationItems.apply(to: [], in: w), [fileMenu([a]), fileMenu([a, b])])

        func choose(_ name: String, _ urls: [URL]) {
            guard let menu = submenu("Open in", of: itemMenu(urls, w, store)) else { return }
            if let index = menu.items.firstIndex(where: { $0.title == name }) { menu.performActionForItem(at: index) }
        }
        func shown() -> [String] { (0..<w.paneLayout.paneCount).map { path(w.browser(at: $0).directory) } }
        let place = store.newPaneLocation
        store.newPaneLocation = .drives
        w.setPaneLayout(.single)
        choose("New Panel", [a])
        let first = shown() == [path(root), path(a)] && w.focusedPaneIndex == 1 && !w.browser(at: 1).showsComputer
        choose("New Panel", [b, a])
        let full = shown() == [path(root), path(a), path(b), path(a)] && w.paneLayout == .four && w.focusedPaneIndex == 3
        let item = submenu("Open in", of: itemMenu([b], w, store))?.items.first { $0.title == "New Panel" }
        w.openInNewPanel(b)
        Unit.check("CM-04", first && full && item?.isEnabled == false && shown().count == 4 && shown()[3] == path(a), [first, full, shown()])
        store.newPaneLocation = place
        let tabs = w.tabs.count
        choose("New Tab", [a])
        Unit.check("CM-05", w.tabs.count == tabs + 1 && path(w.focusedBrowser.directory) == path(a) && w.paneLayout == .single)

        // Each new window takes one of the folders; the one after them opens as usual.
        // There is no scene here, so the windows are made by hand.
        let restores = store.restoreTabs, location = store.newWindowLocation
        store.restoreTabs = false
        store.newWindowLocation = .home
        choose("New Window", [b, a])
        let asked = store.foldersForNewWindows.map(path) == [path(b), path(a)]
        let opened = (0..<3).map { _ in
            let next = WindowState(initialDirectory: root, autoLoad: false)
            next.attach(store: store)
            return next
        }
        let there = await Unit.settle { opened[0].isBrowsingFolder && opened[1].isBrowsingFolder }
            && opened.prefix(2).map { path($0.focusedBrowser.directory) } == [path(b), path(a)]
            && opened.prefix(2).allSatisfy { $0.tabs.count == 1 && !$0.canGoBack }
        Unit.check("CM-06", asked && there && opened[2].selection == .home && store.foldersForNewWindows.isEmpty, [asked, there])
        store.restoreTabs = restores
        store.newWindowLocation = location

        // The menu of the empty space.
        w.setPaneLayout(.single)
        w.openFolder(root)
        let page = w.focusedBrowser
        func empty() -> NSMenu {
            let menu = NSHostingMenu(rootView: FolderContextMenu(directory: root, browser: page).environmentObject(w).environmentObject(store))
            menu.update()
            return menu
        }
        let space = empty().items.map { $0.isSeparatorItem ? "-" : $0.title }
        Unit.check("CM-07", space == ["New Folder", "New File", "-", "Paste", "-", "Show Info", "Copy Path", "-", "View", "Sorting", "Grouping", "Panels", "-",
                                      "Open in Terminal", "Open in Editor", "-", "Quick Actions", "Add to", "-", "Open in Finder"], space)
        // Add to, the same in all three.
        let kept = (store.workspaces, store.folderBookmarks, store.pinnedFolders)
        store.folderBookmarks = []
        store.pinnedFolders = []
        store.workspaces = []
        func addTo(_ menu: NSMenu) -> NSMenu { submenu("Add to", of: menu) ?? NSMenu() }
        let menus = [empty(), itemMenu([a], w, store), itemMenu([text], w, store)].map(addTo)
        let same = menus.allSatisfy { titles($0) == ["Collections", "Workspace", "Favorites", "Pinned"] }
            && menus.map { $0.items.last?.isEnabled } == [true, true, false]
            && titles(submenu("Workspace", of: menus[0])) == ["No workspaces"]
        func add(_ name: String, _ urls: [URL]) {
            let menu = addTo(itemMenu(urls, w, store))
            if let index = menu.items.firstIndex(where: { $0.title == name }) { menu.performActionForItem(at: index) }
        }
        store.toggleBookmark(a)
        add("Favorites", [a, b])
        add("Pinned", [a, b])
        let both = [a, b].allSatisfy { store.isBookmarked($0) && store.isPinned($0) }
            && addTo(itemMenu([a, b], w, store)).items.suffix(2).allSatisfy { $0.state == .on }
        add("Favorites", [a, b])
        add("Pinned", [a])
        let less = ![a, b].contains(where: store.isBookmarked) && !store.isPinned(a) && store.isPinned(b)
        store.workspaces = [Workspace(name: "CM space", cover: "Purple")]
        if let menu = submenu("Workspace", of: addTo(itemMenu([text], w, store))), titles(menu) == ["CM space"] { menu.performActionForItem(at: 0) }
        let placed = store.workspaces.first?.paths.map { URL(fileURLWithPath: $0).lastPathComponent } == ["note.txt"]
        Unit.check("CM-14", same && both && less && placed, [same, both, less, placed, menus.map { titles($0) }] as [Any])
        (store.workspaces, store.folderBookmarks, store.pinnedFolders) = kept
        func pick(_ name: String, in title: String) -> Bool {
            guard let menu = submenu(title, of: empty()), let index = menu.items.firstIndex(where: { $0.title == name }) else { return false }
            menu.performActionForItem(at: index)
            return submenu(title, of: empty())?.items.first { $0.title == name }?.state == .on
        }
        let old = (page.viewMode, page.sortKey, page.sortAscending, page.grouping)
        page.sortAscending = true
        let listed = pick("List", in: "View") && page.viewMode == .list
        let sorted = pick("Size", in: "Sorting") && page.sortKey == .size
        _ = pick("Sort Descending", in: "Sorting")
        let grouped = pick("Kind", in: "Grouping") && page.grouping == .kind && page.viewMode == .icons
        let split = pick("Stacked", in: "Panels") && w.paneLayout == .dualVertical
        let names = ["View", "Sorting", "Grouping", "Panels"].map { titles(submenu($0, of: empty())) }
        store.savedLayouts = []
        let noSaves = titles(submenu("Panels", of: empty())) == PaneLayout.allCases.map(\.label) + ["Swap Panes"]
        func layouts() -> NSMenu {
            let menu = NSHostingMenu(rootView: SavedLayoutItems().environmentObject(w).environmentObject(store))
            menu.update()
            return menu
        }
        let first2 = titles(layouts())
        w.saveCurrentLayout(named: "CM layout")
        let listedLayouts = titles(submenu("Saved Layouts", of: layouts()))
        Unit.check("CM-15", noSaves && first2 == ["Save Current Layout…"] && listedLayouts.filter { !$0.isEmpty } == ["CM layout", "Clear Saved Layouts"], [noSaves, first2, listedLayouts] as [Any])
        store.savedLayouts = []
        Unit.check("CM-08", listed && sorted && !page.sortAscending && grouped && split, [listed, sorted, page.sortAscending, grouped, split, names] as [Any])
        w.setPaneLayout(.single)
        (page.viewMode, page.sortKey, page.sortAscending, page.grouping) = old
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
