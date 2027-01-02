import AppKit
import Foundation

/// Saved settings, window operations, navigation, vault and shelf. Case IDs: Tests/Plans/1-unit-testing.md
@main struct StateUnitTests {
    static let fm = FileManager.default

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
    static func text(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }
    /// A listing writes folders with a trailing slash, so folders are compared by path.
    static func path(_ url: URL) -> String { url.standardizedFileURL.path }

    @MainActor static func main() async throws {
        L10n.setActive(language: "en")
        let root = try Unit.scratch("state")
        try persistence()
        L10n.setActive(language: "en")
        let store = AppStore()
        try await settings(store, in: folder("settings", in: root))
        try await transfers(store, in: folder("transfers", in: root))
        try await panes(store, in: folder("panes", in: root))
        try folderComparison(in: folder("compare", in: root))
        try await paneComparison(store, in: folder("compare-panes", in: root))
        try await history(store, in: folder("history", in: root))
        try await navigation(in: folder("navigation", in: root))
        try largeFolders(in: folder("large", in: root))
        try await rememberedFolders(in: folder("remembered", in: root))
        tabDirections(store, in: root)
        try await keyboard(in: folder("keyboard", in: root))
        try await cloudSync(in: folder("cloud", in: root))
        try await cloudTags(in: folder("cloud-tags", in: root))
        try await cloudFolderIcon(in: folder("cloud-icon", in: root))
        try tagsInSettings(in: folder("tags", in: root))
        try await vault()
        try shelf(in: folder("shelf", in: root))
        try fm.removeItem(at: root)
        Unit.finish()
    }

    // MARK: Sync through iCloud Drive

    /// Two Macs with users of different names, sharing one iCloud Drive folder.
    @MainActor static func cloudSync(in root: URL) async throws {
        let drive = try folder("Drive", in: root)
        func mac(_ name: String, drive: URL? = nil) throws -> AppStore {
            AppStore(support: try folder("\(name)-support", in: root), cloudDrive: drive ?? root.appendingPathComponent("Drive"), home: "/Users/\(name)")
        }
        func synced(_ store: AppStore) -> Bool { if case .synced = store.cloud.status { true } else { false } }
        let a = try mac("anna"), b = try mac("bela"), url = a.cloud.file.url
        func shared() -> CloudDocument? { (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(CloudDocument.self, from: $0) } }
        /// Both Macs hold the same and neither has something to send.
        func same(_ done: () -> Bool) async -> Bool { await Unit.settle(12, done) }

        // Off: nothing is written.
        a.homeNote = "private"
        try await Task.sleep(nanoseconds: 1_300_000_000)
        Unit.check("CS-01", !a.iCloudSync && a.cloud.status == .off && fm.enumeratorNames(drive).isEmpty, fm.enumeratorNames(drive))

        let project = Workspace(name: "Project", paths: ["/Users/anna/Project", "/Volumes/Disk"], note: "plan")
        a.workspaces = [project]
        a.folderBookmarks = [FolderBookmark(name: "Work", path: "/Users/anna/Work"), FolderBookmark(name: "Both", path: "/Users/anna/Both")]
        a.savedLayouts = [SavedLayout(name: "L", layoutMode: "single", paths: ["/Users/anna"])]
        a.pinnedFolders = ["/Users/anna/Work"]
        a.appearance = "light"
        a.themeAccent = 0x123456
        a.folderIconStyle = .finder
        a.homeNote = "from anna"
        a.recentPaths = ["/Users/anna/secret"]
        a.networkServers = [NetworkServer(name: "S", address: "smb://host/share", username: "anna")]
        a.iCloudSync = true
        var ok = await same { synced(a) && shared()?.entries["home.note"]?.value == "\"from anna\"" }
        let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        Unit.check("CS-02", ok && text.contains("~/Work") && !text.contains("/Users/anna") && !text.contains("secret") && !text.contains("smb:"), text)

        // The second Mac takes over the settings; the items of both are kept.
        let own = Workspace(name: "Own")
        b.workspaces = [own]
        b.folderBookmarks = [FolderBookmark(name: "Both", path: "/Users/bela/Both"), FolderBookmark(name: "Mine", path: "/Users/bela/Mine")]
        let kept = b.folderBookmarks[0].id
        b.homeNote = "from bela"
        b.appearance = "dark"
        b.iCloudSync = true
        ok = await same { synced(b) && a.workspaces.count == 2 && a.folderBookmarks.count == 3 && a.homeNote == b.homeNote }
        Unit.check("CS-03 settings", ok && b.appearance == "light" && b.themeAccent == 0x123456 && b.folderIconStyle == .finder && a.appearance == "light",
                   [b.appearance, "\(b.themeAccent)", "\(a.workspaces.count) \(a.folderBookmarks.map(\.path))"])
        Unit.check("CS-03 notes", b.homeNote == "from anna\n\nfrom bela" && a.homeNote == b.homeNote, [a.homeNote, b.homeNote])
        Unit.check("CS-03 items", Set(b.folderBookmarks.map(\.path)) == ["/Users/bela/Work", "/Users/bela/Both", "/Users/bela/Mine"] && b.folderBookmarks.first?.id == kept
            && Set(a.folderBookmarks.map(\.path)) == ["/Users/anna/Work", "/Users/anna/Both", "/Users/anna/Mine"]
            && b.workspaces.first { $0.id == project.id }?.paths == ["/Users/bela/Project", "/Volumes/Disk"]
            && b.savedLayouts.first?.paths == ["/Users/bela"] && b.pinnedFolders == ["/Users/bela/Work"], b.folderBookmarks.map(\.path))
        Unit.check("CS-04", b.networkServers.isEmpty && b.recentPaths.isEmpty && fm.fileExists(atPath: b.supportDir.appendingPathComponent("store.before-sync.json").path))

        // Changes, deletions and orders go both ways, without echoes.
        b.workspaces.removeAll { $0.id == own.id }
        b.folderBookmarks.removeAll { $0.name == "Mine" }
        ok = await same { a.workspaces.map(\.id) == [project.id] && a.folderBookmarks.count == 2 }
        Unit.check("CS-05 deleted there", ok, a.workspaces.map(\.name))
        a.workspaces[0].note = "changed"
        a.homeWallpaperPath = "/Users/anna/own.jpg"
        b.themeAccent = 0x654321
        ok = await same { b.workspaces.first?.note == "changed" && a.themeAccent == 0x654321 }
        Unit.check("CS-05 both at once", ok && b.homeWallpaperPath == "aurora" && a.homeWallpaperPath == "/Users/anna/own.jpg", [b.workspaces.first?.note as Any, a.themeAccent])
        func names(_ store: AppStore) -> [String] {
            store.sidebarOrder("favorites", ids: store.folderBookmarks.map { "bookmark:" + $0.id.uuidString }).compactMap { row in
                store.folderBookmarks.first { "bookmark:" + $0.id.uuidString == row }?.name
            }
        }
        let rows = a.sidebarOrder("favorites", ids: a.folderBookmarks.map { "bookmark:" + $0.id.uuidString }), before = names(a)
        a.reorderSidebar("favorites", ids: rows, source: rows[1], target: SidebarInsertion(row: rows[0], edge: .before))
        ok = await same { names(b) == before.reversed() }
        Unit.check("CS-06", ok && names(a) == before.reversed(), [names(a), names(b)])
        try await Task.sleep(nanoseconds: 2_500_000_000)
        let quiet = try Data(contentsOf: url), date = try fm.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
        a.recentPaths = ["/x"]; b.recentPaths = ["/y"]
        try await Task.sleep(nanoseconds: 2_500_000_000)
        Unit.check("CS-07", try Data(contentsOf: url) == quiet && (try fm.attributesOfItem(atPath: url.path)[.modificationDate] as? Date) == date)

        // What the file holds from a newer version stays, and changes nothing here.
        var newer = shared()!
        newer.entries["future.setting"] = .init(value: "1", changed: 1)
        newer.entries["look.folderIcons"] = .init(value: "\"crystal\"", changed: Date().timeIntervalSince1970 + 5)
        try JSONEncoder().encode(newer).write(to: url, options: .atomic)
        a.cloud.sync(); b.cloud.sync()
        try await Task.sleep(nanoseconds: 1_000_000_000)
        a.homeNote = "after"
        ok = await same { b.homeNote == "after" }
        Unit.check("CS-08", ok && shared()?.entries["future.setting"]?.value == "1" && shared()?.entries["look.folderIcons"]?.value == "\"crystal\""
            && a.folderIconStyle == .finder, shared()?.entries["look.folderIcons"] as Any)

        // A damaged file is never written over; the changes are sent once it is readable.
        let good = try Data(contentsOf: url)
        try Data("{broken".utf8).write(to: url, options: .atomic)
        a.homeNote = "while broken"
        ok = await same { a.cloud.status == .unreadable }
        try await Task.sleep(nanoseconds: 1_300_000_000)
        Unit.check("CS-09 damaged", ok && self.text(url) == "{broken" && a.homeNote == "while broken" && a.workspaces.count == 1, a.cloud.status)
        try good.write(to: url, options: .atomic)
        a.cloud.sync()
        ok = await same { b.homeNote == "while broken" }
        Unit.check("CS-09 readable again", ok, b.homeNote)
        // Deleted by hand, it is written again, and no Mac loses anything.
        try fm.removeItem(at: url)
        a.cloud.sync()
        ok = await same { shared()?.entries["home.note"]?.value == "\"while broken\"" }
        Unit.check("CS-10", ok && a.workspaces.count == 1 && b.workspaces.count == 1 && b.folderBookmarks.count == 2)
        // The second file iCloud makes when two Macs create theirs at once.
        var second = CloudDocument()
        second.entries["home.note"] = .init(value: "\"second file\"", changed: Date().timeIntervalSince1970 + 5)
        try JSONEncoder().encode(second).write(to: a.cloud.file.folder.appendingPathComponent("Finder Plus Sync 2.json"))
        a.cloud.sync()
        ok = await same { a.homeNote == "second file" && b.homeNote == "second file" && shared()?.entries["home.note"]?.value == "\"second file\"" }
        Unit.check("CS-11", ok, [a.homeNote, b.homeNote])

        // Changed right before quitting, and while the other Mac was closed.
        b.iCloudSync = false
        a.homeNote = "last words"
        a.flushState()
        a.cloud.finishBeforeQuit()
        Unit.check("CS-12 sent on quitting", shared()?.entries["home.note"]?.value == "\"last words\"", shared()?.entries["home.note"] as Any)
        a.iCloudSync = false
        a.homeNote = "not shared"
        try await Task.sleep(nanoseconds: 1_300_000_000)
        Unit.check("CS-12 off again", shared()?.entries["home.note"]?.value == "\"last words\"" && b.homeNote == "second file")

        // Resetting turns the sync off, and turning it on again deletes nothing.
        b.iCloudSync = true
        ok = await same { b.homeNote == "last words" }
        b.resetToDefaults()
        Unit.check("CS-13 reset", ok && !b.iCloudSync && b.cloud.status == .off && b.savedLayouts.isEmpty && shared()?.entries["look.appearance"]?.value == "\"light\"")
        b.iCloudSync = true
        ok = await same { b.savedLayouts.count == 1 && b.appearance == "light" }
        Unit.check("CS-13 on again", ok && shared()?.entries.filter { $0.key.hasPrefix("layouts/") }.allSatisfy { $0.value.value != nil } == true, b.savedLayouts.count)
        b.flushState()
        let reopened = try mac("bela")
        ok = await same { synced(reopened) }
        Unit.check("CS-14", ok && reopened.iCloudSync && reopened.savedLayouts.count == 1 && reopened.homeNote == b.homeNote)
        reopened.iCloudSync = false
        b.iCloudSync = false

        let away = try mac("carol", drive: root.appendingPathComponent("No Drive"))
        away.iCloudSync = true
        ok = await same { away.cloud.status == .unavailable }
        Unit.check("CS-15", ok && !fm.fileExists(atPath: root.path + "/No Drive"), away.cloud.status)
        away.iCloudSync = false

        // Merging gives the same in any order, also for changes made at the same moment.
        var one = CloudDocument(), two = CloudDocument()
        one.entries = ["x": .init(value: "1", changed: 5), "y": .init(value: "1", changed: 9), "z": .init(value: nil, changed: 7)]
        two.entries = ["x": .init(value: "2", changed: 5), "y": .init(value: nil, changed: 8), "z": .init(value: "3", changed: 6)]
        var left = one, right = two
        left.merge(two); right.merge(one)
        Unit.check("CS-16", left == right && left.entries["x"]?.value == "2" && left.entries["y"]?.value == "1" && left.entries["z"]?.value == nil && left.merge(right).isEmpty)
    }

