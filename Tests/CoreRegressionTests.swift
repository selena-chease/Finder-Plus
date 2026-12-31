import Foundation
import AppKit
import PDFKit
import CryptoKit

@main
struct FinderPlusRegressions {
    @MainActor static func main() async throws {
        try await securityRegressions()
        try homeWidgetRegressions()
        let vaultMaster = SymmetricKey(size: .bits256)
        let vaultKey = VaultDisk.key(vaultMaster)
        let record = VaultEntry(kind: .login, title: "Hidden title", folder: "Example", tags: "Sensitive",
                                fields: ["Password":"secret value"], attachment: Data("private attachment".utf8))
        let sealed = try VaultDisk.seal([record], key: vaultKey)
        for marker in ["Hidden title", "secret value", "private attachment"] {
            precondition(sealed.range(of: Data(marker.utf8)) == nil)
        }
        let decoded = try VaultDisk.open(sealed, key: vaultKey)
        precondition(decoded.first?.fields == record.fields && decoded.first?.attachment == record.attachment)
        precondition(record.matches("sensitive") && !record.matches("secret value"))
        var damaged = sealed
        damaged[damaged.count - 1] ^= 1
        precondition((try? VaultDisk.open(damaged, key: vaultKey)) == nil)
        precondition((try? VaultDisk.open(sealed, key: vaultMaster)) == nil)
        print("PASS: Collections encrypted records, attachment, search boundaries, wrong key and tamper rejection")
        let plainCollection = FileCollection(id: UUID(), name: "Recipes", encrypted: false)
        let privateCollection = FileCollection(id: UUID(), name: "Receipts", encrypted: true)
        precondition(FileCollection.original.url == VaultDisk.url)
        precondition(plainCollection.url != privateCollection.url && privateCollection.url != VaultDisk.url)
        let clearData = try plainCollection.encode([record], key: nil)
        let clearItems = try plainCollection.decode(clearData, key: nil)
        precondition(clearItems.first?.fields == record.fields)
        precondition((try? privateCollection.encode([record], key: nil)) == nil)
        precondition((try? privateCollection.decode(clearData, key: vaultKey)) == nil)
        precondition((try? plainCollection.decode(sealed, key: nil)) == nil)
        let originalItems = try FileCollection.original.decode(sealed, key: vaultKey)
        precondition(originalItems.first?.id == record.id)
        var catalogState = PersistedState()
        catalogState.collections = [.original, plainCollection, privateCollection]
        let restoredCatalog = try JSONDecoder().decode(PersistedState.self, from: JSONEncoder().encode(catalogState))
        precondition(restoredCatalog.collections == catalogState.collections)
        print("PASS: collection storage isolation, encryption mode, legacy vault and catalog persistence")
        // Old workspace records must decode without the newly added resources.
        let oldJSON = """
        {"id":"D6B0E8C9-CF35-4B29-B7D9-F9A7F241CC12","name":"Existing","paths":["/tmp/example"],"note":"Old description","cover":"Blue"}
        """
        var workspace = try JSONDecoder().decode(Workspace.self, from: Data(oldJSON.utf8))
        precondition(workspace.content.isEmpty && workspace.paths == ["/tmp/example"] && workspace.note == "Old description")
        workspace.content.append(WorkspaceResource(kind: .note, title: "Résumé", value: "Note with İ, ß, and emoji 🔍"))
        workspace.content.append(WorkspaceResource(kind: .webpage, title: "Example", value: "https://example.com"))
        var state = PersistedState()
        state.workspaces = [workspace]
        state.themeAccent = 0x22BB77
        state.folderIconStyle = FolderIconStyle.finder.rawValue
        state.customLocationPaths = ["/tmp/example"]
        state.tagSeedPaths = ["/tmp/tagged"]
        state.sidebarGroupOrders = ["locations": ["B", "A"], "tags": ["Project B", "Project A"]]
        state.recentPaths = ["/tmp/example"]
        state.folderBookmarks = [FolderBookmark(name: "Bookmarked file", path: "/tmp/example")]
        let roundTrip = try JSONDecoder().decode(PersistedState.self, from: JSONEncoder().encode(state))
        precondition(roundTrip.workspaces.first?.content.count == 2)
        precondition(roundTrip.folderBookmarks == state.folderBookmarks && roundTrip.recentPaths == state.recentPaths)
        precondition(roundTrip.folderIconStyle == "finder" && PersistedState().folderIconStyle == nil)
        precondition(roundTrip.themeAccent == state.themeAccent && roundTrip.customLocationPaths == state.customLocationPaths)
        precondition(roundTrip.tagSeedPaths == state.tagSeedPaths && roundTrip.sidebarGroupOrders == state.sidebarGroupOrders)
        precondition(SidebarOrdering.apply(saved: ["B", "removed", "A", "B"], current: ["A", "B", "C"]) == ["B", "A", "C"])
        // The visual insertion gap and the persisted order must agree for
        // every source row, hit-row and half of a row (including boundaries).
        let rowIDs = ["A", "B", "C", "D"]
        precondition(SidebarInsertionEdge.at(y: 0, height: 26) == .before)
        precondition(SidebarInsertionEdge.at(y: 12.9, height: 26) == .before)
        precondition(SidebarInsertionEdge.at(y: 13, height: 26) == .after)
        precondition(SidebarInsertionEdge.at(y: 25.9, height: 26) == .after)
        precondition(SidebarInsertionEdge.at(y: 39, height: 80) == .before)
        precondition(SidebarInsertionEdge.at(y: 41, height: 80) == .after)
        for (sourceIndex, source) in rowIDs.enumerated() {
            for (hitIndex, hit) in rowIDs.enumerated() {
                for edge in [SidebarInsertionEdge.before, .after] {
                    let insertion = SidebarOrdering.boundary(in: rowIDs, row: hit, edge: edge)!
                    let slot = hitIndex + (edge == .after ? 1 : 0)
                    var expected = rowIDs
                    expected.remove(at: sourceIndex)
                    expected.insert(source, at: slot - (sourceIndex < slot ? 1 : 0))
                    precondition(SidebarOrdering.insert(rowIDs, source: source, at: insertion) == expected)
                }
            }
        }
        let firstBoundary = SidebarOrdering.boundary(in: rowIDs, row: "A", edge: .before)!
        let lastBoundary = SidebarOrdering.boundary(in: rowIDs, row: "D", edge: .after)!
        precondition(SidebarOrdering.insert(rowIDs, source: "D", at: firstBoundary) == ["D", "A", "B", "C"])
        precondition(SidebarOrdering.insert(rowIDs, source: "A", at: lastBoundary) == ["B", "C", "D", "A"])
        precondition(SidebarOrdering.insert(rowIDs, source: "external", at: firstBoundary) == rowIDs)
        precondition(SidebarOrdering.boundary(in: rowIDs, row: "missing", edge: .before) == nil)
        precondition(SidebarOrdering.boundary(in: rowIDs, row: "A", edge: .after) ==
                     SidebarOrdering.boundary(in: rowIDs, row: "B", edge: .before))
        print("PASS: exact sidebar insertion boundaries, first/last positions and all drag directions")

        Theme.setAccent(0x22BB77)
        precondition(AccentPalette.shared.hex == 0x22BB77)
        Theme.setAccent(Theme.defaultAccent)
        print("PASS: persistent theme color, custom locations, tag sources, per-group ordering")
        print("PASS: existing workspace decoding, notes/webpages, file bookmarks and recents persistence")

        // One name per location, in the chosen language, wherever it is shown.
        let applications = URL(fileURLWithPath: "/Applications")
        let homeFolder = FileManager.default.homeDirectoryForCurrentUser
        let previousLanguage = L10n.active
        let applicationsNames = ["en": "Applications", "hu": "Alkalmazások", "de": "Programme", "fr": "Applications"]
        for language in AppLanguage.explicitLanguages {
            L10n.setActive(language: language.rawValue)
            let name = applications.displayName
            if let expected = applicationsNames[language.rawValue] { precondition(name == expected) }
            precondition(applications.labelName == name)
            precondition(BrowserModel(directory: applications, autoLoad: false).title == name)
            precondition(FolderBookmark(name: "Alkalmazások", path: "/Applications").displayName == name)
        }
        L10n.setActive(language: "hu")
        precondition(homeFolder.appendingPathComponent("Documents").displayName == "Dokumentumok")
        precondition(homeFolder.appendingPathComponent("Projects/Documents").labelName == "Documents")
        precondition(FolderBookmark(name: "My apps", path: "/Applications").displayName == "My apps")
        L10n.setActive(language: previousLanguage)
        precondition(URL(fileURLWithPath: "/Applications/Utilities").folderHierarchy.map(\.path) == ["/", "/Applications", "/Applications/Utilities"])
        let cloudDocs = homeFolder.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")
        precondition(cloudDocs.appendingPathComponent("Work").folderHierarchy.map(\.lastPathComponent) == ["com~apple~CloudDocs", "Work"])
        print("PASS: localized location names and folder hierarchy")

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("finder-plus-check-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let tagged = dir.appendingPathComponent("tagged.txt")
        let untagged = dir.appendingPathComponent("untagged.txt")
        try Data("test".utf8).write(to: tagged)
        try Data("test".utf8).write(to: untagged)
        try FinderTag.set(FinderTagDefinition(name: "Project A", colorIndex: 6), enabled: true, on: tagged)
        try FinderTag.set(FinderTagDefinition(name: "Project B", colorIndex: 3), enabled: true, on: tagged)
        let browser = BrowserModel(directory: dir, autoLoad: false)
        await browser.reload()
        precondition(browser.alternateRows == [browser.items[1].url])
        precondition(browser.dateGroups.isEmpty, "dates are not grouped while nobody asks for it")
        browser.grouping = .date
        for _ in 0..<100 where browser.dateGroups.isEmpty { try? await Task.sleep(nanoseconds: 20_000_000) }
        precondition(browser.files.count == 2 && browser.dateGroups.flatMap(\.items).count == 2)
        browser.filter = "missing"
        browser.filter = "untagged"
        await browser.reload()
        precondition(browser.items.map(\.name) == ["untagged.txt"] && browser.alternateRows.isEmpty)
        browser.filter = ""
        await browser.reload()
        print("PASS: latest filter, date buckets and list stripes after background loading")
        browser.grouping = .tags
        precondition(browser.tagGroups.count == 3)
        precondition(browser.tagGroups.first { $0.tag == "Project A" }?.items.map { $0.url.lastPathComponent } == ["tagged.txt"])
        precondition(browser.tagGroups.first { $0.tag == "Project B" }?.items.map { $0.url.lastPathComponent } == ["tagged.txt"])
        precondition(browser.tagGroups.first { $0.tag == nil }?.items.map { $0.url.lastPathComponent } == ["untagged.txt"])
        browser.viewMode = .list
        precondition(browser.grouping == .none)
        precondition(FinderTag.colorIndices(on: tagged) == ["Project A": 6, "Project B": 3])
        precondition(FinderTag.names(on: tagged) == ["Project A", "Project B"])
        await FinderTagCatalog.shared.registerURLs([tagged])
        // The colour Finder stored with the tag stays on the file but is never shown.
        precondition(FinderTagCatalog.shared.tags.contains { $0.name == "Project A" && $0.colorIndex == nil })
        precondition(FinderTag.color(for: "Project A") == nil)
        precondition(FinderTagCatalog.shared.registeredURLs(for: "Project B").contains(tagged.standardizedFileURL))
        let records = ["FinderTags": [["n": "Recolored", "l": 4], ["n": "Cleared", "l": 0]]]
        let bytes = try PropertyListSerialization.data(fromPropertyList: records, format: .binary, options: 0)
        let tags = FinderTagPreferences.definitions(["values": ["FinderTagDict": ["value": bytes]]])
        precondition(tags.map(\.name) == ["Recolored", "Cleared"])
        precondition(FinderTag.decode("Unknown color").colorIndex == nil)
        precondition(FinderTag.decode("No Color\n0").colorIndex == 0)
        precondition(FinderTag.colorIndices(on: tagged)["Project A"] == 6)
        print("PASS: grouping by actual Finder tags, multiple tags, Finder colors kept on file but not shown, untagged group")

        let secondFolder = dir.appendingPathComponent("second", isDirectory: true)
        let thirdFolder = dir.appendingPathComponent("third", isDirectory: true)
        try FileManager.default.createDirectory(at: secondFolder, withIntermediateDirectories: false)
        try FileManager.default.createDirectory(at: thirdFolder, withIntermediateDirectories: false)
        let window = WindowState(initialDirectory: dir, autoLoad: false)
        let first = window.activeTabID!
        window.newTab(directory: secondFolder)
        let second = window.activeTabID!
        window.newTab(directory: thirdFolder)
        let third = window.activeTabID!
        window.activateTab(first)
        precondition(window.activeTabID == first && window.activeBrowser?.directory == dir)
        window.closeTab(second)
        precondition(window.activeTabID == first && window.tabs.count == 2)
        window.cycleTab(by: 1)
        precondition(window.activeTabID == third && window.activeBrowser?.directory == thirdFolder)
        window.moveTab(dragged: third, target: first, edge: .before)
        precondition(window.orderedTabs.map(\.id) == [third, first] && window.activeTabID == third)
        window.moveTab(dragged: third, target: first, edge: .after)
        precondition(window.orderedTabs.map(\.id) == [first, third] && window.activeTabID == third)
        window.moveTab(dragged: third, target: first, edge: .before)
        window.tabs.first(where: { $0.id == third })?.pinned = true
        window.moveTab(dragged: first, target: third, edge: .before)
        precondition(window.orderedTabs.map(\.id) == [third, first] && window.activeTabID == third)
        window.tabs.first(where: { $0.id == third })?.pinned = false
        window.closeTab(third)
        precondition(window.activeTabID == first)
        window.activeTab?.pinned = true
        window.closeActiveTab()
        precondition(window.tabs.count == 1)
        window.activeTab?.pinned = false
        window.closeActiveTab()
        precondition(window.tabs.isEmpty && window.activeTabID == nil && window.selection == .home)
        window.newTab(directory: dir)

        // A folder opened from Home gets its own tab; the open one keeps its folder.
        let beforeHome = window.activeTabID!
        window.selection = .home
        window.openInNewTab(secondFolder)
        precondition(window.tabs.count == 2 && window.activeTabID != beforeHome && window.isBrowsingFolder)
        precondition(window.focusedBrowser.directory.path == secondFolder.path)
        window.closeActiveTab()
        precondition(window.activeTabID == beforeHome && window.focusedBrowser.directory.path == dir.path)

        // Duplicating copies folders, panes and view options, next to the original.
        let original = window.activeTabID!
        window.setPaneLayout(.dualHorizontal)
        window.browser(at: 1).navigate(to: secondFolder)
        window.browser(at: 0).viewMode = .list
        window.newTab(directory: thirdFolder)
        let last = window.activeTabID!
        window.duplicateTab(original)
        let copy = window.activeTabID!
        precondition(window.orderedTabs.map(\.id) == [original, copy, last])
        precondition(window.paneLayout == .dualHorizontal && window.browser(at: 0).viewMode == .list)
        precondition(window.browser(at: 0).directory.path == dir.path && window.browser(at: 1).directory.path == secondFolder.path)
        window.togglePin(last)
        window.duplicateTab(last)
        let unpinnedCopy = window.activeTabID!
        precondition(window.orderedTabs.map(\.id) == [last, unpinnedCopy, original, copy] && !window.activeTab!.pinned)
        window.togglePin(last)
        [copy, unpinnedCopy, last].forEach(window.closeTab)
        precondition(window.tabs.map(\.id) == [original])
        window.browser(at: 0).viewMode = .icons
        window.setPaneLayout(.single)

        // Every tab owns its own layout, secondary browser models, focus and paths.
        let layoutTab = window.activeTabID!
        window.setPaneLayout(.four)
        let secondaryPane = window.browser(at: 1)
        await window.open([secondFolder], in: secondaryPane)?.value
        precondition(secondaryPane.directory.standardizedFileURL == secondFolder.standardizedFileURL)
        precondition(window.activeBrowser?.directory == dir && window.focusedPaneIndex == 1)
        window.browser(at: 3).navigate(to: thirdFolder)
        window.focusedPaneIndex = 3
        window.newTab(directory: thirdFolder)
        let independentTab = window.activeTabID!
        precondition(window.paneLayout == .single && window.focusedPaneIndex == 0)
        window.setPaneLayout(.dualVertical)
        precondition(window.browser(at: 1) !== secondaryPane)
        window.browser(at: 1).navigate(to: dir)
        window.focusedPaneIndex = 1

        window.activateTab(layoutTab)
        precondition(window.paneLayout == .four && window.focusedPaneIndex == 3)
        precondition(window.browser(at: 1) === secondaryPane)
        precondition(window.browser(at: 3).directory.standardizedFileURL == thirdFolder.standardizedFileURL)
        window.moveTab(dragged: independentTab, target: layoutTab, edge: .before)
        precondition(window.activeTabID == layoutTab && window.paneLayout == .four)
        let encodedTab = try JSONEncoder().encode(window.activeTab!.persisted)
        let restoredLayoutTab = TabModel(persisted: try JSONDecoder().decode(PersistedTab.self, from: encodedTab))
        precondition(restoredLayoutTab.paneLayout == .four && restoredLayoutTab.focusedPaneIndex == 3)
        precondition(restoredLayoutTab.extraPanes[0].directory.path == secondFolder.path)
        precondition(restoredLayoutTab.extraPanes[2].directory.path == thirdFolder.path)

        window.activateTab(independentTab)
        precondition(window.paneLayout == .dualVertical && window.focusedPaneIndex == 1)
        precondition(window.browser(at: 1).directory.standardizedFileURL == dir.standardizedFileURL)
        window.setPaneLayout(.single)
        precondition(window.focusedPaneIndex == 0)
        window.setPaneLayout(.dualHorizontal)
        precondition(window.browser(at: 1).directory.standardizedFileURL == dir.standardizedFileURL)
        window.closeTab(independentTab)
        precondition(window.activeTabID == layoutTab && window.paneLayout == .four && window.focusedPaneIndex == 3)

        precondition(window.selection == window.sidebarItem(for: thirdFolder))
        window.openFolder(secondFolder)
        precondition(window.focusedPaneIndex == 3 && window.focusedBrowser.directory.path == secondFolder.path)
        precondition(window.browser(at: 0).directory.path == dir.path)
        window.focusedBrowser.goBack()
        precondition(window.selection == window.sidebarItem(for: thirdFolder))
        window.browser(at: 1).navigate(to: dir)
        precondition(window.focusedPaneIndex == 3 && window.selection == window.sidebarItem(for: thirdFolder))
        window.selection = .home
        window.showBrowser()
        precondition(window.focusedPaneIndex == 3 && window.selection == window.sidebarItem(for: thirdFolder))
        window.focusedPaneIndex = 1
        precondition(window.selection == window.sidebarItem(for: dir))
        window.openFolder(secondFolder)
        window.newTab()
        precondition(window.focusedBrowser.directory.path == secondFolder.path)
        window.closeActiveTab()
        precondition(window.focusedPaneIndex == 1 && window.selection == window.sidebarItem(for: secondFolder))
        window.setPaneLayout(.single)
        precondition(window.selection == window.sidebarItem(for: dir))
        print("PASS: active pane navigation, sidebar sync, independent history and focus restoration")

        let shareWindow = WindowState(initialDirectory: dir, autoLoad: false)
        shareWindow.selection = .folder(dir.path)
        shareWindow.setPaneLayout(.dualHorizontal)
        let primaryShare = shareWindow.browser(at: 0)
        let secondaryShare = shareWindow.browser(at: 1)
        primaryShare.selection = [tagged]
        secondaryShare.selection = [secondFolder, untagged]
        shareWindow.focusedPaneIndex = 1
        precondition(Set(FileShareTargets.toolbar(in: shareWindow)) == [secondFolder, untagged])
        precondition(FileShareTargets.toolbar(in: shareWindow, browser: primaryShare).isEmpty)
        precondition(FileShareTargets.context(clicked: untagged, selection: secondaryShare.selection).count == 2)
        precondition(FileShareTargets.context(clicked: tagged, selection: secondaryShare.selection) == [tagged])
        precondition(FileShareTargets.files([tagged, tagged, URL(string: "https://example.invalid")!]) == [tagged])
        shareWindow.focusedPaneIndex = 0
        precondition(FileShareTargets.toolbar(in: shareWindow) == [tagged])
        primaryShare.selection = []
        precondition(FileShareTargets.toolbar(in: shareWindow).isEmpty)
        primaryShare.selection = [tagged]
        shareWindow.showSearch = true
        precondition(FileShareTargets.toolbar(in: shareWindow).isEmpty)
        shareWindow.peekState = PeekState(urls: [untagged, tagged], index: 0)
        precondition(FileShareTargets.toolbar(in: shareWindow) == [untagged])
        shareWindow.peekState = nil
        shareWindow.closeSearch()
        shareWindow.selection = .home
        precondition(FileShareTargets.toolbar(in: shareWindow).isEmpty)
        shareWindow.selection = .markdown(tagged)
        precondition(FileShareTargets.toolbar(in: shareWindow) == [tagged])
        precondition(AppLanguage.explicitLanguages.allSatisfy {
            L10n.t("browser.share", language: $0.rawValue) != "browser.share"
        })
        print("PASS: file sharing uses explicit context targets, active-pane selections, previews and localized labels")

        print("PASS: independent pane layouts, folder navigation, focus, tab reorder/close and persisted sessions")

        window.peek(url: tagged, in: browser)
        precondition(window.peekState?.url?.resolvingSymlinksInPath().path == tagged.resolvingSymlinksInPath().path)
        window.peek(url: secondFolder, in: browser)
        precondition(window.peekState?.url?.resolvingSymlinksInPath().path == secondFolder.resolvingSymlinksInPath().path)
        precondition(PeekState(urls: [], index: 0).url == nil)
        // Native Quick Look steps through the folder's items; a URL outside the
        // listing previews alone. Without the native setting, Space opens Peek.
        window.peekState = nil
        window.quickLook(tagged, in: browser)
        precondition(window.quickLookURL.map { window.quickLookItems.contains($0) } == true)
        precondition(window.quickLookItems.count == browser.items.count)
        let outside = URL(fileURLWithPath: "/private/var/empty/outside.txt")
        window.quickLook(outside, in: browser)
        precondition(window.quickLookURL == outside && window.quickLookItems == [outside])
        window.quickLookURL = nil
        window.quickPreview(url: tagged, in: browser)
        precondition(window.peekState != nil && window.quickLookURL == nil)
        precondition(AppStore.iconSizeSteps.count == 7)
        // Shell scripts run in a terminal: directly when executable, otherwise
        // through their #! interpreter or the shell their extension names.
        let script = URL(fileURLWithPath: "/tmp/it's here/build.sh")
        precondition(ScriptRunner.isScript(script) && ScriptRunner.isScript(URL(fileURLWithPath: "/a/B.COMMAND")))
        precondition(!ScriptRunner.isScript(URL(fileURLWithPath: "/a/notes.txt")))
        precondition(ScriptRunner.commandLine(for: script, executable: true, shebang: nil) == "'/tmp/it'\\''s here/build.sh'")
        precondition(ScriptRunner.commandLine(for: script, executable: false, shebang: "/usr/bin/env bash").hasPrefix("/usr/bin/env bash '"))
        precondition(ScriptRunner.commandLine(for: script, executable: false, shebang: nil).hasPrefix("/bin/sh '"))
        precondition(ScriptRunner.commandLine(for: URL(fileURLWithPath: "/a/x.zsh"), executable: false, shebang: nil) == "/bin/zsh '/a/x.zsh'")
        precondition(ScriptRunner.launcherText(for: script, executable: true, shebang: nil).contains("cd '/tmp/it'\\''s here' || exit 1"))
        let shebangFile = FileManager.default.temporaryDirectory.appendingPathComponent("fp-shebang-\(UUID().uuidString).sh")
        try! "#!/bin/bash -e\necho hi\n".write(to: shebangFile, atomically: true, encoding: .utf8)
        precondition(ScriptRunner.shebang(of: shebangFile) == "/bin/bash -e")
        try! "#!/bin/sh; rm -rf ~\n".write(to: shebangFile, atomically: true, encoding: .utf8)
        precondition(ScriptRunner.shebang(of: shebangFile) == nil)
        try? FileManager.default.removeItem(at: shebangFile)
        print("PASS: shell scripts run directly, by shebang or by extension, with safe quoting")
        print("PASS: tab switching, tab order, background/active/last tab closing, pinned tabs, Peek navigation")
        // Reorder IDs independently of the active route: navigation must never
        // follow a row's old numeric position or open another folder.
        let selectedWorkspace = UUID()
        let anotherWorkspace = UUID()
        window.selection = .workspace(selectedWorkspace)
        let ids = [selectedWorkspace.uuidString, anotherWorkspace.uuidString]
        let reordered = SidebarOrdering.insert(ids, source: ids[0], at: SidebarInsertion(row: ids[1], edge: .after))
        precondition(reordered == [ids[1], ids[0]] && window.selection == .workspace(selectedWorkspace))
        window.selection = .location(dir.path)
        window.updateSidebarSelection(for: dir)
        precondition(window.selection == .location(dir.path))
        window.selection = .folder(dir.path)
        window.updateSidebarSelection(for: dir)
        precondition(window.selection == .folder(dir.path))
        window.protect([tagged])
        if case .protect(let urls) = window.sheet { precondition(urls == [tagged]) } else { preconditionFailure("Protect action missing") }
        let protectedURL = dir.appendingPathComponent("sample.finderlock")
        window.open([protectedURL])
        if case .unlock(let urls) = window.sheet { precondition(urls == [protectedURL]) } else { preconditionFailure("Opening encrypted item must ask for password") }
        window.quickLook(protectedURL)
        if case .unlock = window.sheet {} else { preconditionFailure("Quick Look bypassed unlock") }
        print("PASS: stable sidebar route after reordering and protected-item open, Peek/Quick Look routing")

        // Transparent app and bundle icons must never go through the
        // document-thumbnail renderer. Media and real document previews remain.
        let exampleApp = dir.appendingPathComponent("Example.APP", isDirectory: true)
        try FileManager.default.createDirectory(at: exampleApp, withIntermediateDirectories: false)
        precondition(FileThumbnailStyle.forURL(exampleApp) == .nativeIcon)
        let bundleContents = exampleApp.appendingPathComponent("Contents", isDirectory: true)
        let iconResources = bundleContents.appendingPathComponent("Resources", isDirectory: true)
        try FileManager.default.createDirectory(at: iconResources, withIntermediateDirectories: true)
        let bundleInfo: [String: String] = [
            "CFBundleIdentifier": "com.finderplus.test.example",
            "CFBundlePackageType": "APPL",
            "CFBundleIconFile": "PreviewIcon.png"
        ]
        let infoData = try PropertyListSerialization.data(fromPropertyList: bundleInfo, format: .xml, options: 0)
        try infoData.write(to: bundleContents.appendingPathComponent("Info.plist"))
        let iconBitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 16, pixelsHigh: 16, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        iconBitmap.setColor(NSColor(deviceRed: 1, green: 0, blue: 0, alpha: 1), atX: 8, y: 8)
        try iconBitmap.representation(using: .png, properties: [:])!.write(to: iconResources.appendingPathComponent("PreviewIcon.png"))

        // Icons come from macOS, not from the leftover .icns in the app: that is
        // blank in Books and an unmasked square in Phone. A replaced icon wins.
        func pixel(_ icon: NSImage, _ x: Int, _ y: Int) -> NSColor {
            let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 64, pixelsHigh: 64, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
            icon.draw(in: NSRect(x: 0, y: 0, width: 64, height: 64))
            NSGraphicsContext.restoreGraphicsState()
            return bitmap.colorAt(x: x, y: y)!
        }
        for name in ["Books", "Phone"] {
            let app = URL(fileURLWithPath: "/System/Applications/\(name).app")
            guard FileManager.default.fileExists(atPath: app.path) else { continue }
            let icon = NativeFileIcon.resolveIcon(for: app)
            precondition(pixel(icon, 32, 32).alphaComponent > 0.9 && pixel(icon, 1, 1).alphaComponent < 0.1, "\(name) icon")
        }
        let replaced = dir.appendingPathComponent("Replaced.app", isDirectory: true)
        try FileManager.default.copyItem(at: exampleApp, to: replaced)
        let before = NativeFileIcon.changed(replaced)
        let red = NSImage(size: NSSize(width: 128, height: 128), flipped: false) { rect in NSColor.red.setFill(); rect.fill(); return true }
        precondition(NSWorkspace.shared.setIcon(red, forFile: replaced.path))
        precondition(before != nil && NativeFileIcon.changed(replaced) != before, "a replaced icon must be noticed")
        let shown = pixel(await ThumbnailCache.shared.nativeIcon(for: replaced), 32, 32)
        precondition(shown.redComponent > 0.9 && shown.greenComponent < 0.1, "a replaced icon must be shown")
        precondition(NativeFileIcon.changed(dir.appendingPathComponent("missing")) == nil)

        // As in Finder, a folder shows a sheet of paper once it holds something. A
        // hidden file doesn't count, and a folder with its own icon has no paper.
        func hasPaper(_ icon: NSImage) -> Bool {
            (4..<24).contains { y in
                let color = pixel(icon, 32, y)
                return color.alphaComponent > 0.9 && min(color.redComponent, color.greenComponent, color.blueComponent) > 0.9
            }
        }
        let papers = dir.appendingPathComponent("Papers", isDirectory: true), sheet = papers.appendingPathComponent("a.txt")
        try FileManager.default.createDirectory(at: papers, withIntermediateDirectories: false)
        try Data().write(to: papers.appendingPathComponent(".hidden"))
        var folderIcon = await ThumbnailCache.shared.nativeIcon(for: papers)
        precondition(!hasPaper(folderIcon), "an empty folder has no paper")
        try Data().write(to: sheet)
        folderIcon = await ThumbnailCache.shared.nativeIcon(for: papers)
        precondition(hasPaper(folderIcon), "a filled folder shows paper")
        let alike = await FolderLook.icon(for: papers), other = await FolderLook.icon(for: dir)
        precondition(alike != nil && alike === other, "folders that look the same share one picture")
        try FileManager.default.removeItem(at: sheet)
        folderIcon = await ThumbnailCache.shared.nativeIcon(for: papers)
        precondition(!hasPaper(folderIcon), "an emptied folder loses its paper")
        precondition(NSWorkspace.shared.setIcon(red, forFile: papers.path))
        let own = pixel(await ThumbnailCache.shared.nativeIcon(for: papers), 32, 32)
        precondition(own.redComponent > 0.9 && own.greenComponent < 0.1, "a folder's own icon must be shown")
        for other in [exampleApp, sheet, URL(fileURLWithPath: "/")] {
            let look = await FolderLook.icon(for: other)
            precondition(look == nil, "\(other.path) is not a plain folder")
        }

        // The folder an app has in iCloud Drive carries the app's icon.
        precondition(FolderLook.bundleIDs(ofContainer: "com~apple~Keynote") == ["com.apple.Keynote", "apple.Keynote"])
        precondition(FolderLook.bundleIDs(ofContainer: "iCloud~md~obsidian").last == "md.obsidian")
        let container = CloudDrive.folder.deletingLastPathComponent().appendingPathComponent("com~apple~TextEdit/Documents", isDirectory: true)
        precondition(FolderLook.app(of: container)?.lastPathComponent == "TextEdit.app")
        precondition(FolderLook.app(of: container.appendingPathComponent("Letters")) == nil && FolderLook.app(of: papers) == nil)

        precondition(FileThumbnailStyle.forURL(dir.appendingPathComponent("Example.prefPane")) == .nativeIcon)
        precondition(FileThumbnailStyle.forURL(dir.appendingPathComponent("photo.jpg")) == .media)
        precondition(FileThumbnailStyle.forURL(dir.appendingPathComponent("video.mp4")) == .media)
        precondition(FileThumbnailStyle.forURL(dir.appendingPathComponent("report.pdf")) == .document)
        let appPreview = await FilePreviewPayload.load(exampleApp)
        if case .nativeIcon = appPreview.content {} else { preconditionFailure("An app preview must use its native icon") }

        // Finder aliases and symlinks resolve their target's icon and carry the alias flag.
        let aliasTargetDir = dir.appendingPathComponent("AliasTargetFolder", isDirectory: true)
        try FileManager.default.createDirectory(at: aliasTargetDir, withIntermediateDirectories: false)
        let createdAliases = try FileOps.makeAliases([aliasTargetDir, exampleApp])
        let folderAliasURL = createdAliases[0].to
        let appAliasURL = createdAliases[1].to
        precondition(NativeFileIcon.isAlias(folderAliasURL), "folder alias must be detected")
        precondition(NativeFileIcon.isAlias(appAliasURL), "app alias must be detected")
        precondition(!NativeFileIcon.isAlias(aliasTargetDir), "regular folder is not an alias")
        let folderAliasInfo = await ThumbnailCache.shared.aliasInfo(for: folderAliasURL)
        precondition(folderAliasInfo.isAlias && folderAliasInfo.targetIsFolder, "folder alias must resolve as a folder")
        let appAliasInfo = await ThumbnailCache.shared.aliasInfo(for: appAliasURL)
        precondition(appAliasInfo.isAlias && !appAliasInfo.targetIsFolder && appAliasInfo.target?.standardizedFileURL.path == exampleApp.standardizedFileURL.path)
        let resolvedFolderIcon = NativeFileIcon.resolveIcon(for: folderAliasURL)
        precondition(resolvedFolderIcon.isValid && resolvedFolderIcon.size.width >= 128, "resolved alias icon must be high-res")
        let listedItems = DirectoryLoader.load(dir, showHidden: false)
        // By name: macOS lists the items of /var with /private in front.
        precondition(listedItems.first(where: { $0.url.lastPathComponent == folderAliasURL.lastPathComponent })?.isAlias == true)
        precondition(listedItems.first(where: { $0.url.lastPathComponent == aliasTargetDir.lastPathComponent })?.isAlias == false)

        // Palette contrast remains moderate in both appearances. Verify that
        // the native row probe recolors the whole row, including after reuse.
        for dark in [false, true] {
            let plain = Theme.listRowBackground(alternate: false, dark: dark)
            let striped = Theme.listRowBackground(alternate: true, dark: dark)
            let difference = abs(plain.redComponent - striped.redComponent)
            precondition(difference >= 0.035 && difference <= 0.075)
            let nativeRow = NSTableRowView(frame: NSRect(x: 0, y: 0, width: 400, height: 24))
            let cell = NSView(frame: nativeRow.bounds)
            nativeRow.addSubview(cell)
            let probe = FileListRowStripe.RowProbe(frame: cell.bounds)
            probe.stripeColor = striped
            cell.addSubview(probe)
            probe.applyStripe()
            precondition(nativeRow.backgroundColor == striped)
            probe.stripeColor = plain
            probe.applyStripe()
            precondition(nativeRow.backgroundColor == plain)
            precondition(probe.hitTest(.zero) == nil)
        }
        print("PASS: native application previews, media/document classification and light/dark list row contrast")

        let textFile = dir.appendingPathComponent("large.txt")
        try Data(repeating: 65, count: FilePreviewPayload.maximumTextBytes + 100).write(to: textFile)
        let textPreview = await FilePreviewPayload.load(textFile)
        if case .text(let text) = textPreview.content {
            precondition(text.contains("Preview limited") && text.filter { $0 == "A" }.count == FilePreviewPayload.maximumTextBytes)
        } else { preconditionFailure("Text preview was not loaded") }
        let imageFile = dir.appendingPathComponent("sample.png")
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 12, pixelsHigh: 8, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        bitmap.setColor(.red, atX: 0, y: 0)
        try bitmap.representation(using: .png, properties: [:])!.write(to: imageFile)
        let imagePreview = await FilePreviewPayload.load(imageFile)
        if case .image = imagePreview.content { precondition(imagePreview.dimensions == "12 × 8") }
        else { preconditionFailure("Image preview failed") }
        let pdfFile = dir.appendingPathComponent("sample.pdf")
        var mediaBox = CGRect(x: 0, y: 0, width: 120, height: 80)
        let context = CGContext(pdfFile as CFURL, mediaBox: &mediaBox, nil)!
        context.beginPDFPage(nil)
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        context.fill(CGRect(x: 5, y: 5, width: 20, height: 20))
        context.endPDFPage()
        context.closePDF()
        let pdfPreview = await FilePreviewPayload.load(pdfFile)
        precondition(pdfPreview.pageCount == 1)
        let folderPreview = await FilePreviewPayload.load(dir)
        if case .folder(_, let count) = folderPreview.content { precondition(count >= 7) }
        else { preconditionFailure("Folder preview failed") }
        print("PASS: bounded text, image dimensions, PDF page count and folder preview loading")

        let search = SearchModel()
        search.search("résumé", includeContents: false, workspaces: [workspace], bookmarks: state.folderBookmarks, scope: .all)
        precondition(search.results.contains { $0.workspaceID == workspace.id })
        search.search("Bookmarked", includeContents: false, workspaces: [workspace], bookmarks: state.folderBookmarks, scope: .all)
        precondition(search.results.contains { $0.kind == .bookmark && $0.url?.isFileURL == true })
        for query in ["İ", "ß", "🔍", "[*]", "Bookmarked"] {
            search.search(query, includeContents: true, workspaces: [workspace], bookmarks: state.folderBookmarks, scope: .all)
        }
        try await Task.sleep(nanoseconds: 600_000_000)
        precondition(search.results.contains { $0.kind == .bookmark && $0.title == "Bookmarked file" })
        search.stop()
        search.prepareForSearch(pending: false)
        try await Task.sleep(nanoseconds: 300_000_000)
        precondition(search.results.isEmpty && !search.isSearching)
        search.search("urg", includeContents: false, workspaces: [], bookmarks: [], tags: ["Urgent", "Home"], scope: .all)
        precondition(search.results.filter { $0.kind == .tag }.map(\.tagName) == ["Urgent"])
        search.stop()
        typealias Kind = SearchResult.Kind
        precondition(Kind.allCases == [.application, .bookmark, .workspace, .folder, .tag, .document, .music, .video, .image, .source, .other])
        let kinds: [(Kind, String)] = [(.application, "app"), (.document, "pages numbers docx md html pdf txt csv rtf epub"), (.music, "mp3 m4a"),
            (.video, "mov mp4"), (.image, "png heic svg dng"), (.source, "swift py css js ts json java sql xml"), (.other, "zip dmg ttf qa-unknown")]
        for (kind, names) in kinds {
            for ext in names.split(separator: " ") { precondition(Kind.of(URL(fileURLWithPath: "/x/File.\(ext)")) == kind, "\(ext)") }
        }
        precondition(Kind.of(URL(fileURLWithPath: "/x/Makefile")) == .other)
        let apps = dir.appendingPathComponent("qa-apps")
        for name in ["Budget.app", "Other.app", "Budget folder"] {
            try FileManager.default.createDirectory(at: apps.appendingPathComponent(name), withIntermediateDirectories: true)
        }
        precondition(SearchModel.applications(matching: "budg", in: [apps]).map { ($0 as NSString).lastPathComponent } == ["Budget.app"])
        let views = AppStore()
        precondition(views.searchView(for: .folder) == .icons && views.searchView(for: .image) == .gallery && views.searchView(for: .document) == .list)
        views.setSearchView(.gallery, for: .document)
        precondition(views.searchView(for: .document) == .gallery && views.searchViews == ["Documents": "gallery"])
        views.setSearchView(.list, for: .document)
        precondition(views.searchViews.isEmpty)
        views.flushState()
        print("PASS: search result order, kinds, tags, applications and views")
        print("PASS: repeated Spotlight query replacement, Unicode input, file bookmark matches, cancellation")
    }
    /// Uses a mock Trash folder so the tests never touch the real one.
    static func transferUndoRegressions(in root: URL) throws {
        let fm = FileManager.default
        let base = root.appendingPathComponent("transfer-undo", isDirectory: true)
        let bin = base.appendingPathComponent("bin", isDirectory: true)
        try fm.createDirectory(at: bin, withIntermediateDirectories: true)
        let toBin: (URL) throws -> URL = { url in
            let dest = bin.appendingPathComponent(UUID().uuidString)
            try fm.moveItem(at: url, to: dest)
            return dest
        }
        func text(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }
        func folders(_ name: String) throws -> (from: URL, to: URL) {
            let from = base.appendingPathComponent(name + "-from", isDirectory: true)
            let to = base.appendingPathComponent(name + "-to", isDirectory: true)
            for dir in [from, to] { try fm.createDirectory(at: dir, withIntermediateDirectories: false) }
            return (from, to)
        }

        for kind in [FileJournalEntry.Kind.moved, .copied] {
            let run: ([URL], URL, CancellationFlag?, ((Int, Int, String) -> Void)?) throws -> [FileJournalEntry] = {
                kind == .moved
                    ? try FileOps.move($0, to: $1, resolution: .replace, cancelFlag: $2, moveToTrash: toBin, onProgress: $3)
                    : try FileOps.copy($0, to: $1, resolution: .replace, cancelFlag: $2, moveToTrash: toBin, onProgress: $3)
            }

            // Replace: Undo returns both the transferred and the displaced file.
            let replace = try folders("replace-\(kind)")
            let a = replace.from.appendingPathComponent("a.txt"), b = replace.from.appendingPathComponent("b.txt")
            let oldA = replace.to.appendingPathComponent("a.txt"), newB = replace.to.appendingPathComponent("b.txt")
            try "new".write(to: a, atomically: true, encoding: .utf8)
            try "b".write(to: b, atomically: true, encoding: .utf8)
            try "old".write(to: oldA, atomically: true, encoding: .utf8)
            let journal = try run([a, b], replace.to, nil, nil)
            precondition(journal.count == 3 && journal.itemCount == 2)
            precondition(text(oldA) == "new" && text(newB) == "b")
            try FileOps.undo(journal, moveToTrash: toBin)
            precondition(text(a) == "new" && text(b) == "b" && text(oldA) == "old" && !fm.fileExists(atPath: newB.path))

            // Cancelled after one item: the error carries what already happened.
            let cancel = try folders("cancel-\(kind)")
            let first = cancel.from.appendingPathComponent("1"), second = cancel.from.appendingPathComponent("2")
            try "1".write(to: first, atomically: true, encoding: .utf8)
            try "2".write(to: second, atomically: true, encoding: .utf8)
            let flag = CancellationFlag()
            do {
                _ = try run([first, second], cancel.to, flag, { _, _, _ in flag.cancel() })
                preconditionFailure("Expected cancellation")
            } catch let partial as TransferBatchError {
                precondition(partial.isCancellation && partial.journal.itemCount == 1)
                try FileOps.undo(partial.journal, moveToTrash: toBin)
            }
            precondition(text(first) == "1" && text(second) == "2")
            let leftovers = try fm.contentsOfDirectory(atPath: cancel.to.path)
            precondition(leftovers.isEmpty)

            // The transfer itself fails: the displaced file returns immediately.
            let fail = try folders("fail-\(kind)")
            let missing = fail.from.appendingPathComponent("x"), kept = fail.to.appendingPathComponent("x")
            try "kept".write(to: kept, atomically: true, encoding: .utf8)
            var failed = false
            do { _ = try run([missing], fail.to, nil, nil) } catch { failed = true }
            precondition(failed && text(kept) == "kept")
        }

        // Replace never displaces the item being copied.
        let same = try folders("same")
        let own = same.from.appendingPathComponent("own.txt")
        try "own".write(to: own, atomically: true, encoding: .utf8)
        let copies = try FileOps.copy([own], to: same.from, resolution: .replace, moveToTrash: toBin)
        precondition(text(own) == "own" && copies.count == 1 && copies[0].to != own && text(copies[0].to) == "own")

        // Replace refuses to displace a folder containing the source, and a
        // folder never goes into itself. Nothing may be touched either way.
        let outer = base.appendingPathComponent("nest/foo", isDirectory: true)
        let inner = outer.appendingPathComponent("foo", isDirectory: true)
        try fm.createDirectory(at: inner, withIntermediateDirectories: true)
        let nest = outer.deletingLastPathComponent()
        for (source, target) in [(inner, nest), (outer, inner)] {
            for move in [true, false] {
                do {
                    _ = move ? try FileOps.move([source], to: target, resolution: .replace, moveToTrash: toBin)
                             : try FileOps.copy([source], to: target, resolution: .replace, moveToTrash: toBin)
                    preconditionFailure("Expected containment error")
                } catch FileOpsError.wouldReplaceSource { precondition(source == inner) }
                catch FileOpsError.intoItself { precondition(source == outer) }
                precondition(fm.fileExists(atPath: inner.path))
            }
        }

        // Undo blocked by a new file at the original path keeps the remaining steps.
        let blocked = try folders("blocked")
        let p = blocked.from.appendingPathComponent("p"), q = blocked.from.appendingPathComponent("q")
        try "p".write(to: p, atomically: true, encoding: .utf8)
        try "q".write(to: q, atomically: true, encoding: .utf8)
        let moved = try FileOps.move([p, q], to: blocked.to)
        try "other".write(to: p, atomically: true, encoding: .utf8)
        do {
            try FileOps.undo(moved, moveToTrash: toBin)
            preconditionFailure("Expected blocked Undo")
        } catch let partial as UndoBatchError {
            precondition(partial.undone.map(\.from) == [q] && partial.remaining.map(\.from) == [p])
            precondition(text(p) == "other" && text(q) == "q")
            try fm.removeItem(at: p)
            try FileOps.undo(partial.remaining, moveToTrash: toBin)
        }
        precondition(text(p) == "p")
        print("PASS: Undo after Replace, interrupted move/copy, containment checks, failed transfer rollback and blocked Undo retry")
    }

    @MainActor static func securityRegressions() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("finder-plus-security-" + UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }

        let git = root.appendingPathComponent(".git")
        try fm.createDirectory(at: git, withIntermediateDirectories: false)
        try Data("ref: refs/heads/test-branch\n".utf8).write(to: git.appendingPathComponent("HEAD"))
        precondition(GitStatus.localBranch(for: root) == "test-branch")
        print("PASS: local Git branch read")

        let payload = root.appendingPathComponent("quarantined")
        let nested = payload.appendingPathComponent("Demo.app/Contents/MacOS", isDirectory: true)
        try fm.createDirectory(at: nested, withIntermediateDirectories: true)
        let executable = nested.appendingPathComponent("Demo")
        try Data("test".utf8).write(to: executable)
        let external = root.appendingPathComponent("outside.txt")
        try Data("unmodified".utf8).write(to: external)
        try fm.createSymbolicLink(at: payload.appendingPathComponent("outside-link"), withDestinationURL: external)
        let archive = try FileOps.compress([payload])[0]
        let quarantine = Data("0081;00000000;FinderPlusTest;00000000-0000-0000-0000-000000000000".utf8)
        try ArchiveQuarantine.apply(quarantine, to: archive)
        let extracted = try FileOps.extract(archive)
        for relative in ["", "quarantined", "quarantined/Demo.app", "quarantined/Demo.app/Contents/MacOS/Demo", "quarantined/outside-link"] {
            let item = relative.isEmpty ? extracted : extracted.appendingPathComponent(relative)
            let actual = try ArchiveQuarantine.read(from: item)
            // macOS may normalize the agent and timestamp for executable files.
            let fields = actual.map { String(decoding: $0, as: UTF8.self).split(separator: ";", omittingEmptySubsequences: false) }
            precondition(fields?.first == "0081" && fields?.last == "00000000-0000-0000-0000-000000000000",
                         "Missing quarantine flags/event on \(relative)")
        }
        let externalMark = try ArchiveQuarantine.read(from: external)
        precondition(externalMark == nil)
        print("PASS: quarantined ZIP propagates to root, app bundle and executable without following symlinks")

        let duplicates = root.appendingPathComponent("duplicates", isDirectory: true)
        try fm.createDirectory(at: duplicates, withIntermediateDirectories: false)
        let a = duplicates.appendingPathComponent("a").standardizedFileURL
        let b = duplicates.appendingPathComponent("b").standardizedFileURL
        let c = duplicates.appendingPathComponent("c").standardizedFileURL
        let bytes = Data(repeating: 7, count: 4 * 1024 * 1024)
        try (bytes + Data([1])).write(to: a)
        try (bytes + Data([2])).write(to: b)
        try (bytes + Data([1])).write(to: c)
        let matches = CleanScanner.findDuplicates(in: [duplicates])
        precondition(matches == [c: a], "Files with same prefix and different tail must not match")
        precondition(CleanScanner.revalidatedDuplicates(matches, excluding: [a,c]).isEmpty)
        precondition(CleanScanner.revalidatedDuplicates(matches, excluding: [c]) == [c])
        try (bytes + Data([3])).write(to: c)
        precondition(CleanScanner.revalidatedDuplicates(matches, excluding: [c]).isEmpty)
        let linked = duplicates.appendingPathComponent("hard-link")
        try fm.linkItem(at: a, to: linked)
        precondition(CleanScanner.fullSHA256(a) == nil && CleanScanner.fullSHA256(linked) == nil)
        print("PASS: full-file duplicate detection rejects equal prefixes, changed copies, selected keepers and hard links")

        let original = root.appendingPathComponent("undo-original")
        let trashed = root.appendingPathComponent("mock-trash")
        let absent = root.appendingPathComponent("absent")
        try Data("undo".utf8).write(to: original)
        do {
            _ = try FileOps.trash([original, absent]) { url in
                try fm.moveItem(at: url, to: trashed)
                return trashed
            }
            preconditionFailure("Expected partial failure")
        } catch let partial as TrashBatchError {
            precondition(partial.journal.count == 1 && partial.journal[0].from == original)
            try FileOps.undo(partial.journal)
        }
        precondition(fm.fileExists(atPath: original.path) && !fm.fileExists(atPath: trashed.path))
        print("PASS: partial Trash failure retains Undo for completed moves")

        try transferUndoRegressions(in: root)
        try syncRegressions(in: root)
        try toolFolderRegressions(in: root)
        try trashSearchRegressions(in: root)
        screenshotSearchRegressions()
        try await collectionSaveRegressions(in: root)
        try previewTextRegressions(in: root)
        try sunburstRegressions(in: root)

        precondition(NetworkEndpoint("smb://user:secret@example.invalid/share") == nil)
        precondition(NetworkEndpoint("smb://user@example.invalid/share") == nil)
        precondition(NetworkEndpoint("smb://example.invalid/share?password=secret") == nil)
        let plain = NetworkEndpoint("smb://example.invalid/share")!
        precondition(plain.keychainService != NetworkEndpoint("smb://other.invalid/share")!.keychainService)
        precondition(plain.keychainService != NetworkEndpoint("smb://example.invalid:1445/share")!.keychainService)
        let legacy = ["id": UUID().uuidString, "name": "Test", "address": "smb://user:secret@example.invalid/share", "username": "user"]
        let network = try JSONDecoder().decode(NetworkServer.self, from: JSONEncoder().encode(legacy))
        precondition(network.needsCredentialCleanup && network.address == plain.address)
        let encoded = try JSONEncoder().encode(network)
        precondition(!String(decoding: encoded, as: UTF8.self).contains("secret"))
        print("PASS: network URL credential rejection, legacy sanitization and endpoint scope")

        for source in ["https://example.invalid/pixel", "HTTP://example.invalid/logo", "//example.invalid/pixel"] {
            precondition(MarkdownImageSource.remoteURL(source) != nil && !MarkdownImageSource.isLocalPath(source))
        }
        precondition(MarkdownImageSource.isLocalPath("images/logo.png"))
        precondition(!MarkdownImageSource.isLocalPath("ftp://example.invalid/file"))
        print("PASS: Markdown classifies remote images and leaves local image paths available")
    }

    private static func toolFolderRegressions(in root: URL) throws {
        let fm = FileManager.default
        let pane = root.appendingPathComponent("tool folder")
        let sub = pane.appendingPathComponent("sub"), deep = sub.appendingPathComponent("deep")
        try fm.createDirectory(at: deep, withIntermediateDirectories: true)
        let file = sub.appendingPathComponent("a.txt"), other = pane.appendingPathComponent("b.txt")
        try Data().write(to: file)
        try Data().write(to: other)
        func path(_ selection: Set<URL>) -> String { WindowState.toolFolder(selection: selection, directory: pane) { $0.isBrowsableDirectory }.standardizedFileURL.path }
        precondition(path([]) == pane.standardizedFileURL.path)
        precondition(path([sub]) == sub.standardizedFileURL.path, "A selected folder is the one to open")
        precondition(path([file]) == sub.standardizedFileURL.path, "Column view can select below the pane's folder")
        precondition(path([file, deep]) == sub.standardizedFileURL.path)
        precondition(path([file, other]) == pane.standardizedFileURL.path)
        print("PASS: Open in Terminal follows the selected folder, deeper columns and mixed selections")
    }

    /// Saves run in the background: quick edits must all reach the disk, in order.
    @MainActor private static func collectionSaveRegressions(in root: URL) async throws {
        let collection = FileCollection(id: UUID(), name: "Queue", encrypted: false)
        defer { try? FileManager.default.removeItem(at: collection.url) }
        let session = VaultSession(collection: collection)
        func unlock(_ session: VaultSession) async throws {
            session.unlock("")
            for _ in 0..<200 where !session.unlocked { try await Task.sleep(nanoseconds: 10_000_000) }
            precondition(session.unlocked, session.error ?? "Collection did not open")
        }
        try await unlock(session)
        var writes: [Task<Void, Error>] = []
        for index in 1...5 {
            writes.append(Task { try await session.commit(session.entries + [VaultEntry(kind: .file, title: "\(index)")]) })
        }
        for write in writes { try await write.value }
        precondition(session.entries.map(\.title) == ["1", "2", "3", "4", "5"])
        // Locking straight after an edit must not lose it.
        let last = Task { try await session.commit(Array(session.entries.dropLast())) }
        await Task.yield()
        session.lock()
        precondition(session.entries.isEmpty && !session.unlocked)
        try await last.value
        precondition(session.entries.isEmpty, "A finished save must not refill a locked collection")
        try await unlock(session)
        precondition(session.entries.map(\.title) == ["1", "2", "3", "4"])
        // A change made elsewhere is refused, and the rejected edit is taken back.
        let other = VaultSession(collection: collection)
        try await unlock(other)
        try await other.commit([])
        var refused = false
        do { try await session.commit([]) } catch { refused = true }
        precondition(refused && session.entries.count == 4)
        print("PASS: collection saves stay ordered, survive locking and refuse outside changes")
    }