    /// Colours, hidden rows, order, and tags made or deleted in the app.
    @MainActor static func cloudTags(in root: URL) async throws {
        let drive = try folder("Drive", in: root)
        func mac(_ name: String) throws -> AppStore {
            AppStore(support: try folder("\(name)-support", in: root), cloudDrive: drive, home: "/Users/\(name)")
        }
        let a = try mac("anna"), b = try mac("bela"), url = a.cloud.file.url
        func shared() -> CloudDocument? { (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(CloudDocument.self, from: $0) } }
        func state(_ store: AppStore) -> [Any] {
            [store.tagColors, store.hiddenSidebarItems, store.createdTags, store.deletedTags, store.sidebarGroupOrders["tags"] ?? []]
        }
        func same(_ done: () -> Bool) async -> Bool { await Unit.settle(12, done) }

        a.createTag("Work/Now", color: 0x112233)
        a.setTagColor("Both", 0xAA0000)
        a.hideSidebarItem("tags", "Quiet")
        a.hideSidebarItem("tools", "clean")
        a.deletedTags = ["Gone"]
        a.sidebarGroupOrders["tags"] = ["Both", "Work/Now", "Quiet"]
        a.iCloudSync = true
        var ok = await same { shared()?.entries["tagColors/Both"] != nil }
        Unit.check("CS-17 sent", ok && shared()?.entries["tagsHidden/Quiet"]?.value == "true" && shared()?.entries["tagsListed/Work/Now"]?.value == "true"
            && shared()?.entries["tagsListed/Gone"]?.value == "false" && shared()?.entries.keys.contains { $0.contains("clean") } == false, shared()?.entries.keys.sorted() as Any)

        // The second Mac takes over what both have; its own tags are kept and sent.
        b.setTagColor("Both", 0x00BB00)
        b.setTagColor("Mine", 0x0000CC)
        b.createTag("Mine", color: 0x0000CC)
        b.hideSidebarItem("tags", "Mine")
        b.hideSidebarItem("tools", "sync")
        b.sidebarGroupOrders["tags"] = ["Both", "Mine"]
        b.iCloudSync = true
        ok = await same { a.tagColors.count == 3 && a.isSidebarHidden("tags", "Mine") && a.createdTags.contains("Mine") }
        let colors = ["Work/Now": 0x112233, "Both": 0xAA0000, "Mine": 0x0000CC]
        Unit.check("CS-17 colors", ok && a.tagColors == colors && b.tagColors == colors, [a.tagColors, b.tagColors])
        Unit.check("CS-17 hidden", Set(b.hiddenSidebarItems) == ["tags/Mine", "tools/sync", "tags/Quiet"] && Set(a.hiddenSidebarItems) == ["tags/Quiet", "tools/clean", "tags/Mine"],
                   [a.hiddenSidebarItems, b.hiddenSidebarItems])
        Unit.check("CS-17 listed", Set(b.createdTags) == ["Mine", "Work/Now"] && b.deletedTags == ["Gone"] && a.deletedTags == ["Gone"], state(b))
        Unit.check("CS-17 order", b.sidebarGroupOrders["tags"] == ["Both", "Mine", "Work/Now", "Quiet"], state(b))

        // Different things changed on both at once, then a new order.
        a.setTagColor("Mine", 0x777777)
        a.showSidebarItem("tags", "Quiet")
        b.setTagColor("Both", nil)
        b.hideSidebarItem("tags", "Work/Now")
        ok = await same { b.tagColors["Mine"] == 0x777777 && a.tagColors["Both"] == nil && !b.isSidebarHidden("tags", "Quiet") && a.isSidebarHidden("tags", "Work/Now") }
        Unit.check("CS-18 both at once", ok && b.tagColors["Both"] == nil && a.tagColors["Mine"] == 0x777777, [state(a), state(b)])
        b.sidebarGroupOrders["tags"] = ["Quiet", "Mine", "Both", "Work/Now"]
        ok = await same { a.sidebarGroupOrders["tags"] == ["Quiet", "Mine", "Both", "Work/Now"] }
        Unit.check("CS-18 order", ok, state(a))

        // Renamed, deleted, and in use again.
        a.tagRenamed("Mine", to: "Ours")
        ok = await same { b.createdTags.contains("Ours") && b.deletedTags.contains("Mine") && b.tagColors["Ours"] == 0x777777 && b.sidebarGroupOrders["tags"] == ["Quiet", "Ours", "Both", "Work/Now"] }
        Unit.check("CS-19 renamed", ok && b.tagColors["Mine"] == nil && !b.createdTags.contains("Mine") && b.isSidebarHidden("tags", "Ours") && !b.isSidebarHidden("tags", "Mine"), state(b))
        a.tagRenamed("Work/Now", to: nil)
        ok = await same { b.deletedTags.contains("Work/Now") && b.tagColors["Work/Now"] == nil && b.sidebarGroupOrders["tags"] == ["Quiet", "Ours", "Both"] }
        // "Quiet" and "Both" lost the only setting they had: they stay listed.
        Unit.check("CS-19 deleted", ok && Set(b.createdTags) == ["Ours", "Quiet", "Both"] && !b.isSidebarHidden("tags", "Work/Now"), state(b))
        b.restoreTag("Work/Now")
        ok = await same { !a.deletedTags.contains("Work/Now") }
        Unit.check("CS-19 in use again", ok && !b.deletedTags.contains("Work/Now"), [state(a), state(b)])
        try await Task.sleep(nanoseconds: 2_500_000_000)
        let quiet = try Data(contentsOf: url)
        try await Task.sleep(nanoseconds: 2_500_000_000)
        Unit.check("CS-19 no echo", try Data(contentsOf: url) == quiet)

        // A Mac that synced with a version without tags: the shared ones win there too.
        b.iCloudSync = false
        b.setTagColor("Ours", 0x010101)
        b.setTagColor("Late", 0x020202)
        b.iCloudSync = true
        b.flushState()
        b.cloud.set(on: false)
        let notes = b.supportDir.appendingPathComponent("cloud-sync.json")
        var memory = try JSONSerialization.jsonObject(with: Data(contentsOf: notes)) as! [String: Any]
        func withoutTags(_ entries: Any?) -> [String: Any] {
            (entries as? [String: Any] ?? [:]).filter { !$0.key.hasPrefix("tag") && $0.key != "order.tags" }
        }
        var document = memory["document"] as! [String: Any]
        document["entries"] = withoutTags(document["entries"])
        memory["document"] = document
        memory["seen"] = withoutTags(memory["seen"])
        memory["fields"] = nil
        try JSONSerialization.data(withJSONObject: memory).write(to: notes)
        let updated = try mac("bela")
        ok = await same { updated.tagColors["Ours"] == 0x777777 && a.tagColors["Late"] == 0x020202 }
        Unit.check("CS-20", ok && updated.iCloudSync && a.tagColors["Ours"] == 0x777777, [state(a), state(updated)])
        updated.iCloudSync = false
        a.iCloudSync = false
    }

    /// Tags that no file carries, but a setting is kept for.
    @MainActor static func tagsInSettings(in root: URL) throws {
        let store = AppStore(support: root, cloudDrive: root.appendingPathComponent("No Drive"), home: "/Users/qa")
        func listed() -> [String] { FinderTagCatalog.shared.tags.map(\.name).filter { $0.hasPrefix("QA ") }.sorted() }
        store.setTagColor("QA color", 0x112233)
        store.sidebarGroupOrders["tags"] = ["QA place", "QA gone"]
        store.hideSidebarItem("tags", "QA hidden")
        store.setTagColor("QA gone", 0x112233)
        store.tagRenamed("QA gone", to: nil)
        Unit.check("AS-30 listed", listed() == ["QA color", "QA hidden", "QA place"], listed())
        store.deletedTags.append("QA place")
        Unit.check("AS-30 deleted", listed() == ["QA color", "QA hidden"], listed())
        store.restoreTag("QA place")
        store.flushState()
        let again = AppStore(support: root, cloudDrive: root.appendingPathComponent("No Drive"), home: "/Users/qa")
        Unit.check("AS-30 started again", listed() == ["QA color", "QA hidden", "QA place"], listed())
        // Taking the setting back leaves the tag in the list.
        again.setTagColor("QA color", nil)
        again.showSidebarItem("tags", "QA hidden")
        Unit.check("AS-31", listed() == ["QA color", "QA hidden", "QA place"] && again.tagColors.isEmpty && again.hiddenTags.isEmpty
            && again.createdTags == ["QA color", "QA hidden"], [listed(), again.createdTags])
        again.hideSidebarItem("tags", "QA more")
        again.restoreHiddenSidebarItems("tags")
        again.resetToDefaults()
        Unit.check("AS-31 reset", listed() == ["QA color", "QA hidden", "QA more", "QA place"] && again.sidebarGroupOrders.isEmpty, listed())
    }

    /// The app's icon on the folder in iCloud Drive.
    @MainActor static func cloudFolderIcon(in root: URL) async throws {
        let drive = try folder("Drive", in: root)
        func mac(_ name: String) throws -> AppStore {
            AppStore(support: try folder("\(name)-support", in: root), cloudDrive: drive, home: "/Users/\(name)")
        }
        let a = try mac("anna"), b = try mac("bela"), shared = a.cloud.file.folder
        /// The picture lies in the resource fork of the icon file.
        func picture() -> Data? {
            let path = shared.appendingPathComponent("Icon\r").path, size = getxattr(path, "com.apple.ResourceFork", nil, 0, 0, 0)
            guard size > 0 else { return nil }
            var data = Data(count: size)
            return data.withUnsafeMutableBytes { getxattr(path, "com.apple.ResourceFork", $0.baseAddress, size, 0, 0) } == size ? data : nil
        }
        func written() -> Date? { NativeFileIcon.changed(shared.appendingPathComponent("Icon\r")) }
        a.iCloudSync = true
        var ok = await Unit.settle(12) { CloudFolderIcon.isSet(on: shared) && picture() != nil }
        Unit.check("CS-21 set", ok)
        try await Task.sleep(nanoseconds: 1_500_000_000)
        let first = picture(), date = written()
        b.iCloudSync = true
        try await Task.sleep(nanoseconds: 2_500_000_000)
        a.cloud.sync(); b.cloud.sync()
        try await Task.sleep(nanoseconds: 1_500_000_000)
        Unit.check("CS-21 left alone", date != nil && written() == date && picture() == first)
        b.iCloudSync = false
        a.appIcon = AppIconVariant.filesDark.rawValue
        ok = await Unit.settle(12) { picture().map { $0 != first } ?? false }
        Unit.check("CS-21 changed with the app", ok && CloudFolderIcon.isSet(on: shared))
        try fm.removeItem(at: shared)
        a.cloud.sync()
        ok = await Unit.settle(12) { CloudFolderIcon.isSet(on: shared) }
        Unit.check("CS-21 folder made again", ok && fm.fileExists(atPath: a.cloud.file.url.path))
        a.iCloudSync = false
    }

    // MARK: Comparing folders

    static func dated(_ name: String, in parent: URL, _ text: String, _ seconds: TimeInterval) throws {
        try fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_700_000_000 + seconds)],
                             ofItemAtPath: file(name, in: parent, text).path)
    }

    static func folderComparison(in root: URL) throws {
        let a = try folder("A", in: root), b = try folder("B", in: root)
        func compare(_ options: FolderComparison.Options = .init(), _ x: URL? = nil, _ y: URL? = nil) throws -> FolderComparison.Result {
            try FolderComparison.compare(x ?? a, y ?? b, options: options)
        }
        /// Marks by the path inside the compared folder.
        func marks(_ found: [URL: FolderComparison.Status], _ top: URL) -> [String: FolderComparison.Status] {
            Dictionary(uniqueKeysWithValues: found.map { (String(path($0.key).dropFirst(path(top).count + 1)), $0.value) })
        }
        for (side, texts) in [(a, ["same", "aaaa", "long"]), (b, ["same", "bbbb", "longer"])] {
            try dated("same.txt", in: side, texts[0], side == a ? 0 : 1.5)
            try dated("touched.txt", in: side, "equal", side == a ? 0 : 60)
            try dated("edited.txt", in: side, texts[1], side == a ? 60 : 0)
            try dated("quiet.txt", in: side, texts[1], 0)
            try dated("size.txt", in: side, texts[2], 0)
            try dated(side == a ? "Case.TXT" : "case.txt", in: side, "x", 0)
            try file(".DS_Store", in: side, side.path)
            try dated("deep.txt", in: folder("Sub/Deep", in: side), texts[2], 0)
            try dated("in.txt", in: folder("Equal/In", in: side), "x", 0)
            try dated("Info.plist", in: folder("Tool.app/Contents", in: side), texts[2], 0)
        }
        try file("a-only", in: a); try file("b-only", in: b); try file("inside", in: folder("New", in: b))
        try file("mixed", in: a); _ = try folder("mixed", in: b)
        try file(".hidden", in: a)
        // What macOS writes beside a file on a drive that can't hold its tags: not an item of its own.
        try file("._same.txt", in: b)

        let quick = try compare(), left = marks(quick.left, a), right = marks(quick.right, b)
        let expected: [String: FolderComparison.Status] = [
            "same.txt": .same, "touched.txt": .older, "edited.txt": .newer, "quiet.txt": .same, "size.txt": .different, "Case.TXT": .same,
            "Sub": .different, "Sub/Deep": .different, "Sub/Deep/deep.txt": .different, "Equal": .same, "Tool.app": .different,
            "a-only": .onlyHere, "mixed": .different]
        Unit.check("FC-01", left == expected, left)
        Unit.check("FC-02", right["touched.txt"] == .newer && right["edited.txt"] == .older && right["b-only"] == .onlyHere
            && right["New"] == .onlyHere && right["New/inside"] == nil && right["case.txt"] == .same && right["a-only"] == nil, right)
        Unit.check("FC-03", quick.summary == FolderComparison.Summary(onlyLeft: 1, onlyRight: 2, newerLeft: 1, newerRight: 1, different: 4, same: 4),
                   quick.summary)
        let exact = marks(try compare(.init(contents: true)).left, a)
        Unit.check("FC-04", exact["touched.txt"] == .same && exact["quiet.txt"] == .different && exact["edited.txt"] == .newer
            && exact["Tool.app"] == .different && exact["Equal"] == .same, exact)
        let flat = marks(try compare(.init(subfolders: false)).left, a)
        Unit.check("FC-05", flat["Sub"] == nil && flat["Equal"] == nil && flat["Tool.app"] == .different && flat["mixed"] == .different, flat)
        Unit.check("FC-06", marks(try compare(.init(hiddenLeft: true, hiddenRight: true)).left, a)[".hidden"] == .onlyHere)

        // Hidden items count where a pane lists them; inside a folder they always do.
        let veiled = try folder("Veiled A", in: root), open = try folder("Veiled B", in: root)
        for side in [veiled, open] { try dated("flag", in: side, "x", 0); try dated("in", in: folder("Project", in: side), "x", 0) }
        try file(".env", in: veiled.appendingPathComponent("Project")); try file(".right", in: open)
        var flagged = open.appendingPathComponent("flag"), hide = URLResourceValues()
        hide.isHidden = true
        try flagged.setResourceValues(hide)
        let plainPanes = try compare(.init(), veiled, open), leftShows = try compare(.init(hiddenLeft: true), veiled, open)
        let rightShows = try compare(.init(hiddenRight: true), veiled, open)
        Unit.check("FC-19", marks(plainPanes.left, veiled) == ["flag": .same, "Project": .different, "Project/.env": .onlyHere] && plainPanes.summary.onlyRight == 0
            && leftShows.summary == plainPanes.summary && rightShows.summary.onlyRight == 1, [plainPanes.summary, leftShows.summary, rightShows.summary])

        // Compared again, only a changed file is read again.
        let known = FolderComparison.KnownContents()
        var one = stat(), two = stat(), reads = 0
        lstat(a.appendingPathComponent("quiet.txt").path, &one); lstat(b.appendingPathComponent("quiet.txt").path, &two)
        for _ in 0..<2 { _ = known.same(one, two) { reads += 1; return false } }
        try dated("quiet.txt", in: a, "cccc", 0)
        lstat(a.appendingPathComponent("quiet.txt").path, &one)
        _ = known.same(one, two) { reads += 1; return false }
        Unit.check("FC-07", reads == 2, reads)

        let locked = try folder("Equal/In", in: b)
        try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: locked.path)
        let unread = try compare(), missing = Unit.error { _ = try compare(.init(), a, root.appendingPathComponent("none")) }
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path)
        let flag = CancellationFlag()
        flag.cancel()
        let stopped = Unit.error { _ = try FolderComparison.compare(a, b, cancelFlag: flag) }
        Unit.check("FC-08", marks(unread.left, a)["Equal"] == .unknown && unread.summary.unknown == 1 && missing != nil)
        if case FileOpsError.cancelled? = stopped { Unit.check("FC-09", true) } else { Unit.check("FC-09", false, stopped as Any) }
    }

    @MainActor static func paneComparison(_ store: AppStore, in root: URL) async throws {
        let a = try folder("A", in: root), b = try folder("B", in: root)
        for side in [a, b] { try dated("same", in: side, "x", 0); try dated("shared", in: side, "x", side == a ? 60 : 0) }
        try file("only-a", in: a); try file("only-b", in: b); try file("in", in: folder("New", in: a))
        let w = window(store, a)
        // A window opens with the panes of the one before.
        w.setPaneLayout(.single)
        Unit.check("FC-10", !w.canCompareFolders)
        w.setPaneLayout(.dualHorizontal)
        let left = w.browser(at: 0), right = w.browser(at: 1)
        right.navigate(to: a)
        w.toggleComparison()
        let one = w.comparison
        Unit.check("FC-11", one?.problem == .needsTwoFolders, one?.problem as Any)
        right.navigate(to: b)
        _ = await Unit.settle { one?.isRunning == false && one?.result.summary.onlyRight == 1 && left.items.count == 4 && right.items.count == 3 }
        // The panes and the comparison have to use the same URLs, or no item gets its mark.
        let shown = Dictionary(uniqueKeysWithValues: left.items.map { ($0.name, left.mark(for: $0.url)) })
        Unit.check("FC-12", shown == ["same": .same, "shared": .newer, "only-a": .onlyHere, "New": .onlyHere], shown)
        let inside = DirectoryLoader.load(left.items.first { $0.name == "New" }!.url, showHidden: false)
        Unit.check("FC-13", inside.map { left.mark(for: $0.url) } == [.onlyHere] && left.mark(for: b.appendingPathComponent("same")) == nil)

        func picked(_ pane: BrowserModel) -> [String] { pane.selection.map(\.lastPathComponent).sorted() }
        one?.select(.missingAndNewer)
        let newer = [picked(left), picked(right)]
        one?.select(.differences)
        Unit.check("FC-14", newer == [["New", "only-a", "shared"], ["only-b"]] && picked(right) == ["only-b", "shared"], newer)
        right.selection = Set(right.items.map(\.url))
        one?.onlyDifferences = true
        _ = await Unit.settle { left.items.count == 3 && right.items.count == 2 }
        Unit.check("FC-15", left.items.count == 3 && picked(right) == ["only-b", "shared"], picked(right))

        // Copying what is missing brings the panes together.
        one?.select(.missing)
        w.copyToOtherPane(move: false)
        let copied = await Unit.settle { one?.isRunning == false && one?.result.summary.onlyLeft == 0 }
        Unit.check("FC-16", copied && one?.result.summary.same == 3, one?.result.summary as Any)

        w.toggleComparison()
        _ = await Unit.settle { left.items.count == 4 }
        Unit.check("FC-17", w.comparison == nil && left.marks.isEmpty && right.marks.isEmpty && left.items.count == 4, left.items.count)
        w.setPaneLayout(.three)
        w.focusedPaneIndex = 2
        w.toggleComparison()
        let wrapped = w.comparison
        w.setPaneLayout(.dualHorizontal)
        Unit.check("FC-18", wrapped?.left === left && wrapped?.right !== right && w.comparison == nil)

        // Copy to Other Pane stays between the two that are compared.
        w.setPaneLayout(.three)
        w.focusedPaneIndex = 0
        w.toggleComparison()
        let targets = (0..<3).map { index -> Int? in
            w.focusedPaneIndex = index
            return (0..<3).first { w.otherBrowser === w.browser(at: $0) }
        }
        w.toggleComparison()
        w.focusedPaneIndex = 1
        Unit.check("FC-20", targets == [1, 0, 0] && w.otherBrowser === w.browser(at: 2), targets)

        // A file in an open folder of the tree leaves the selection with the folder.
        for side in [a, b] { try dated("deep", in: folder("Twin", in: side), "x", 0) }
        w.setPaneLayout(.dualHorizontal)
        w.focusedPaneIndex = 0
        left.viewMode = .tree
        await left.reload(); await right.reload()
        let twin = left.items.first { $0.name == "Twin" }!.url
        left.setExpanded(twin, true)
        _ = await Unit.settle { left.treeRows.contains { $0.item.name == "deep" } }
        let deep = left.treeRows.first { $0.item.name == "deep" }!.item.url, stays = left.items.first { $0.name == "shared" }!.url
        left.selection = [deep, stays]
        w.toggleComparison()
        w.comparison?.onlyDifferences = true
        let gone = await Unit.settle { w.comparison?.isRunning == false && !left.items.contains { $0.name == "Twin" } }
        Unit.check("FC-21", gone && left.selection == [stays], left.selection)
        w.toggleComparison()

        // A folder that can't be read is never called equal, not even for a moment.
        let barred = try folder("Barred", in: root)
        try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: barred.path)
        right.navigate(to: barred)
        w.toggleComparison()
        let last = w.comparison
        var silent = false
        let ended = await Unit.settle { if last?.isRunning == false, last?.problem == nil { silent = true }; return last?.isRunning == false }
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: barred.path)
        Unit.check("FC-22", ended && !silent && last?.problem != nil, last?.problem as Any)
        w.toggleComparison()
    }

    // MARK: Keyboard

    @MainActor static func keyboard(in root: URL) async throws {
        // Two sections, of 5 and 4 items, in rows of 3.
        func to(_ section: Int, _ index: Int, _ move: KeyMove) -> [Int] {
            let found = GridNavigation.target(from: GridPosition(section: section, index: index), move, counts: [5, 4], columns: 3)
            return [found.section, found.index]
        }
        let grid = [to(0, 1, .down), to(0, 2, .down), to(0, 4, .down), to(1, 1, .up), to(1, 2, .up), to(0, 1, .up), to(1, 3, .down),
                    to(0, 4, .right), to(1, 0, .left), to(0, 0, .left), to(1, 3, .right), to(1, 1, .first), to(0, 1, .last)]
        Unit.check("KN-01", grid == [[0, 4], [0, 4], [1, 1], [0, 4], [0, 4], [0, 1], [1, 3], [1, 0], [0, 4], [0, 0], [1, 3], [0, 0], [1, 3]], grid)
        let columns = [330, 331, 100, 0].map { GridNavigation.columns(width: $0, minimum: 101, spacing: 14) }
        Unit.check("KN-02", columns == [2, 3, 1, 1], columns)
        let card = CGRect(x: 10, y: 20, width: 200, height: 260)
        let areas = [IconHitArea(iconWidth: 100), IconHitArea(iconWidth: 100, topGap: 14), IconHitArea(iconWidth: 300)].map { $0.area(in: card) }
        Unit.check("KN-07", areas == [CGRect(x: 60, y: 32, width: 100, height: 236), CGRect(x: 60, y: 46, width: 100, height: 222),
                                      CGRect(x: 10, y: 32, width: 200, height: 236)], areas)

        for name in ["B", "B/Bb"] { _ = try folder(name, in: root) }
        for name in ["a1", "a2", "Árvíz", "a b", "z9"] { try file(name, in: root) }
        for name in ["x", "y"] { try file(name, in: root.appendingPathComponent("B")) }
        let browser = BrowserModel(directory: root, autoLoad: false)
        browser.viewMode = .list
        await browser.reload()
        func selected() -> [String] { browser.selectedItems.map(\.name) }
        let order = browser.items.map(\.name)
        var steps: [[String]] = []
        func press(_ move: KeyMove, _ extend: Bool = false) { _ = browser.moveSelection(move, extend: extend); steps.append(selected()) }
        press(.down); press(.down); press(.down, true); press(.down, true); press(.up, true); press(.up, true); press(.up, true); press(.last); press(.first, true)
        Unit.check("KN-03", steps == [[order[0]], [order[1]], Array(order[1...2]), Array(order[1...3]), Array(order[1...2]), [order[1]], Array(order[0...1]),
                                      [order[5]], order], steps)
        Unit.check("KN-03 scrolls", browser.reveal?.url.lastPathComponent == order[0])
        Unit.check("KN-04 list ignores left and right", !browser.moveSelection(.right, extend: false))

        // Selected with the mouse: the keyboard carries on from there.
        browser.selection = [browser.items[3].url]
        press(.up)
        Unit.check("KN-04 follows the mouse", steps.last == [order[2]], steps.last as Any)

        // The gallery shows the first item although none is selected.
        browser.viewMode = .gallery
        steps = []
        for (move, extend) in [(KeyMove.right, false), (.left, false), (.right, true), (.last, false)] {
            browser.selection = []
            press(move, extend)
        }
        Unit.check("KN-11", steps == [[order[1]], [order[0]], Array(order[0...1]), [order[order.count - 1]]] && !browser.moveSelection(.down, extend: false), steps)
        browser.viewMode = .list

        browser.typeSelect("Z")
        Unit.check("KN-05 letter", selected() == ["z9"], selected())
        browser.typing = TypeSelect()
        browser.typeSelect("a")
        let space = browser.continuesTyping(with: " ", among: browser.items)
        browser.typeSelect(" ")
        Unit.check("KN-05 space inside a name", space && selected() == ["a b"] && !browser.continuesTyping(with: " ", among: browser.items), selected())
        let names = ["a1", "Árvíz", "c"], now = Date()
        Unit.check("KN-05 accents, next name, none", TypeSelect.match("arv", in: names) == 1 && TypeSelect.match("b", in: names) == 2 && TypeSelect.match("d", in: names) == nil)
        var typing = TypeSelect()
        let typed = [typing.add("a", at: now), typing.add("b", at: now + 0.5), typing.add("c", at: now + 2)]
        Unit.check("KN-05 pause starts over", typed == ["a", "ab", "c"], typed)

        // Columns: down, into a folder and back out.
        browser.typing = TypeSelect()
        browser.viewMode = .columns
        browser.selection = []
        let chain = ColumnChain()
        chain.reset(to: root)
        let folderB = browser.items.first { $0.name == "B" }!
        _ = chain.move(.first, extend: false, in: browser)
        let loaded = await Unit.settle { chain.folders.count == 2 && chain.items(1, of: browser).count == 3 }
        func listed(_ urls: Set<URL>) -> [String] { urls.map(\.lastPathComponent).sorted() }
        _ = chain.move(.right, extend: false, in: browser)
        let inside = listed(browser.selection)
        _ = chain.move(.last, extend: false, in: browser)
        let last = listed(browser.selection)
        _ = chain.move(.up, extend: true, in: browser)
        let both = listed(browser.selection)
        let known = browser.selectedItems.map(\.name).sorted()
        await browser.reload()
        let refreshed = listed(browser.selection)
        chain.typeSelect("b", in: browser)
        let typedInColumn = listed(browser.selection)
        _ = chain.move(.left, extend: false, in: browser)
        Unit.check("KN-06", loaded && inside == ["Bb"] && last == ["y"] && both == ["x", "y"] && typedInColumn == ["Bb"]
            && browser.selection == [folderB.url] && chain.folders.count == 2, [inside, last, both, typedInColumn, listed(browser.selection)])
        Unit.check("KN-08", known == ["x", "y"] && browser.selectedItems.map(\.name) == ["B"]
            && DirectoryLoader.item(folderB.url)?.name == "B" && DirectoryLoader.item(root.appendingPathComponent("none")) == nil, known)

        // A preview asks for an item without selecting it; the columns then open or close with it.
        let plain = browser.items.first { $0.name == "a1" }!
        browser.followPreview(to: plain.url)
        let asked = browser.reveal?.url == plain.url && browser.selection == [folderB.url]
        chain.follow(plain.url, in: browser)
        let closed = browser.selection == [plain.url] && chain.folders == [root]
        chain.follow(folderB.url, in: browser)
        let reopened = await Unit.settle { browser.selection == [folderB.url] && chain.folders.count == 2 && chain.items(1, of: browser).count == 3 }
        Unit.check("KN-10", asked && closed && reopened, [asked, closed, reopened])

        // A preview of an item in a deeper column steps through that column.
        browser.columns = chain
        _ = chain.move(.right, extend: false, in: browser)
        let inner = chain.items(1, of: browser).map(\.url)
        let around = browser.previewURLs(around: inner[0]), above = browser.previewURLs(around: folderB.url)
        browser.followPreview(to: inner[1])
        Unit.check("KN-12", inner.count == 3 && around == inner && above == browser.items.map(\.url) && browser.selection == [inner[1]],
                   [listed(Set(around)), listed(Set(above)), listed(browser.selection)])
        chain.follow(folderB.url, in: browser)
        _ = await Unit.settle { chain.folders.count == 2 && chain.items(1, of: browser).count == 3 }

        // A refresh keeps what is selected in a deeper column, unless it is gone.
        _ = chain.move(.right, extend: false, in: browser)
        _ = chain.move(.last, extend: false, in: browser)
        _ = chain.move(.up, extend: true, in: browser)
        try FileManager.default.removeItem(at: root.appendingPathComponent("B/y"))
        await browser.reload()
        let remaining = listed(browser.selection)
        browser.viewMode = .icons
        Unit.check("KN-09", refreshed == ["x", "y"] && remaining == ["x"] && browser.selection.isEmpty, [refreshed, remaining, listed(browser.selection)])
    }

    // MARK: Saved settings

    /// Every field set to something other than its default.
    static func fullState() -> PersistedState {
        var state = PersistedState()
        state.folderBookmarks = [FolderBookmark(name: "B", path: "/b")]
        state.collections = [.original, FileCollection(id: UUID(), name: "M", encrypted: false, kind: "memories", paths: ["/m"], story: "s", place: "p", coverPath: "/c", itemOrder: ["/m/2", "/m/1"])]
        state.workspaces = [Workspace(name: "W", paths: ["/w"], note: "n", cover: "Blue", resources: [WorkspaceResource(kind: .note, title: "t", value: "v")])]
        state.networkServers = [NetworkServer(name: "S", address: "smb://host/share", username: "u")]
        state.pinnedFolders = ["/p"]
        state.recentPaths = ["/r"]
        state.collapsedHomeSections = ["recents", "tags"]
        state.runScriptsOnOpen = false
        state.lastFolder = "/last"
        state.openLastFolderOnLaunch = true
        state.iconDensity = "large"
        state.iconSpacing = 6
        state.filePreviewStyle = FilePreviewStyle.finder.rawValue
        state.appearance = "light"
        state.darkBackground = DarkWindowBackground.warmGrey.rawValue
        state.lightBackground = LightWindowBackground.lightBeige.rawValue
        state.lightBackground = LightWindowBackground.lightBeige.rawValue
        state.themeAccent = 0x123456
        state.systemAccent = true
        state.folderIconStyle = FolderIconStyle.finder.rawValue
        state.customLocationPaths = ["/custom"]
        state.sidebarGroupOrders = ["tools": ["b", "a"]]
        state.tagSeedPaths = ["/seed"]
        state.tagColors = ["Work": 0xFF0000]
        state.deletedTags = ["qa-deleted"]
        state.createdTags = ["qa-created"]
        state.tabBarPosition = "side"
        state.tabStyle = TabStyle.finder.rawValue
        state.restoreTabs = false
        state.newPaneLocation = NewPaneLocation.drives.rawValue
        state.newTabLocation = NewTabLocation.drives.rawValue
        state.newWindowLocation = NewWindowLocation.folder.rawValue
        state.newWindowFolder = "/new-window"
        state.showPreviewByDefault = true
        state.nativeQuickPreview = true
        state.finderInfoWindow = true
        state.finderAirDrop = true
        state.showItemCards = false
        state.showFolderInfoButton = false
        state.showFolderSizes = false
        state.detectIPhone = false
        state.openShelfAtNotch = true
        state.searchViews = ["Documents": "gallery"]
        state.fullDiskAccessDeclined = true
        state.showSidebarShelf = false
        state.showWorkspaces = false
        state.showCollections = false
        state.showFavorites = false
        state.showNetwork = false
        state.showAirDrop = false
        state.persistedTabs = [PersistedTab(path: "/t", pinned: true, title: "T", color: "Red", paneLayout: "single", panePaths: ["/t"], focusedPaneIndex: 0)]
        state.activeTabIndex = 0
        state.enabledWidgets = ["todo"]
        state.homeNote = "home"
        state.countdown = Countdown(name: "C", date: Date(timeIntervalSince1970: 2_000_000_000))
        state.editorApp = "Zed"
        state.terminalApp = "iTerm"
        state.downloadsFolder = "/downloads"
        state.phoneCopies = ["a": "b"]
        state.convertPhoneHEIC = true
        state.clockCities = ["Europe/Budapest"]
        state.savedLayouts = [SavedLayout(name: "L", layoutMode: "single", paths: ["/l"])]
        state.homeWallpaperPath = "/wallpaper"
        state.photoFrameFolder = "/photos"
        state.customAgentProjects = ["/agents"]
        state.hiddenSidebarItems = ["tools/clean"]
        state.sidebarLabels = ["tools/clean": "Tidy"]
        state.sidebarIcons = ["locations/trash": "leaf"]
        state.language = "hu"
        state.appIcon = AppIconVariant.glassFolder.rawValue
        state.weatherCity = WeatherCity.presets[3]
        state.iCloudSync = true
        state.phoneAccess = true
        state.phoneShares = [PhoneShare(path: "/Volumes/USB", volume: "A"), PhoneShare(path: "/Users/a")]
        state.syncAutomations = [SyncAutomation(name: "s", source: "/a", target: "/b", lastResult: SyncResult(date: Date(timeIntervalSince1970: 1), copied: 2, error: "e"))]
        return state
    }

    /// The icon is drawn once, and written to the app only when it isn't there yet.
    @MainActor static func appIcon() throws {
        let store = AppStore()
        let drawn = store.appIconImage
        store.applyAppIcon()
        let same = store.appIconImage === drawn && drawn.size.width > 0
        store.appIcon = AppIconVariant.finderDark.rawValue
        Unit.check("AS-33", same && store.appIconImage !== drawn, same)

        let root = try Unit.scratch("app-icon"), app = root.appendingPathComponent("QA.app", isDirectory: true)
        try fm.createDirectory(at: app.appendingPathComponent("Contents"), withIntermediateDirectories: true)
        let suite = "FinderPlusTests-icon-\(UUID().uuidString)", defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let dark = AppIconVariant.finderDark, glass = AppIconVariant.glassFolder, usual = AppIconVariant.finderPlus
        func save(_ icon: AppIconVariant) -> Bool { AppStore.saveIcon(icon, icon.image(size: 64), on: app, defaults: defaults) }
        var got = [save(usual), save(dark), save(dark), save(glass), save(glass)]
        // An update replaces the app, and the icon is gone with the old one.
        try fm.removeItem(at: app.appendingPathComponent("Icon\r"))
        got += [save(glass), save(glass), save(usual), save(usual)]
        Unit.check("AS-34", got == [false, true, false, true, false, true, false, true, false], got)
    }

    static func fields(_ state: PersistedState) throws -> [String: String] {
        let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as? [String: Any] ?? [:]
        return try object.mapValues {
            String(decoding: try JSONSerialization.data(withJSONObject: $0, options: [.sortedKeys, .fragmentsAllowed]), as: UTF8.self)
        }
    }

    /// Fields that did not survive loading and saving, or that this test doesn't fill in.
    @MainActor static func persistence() throws {
        let state = fullState(), saved = try fields(state), defaults = try fields(PersistedState())
        let all = Set(Mirror(reflecting: state).children.compactMap(\.label))
        let unfilled = all.filter { saved[$0] == nil || saved[$0] == defaults[$0] }.sorted()
        Unit.check("AS-13 test covers every setting", unfilled.isEmpty, "add to fullState(): \(unfilled)")

        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Finder Plus", isDirectory: true)
        try fm.createDirectory(at: support, withIntermediateDirectories: true)
        let url = support.appendingPathComponent("store.json")
        try JSONEncoder().encode(state).write(to: url)
        AppStore().flushState()
        let kept = try fields(JSONDecoder().decode(PersistedState.self, from: Data(contentsOf: url)))
        let lost = all.filter { kept[$0] != saved[$0] }.sorted()
        Unit.check("AS-13 every setting survives a restart", lost.isEmpty, lost)

        try Data(#"{"folderBookmarks":[],"workspaces":[],"webBookmarks":[],"networkServers":[],"pinnedFolders":[],"recentPaths":[],"folderNotes":{}}"#.utf8).write(to: url)
        let old = AppStore()
        Unit.check("AS-14", old.appearance == "dark" && old.iconDensity == "medium" && old.restoreTabs && old.showItemCards && old.showFolderInfoButton && old.showFolderSizes && old.detectIPhone && !old.openShelfAtNotch && !old.finderInfoWindow && !old.finderAirDrop
            && old.showSidebarShelf && old.showWorkspaces && old.showCollections && old.showFavorites && old.showNetwork && old.showAirDrop
            && old.tabBarPosition == "top" && old.language == "system" && old.themeAccent == Theme.defaultAccent
            && old.enabledWidgets == HomeWidgets.defaults && old.collections.isEmpty
            && !fm.enumeratorNames(support).contains { $0.hasPrefix("store.corrupt-") })

        Unit.check("AS-14 the accent color follows macOS", old.systemAccent && AccentPalette.shared.hex == Theme.systemAccent)
        var colored = PersistedState()
        colored.themeAccent = 0x123456
        try JSONEncoder().encode(colored).write(to: url)
        let chosen = AppStore()
        Unit.check("AS-14 a color chosen earlier stays", !chosen.systemAccent && AccentPalette.shared.hex == 0x123456)
        chosen.systemAccent = true
        Unit.check("AS-14 back to the system color", AccentPalette.shared.hex == Theme.systemAccent && chosen.themeAccent == 0x123456)

        try appIcon()

        var before = PersistedState()
        before.customLocationPaths = ["/custom"]
        try JSONEncoder().encode(before).write(to: url)
        let split = AppStore()
        let rows = split.locationRows(phoneConnected: true).filter { $0 != "icloud" }.map { ($0 as NSString).lastPathComponent }
        Unit.check("AS-17", rows == [AppStore.airDropRow, "applications", "Downloads", "Desktop", "Pictures", "Music", "Documents", "iphone", "trash", "custom"]
            && !split.locationRows(phoneConnected: false).contains("iphone"), rows)
        // Hidden and shown again, the AirDrop row keeps its place among the others.
        split.sidebarGroupOrders["locations"] = ["applications", AppStore.airDropRow, "trash"]
        split.showAirDrop = false
        let without = split.sidebarOrder("locations", ids: split.locationRows(phoneConnected: false))
        split.showAirDrop = true
        let with = split.sidebarOrder("locations", ids: split.locationRows(phoneConnected: false))
        Unit.check("AS-37", !without.contains(AppStore.airDropRow) && Array(with.prefix(2)) == ["applications", AppStore.airDropRow], [without, with])

        // A row let go past its group goes to the nearer end of it.
        typealias Order = SidebarOrdering
        let below = Order.nearestEnd(of: "locations", order: ["a", "b", "c"], over: "drives")
        let above = Order.nearestEnd(of: "tags", order: ["a", "b", "c"], over: "locations")
        Unit.check("AS-20", below == SidebarInsertion(row: "c", edge: .after) && above == SidebarInsertion(row: "a", edge: .before)
            && Order.nearestEnd(of: "tags", order: ["a"], over: "tags") == nil && Order.nearestEnd(of: "tags", order: [], over: "tools") == nil,
            [below, above] as [Any?])
        // An ejected drive and an unplugged iPhone come back where they were.
        split.sidebarGroupOrders["drives"] = ["x", "a", "y", "b"]
        split.reorderSidebar("drives", ids: ["a", "b", "c"], source: "c", target: SidebarInsertion(row: "a", edge: .before))
        Unit.check("AS-21", split.sidebarGroupOrders["drives"] == ["x", "c", "a", "y", "b"], split.sidebarGroupOrders["drives"] as Any)

        // AirDrop left Locations for the File menu; nothing of its row stays behind.
        var airdrop = PersistedState()
        airdrop.sidebarGroupOrders = ["locations": ["trash", "airdrop", "applications"]]
        airdrop.hiddenSidebarItems = ["locations/airdrop", "locations/trash"]
        airdrop.sidebarLabels = ["locations/airdrop": "Send"]
        airdrop.iconSpacing = 99
        try JSONEncoder().encode(airdrop).write(to: url)
        let moved = AppStore()
        Unit.check("AS-23", moved.sidebarGroupOrders["locations"] == ["trash", "applications"] && moved.hiddenSidebarItems == ["locations/trash"]
            && moved.sidebarLabels.isEmpty, moved.sidebarGroupOrders)
        // Seven steps, the middle one as before; a value out of range is taken back into it.
        Unit.check("AS-24", AppStore.iconSpacings.count == 7 && AppStore.iconSpacings == AppStore.iconSpacings.sorted()
            && AppStore.iconSpacings[AppStore.defaultIconSpacing] == 14 && moved.iconSpacing == 6 && moved.iconGridSpacing == 44, moved.iconSpacing)

        // Memories keep their months; a file moves only within its own.
        func memory(_ name: String, _ day: Double) -> MemoryItem {
            MemoryItem(url: URL(fileURLWithPath: "/m/\(name)"), date: Date(timeIntervalSince1970: 1_700_000_000 + day * 86400), kind: .photo, source: "/m")
        }
        let memories = [memory("d", 60), memory("c", 2), memory("b", 1), memory("a", 0)]
        let order = MemoryItem.moving("/m/a", to: SidebarInsertion(row: "/m/c", edge: .before), in: memories, order: [])
        let names = MemoryItem.arrange(memories, by: order ?? []).map(\.url.lastPathComponent)
        Unit.check("AS-25", names == ["d", "a", "c", "b"] && MemoryItem.arrange(memories, by: []) == memories
            && MemoryItem.moving("/m/a", to: SidebarInsertion(row: "/m/d", edge: .before), in: memories, order: []) == nil
            && MemoryItem.arrange(memories + [memory("new", -1)], by: order ?? []).last?.url.lastPathComponent == "new", names)

        // Resetting keeps only what the user made or collected, on screen and on disk.
        try JSONEncoder().encode(state).write(to: url)
        AppStore().resetToDefaults()
        let reset = try fields(JSONDecoder().decode(PersistedState.self, from: Data(contentsOf: url)))
        try fm.removeItem(at: url)
        AppStore().flushState()
        let first = try fields(JSONDecoder().decode(PersistedState.self, from: Data(contentsOf: url)))
        let keep: Set = ["folderBookmarks", "tagSeedPaths", "tagColors", "deletedTags", "createdTags", "networkServers", "workspaces", "collections",
                         "homeNote", "syncAutomations", "phoneShares", "phoneCopies",
                         "fullDiskAccessDeclined", "persistedTabs", "activeTabIndex"]
        let wrong = all.filter { reset[$0] != (keep.contains($0) ? saved[$0] : first[$0]) }.sorted()
        Unit.check("AS-15", wrong.isEmpty, wrong)
        try fm.removeItem(at: url)
    }

    @MainActor static func settings(_ store: AppStore, in root: URL) async throws {
        let old = root.path + "/old", new = root.path + "/new"
        store.pinnedFolders = [old + "/in"]
        store.recentPaths = [old]
        store.workspaces = [Workspace(name: "W", paths: [old + "/in"])]
        store.folderBookmarks = [FolderBookmark(name: "old", path: old), FolderBookmark(name: "Mine", path: old + "/in")]
        store.moveNote(from: old, to: new)
        Unit.check("AS-02", store.pinnedFolders == [new + "/in"] && store.recentPaths == [new] && store.workspaces[0].paths == [new + "/in"])
        Unit.check("AS-03", store.folderBookmarks.map(\.name) == ["new", "Mine"] && store.folderBookmarks.map(\.path) == [new, new + "/in"], store.folderBookmarks)

        // Everything else that is kept by path.
        store.syncAutomations = [SyncAutomation(name: "S", source: old + "/in", target: "/elsewhere")]
        store.savedLayouts = [SavedLayout(name: "L", layoutMode: "dualHorizontal", paths: [old, "/elsewhere"])]
        store.collections = [FileCollection(id: UUID(), name: "M", encrypted: false, kind: "memories", paths: [old + "/a.jpg"], coverPath: old + "/a.jpg", itemOrder: [old + "/a.jpg"])]
        store.downloadsFolder = old; store.photoFrameFolder = old + "/in"
        store.sidebarGroupOrders["drives"] = ["computer", "drive:" + old, "drive:/x"]
        store.hideSidebarItem("drives", "drive:" + old); store.setSidebarLabel("drives", "drive:" + old, "Mine")
        store.setSidebarIcon("drives", "drive:" + old, "camera"); store.setSidebarIcon("locations", "custom:" + old + "/in", "leaf")
        store.driveMoved(from: URL(fileURLWithPath: old), to: URL(fileURLWithPath: new))
        let album = store.collections[0], row = "drive:" + new
        let everywhere = [store.syncAutomations[0].source == new + "/in" && store.syncAutomations[0].target == "/elsewhere",
                        store.savedLayouts[0].paths == [new, "/elsewhere"],
                        album.paths == [new + "/a.jpg"] && album.coverPath == new + "/a.jpg" && album.itemOrder == [new + "/a.jpg"],
                        store.downloadsFolder == new && store.photoFrameFolder == new + "/in",
                        store.sidebarGroupOrders["drives"] == ["computer", row, "drive:/x"] && store.isSidebarHidden("drives", row)
                            && !store.isSidebarHidden("drives", "drive:" + old) && store.sidebarLabel("drives", row, default: "") == "Mine",
                        store.sidebarIcons == ["drives/" + row: "camera", "locations/custom:" + new + "/in": "leaf"]]
        Unit.check("AS-27", everywhere.allSatisfy { $0 }, everywhere)
        store.showSidebarItem("drives", row); store.setSidebarLabel("drives", row, "")
        store.syncAutomations = []; store.savedLayouts = []; store.collections = []; store.downloadsFolder = nil; store.photoFrameFolder = nil
        store.sidebarGroupOrders["drives"] = nil; store.sidebarIcons = [:]

        // The row of an added location stays as it was. Its new path may have been listed before.
        let place = "custom:" + old, renamed = "custom:" + new
        store.customLocationPaths = [old, "/x"]
        store.sidebarGroupOrders["locations"] = [renamed, place, "trash", "custom:/x"]
        store.setSidebarLabel("locations", place, "Mine"); store.setSidebarIcon("locations", place, "leaf")
        store.moveNote(from: old, to: new)
        Unit.check("AS-32", store.customLocationPaths == [new, "/x"] && store.sidebarGroupOrders["locations"] == [renamed, "trash", "custom:/x"]
            && store.sidebarLabels == ["locations/" + renamed: "Mine"] && store.sidebarIcons == ["locations/" + renamed: "leaf"],
            [store.sidebarGroupOrders["locations"] as Any, store.sidebarLabels, store.sidebarIcons])
        store.customLocationPaths = []; store.sidebarGroupOrders["locations"] = nil; store.sidebarLabels = [:]; store.sidebarIcons = [:]

        // A listing names the items of /tmp and /var with /private in front.
        let short = root.standardizedFileURL.path, listed = "/private" + short
        store.pinnedFolders = [short + "/before"]
        store.moveNote(from: listed + "/before", to: listed + "/after")
        Unit.check("AS-22", !short.hasPrefix("/private") && store.pinnedFolders == [short + "/after"], store.pinnedFolders)

        let id = store.workspaces[0].id, page = URL(string: "https://example.com/x")!
        let added = [store.addWorkspaceURL(page, to: id), store.addWorkspaceURL(page, to: id),
                     store.addWorkspaceURL(URL(string: "ftp://example.com")!, to: id), store.addWorkspaceURL(root, to: UUID())]
        Unit.check("AS-05", added == [true, false, false, false], added)

        store.recentPaths = []
        for index in 0..<60 { store.addRecent(root.appendingPathComponent("f\(index)")) }
        store.addRecent(root.appendingPathComponent("f50"))
        Unit.check("AS-06", store.recentPaths.count == 40 && Set(store.recentPaths).count == 40
            && store.recentPaths.prefix(2) == [root.path + "/f50", root.path + "/f59"], store.recentPaths.prefix(3))

        store.setSidebarLabel("tools", "clean", "  Tidy ")
        let label = store.sidebarLabel("tools", "clean", default: "d")
        store.setSidebarLabel("tools", "clean", " ")
        Unit.check("AS-07", label == "Tidy" && store.sidebarLabel("tools", "clean", default: "d") == "d", label)

        // Every icon exists and is listed once; one that isn't offered is not shown.
        let symbols = SidebarIcons.categories.flatMap(\.symbols)
        let missing = symbols.filter { NSImage(systemSymbolName: $0, accessibilityDescription: nil) == nil }
        Unit.check("AS-28", symbols.count > 200 && missing.isEmpty && Set(symbols).count == symbols.count, missing)
        store.setSidebarIcon("locations", "trash", "leaf")
        let icon = store.sidebarIcon("locations", "trash")
        store.setSidebarIcon("locations", "trash", "no.such.icon")
        let unknown = store.sidebarIcon("locations", "trash")
        store.setSidebarIcon("locations", "trash", nil)
        Unit.check("AS-29", icon == "leaf" && unknown == nil && store.sidebarIcons.isEmpty, [icon, unknown])

        store.hideSidebarItem("tools", "clean"); store.hideSidebarItem("tools", "clean"); store.hideSidebarItem("tags", "x")
        let hidden = store.hiddenSidebarCount("tools")
        store.restoreHiddenSidebarItems("tools")
        Unit.check("AS-08", hidden == 1 && store.hiddenSidebarItems == ["tags/x"], store.hiddenSidebarItems)
        let schemes = ["light", "system", "??"].map { value in store.appearance = value; return store.nsAppearance?.name }
        Unit.check("AS-09", schemes == [.aqua, nil, .darkAqua], schemes)

        let nativeBefore = store.nativeQuickPreview
        store.nativeQuickPreview = true
        let previews = WindowState(initialDirectory: root, autoLoad: false), first = root.appendingPathComponent("p.txt"), second = root.appendingPathComponent("q.txt")
        previews.attach(store: store)
        let shown = [first, first, first, second, second].map { url -> URL? in
            previews.quickPreview(url: url, in: previews.focusedBrowser)
            return previews.quickLookURL
        }
        Unit.check("AS-18 Space opens and closes Quick Look every time", shown == [first, nil, first, second, nil], shown)

        // The selection goes with the preview, but several selected items stay selected.
        let followed = try folder("follow", in: root)
        for name in ["f1", "f2", "f3"] { try file(name, in: followed) }
        let follow = WindowState(initialDirectory: followed, autoLoad: false), pane = follow.focusedBrowser
        follow.attach(store: store)
        follow.selection = .folder(followed.path)
        pane.viewMode = .list
        await pane.reload()
        let files = pane.items.map(\.url)
        func names(_ urls: Set<URL>) -> [String] { urls.map(\.lastPathComponent).sorted() }
        pane.selection = [files[0]]
        follow.quickPreview(url: files[0], in: pane)
        var went = [names(pane.selection)]
        follow.quickLookMoved(to: files[1]); went.append(names(pane.selection))
        let scrolled = pane.reveal?.url == files[1]
        follow.quickLookMoved(to: nil); went.append(names(pane.selection))
        follow.quickLookSelection()
        follow.quickLookMoved(to: files[2]); went.append(names(pane.selection))
        follow.quickLookURL = nil
        Unit.check("AS-26 Quick Look", went == [["f1"], ["f2"], ["f2"], ["f3"]] && scrolled && follow.quickLookURL == nil, went)
        store.nativeQuickPreview = false
        follow.quickPreview(url: files[2], in: pane)
        went = [-1, -1, -1, 1].map { follow.stepPeek($0); return names(pane.selection) }
        Unit.check("AS-26 Peek", went == [["f2"], ["f1"], ["f1"], ["f2"]] && follow.peekState?.index == 1, went)
        went = [KeyMove.up, .up, .down, .down, .down].map { follow.stepPeek($0); return names(pane.selection) }
        Unit.check("AS-35 Peek", went == [["f1"], ["f1"], ["f2"], ["f3"], ["f3"]] && follow.peekState?.index == 2, went)
        follow.peekState = nil
        // Among the icons they move by a row: here of two.
        pane.viewMode = .icons
        pane.gridWidth = store.iconGridMin * 2 + store.iconGridSpacing
        follow.quickLook(files[0], in: pane)
        went = [KeyMove.down, .down, .up].map { follow.stepQuickLook($0); return names(pane.selection) }
        Unit.check("AS-35 Quick Look", went == [["f3"], ["f3"], ["f1"]] && follow.quickLookURL == files[0], went)
        // The open panel shows what is selected in the window; several items leave it as it is.
        pane.selection = [files[1]]
        let followsSelection = await Unit.settle { follow.quickLookURL == files[1] }
        pane.selection = [files[0], files[2]]
        try await Task.sleep(nanoseconds: 100_000_000)
        let staysPut = follow.quickLookURL == files[1]
        follow.quickLookURL = nil
        pane.selection = [files[2]]
        try await Task.sleep(nanoseconds: 100_000_000)
        Unit.check("AS-36", followsSelection && staysPut && follow.quickLookURL == nil, [followsSelection, staysPut])
        pane.viewMode = .list
        pane.selection = [files[0], files[1]]
        follow.quickLook(files[0], in: pane)
        follow.quickLookMoved(to: files[2])
        Unit.check("AS-26 several selected", names(pane.selection) == ["f1", "f2"], names(pane.selection))
        follow.quickLookURL = nil
        store.nativeQuickPreview = nativeBefore

        store.homeNote = "persist"
        store.flushState()
        store.runScriptsOnOpen = false
        let editing = !ScriptRunner.runsOnOpen
        store.runScriptsOnOpen = true
        Unit.check("SR-04", editing && ScriptRunner.runsOnOpen)
        Unit.check("AS-10", AppStore().homeNote == "persist")
        let url = store.supportDir.appendingPathComponent("store.json"), good = try Data(contentsOf: url)
        try Data("{broken".utf8).write(to: url)
        let fresh = AppStore(), kept = fm.enumeratorNames(store.supportDir).filter { $0.hasPrefix("store.corrupt-") }
        Unit.check("AS-11", fresh.homeNote == "" && kept.count == 1
            && text(store.supportDir.appendingPathComponent(kept.first ?? "")) == "{broken", kept)
        try good.write(to: url)

        let memories = UUID(), a = root.appendingPathComponent("a"), b = root.appendingPathComponent("b")
        store.collections.append(FileCollection(id: memories, name: "M", encrypted: false, kind: "memories", paths: []))
        let counts = [store.addToCollection([a, a, b], id: memories), store.addToCollection([a], id: memories)]
        Unit.check("AS-12", counts == [2, 0], counts)
    }

    // MARK: Window

    @MainActor static func window(_ store: AppStore, _ folder: URL) -> WindowState {
        let window = WindowState(initialDirectory: folder, autoLoad: false)
        window.attach(store: store)
        window.openFolder(folder)
        return window
    }

    @MainActor static func transfers(_ store: AppStore, in root: URL) async throws {
        let from = try folder("from", in: root), to = try folder("to", in: root)
        // The replaced file visits the real Trash until Undo, hence its name.
        let new = try file("qa-unit.txt", in: from, "new"), old = try file("qa-unit.txt", in: to, "old")
        let w = window(store, from)
        w.transfer([new], to: to, copy: false)
        let asked = await Unit.settle { w.pendingConflict != nil }
        Unit.check("WS-01", asked && text(new) == "new" && text(old) == "old" && !w.canUndo)
        w.pendingConflict = nil
        w.transfer([new], to: to, copy: false, resolution: .replace)
        let moved = await Unit.settle { w.statusMessage?.hasPrefix("Moved 1 item to") == true && w.canUndo }
        Unit.check("WS-02", moved && text(old) == "new" && !fm.fileExists(atPath: new.path), w.statusMessage as Any)
        w.undoLast()
        let undone = await Unit.settle { w.statusMessage?.hasPrefix("Undid last action") == true }
        Unit.check("WS-03", undone && w.statusMessage == "Undid last action (1 item)" && text(old) == "old" && text(new) == "new"
            && w.canRedo && !w.canUndo, w.statusMessage as Any)

        let noted = try folder("noted", in: from)
        store.pinnedFolders = [noted.path]
        w.transfer([noted], to: to, copy: false, resolution: .keepBoth)
        _ = await Unit.settle { w.canUndo }
        let followed = store.pinnedFolders == [to.appendingPathComponent("noted").path]
        w.undoLast()
        _ = await Unit.settle { w.canRedo }
        Unit.check("WS-08", followed && store.pinnedFolders == [noted.path], store.pinnedFolders)

        let one = try file("1", in: from), two = try file("2", in: from), again = window(store, from)
        again.transfer([one], to: to, copy: false, resolution: .keepBoth)
        _ = await Unit.settle { again.undoSteps.count == 1 }
        again.transfer([two], to: to, copy: false, resolution: .keepBoth)
        _ = await Unit.settle { again.undoSteps.count == 2 }
        again.undoLast(); again.undoLast()
        _ = await Unit.settle { again.canRedo }
        // Time for a second Undo to do harm, if it had not been ignored.
        try await Task.sleep(nanoseconds: 300_000_000)
        Unit.check("WS-14", again.undoSteps.count == 1 && again.redoSteps.count == 1
            && fm.fileExists(atPath: two.path) && !fm.fileExists(atPath: one.path), again.undoSteps.count)
        let afterUndo = again.replays
        again.redoLast()
        _ = await Unit.settle { again.replays == 2 }
        Unit.check("WS-16", afterUndo == 1 && again.replays == 2 && again.undoSteps.count == 2 && !again.canRedo, [afterUndo, again.replays])

        try await steps(store, in: folder("steps", in: root))
    }

    /// The History page: several steps at once, in order, and what each step says.
    @MainActor static func steps(_ store: AppStore, in root: URL) async throws {
        let fm = FileManager.default
        let from = try folder("from", in: root), to = try folder("to", in: root)
        let files = try ["a", "b", "c"].map { try file($0, in: from) }
        func there(_ folder: URL) -> String { ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []).sorted().joined() }
        let w = window(store, from)
        for (index, url) in files.enumerated() {
            w.transfer([url], to: to, copy: false, resolution: .keepBoth)
            _ = await Unit.settle { w.doneSteps.count == index + 1 }
        }
        let titles = w.doneSteps.map(\.title), ids = w.doneSteps.map(\.id)
        w.undo(steps: 2)
        _ = await Unit.settle { w.undoneSteps.count == 2 && w.replayingStep == nil && w.statusMessage == "Undid 2 actions" }
        Unit.check("WS-19", there(from) == "bc" && there(to) == "a" && w.doneSteps.count == 1 && w.replays == 1
            && w.undoneSteps.map { $0.changes[0].from.lastPathComponent } == ["c", "b"] && w.undoneSteps.allSatisfy(\.isUndone)
            && w.undoneSteps.map(\.title) == [titles[2], titles[1]], [there(from), there(to), w.statusMessage as Any])
        w.redo(steps: 9)
        _ = await Unit.settle { w.doneSteps.count == 3 && w.replayingStep == nil && w.statusMessage == "Redid 2 actions" }
        Unit.check("WS-20", there(from) == "" && there(to) == "abc" && !w.canRedo && w.doneSteps.map(\.title) == titles && w.doneSteps.map(\.id) == ids
            && titles.allSatisfy { $0 == "Moved 1 item to to" }, titles)

        // Something new took the place of b: c comes back, b stops, and a is not tried.
        try "new".write(to: files[1], atomically: true, encoding: .utf8)
        w.undo(steps: 3)
        _ = await Unit.settle { w.errorMessage != nil && w.replayingStep == nil }
        Unit.check("WS-21", w.errorMessage != nil && there(from) == "bc" && there(to) == "ab" && w.doneSteps.count == 2 && w.undoneSteps.count == 1
            && (try? String(contentsOf: files[1], encoding: .utf8)) == "new", [there(from), there(to), w.errorMessage as Any])
        try fm.removeItem(at: files[1])
        w.undo(steps: 2)
        _ = await Unit.settle { w.undoneSteps.count == 3 && w.replayingStep == nil }
        Unit.check("WS-22", there(from) == "abc" && there(to) == "" && !w.canUndo, [there(from), there(to)])
        w.undo(steps: 1); w.redo(steps: 0)
        Unit.check("WS-23", w.replayingStep == nil && w.undoneSteps.count == 3)

        // What a step says without a status message, and where its items are.
        func url(_ path: String) -> URL { URL(fileURLWithPath: path) }
        func step(_ journal: [FileJournalEntry]) -> HistoryStep { HistoryStep(date: .now, journal: journal) }
        let swap = step([FileJournalEntry(from: url("/d/x"), to: url("/d/.aside"), kind: .staged),
                         FileJournalEntry(from: url("/d/y"), to: url("/d/x")), FileJournalEntry(from: url("/d/.aside"), to: url("/d/y"))])
        Unit.check("WS-24", swap.changes.map { [$0.from.path, $0.to.path] } == [["/d/y", "/d/x"], ["/d/x", "/d/y"]] && swap.changes.allSatisfy(\.isRename),
                   swap.changes)
        let replaced = step([FileJournalEntry(from: url("/e/x"), to: url("/T/x"), kind: .trashed), FileJournalEntry(from: url("/d/x"), to: url("/e/x"), kind: .copied)])
        let said = [replaced.title, step([FileJournalEntry(from: url("/d/x"), to: url("/T/x"), kind: .trashed)]).title,
                    step([FileJournalEntry(from: url("/d/x"), to: url("/d/z"))]).title, step([FileJournalEntry(from: url("/d/n"), to: url("/d/n"), kind: .created)]).title]
        Unit.check("WS-25", said == ["Copied 1 item", "Moved 1 item to Trash", "Renamed to “z”", "Created “n”"] && replaced.symbol == "doc.on.doc", said)
        let undone = HistoryStep(date: .now, redo: [RedoEntry(entry: FileJournalEntry(from: url("/d/x"), to: url("/e/x"), kind: .copied), trashedAt: url("/T/x")),
                                                    RedoEntry(entry: FileJournalEntry(from: url("/d/m"), to: url("/e/m")))])
        Unit.check("WS-26", undone.changes.map { $0.place?.path } == ["/T/x", "/d/m"], undone.changes)
    }

    @MainActor static func panes(_ store: AppStore, in root: URL) async throws {
        let left = try folder("left", in: root), right = try folder("right", in: root), gone = try folder("gone", in: root)
        let w = window(store, left)
        w.setPaneLayout(.dualHorizontal)
        w.browser(at: 1).navigate(to: right)
        w.swapPanes()
        Unit.check("WS-04", path(w.browser(at: 0).directory) == path(right) && path(w.browser(at: 1).directory) == path(left))
        w.saveCurrentLayout(named: "  ")
        let blank = store.savedLayouts.count
        w.saveCurrentLayout(named: " L ")
        Unit.check("WS-05", blank == 0 && store.savedLayouts.map(\.name) == ["L"] && store.savedLayouts.first?.paths.count == 2, store.savedLayouts)
        w.setPaneLayout(.single)
        if let layout = store.savedLayouts.first { w.applySavedLayout(layout) }
        Unit.check("WS-06", w.paneLayout == .dualHorizontal, w.paneLayout)

        try fm.removeItem(at: gone)
        w.applySavedLayout(SavedLayout(name: "G", layoutMode: PaneLayout.dualHorizontal.rawValue, paths: [left.path, gone.path]))
        let first = await Unit.settle { path(w.browser(at: 0).directory) == path(left) }
        try await Task.sleep(nanoseconds: 300_000_000)
        Unit.check("WS-09", first && path(w.browser(at: 1).directory) == path(left), [w.browser(at: 0).directory, w.browser(at: 1).directory])

        // The folders of a layout are looked for in the background, in any order.
        func layout(_ first: URL, _ second: URL) -> SavedLayout {
            SavedLayout(name: "O", layoutMode: PaneLayout.dualHorizontal.rawValue, paths: [first.path, second.path])
        }
        var overtaken = 0
        for _ in 0..<20 {
            for _ in 0..<5 { w.applySavedLayout(layout(right, left)) }
            w.applySavedLayout(layout(left, right))
            _ = await Unit.settle { path(w.browser(at: 0).directory) == path(left) && path(w.browser(at: 1).directory) == path(right) }
            try await Task.sleep(nanoseconds: 20_000_000)
            if path(w.browser(at: 0).directory) != path(left) || path(w.browser(at: 1).directory) != path(right) { overtaken += 1 }
        }
        let other = try folder("other", in: root)
        w.applySavedLayout(layout(right, left))
        w.browser(at: 0).navigate(to: other)
        _ = await Unit.settle { path(w.browser(at: 1).directory) == path(left) }
        try await Task.sleep(nanoseconds: 100_000_000)
        Unit.check("WS-18", overtaken == 0 && path(w.browser(at: 0).directory) == path(other), [overtaken, w.browser(at: 0).directory])
        w.tidyFolder(left)
        Unit.check("WS-07", w.selection == .smartDownloads && w.tidyTargetURL.map(path) == path(left), w.tidyTargetURL as Any)
    }

    @MainActor static func history(_ store: AppStore, in root: URL) async throws {
        func entry(_ to: URL, _ kind: FileJournalEntry.Kind = .moved) -> FileJournalEntry {
            FileJournalEntry(from: URL(fileURLWithPath: "/x"), to: to, kind: kind)
        }
        let w = window(store, root)
        w.recordUndo([])
        Unit.check("WS-11", !w.canUndo)
        for index in 0..<55 { w.recordUndo([entry(URL(fileURLWithPath: "/n\(index)"))]) }
        Unit.check("WS-10", w.undoSteps.count == 50 && w.undoSteps.first?.first?.to.path == "/n5"
            && w.undoSteps.last?.first?.to.path == "/n54", w.undoSteps.count)
        // At the limit the number of steps stays the same, so a new one must show in `recordings`,
        // and must survive a clean-up that started before it.
        let before = w.recordings
        w.recordUndo([entry(root.appendingPathComponent("missing"), .trashed)])
        let cleanup = Task { await w.forgetMissingUndoSteps() }
        await Task.yield()
        w.recordUndo([entry(URL(fileURLWithPath: "/new"))])
        await cleanup.value
        Unit.check("WS-17", before == 55 && w.recordings == 57 && w.undoSteps.count == 50 && w.undoSteps.last?.first?.to.path == "/new",
                   [before, w.recordings, w.undoSteps.count])

        let here = try file("here", in: root), gone = root.appendingPathComponent("gone"), other = window(store, root)
        other.recordUndo([entry(gone, .trashed)])
        other.recordUndo([entry(here, .trashed), entry(gone, .trashed)])
        other.recordUndo([entry(gone, .moved)])
        await other.forgetMissingUndoSteps()
        Unit.check("WS-12", other.undoSteps.map { $0.map(\.to) } == [[here], [gone]], other.undoSteps)

        let trash = [store.trashURL, root, URL(fileURLWithPath: "/Volumes/X/.Trashes/\(getuid())"), URL(fileURLWithPath: "/Volumes/X/.Trashes/1")]
        Unit.check("WS-13", trash.map(w.isTrash) == [true, false, true, false], trash.map(w.isTrash))
        let names = FolderSetMenuItems.names([try folder("q1/S", in: root), try folder("q2/S", in: root)])
        Unit.check("WS-15", names == ["q1/S", "q2/S"], names)
    }

    // MARK: Navigation

    @MainActor static func navigation(in root: URL) async throws {
        let a = try folder("a", in: root), b = try folder("b", in: root), c = try folder("c", in: root)
        for index in 0..<500 { try file("a\(index)", in: a) }
        try file("only-b", in: b); try file("only-c", in: c)
        let browser = BrowserModel(directory: root, autoLoad: false)
        browser.navigate(to: a); browser.navigate(to: b); browser.navigate(to: c)
        _ = await Unit.settle { !browser.items.isEmpty }
        try await Task.sleep(nanoseconds: 300_000_000)
        Unit.check("BM-03", browser.items.map(\.name) == ["only-c"], browser.items.map(\.name).prefix(3))

        var seen: [String] = []
        browser.goBack(); seen.append(path(browser.directory))
        browser.goForward(); seen.append(path(browser.directory))
        browser.goBack()
        browser.navigate(to: root); browser.goForward(); seen.append(path(browser.directory))
        Unit.check("BM-01", seen == [path(b), path(c), path(root)] && !browser.canGoForward, seen)
        browser.navigate(to: a); browser.goUp()
        let parent = path(browser.directory), top = BrowserModel(directory: URL(fileURLWithPath: "/"), autoLoad: false)
        top.goUp()
        Unit.check("BM-02", parent == path(root) && top.directory.path == "/" && !top.canGoBack, parent)
    }

    /// Large folders are read and sorted another way than small ones, to the same result.
    static func largeFolders(in root: URL) throws {
        let words = ["Csaba", "cukor", "Cézár", "czech", "Gyula", "gömb", "Árvíz", "alma", "Zsófi", "zebra", "_x", "-x", "(x)", "x y", "x_y", "x-y", "日本", "Ωmega", "🎉", "résumé", "RESUME", "nj", "ß"]
        let names = (0..<1_500).map { index in
            let word = words[index % words.count]
            return [word + " \(index * 7 % 1_000)", "\(index % 120) " + word, word + "00\(index % 30)-\(index)", word + ".\(index)"][index % 4]
        }
        let tags = [["Red"], [], ["Blue", "Red"]]
        func item(_ name: String, _ index: Int) -> FileItem {
            FileItem(url: root.appendingPathComponent("\(index % 3)/" + name), name: name, isDirectory: index % 9 == 0, isPackage: false, isHidden: false,
                     size: Int64(index % 50), modified: index % 11 == 0 ? nil : Date(timeIntervalSince1970: Double(index % 40)), created: nil,
                     kind: ["Dokument", "Ábra", "app"][index % 3], tags: tags[index % 3], comments: index % 5 == 0 ? "c\(index % 20)" : nil)
        }
        let items = names.enumerated().map { item($1, $0) }
        /// The slow way: each item put behind the last one that doesn't come after it, by lists too short for the other way.
        func merged(_ items: [FileItem], _ sort: ([FileItem]) -> [FileItem]) -> [FileItem] {
            guard items.count > 50 else { return sort(items) }
            var left = merged(Array(items[..<(items.count / 2)]), sort)[...], right = merged(Array(items[(items.count / 2)...]), sort)[...]
            var result: [FileItem] = []
            while let l = left.first, let r = right.first {
                if sort([l, r])[0].url == l.url { result.append(l); left.removeFirst() } else { result.append(r); right.removeFirst() }
            }
            return result + left + right
        }
        var wrong: [String] = []
        for key in SortKey.allCases {
            for foldersFirst in [true, false] {
                let sort = { DirectoryLoader.sort($0, by: key, ascending: true, foldersFirst: foldersFirst) }
                let fast = sort(items)
                if fast.map(\.url) != merged(items, sort).map(\.url) { wrong.append(key.rawValue) }
                if DirectoryLoader.sort(items, by: key, ascending: false, foldersFirst: foldersFirst).map(\.url) != fast.map(\.url).reversed() { wrong.append("-" + key.rawValue) }
            }
        }
        Unit.check("BM-04", wrong.isEmpty, wrong)

        let many = try folder("many", in: root)
        for index in 0..<300 { try file("qa-\(index)", in: many, String(repeating: "x", count: index)) }
        try FinderTag.set(FinderTagDefinition(name: "qa-tag", colorIndex: 2), enabled: true, on: many.appendingPathComponent("qa-7"))
        let urls = try fm.contentsOfDirectory(at: many, includingPropertiesForKeys: nil)
        let gone = many.appendingPathComponent("gone"), read = DirectoryLoader.read([gone] + urls)
        let listed = DirectoryLoader.load(many, showHidden: false)
        Unit.check("BM-05", read == urls.compactMap { DirectoryLoader.item($0) } && read.count == 300
            && Set(listed.map(\.name)) == Set(urls.map(\.lastPathComponent)) && listed.filter { $0.tags == ["qa-tag"] }.map(\.name) == ["qa-7"],
            [read.count, listed.count])
    }

    /// A folder opened before shows what it held at once, and then what it holds now.
    @MainActor static func rememberedFolders(in root: URL) async throws {
        let a = try folder("a", in: root), inner = try folder("a/inner", in: root), b = try folder("b", in: root)
        let gone = try file("gone", in: a)
        try file("stays", in: a); try file("x", in: inner); try file("only-b", in: b)
        let browser = BrowserModel(directory: root, autoLoad: false)
        func names() -> [String] { browser.items.map(\.name) }
        func open(_ folder: URL, _ expected: [String]) async -> Bool {
            browser.navigate(to: folder)
            return await Unit.settle { names() == expected && !browser.isLoading }
        }
        let first = await open(a, ["gone", "inner", "stays"])
        let into = browser.arrival
        let second = await open(inner, ["x"])
        let deeper = browser.arrival
        try fm.removeItem(at: gone)
        try file("new", in: a)
        browser.goUp()
        let atOnce = names(), selected = browser.selection.map(path), way = browser.arrival
        let fresh = await Unit.settle { names() == ["inner", "new", "stays"] }
        Unit.check("BM-06", first && second && atOnce == ["gone", "inner", "stays"] && fresh, [atOnce, names()])
        Unit.check("BM-07", selected == [path(inner)] && browser.selection.map(path) == [path(inner)], selected)

        // The items come in once for each folder: a refresh doesn't move them again.
        let third = await open(b, ["only-b"])
        let aside = browser.arrival
        await browser.reload()
        Unit.check("BM-08", third && [into, deeper, way, aside].map(\.direction) == [.forward, .forward, .back, .elsewhere] && browser.arrival == aside,
                   [into, deeper, way, aside].map(\.direction))

        // A filter that was on hides nothing of the folder opened next.
        browser.filter = "nothing"
        browser.navigate(to: a)
        let unfiltered = names()
        try await Task.sleep(nanoseconds: 300_000_000)
        Unit.check("BM-09", unfiltered == ["inner", "new", "stays"] && names() == unfiltered, [unfiltered, names()])

        // Sorted another way meanwhile; then the folder is gone.
        browser.goBack()
        browser.sortAscending = false
        browser.goForward()
        let sorted = await Unit.settle { names() == ["stays", "new", "inner"] }
        _ = await open(b, ["only-b"])
        try fm.removeItem(at: a)
        browser.goBack()
        let emptied = await Unit.settle { browser.items.isEmpty && browser.obstacle == .missing }
        _ = await open(b, ["only-b"])
        browser.goBack()
        let back = names()
        _ = await open(inner.deletingLastPathComponent().deletingLastPathComponent(), ["b"])
        _ = await open(b, ["only-b"])
        browser.startFilter("nothing")
        let hidden = await Unit.settle { names().isEmpty && browser.filterCount?.total == 1 }
        browser.goBack()
        let restored = names()
        browser.goForward()
        Unit.check("BM-13", hidden && restored == ["b"] && names() == ["only-b"] && !browser.isFiltering && browser.filterCount == nil, [restored, names()])
        Unit.check("BM-10", sorted && emptied && back.isEmpty, back)
    }

    @MainActor static func tabDirections(_ store: AppStore, in root: URL) {
        let w = window(store, root)
        w.newTab(directory: root); w.newTab(directory: root)
        let tabs = w.orderedTabs.map(\.id)
        let seen = [tabs[0], tabs[2], tabs[1], tabs[1]].map { id -> Arrival.Direction in w.activateTab(id); return w.tabDirection }
        Unit.check("BM-11", Array(seen.prefix(3)) == [.back, .forward, .back], seen)
        // A page or a search in the same tab comes from no side, and going to another tab does.
        w.selection = .smartClean
        let page = w.tabDirection
        w.activateTab(tabs[2])
        let other = w.tabDirection
        w.focusSearch()
        let search = w.tabDirection
        w.activateTab(tabs[1])
        Unit.check("BM-14", [page, other, search, w.tabDirection] == [.elsewhere, .forward, .elsewhere, .back] && w.selection == .smartClean, [page, other, search, w.tabDirection])
        Unit.check("BM-12", WindowChrome.isTranslucent(reduceTransparency: false, increasedContrast: false)
            && !WindowChrome.isTranslucent(reduceTransparency: true, increasedContrast: false)
            && !WindowChrome.isTranslucent(reduceTransparency: false, increasedContrast: true))
    }

    // MARK: Vault and shelf

    @MainActor static func vault() async throws {
        let plain = VaultSession(collection: FileCollection(id: UUID(), name: "P", encrypted: false))
        plain.unlock("")
        let opened = await Unit.settle { plain.unlocked }
        plain.checkIdle(0)
        Unit.check("VS-01", opened && plain.unlocked)

        // Made up, and kept in the test's own home folder.
        let password = "qa-Unit-1234"
        try ProtectionKeyStore.standard.create(password: password)
        let vault = VaultSession(collection: FileCollection(id: UUID(), name: "E", encrypted: true))
        vault.unlock("wrong-" + password)
        _ = await Unit.settle(20) { !vault.busy }
        Unit.check("VS-02 wrong password", !vault.unlocked && vault.error != nil && vault.entries.isEmpty)
        vault.unlock(password)
        let unlocked = await Unit.settle(20) { vault.unlocked }
        if unlocked { try await vault.commit([VaultEntry(kind: .note, title: "T")]) }
        Unit.check("VS-02 right password", unlocked && vault.entries.map(\.title) == ["T"], vault.error as Any)
        vault.checkIdle(1)
        let stayed = vault.unlocked
        vault.checkIdle(0)
        Unit.check("VS-02 idle", stayed && !vault.unlocked && vault.entries.isEmpty)
    }

    @MainActor static func shelf(in root: URL) throws {
        let shelf = ShelfController.shared, a = try file("a", in: root), b = try file("b", in: root)
        shelf.holding = []
        shelf.hold([a]); shelf.hold([a])
        Unit.check("SH-01", shelf.holding == [a], shelf.holding)
        shelf.hold([b, b])
        Unit.check("SH-02", shelf.holding == [a, b])
        shelf.holding = []
        shelf.hold([URL(string: "https://example.com")!])
        Unit.check("SH-03", shelf.holding.isEmpty, shelf.holding)
        let screen = NSRect(x: 0, y: 0, width: 1512, height: 982)
        let left = NSRect(x: 0, y: 950, width: 663.5, height: 32), right = NSRect(x: 848.5, y: 950, width: 663.5, height: 32)
        let notch = ShelfController.notchSize(screen: screen, top: 32, left: left, right: right)
        Unit.check("SH-04", notch == CGSize(width: 185, height: 32)
                   && ShelfController.notchSize(screen: screen, top: 0, left: nil, right: nil) == nil, notch as Any)
        let drawer = ShelfController.drawerFrame(on: NSRect(x: 1512, y: 100, width: 1920, height: 1080), height: 200)
        Unit.check("SH-05", drawer == NSRect(x: 2202, y: 980, width: 540, height: 200), drawer)
    }
}

private extension FileManager {
    func enumeratorNames(_ dir: URL) -> [String] { (try? contentsOfDirectory(atPath: dir.path)) ?? [] }
}