    private static func previewTextRegressions(in root: URL) throws {
        let minified = String(repeating: "x", count: 4500)
        precondition(PlainTextPreview.wrapped(minified).split(separator: "\n").map(\.count) == [2000, 2000, 500])
        let normal = "one\r\ntwo\n\n" + String(repeating: "y", count: 2000) + "\nend"
        precondition(PlainTextPreview.wrapped(normal) == normal, "Ordinary text must not change")
        let code = "```\n" + (0..<450).map { "line \($0)" }.joined(separator: "\n") + "\n```\ndone"
        let blocks = MarkdownParser.parse(code)
        precondition(blocks.count == 4 && Set(blocks.map(\.id)).count == 4)
        let lines = blocks.flatMap { block -> [String] in
            if case .code(let text) = block.kind { return text.components(separatedBy: "\n") }
            return []
        }
        precondition(lines == (0..<450).map { "line \($0)" })
        print("PASS: long preview lines are wrapped and long code listings are split without loss")
    }

    @MainActor private static func screenshotSearchRegressions() {
        func matches(_ name: String, type: String = "public.image", marked: Bool = false) -> Bool {
            var item: [String: Any] = ["kMDItemDisplayName": name, "kMDItemContentTypeTree": type]
            if marked { item["kMDItemIsScreenCapture"] = 1 }
            return SearchModel.screenshotPredicate.evaluate(with: item)
        }
        precondition(matches("holiday.png", marked: true), "macOS marks screenshots whatever they are called")
        for name in ["Screenshot 2026-01-02 at 10.00.00.png", "Képernyőfotó 2026-01-02 - 10.00.00.png",
                     "Képernyőfotó 1.png".decomposedStringWithCanonicalMapping, "Bildschirmfoto 1.png", "截屏 1.png"] {
            precondition(matches(name), name)
        }
        precondition(!matches("holiday.png"))
        precondition(!matches("Képernyőfotó", type: "com.apple.application"), "The Screenshot app is not a screenshot")
        print("PASS: screenshots are found by the macOS mark or by name in every language")
    }

    private static func trashSearchRegressions(in root: URL) throws {
        let fm = FileManager.default
        let trash = root.appendingPathComponent("home/.Trash")
        try fm.createDirectory(at: trash.appendingPathComponent("Old project"), withIntermediateDirectories: true)
        try Data().write(to: trash.appendingPathComponent("Old project/Budget.txt"))
        try Data().write(to: trash.appendingPathComponent("photo.jpg"))
        let folders = SearchModel.trashFolders(home: root.appendingPathComponent("home"))
        precondition(folders.map(\.path) == [trash.path])
        let all = SearchModel.scanTrash(folders, for: "", contents: false)!
        precondition(Set(all.map(\.title)) == ["Old project", "photo.jpg"])
        precondition(all.first { $0.title == "Old project" }?.kind == .folder && all.first { $0.title == "photo.jpg" }?.kind == .image)
        precondition(SearchModel.scanTrash(folders, for: "budget", contents: false)?.map(\.title) == ["Budget.txt"])
        try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: trash.path)
        let blocked = SearchModel.scanTrash(folders, for: "", contents: false)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: trash.path)
        precondition(blocked == nil, "An unreadable Trash must not look empty")
        precondition(SearchModel.scanTrash([root.appendingPathComponent("no trash")], for: "", contents: false)?.isEmpty == true)
        print("PASS: Trash search lists, matches inside folders and reports missing access")
    }

    private static func sunburstRegressions(in root: URL) throws {
        let fm = FileManager.default
        let top = root.appendingPathComponent("sunburst")
        func write(_ path: String, _ kilobytes: Int) throws {
            let url = top.appendingPathComponent(path)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(repeating: 1, count: kilobytes * 1024).write(to: url)
        }
        try write("a/b/c/d/e/deep.bin", 400)
        try write("a/b/near.bin", 200)
        try write("a/last.bin", 200)
        try write("a/Tool.app/Contents/Info.plist", 100)
        for index in 0..<100 { try write("a/many/\(index).bin", 4) }

        func checkSizes(_ entry: SpaceEntry) {
            precondition(entry.children.reduce(0) { $0 + $1.size } <= entry.size, entry.name)
            entry.children.forEach(checkSizes)
        }
        let entry = SpaceScanner.entry(for: top.appendingPathComponent("a"), atRoot: false)
        checkSizes(entry)
        precondition(entry.children.reduce(0) { $0 + $1.size } == entry.size && entry.itemCount == 104)
        let b = entry.children.first { $0.name == "b" }!
        precondition(b.children.map(\.name).sorted() == ["c", "near.bin"])
        precondition(b.children.first { $0.name == "c" }?.children.first?.size == b.children.first { $0.name == "c" }?.size)
        let app = entry.children.first { $0.url.lastPathComponent == "Tool.app" }!
        precondition(app.children.isEmpty && !app.isDirectory && app.size > 0)
        let many = entry.children.first { $0.name == "many" }!
        precondition(many.children.count == 16 && many.size == 100 * many.children[0].size)

        let half = SpaceEntry(url: top.appendingPathComponent("x"), name: "x", size: entry.size, isDirectory: true, itemCount: 0, skipped: false)
        let tiny = SpaceEntry(url: top.appendingPathComponent("y"), name: "y", size: 1, isDirectory: false, itemCount: 1, skipped: false)
        let segments = SunburstLayout.segments(from: [entry, half, tiny])
        let first = segments.filter { $0.ring == 0 }
        precondition(first.count == 3 && first.last?.entry == nil && abs(first[0].end - 0.5) < 0.001)
        for segment in segments {
            precondition(segment.end > segment.start && segment.end <= 1.000001 && segment.ring < SunburstLayout.rings)
        }
        // Children stay within their parent's angle and never overlap.
        for ring in 1..<SunburstLayout.rings {
            let sorted = segments.filter { $0.ring == ring }.sorted { $0.start < $1.start }
            for (left, right) in zip(sorted, sorted.dropFirst()) { precondition(left.end <= right.start + 1e-9) }
        }
        let size = CGSize(width: 800, height: 600)
        for segment in segments where segment.end - segment.start > 0.001 {
            let band = SunburstLayout.radii(ring: segment.ring, outer: SunburstLayout.outerRadius(in: size))
            let angle = (segment.start + segment.end) * .pi, radius = (band.inner + band.outer) / 2
            let point = CGPoint(x: 400 + radius * sin(angle), y: 300 - radius * cos(angle))
            precondition(SunburstLayout.hit(point, in: size, segments: segments) == .segment(segment.id))
            precondition(SunburstLayout.path(segment, in: size).contains(point), "The drawn arc and the clicked arc must match")
        }
        precondition(SunburstLayout.hit(CGPoint(x: 400, y: 300), in: size, segments: segments) == .center)
        precondition(SunburstLayout.hit(.zero, in: size, segments: segments) == .nothing)
        precondition(SunburstLayout.segments(from: []).isEmpty)
        print("PASS: sunburst sizes, packages, grouping, nesting and click targets")
    }

    @MainActor private static func homeWidgetRegressions() throws {
        let ids = HomeWidgets.all.map(\.id)
        precondition(Set(ids).count == ids.count && Set(HomeWidgets.defaults).isSubset(of: ids))
        precondition(!HomeWidgets.defaults.contains("usage"), "Agent logs are read only when the user adds the widget")

        let store = AppStore()
        let previous = (store.homeNote, store.enabledWidgets)
        precondition(store.showSidebarShelf, "The sidebar shelf is on by default")
        store.showSidebarShelf = false
        store.homeNote = "Buy milk\n– é"
        store.enabledWidgets = ["note", "today"]
        let countdown = Countdown(name: "Trip", date: Date(timeIntervalSince1970: 1_800_000_000))
        store.countdown = countdown
        store.flushState()
        let reopened = AppStore()
        precondition(reopened.homeNote == "Buy milk\n– é" && reopened.enabledWidgets == ["note", "today"])
        precondition(!reopened.showSidebarShelf && reopened.countdown == countdown)
        store.countdown = nil
        store.showSidebarShelf = true
        // A store saved before the note existed still opens.
        var old = try JSONSerialization.jsonObject(with: JSONEncoder().encode(PersistedState())) as! [String: Any]
        old["homeNote"] = nil
        _ = try JSONDecoder().decode(PersistedState.self, from: JSONSerialization.data(withJSONObject: old))
        (store.homeNote, store.enabledWidgets) = previous
        store.flushState()

        let status = MacStatus.read()
        precondition(status.memoryUsed > 0 && status.memoryUsed < status.memoryTotal)
        precondition(status.battery.map { (0...100).contains($0) } ?? true)

        let shelf = ShelfController.shared
        let file = URL(fileURLWithPath: "/tmp/a")
        shelf.hold([file])
        shelf.hold([file, URL(fileURLWithPath: "/tmp/b"), URL(string: "https://example.com")!])
        precondition(shelf.holding.count == 2, "A file is held once and webpages are not held")
        shelf.holding = []
        precondition(AgentScanner.formatTokens(999) == "999" && AgentScanner.formatTokens(1_500_000) == "1.5M")

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Budapest")!
        func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
            calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
        }
        // February 2027 starts on a Monday, August 2026 on a Saturday.
        for (first, year, month, blanks, count) in [(2, 2027, 2, 0, 28), (1, 2027, 2, 1, 28), (2, 2026, 8, 5, 31), (2, 2028, 2, 1, 29)] {
            calendar.firstWeekday = first
            let days = MonthGrid.days(of: date(year, month, 15), calendar: calendar)
            precondition(days.prefix { $0 == nil }.count == blanks && days.compactMap { $0 }.count == count)
            precondition(calendar.component(.day, from: days.last!!) == count)
        }
        // Whole days, whatever the time of day and across a clock change.
        precondition(Countdown(date: date(2027, 3, 29, 1)).days(from: date(2027, 3, 27, 23), calendar: calendar) == 2)
        precondition(Countdown(date: date(2027, 3, 1, 1)).days(from: date(2027, 3, 1, 23), calendar: calendar) == 0)
        precondition(Countdown(date: date(2026, 12, 31)).days(from: date(2027, 1, 1), calendar: calendar) == -1)
        let language = L10n.active
        L10n.setActive(language: "en")
        precondition(Countdown.text(days: 12) == "In 12 days" && Countdown.text(days: 1) == "Tomorrow")
        L10n.setActive(language: language)

        let note = "Plans\n- [x] done\n  - [ ] first - [ ] literal\n- [ ] \n- [X] old\n- [ ] last"
        let todos = TodoWidget.items(homeNote: note)
        precondition(todos.map(\.title) == ["first - [ ] literal", "last"])
        let ticked = FolderNote(text: note).toggling(todos[0].index)
        precondition(ticked == note.replacingOccurrences(of: "  - [ ] first", with: "  - [x] first"))
        precondition(FolderNote(text: ticked).toggling(todos[0].index) == note && FolderNote(text: note).toggling(9) == note)
        precondition(AgentScanner.workingFolders("p12\nfcwd\nn/Users/a b\np7\nfcwd\nn/\n") == [12: "/Users/a b", 7: "/"])
        print("PASS: Home widget list, note persistence, Mac status, shelf holding, calendar, countdown, to-dos and server folders")
    }

    private static func syncRegressions(in root: URL) throws {
        let fm = FileManager.default
        let source = root.appendingPathComponent("sync 'source'")
        let target = root.appendingPathComponent("sync target: é")
        try fm.createDirectory(at: source.appendingPathComponent(".git"), withIntermediateDirectories: true)
        try fm.createDirectory(at: source.appendingPathComponent("nested"), withIntermediateDirectories: true)
        try fm.createDirectory(at: target, withIntermediateDirectories: true)
        let file = source.appendingPathComponent("a.txt")
        try Data("one".utf8).write(to: file)
        try Data("two".utf8).write(to: source.appendingPathComponent("nested/b $(x).txt"))
        try Data("git".utf8).write(to: source.appendingPathComponent(".git/HEAD"))
        try Data("mine".utf8).write(to: target.appendingPathComponent("unrelated.txt"))

        var sync = SyncAutomation(name: "Backup", source: source.path, target: target.path)
        precondition(try! SyncJob().run(sync) == 2)
        let copy = sync.destinationURL
        precondition(copy.deletingLastPathComponent().path == target.path)
        precondition(try! String(contentsOf: copy.appendingPathComponent("nested/b $(x).txt"), encoding: .utf8) == "two")
        precondition(!fm.fileExists(atPath: copy.appendingPathComponent(".git").path))
        precondition(try! SyncJob().run(sync) == 0, "An unchanged folder must not be copied again")

        // Removing a source file must not remove its copy.
        try fm.removeItem(at: source.appendingPathComponent("nested/b $(x).txt"))
        try Data("changed".utf8).write(to: file)
        precondition(try! SyncJob().run(sync) == 1)
        precondition(fm.fileExists(atPath: copy.appendingPathComponent("nested/b $(x).txt").path))
        precondition(fm.fileExists(atPath: target.appendingPathComponent("unrelated.txt").path))

        sync.keepNewer = true
        let copied = copy.appendingPathComponent("a.txt")
        try Data("edited in target".utf8).write(to: copied)
        try fm.setAttributes([.modificationDate: Date().addingTimeInterval(3600)], ofItemAtPath: copied.path)
        precondition(try! SyncJob().run(sync) == 0)
        sync.keepNewer = false
        precondition(try! SyncJob().run(sync) == 1)

        sync.contentsOnly = true
        precondition(try! SyncJob().run(sync) >= 1)
        precondition(fm.fileExists(atPath: target.appendingPathComponent("a.txt").path))

        // Unreadable files are reported rather than silently skipped.
        let locked = source.appendingPathComponent("locked")
        try Data("x".utf8).write(to: locked)
        try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: locked.path)
        do {
            _ = try SyncJob().run(sync)
            preconditionFailure("Expected an error for an unreadable file")
        } catch let error as SyncError {
            precondition(error.message.hasPrefix("Some files were not copied"), error.message)
        }

        for bad in [source.path, source.path + "/nested", root.path + "/missing", "/Volumes/Finder Plus Missing/Backup"] {
            precondition(SyncJob.problem(with: SyncAutomation(name: "", source: source.path, target: bad)) != nil)
        }
        precondition(SyncJob.problem(with: SyncAutomation(name: "", source: source.path, target: root.path)) != nil)
        let cancelled = SyncJob()
        cancelled.cancel()
        do {
            _ = try cancelled.run(sync)
            preconditionFailure("Expected cancellation")
        } catch is CancellationError {}

        precondition(SyncAutomation.parseExcludes(" .git, node_modules,, *.tmp ") == [".git", "node_modules", "*.tmp"])
        var state = PersistedState()
        state.syncAutomations = [sync]
        let restored = try JSONDecoder().decode(PersistedState.self, from: JSONEncoder().encode(state))
        precondition(restored.syncAutomations == [sync])
        print("PASS: folder sync copies, exclusions, no deletions, overlap and missing-drive refusal, errors and persistence")
    }
}
