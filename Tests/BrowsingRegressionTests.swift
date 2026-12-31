import Foundation
import AppKit
import SwiftUI

/// Everyday browsing: sorting, file kinds, folder listings, folder sizes,
/// names, icon sizes, Markdown blocks and the translation files.
@main
struct FinderPlusBrowsingRegressions {
    static func item(_ name: String, folder: Bool = false, package: Bool = false, size: Int64 = 0,
                     modified: Date? = nil, kind: String = "") -> FileItem {
        FileItem(url: URL(fileURLWithPath: "/tmp/sample/" + name), name: name, isDirectory: folder || package,
                 isPackage: package, isHidden: name.hasPrefix("."), size: size, modified: modified,
                 created: nil, kind: kind, tags: [])
    }

    static func scratch(_ label: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("finder-plus-browsing-\(label)-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // The real path (/private/var/…), as folder walks report it.
        guard let real = realpath(dir.path, nil) else { return dir }
        defer { free(real) }
        return URL(fileURLWithPath: String(cString: real), isDirectory: true)
    }

    @MainActor static func main() async throws {
        sorting()
        kinds()
        try downloadsPlan()
        markdown()
        names()
        weather()
        try memories()
        try await listings()
        try systemApplications()
        try cloudDrive()
        sectionsAndSortKeys()
        try await tree()
        try await folderSizes()
        iconSizes()
        try await tags()
        try inspector()
        try fullDiskAccess()
        try translations()
    }

    /// Applications shows macOS's own apps with the installed ones, like Finder.
    static func systemApplications() throws {
        let fm = FileManager.default
        let root = try scratch("applications")
        defer { try? fm.removeItem(at: root) }
        let mine = root.appendingPathComponent("mine"), system = root.appendingPathComponent("system")
        for path in ["mine/Own.app", "mine/Both.app", "mine/Utilities", "system/Both.app", "system/utilities",
                     "system/Browser.app", "system/Clock.app"] {
            try fm.createDirectory(at: root.appendingPathComponent(path), withIntermediateDirectories: true)
        }
        try fm.createSymbolicLink(at: mine.appendingPathComponent("Browser.app"), withDestinationURL: system.appendingPathComponent("Browser.app"))
        func paths(_ sources: [URL]) throws -> [String] {
            try SystemApplications.contents(of: sources)
                .map { $0.pathComponents.suffix(2).joined(separator: "/") }.sorted()
        }
        // The first folder wins, but a link gives way to the app; a missing folder adds nothing.
        let merged = try paths([mine, system, root.appendingPathComponent("none")]), alone = try paths([mine])
        precondition(merged == ["mine/Both.app", "mine/Own.app", "mine/Utilities", "system/Browser.app", "system/Clock.app"])
        precondition(alone == ["mine/Both.app", "mine/Browser.app", "mine/Own.app", "mine/Utilities"])
        precondition((try? SystemApplications.contents(of: [root.appendingPathComponent("none"), system])) == nil)

        // An app made for other regions is left out, unless hidden files are shown.
        func app(_ name: String, regions: [String]) throws -> URL {
            let url = root.appendingPathComponent("regions/\(name).app")
            let macOS = url.appendingPathComponent("Contents/MacOS")
            try fm.createDirectory(at: macOS, withIntermediateDirectories: true)
            try fm.copyItem(at: URL(fileURLWithPath: "/bin/echo"), to: macOS.appendingPathComponent(name))
            var info: [String: Any] = ["CFBundleIdentifier": "test.finderplus.\(name)", "CFBundleExecutable": name, "CFBundlePackageType": "APPL"]
            if !regions.isEmpty { info["LSSupportedRegions"] = regions }
            try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
                .write(to: url.appendingPathComponent("Contents/Info.plist"))
            return url
        }
        let elsewhere = try app("Elsewhere", regions: ["ZZ"]), everywhere = try app("Everywhere", regions: [])
        precondition(UnavailableApps.contains(elsewhere, region: "HU") && !UnavailableApps.contains(elsewhere, region: "zz"))
        precondition(!UnavailableApps.contains(elsewhere, region: nil) && !UnavailableApps.contains(everywhere, region: "HU"))
        precondition(!UnavailableApps.contains(root))
        let regional = elsewhere.deletingLastPathComponent()
        let shown = DirectoryLoader.load(regional, showHidden: false).map { $0.url.lastPathComponent }
        let all = DirectoryLoader.load(regional, showHidden: true)
        precondition(shown == ["Everywhere.app"] && all.count == 2)
        precondition(all.first { $0.url.lastPathComponent == "Elsewhere.app" }?.isHidden == true)
        precondition(SearchModel.applications(matching: "where", in: [regional]).map { ($0 as NSString).lastPathComponent } == ["Everywhere.app"])
        precondition(SearchModel.scan(regional, for: "where", contents: false).compactMap { $0.url?.lastPathComponent } == ["Everywhere.app"])

        // The real folders of this Mac.
        let applications = URL(fileURLWithPath: "/Applications"), utilities = URL(fileURLWithPath: "/Applications/Utilities")
        for hidden in [false, true] {
            let items = DirectoryLoader.load(applications, showHidden: hidden)
            let names = items.map { $0.url.lastPathComponent }
            precondition(names.count == Set(names).count)
            for app in ["Calculator.app", "System Settings.app", "Safari.app"] {
                precondition(items.first { $0.url.lastPathComponent == app }?.isPackage == true, "\(app) is missing")
            }
            precondition(items.first { $0.url.lastPathComponent == "Utilities" }?.url.path == utilities.path)
            precondition(hidden || !items.contains { UnavailableApps.contains($0.url) })
        }
        precondition(DirectoryLoader.load(utilities, showHidden: false).contains { $0.url.lastPathComponent == "Terminal.app" })
        // Only these two folders are put together.
        precondition(SystemApplications.sources(of: root) == [root])

        let found = SearchModel.scan(applications, for: "util", contents: false).compactMap(\.url)
        precondition(found.filter { $0.lastPathComponent == "Utilities" }.map(\.path) == [utilities.path])
        precondition(found.contains { $0.lastPathComponent == "Disk Utility.app" })

        // A system app is already in Applications: moving it there does nothing.
        let calculator = URL(fileURLWithPath: "/System/Applications/Calculator.app")
        precondition(SystemApplications.isListed(calculator, in: applications))
        precondition(!SystemApplications.isListed(calculator, in: utilities) && !SystemApplications.isListed(calculator, in: root))
        print("PASS: system apps in Applications and Utilities")
    }

    /// iCloud Drive lists the folders of apps, and Desktop and Documents kept in iCloud, like Finder.
    static func cloudDrive() throws {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.standardizedFileURL
        // The test makes folders there: never in the user's own home folder.
        precondition(getpwuid(getuid()).map { String(cString: $0.pointee.pw_dir) } != home.path, "needs a home folder of its own")
        let containers = home.appendingPathComponent("Library/Mobile Documents"), drive = CloudDrive.folder
        precondition(!fm.fileExists(atPath: containers.path))
        defer {
            try? fm.removeItem(at: containers)
            for name in ["Desktop", "Documents"] { try? fm.removeItem(at: home.appendingPathComponent(name)) }
        }
        for path in ["com~apple~CloudDocs/Work", "com~apple~Pages/Documents/Drafts", "com~apple~Preview/Documents", "com~apple~Grab"] {
            try fm.createDirectory(at: containers.appendingPathComponent(path), withIntermediateDirectories: true)
        }
        for name in ["Desktop", "Documents"] { try fm.createDirectory(at: home.appendingPathComponent(name), withIntermediateDirectories: true) }
        try Data("a".utf8).write(to: containers.appendingPathComponent("com~apple~Pages/Documents/Letter.txt"))
        try Data("a".utf8).write(to: home.appendingPathComponent("Documents/Letter home.txt"))
        precondition(chflags(containers.appendingPathComponent("com~apple~Preview").path, UInt32(UF_HIDDEN)) == 0)
        let pages = containers.appendingPathComponent("com~apple~Pages/Documents", isDirectory: true)
        func listed(_ hidden: Bool = false) -> [String] {
            // Listed items of a temporary folder have /private in front.
            DirectoryLoader.load(drive, showHidden: hidden).map { $0.url.path.components(separatedBy: home.path + "/").last! }.sorted()
        }
        let cloud = "Library/Mobile Documents/com~apple~CloudDocs/", app = "Library/Mobile Documents/com~apple~Pages/Documents"

        // Not kept in iCloud: the home folder's Desktop and Documents are not part of the drive.
        precondition(listed() == [cloud + "Work", app], "\(listed())")
        // Folders of their own in the drive are listed as they are.
        try fm.createDirectory(at: drive.appendingPathComponent("Desktop"), withIntermediateDirectories: false)
        precondition(listed() == [cloud + "Desktop", cloud + "Work", app])
        try fm.removeItem(at: drive.appendingPathComponent("Desktop"))
        // Kept in iCloud: links to them, hidden or not, give way to the folders.
        for name in ["Desktop", "Documents"] {
            try fm.createSymbolicLink(at: drive.appendingPathComponent(name), withDestinationURL: home.appendingPathComponent(name))
        }
        precondition(lchflags(drive.appendingPathComponent("Desktop").path, UInt32(UF_HIDDEN)) == 0)
        for hidden in [false, true] { precondition(listed(hidden) == ["Desktop", "Documents", cloud + "Work", app], "\(listed(hidden))") }
        // Only iCloud Drive itself is put together.
        precondition(CloudDrive.linkedFolders(in: containers).isEmpty && CloudDrive.linkedFolders(in: home).isEmpty)

        // The folder of an app has its name, and is in iCloud Drive wherever that is told.
        let previous = L10n.active
        defer { L10n.setActive(language: previous) }
        L10n.setActive(language: "en")
        precondition(DirectoryLoader.item(pages)?.name == "Pages" && pages.labelName == "Pages")
        precondition(pages.appendingPathComponent("Drafts").breadcrumb == "iCloud Drive › Pages › Drafts")
        precondition(pages.enclosingFolder.path == drive.path && pages.appendingPathComponent("Drafts").enclosingFolder.path == pages.path)
        precondition(!CloudDrive.isAppFolder(drive.appendingPathComponent("Documents")) && !CloudDrive.isAppFolder(home.appendingPathComponent("Documents")))
        precondition(!CloudDrive.isAppFolder(pages.appendingPathComponent("Documents")))

        let found = SearchModel.scan(drive, for: "letter", contents: false).map(\.title)
        precondition(Set(found) == ["Letter.txt", "Letter home.txt"], "\(found)")
        precondition(SearchModel.scan(drive, for: "pages", contents: false).compactMap(\.url?.path) == [pages.path])

        // It can't be renamed, moved or put in the Trash, but copied under its name.
        func refused(_ change: () throws -> Void) -> Bool {
            do { try change(); return false } catch { return "\(error)".contains("appFolder") }
        }
        let work = drive.appendingPathComponent("Work", isDirectory: true)
        precondition(refused { _ = try FileOps.rename(pages, to: "Other") })
        precondition(refused { _ = try FileOps.trash([pages]) })
        precondition(refused { _ = try FileOps.move([pages], to: work) })
        precondition(fm.fileExists(atPath: pages.appendingPathComponent("Letter.txt").path))
        precondition(SystemApplications.isListed(pages, in: drive) && !SystemApplications.isListed(pages, in: work))
        _ = try FileOps.copy([pages], to: work)
        precondition(fm.fileExists(atPath: work.appendingPathComponent("Pages/Letter.txt").path))
        // What is in it is the user's own.
        let renamed = try FileOps.rename(pages.appendingPathComponent("Letter.txt"), to: "Note.txt")
        precondition(renamed.lastPathComponent == "Note.txt")
        print("PASS: app folders, Desktop and Documents in iCloud Drive")
    }

    static func sorting() {
        let day = { (n: Double) in Date(timeIntervalSince1970: n * 86_400) }
        let items = [
            item("file10.txt", size: 10, modified: day(3), kind: "Text"),
            item("File2.txt", size: 300, modified: day(1), kind: "Text"),
            item("archive.zip", size: 10, modified: nil, kind: "Archive"),
            item("Zebra", folder: true, modified: day(2)),
            item("alpha", folder: true, modified: day(5)),
            item("Tool.app", package: true, size: 50, modified: day(4), kind: "Application"),
        ]
        func names(_ key: SortKey, ascending: Bool = true) -> [String] {
            DirectoryLoader.sort(items, by: key, ascending: ascending).map(\.name)
        }
        // Folders lead; numbers inside names count as numbers; case is ignored.
        precondition(names(.name) == ["alpha", "Zebra", "archive.zip", "File2.txt", "file10.txt", "Tool.app"])
        // Equal kinds fall back to the name; an app is a file here, not a folder.
        precondition(names(.kind) == ["alpha", "Zebra", "Tool.app", "archive.zip", "File2.txt", "file10.txt"])
        // An item without a date is the oldest.
        precondition(names(.date) == ["Zebra", "alpha", "archive.zip", "File2.txt", "file10.txt", "Tool.app"])
        // Equal sizes fall back to the name.
        precondition(names(.size) == ["alpha", "Zebra", "archive.zip", "file10.txt", "Tool.app", "File2.txt"])
        // Descending is the exact reverse, and sorting never loses or repeats an item.
        for key in SortKey.allCases {
            precondition(names(key, ascending: false) == names(key).reversed())
            precondition(Set(names(key)).count == items.count)
        }
        precondition(DirectoryLoader.sort([], by: .name, ascending: true).isEmpty)
        print("PASS: sorting by name, kind, date and size, folders first, natural numbers, ties and reverse order")
    }

    static func sectionsAndSortKeys() {
        let now = Date(), old = now.addingTimeInterval(-40 * 86_400)
        func file(_ name: String, size: Int64 = 0, created: Date? = nil, modified: Date? = nil, added: Date? = nil,
                  tags: [String] = [], folder: Bool = false) -> FileItem {
            FileItem(url: URL(fileURLWithPath: "/tmp/sample/" + name), name: name, isDirectory: folder, isPackage: false,
                     isHidden: false, size: size, modified: modified, created: created, kind: "", tags: tags, added: added)
        }
        let items = [
            file("Docs", modified: old, folder: true),
            file("árvíz.txt", size: 2_000_000, created: now, modified: old, added: nil, tags: ["Work"]),
            file("apple.PNG", size: 5_000_000_000, created: old, modified: now, added: now),
            file("7up", size: 10, created: nil, modified: nil, added: old, tags: ["Home"]),
        ]
        func names(_ key: SortKey) -> [String] { DirectoryLoader.sort(items, by: key, ascending: true).map(\.name) }
        precondition(names(.created) == ["Docs", "7up", "apple.PNG", "árvíz.txt"])
        precondition(names(.added) == ["Docs", "árvíz.txt", "7up", "apple.PNG"])
        precondition(names(.ext) == ["Docs", "7up", "apple.PNG", "árvíz.txt"])
        let apart = ["/tmp/b/1", "/tmp/a 10/2", "/tmp/a 2/4", "/tmp/a 2/3"].map { path in
            FileItem(url: URL(fileURLWithPath: path), name: String(path.suffix(1)), isDirectory: false, isPackage: false,
                     isHidden: false, size: 0, modified: nil, created: nil, kind: "", tags: [])
        }
        precondition(DirectoryLoader.sort(apart, by: .location, ascending: true).map(\.name) == ["3", "4", "2", "1"], "by folder, then by name")
        precondition(names(.tags) == ["Docs", "7up", "árvíz.txt", "apple.PNG"], "untagged items come last")
        var detailed = items
        detailed[1].opened = now; detailed[2].opened = old
        detailed[1].version = "10.1"; detailed[2].version = "9.2"
        detailed[2].comments = "b"; detailed[3].comments = "a"
        func detailedNames(_ key: SortKey) -> [String] { DirectoryLoader.sort(detailed, by: key, ascending: true).map(\.name) }
        precondition(detailedNames(.opened) == ["Docs", "7up", "apple.PNG", "árvíz.txt"])
        precondition(detailedNames(.version) == ["Docs", "7up", "apple.PNG", "árvíz.txt"], "9 comes before 10")
        precondition(detailedNames(.comments) == ["Docs", "árvíz.txt", "7up", "apple.PNG"])

        func labels(_ grouping: Grouping) -> [String] { BrowserModel.sections(items, by: grouping).map(\.label) }
        precondition(labels(.name) == ["A", "D", "#"], "accents share a letter, digits come last")
        precondition(labels(.folders) == ["Folders", "Files"] && labels(.kind).first == "Folders" && labels(.kind).count > 2)
        precondition(DirectoryLoader.sort(items, by: .name, ascending: true, foldersFirst: false).map(\.name) == ["7up", "apple.PNG", "árvíz.txt", "Docs"])
        precondition(labels(.size) == ["Folders", "Over 1 GB", "1 – 10 MB", "Under 1 MB"])
        precondition(labels(.ext) == ["Folders", "PNG", "TXT", "No extension"])
        precondition(labels(.modified).first == "Today" && labels(.modified).last == "No date" && labels(.modified).count == 3)
        precondition(labels(.added).first == "Today" && labels(.added).last == "No date")
        for grouping in [Grouping.folders, .kind, .name, .modified, .added, .size, .ext] {
            let grouped = BrowserModel.sections(items, by: grouping).flatMap(\.items).map(\.name)
            precondition(grouped.sorted() == items.map(\.name).sorted(), "every item is in exactly one section")
        }
        print("PASS: sorting by created, added, extension and tags; sections by name, dates, size and extension")
    }

    /// Waits for work the model started on its own, such as reading a folder.
    @MainActor static func settle(_ what: String, _ done: () -> Bool) async throws {
        for _ in 0..<500 {
            if done() { return }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        preconditionFailure("timed out: " + what)
    }

    @MainActor static func tree() async throws {
        let dir = try scratch("tree")
        defer { try? FileManager.default.removeItem(at: dir) }
        let fm = FileManager.default
        try fm.createDirectory(at: dir.appendingPathComponent("A/B"), withIntermediateDirectories: true)
        for path in ["A/B/deep.txt", "A/one.txt", "z.txt"] { try Data(count: 1).write(to: dir.appendingPathComponent(path)) }

        let browser = BrowserModel(directory: dir, autoLoad: false)
        await browser.reload()
        precondition(browser.treeRows.isEmpty)
        browser.viewMode = .tree
        func shown() -> [String] { browser.treeRows.map { String(repeating: ">", count: $0.depth) + $0.item.name } }
        func url(_ name: String) -> URL { browser.treeRows.first { $0.item.name == name }!.id }
        try await settle("first rows") { shown() == ["A", "z.txt"] }
        browser.setExpanded(url("A"), true)
        try await settle("A opens") { shown() == ["A", ">B", ">one.txt", "z.txt"] }
        browser.setExpanded(url("B"), true)
        try await settle("B opens") { shown() == ["A", ">B", ">>deep.txt", ">one.txt", "z.txt"] }
        precondition(browser.treeRows.map(\.alternate) == [false, true, false, true, false])

        // Items at any depth can be selected, looked up and kept by a refresh.
        let deep = url("deep.txt")
        browser.selection = [url("z.txt"), deep]
        precondition(browser.selectedItems.map(\.name) == ["deep.txt", "z.txt"] && browser.item(for: deep) != nil)
        await browser.reload()
        precondition(browser.selection.contains(deep))

        // A filter keeps the way to a match; a matching folder keeps its contents.
        browser.filter = "deep"
        try await settle("filter") { shown() == ["A", ">B", ">>deep.txt"] }
        browser.filter = ""
        try await settle("no filter") { shown().count == 5 }

        // Each level is sorted on its own.
        browser.sortAscending = false
        try await settle("descending") { shown() == ["z.txt", "A", ">one.txt", ">B", ">>deep.txt"] }
        browser.sortAscending = true
        try await settle("ascending") { shown().first == "A" }

        // Changes inside an open folder show up, and what is gone is deselected.
        try fm.removeItem(at: deep)
        try Data(count: 1).write(to: dir.appendingPathComponent("A/two.txt"))
        await browser.reload()
        precondition(shown() == ["A", ">B", ">one.txt", ">two.txt", "z.txt"] && !browser.selection.contains(deep))

        // Closing a folder selects it in place of the items it hides.
        browser.selection = [url("two.txt")]
        let a = url("A")
        browser.setExpanded(a, false)
        precondition(browser.selection == [a])
        try await settle("A closes") { shown() == ["A", "z.txt"] }
        precondition(browser.expandSelection())
        try await settle("A opens again") { shown().count == 5 }
        precondition(browser.expandSelection() && browser.selection == [url("B")])
        precondition(browser.collapseSelection())
        try await settle("B closes") { browser.treeRows.first { $0.item.name == "B" }?.isExpanded == false }
        precondition(browser.collapseSelection() && browser.selection == [a])

        // Open folders are remembered when coming back; other views show the folder alone.
        browser.navigate(to: dir.appendingPathComponent("A"))
        try await settle("inside A") { shown() == ["B", "one.txt", "two.txt"] }
        browser.goBack()
        try await settle("back") { shown().count == 5 }
        browser.selection = [url("one.txt"), url("z.txt")]
        browser.viewMode = .list
        precondition(browser.selection == [dir.appendingPathComponent("z.txt")])
        try await settle("list") { browser.treeRows.isEmpty && browser.items.count == 2 }
        print("PASS: tree view opens and closes folders, nested selection, filter, sorting, refresh and history")
    }

    static func kinds() {
        let expected: [(String, FileKindGroup)] = [
            ("photo.HEIC", .images), ("clip.MOV", .videos), ("song.flac", .music), ("paper.PDF", .pdfs),
            ("bundle.tar", .archives), ("locked.finderlock", .archives), ("setup.dmg", .installers),
            ("main.swift", .code), ("notes.md", .documents), ("data.csv", .documents),
            ("mystery.xyz", .other), ("README", .other),
        ]
        for (name, group) in expected { precondition(FileKindGroup.of(item(name)) == group, name) }
        precondition(FileKindGroup.of(item("Pictures.png", folder: true)) == .folders)
        precondition(FileKindGroup.of(item("Tool.app", package: true)) == .other)
        precondition(item("Tool.app", package: true).isBrowsable == false && item("Docs", folder: true).isBrowsable)
        precondition(item("Photo.JPG").ext == "jpg")
        precondition(Set(FileKindGroup.allCases.map(\.rawValue)).count == FileKindGroup.allCases.count)

        precondition(Formatters.size(0).isEmpty)
        precondition(Formatters.size(1_500_000) == Formatters.bytes.string(fromByteCount: 1_500_000))
        precondition(!Formatters.size(1).isEmpty && !Formatters.size(5_000_000_000).isEmpty)
        print("PASS: file kinds by extension in any letter case, folders, packages and size text")
    }

    static func downloadsPlan() throws {
        let dir = try scratch("downloads")
        defer { try? FileManager.default.removeItem(at: dir) }
        let fm = FileManager.default
        for name in ["movie.mp4", "shot.PNG", "invoice.pdf", "pack.zip", "tool.dmg", "song.mp3", "sheet.xlsx",
                     "run.py", "odd.bin", "half.crdownload", "half.part", ".hidden.pdf"] {
            try Data("x".utf8).write(to: dir.appendingPathComponent(name))
        }
        try fm.createDirectory(at: dir.appendingPathComponent("Projects"), withIntermediateDirectories: false)
        // A PDF of the same name already sits in the folder it would move to.
        try fm.createDirectory(at: dir.appendingPathComponent("PDFs"), withIntermediateDirectories: false)
        try Data("y".utf8).write(to: dir.appendingPathComponent("PDFs/invoice.pdf"))

        let plan = DownloadClassifier.plan(for: dir)
        let byName = Dictionary(uniqueKeysWithValues: plan.map { ($0.source.lastPathComponent, $0) })
        precondition(byName.mapValues(\.category) == [
            "movie.mp4": "Videos", "shot.PNG": "Images", "invoice.pdf": "PDFs", "pack.zip": "Archives",
            "tool.dmg": "Installers", "song.mp3": "Audio", "sheet.xlsx": "Documents", "run.py": "Code", "odd.bin": "Other",
        ], "folders, unfinished downloads and hidden files stay where they are")
        for entry in plan {
            precondition(entry.dest == dir.appendingPathComponent(entry.category).appendingPathComponent(entry.source.lastPathComponent))
            precondition(entry.conflict == (entry.source.lastPathComponent == "invoice.pdf"))
            precondition(entry.size > 0)
        }
        precondition(plan.map(\.category) == plan.map(\.category).sorted())
        precondition(DownloadClassifier.plan(for: dir.appendingPathComponent("missing")).isEmpty)
        print("PASS: Downloads tidy plan sorts by type, skips folders, hidden and unfinished files, and flags name clashes")
    }

    static func markdown() {
        let text = [
            "# Title",                 // 0
            "",                        // 1
            "Some *text* here.",       // 2
            "####### Too deep",        // 3
            "- one",                   // 4
            "* two",                   // 5
            "- [ ] open",              // 6
            "- [X] done",              // 7
            "3. third",                // 8
            "> quoted",                // 9
            "---",                     // 10
            "```swift",                // 11
            "let a = 1\r",             // 12
            "# not a heading",         // 13
            "```",                     // 14
            "1.5 is a number",         // 15
            "<p>",                     // 16
            "```",                     // 17
            "left open",               // 18
        ].joined(separator: "\n")
        let blocks = MarkdownParser.parse(text)
        var seen: [String] = []
        for block in blocks {
            switch block.kind {
            case .heading(let level, let title): seen.append("h\(level):\(title)@\(block.id)")
            case .paragraph(let body): seen.append("p:\(body)@\(block.id)")
            case .bullet(let body): seen.append("b:\(body)@\(block.id)")
            case .checkbox(let line, let done, let body): seen.append("c\(done ? 1 : 0):\(body)#\(line)@\(block.id)")
            case .numbered(let number, let body): seen.append("n\(number):\(body)@\(block.id)")
            case .code(let body): seen.append("code:\(body)@\(block.id)")
            case .quote(let body): seen.append("q:\(body)@\(block.id)")
            case .image: seen.append("img@\(block.id)")
            case .divider: seen.append("hr@\(block.id)")
            }
        }
        precondition(seen == [
            "h1:Title@0", "p:Some *text* here.@2", "h6:Too deep@3", "b:one@4", "b:two@5",
            "c0:open#6@6", "c1:done#7@7", "n3:third@8", "q:quoted@9", "hr@10",
            "code:let a = 1\n# not a heading@11", "p:1.5 is a number@15", "code:left open@17",
        ], "\(seen)")
        precondition(MarkdownParser.parse("").isEmpty && MarkdownParser.parse("\n \n\r\n").isEmpty)
        let windows = MarkdownParser.parse("# One\r\n\r\nline\r\n")
        precondition(windows.count == 2, "Windows line endings do not leave stray characters or blocks")
        if case .heading(_, let title) = windows[0].kind { precondition(title == "One") } else { preconditionFailure() }
        precondition(String(MarkdownParser.inline("a **b** c").characters) == "a b c")
        precondition(Set(blocks.map(\.id)).count == blocks.count, "block ids stay unique for scrolling and jumps")
        print("PASS: Markdown headings, lists, checkboxes, quotes, code fences, Windows line endings and stable block ids")
    }

    static func names() {
        let previous = L10n.active
        defer { L10n.setActive(language: previous) }
        L10n.setActive(language: "en")
        let home = FileManager.default.homeDirectoryForCurrentUser

        precondition(URL.friendlySpecialName(for: "com~apple~Pages", parent: "Mobile Documents") == "Pages")
        precondition(URL.friendlySpecialName(for: "iCloud~md~obsidian", parent: "Mobile Documents") == "Obsidian")
        precondition(URL.friendlySpecialName(for: "com~example~my-notes_app", parent: "Mobile Documents") == "My notes app")
        precondition(URL.friendlySpecialName(for: "OneDrive-Personal", parent: "CloudStorage") == "OneDrive")
        precondition(URL.friendlySpecialName(for: "OneDrive-Contoso", parent: "CloudStorage") == "OneDrive – Contoso")
        precondition(URL.friendlySpecialName(for: "Dropbox", parent: "CloudStorage") == "Dropbox")
        precondition(URL.friendlySpecialName(for: "Dropbox", parent: "Documents") == nil)
        precondition(URL.friendlySpecialName(for: "Holiday ~ 2024", parent: "Pictures") == nil, "the user's own names are left alone")
        precondition(URL.friendlySpecialName(for: "Mobile Documents", parent: "Library")
                     == URL.friendlySpecialName(for: "com~apple~CloudDocs", parent: "Mobile Documents"))
        precondition(URL.friendlySpecialName(for: "Mobile Documents", parent: "Backups") == nil)

        precondition(home.appendingPathComponent("Projects/app").shortPath == "~/Projects/app")
        precondition(home.shortPath == "~" && URL(fileURLWithPath: "/usr/local").shortPath == "/usr/local")
        precondition(home.breadcrumb == home.lastPathComponent)
        precondition(home.appendingPathComponent("Projects/app").breadcrumb == "Projects › app")
        let drive = home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
        precondition(drive.appendingPathComponent("Papers/Bills").breadcrumb == drive.labelName + " › Papers › Bills", "iCloud Drive is named once")
        precondition(URL(fileURLWithPath: "/").locationName == URL.startupDiskName && !URL.startupDiskName.isEmpty)
        precondition(home.appendingPathComponent("Projects").locationName == nil)

        let documents = home.appendingPathComponent("Documents").path
        precondition(SystemFolderNames.name(forPath: documents, code: "en") == "Documents")
        precondition(SystemFolderNames.name(forPath: home.appendingPathComponent("Projects").path, code: "en") == nil)
        precondition(SystemFolderNames.isStandardName("Documents", forPath: documents))
        precondition(SystemFolderNames.isStandardName("Dokumentumok", forPath: documents))
        precondition(!SystemFolderNames.isStandardName("My papers", forPath: documents))
        precondition(!SystemFolderNames.isStandardName("Documents", forPath: home.appendingPathComponent("Projects").path))
        for language in AppLanguage.explicitLanguages {
            let name = SystemFolderNames.name(forPath: documents, code: language.rawValue)
            precondition(name?.isEmpty == false, language.rawValue)
        }

        // The remembered name follows a language change instead of sticking.
        let downloads = home.appendingPathComponent("Downloads")
        let english = downloads.displayName
        precondition(english == "Downloads" && downloads.displayName == english)
        L10n.setActive(language: "hu")
        precondition(downloads.displayName == "Letöltések" && downloads.labelName == "Letöltések")
        L10n.setActive(language: "en")
        precondition(downloads.displayName == "Downloads")

        precondition(L10n.s(1) == "" && L10n.s(0) == "s" && L10n.s(2) == "s")
        L10n.setActive(language: "hu")
        precondition(L10n.s(2) == "", "only languages that add an s get one")
        L10n.setActive(language: "not-a-language")
        precondition(AppLanguage.explicitLanguages.map(\.rawValue).contains(L10n.active))
        precondition(L10n.t("no.such.key", language: "en") == "no.such.key")
        for language in AppLanguage.explicitLanguages {
            precondition(!L10n.t("sidebar.trash", language: language.rawValue).isEmpty)
            precondition(L10n.t("sidebar.trash", language: language.rawValue) != "sidebar.trash", language.rawValue)
        }
        print("PASS: cloud and system folder names, short paths, breadcrumbs, remembered names across languages and plurals")
    }

    static func weather() {
        func snapshot(_ code: Int, day: Bool = true) -> WeatherSnapshot {
            WeatherSnapshot(temperature: 1, high: nil, low: nil, code: code, isDay: day)
        }
        precondition(snapshot(0).symbol == "sun.max.fill" && snapshot(0, day: false).symbol == "moon.stars.fill")
        precondition(snapshot(2).symbol == "cloud.sun.fill" && snapshot(2, day: false).symbol == "cloud.moon.fill")
        let expected: [(Int, String, String)] = [
            (0, "sun.max.fill", "Clear Sky"), (3, "cloud.fill", "Overcast"), (48, "cloud.fog.fill", "Foggy"),
            (55, "cloud.drizzle.fill", "Drizzle"), (65, "cloud.rain.fill", "Rain"), (82, "cloud.rain.fill", "Rain"),
            (75, "cloud.snow.fill", "Snow"), (86, "cloud.snow.fill", "Snow"), (99, "cloud.bolt.rain.fill", "Thunderstorm"),
            (1234, "cloud.sun.fill", "Cloudy"),
        ]
        for (code, symbol, condition) in expected {
            precondition(snapshot(code).symbol == symbol && snapshot(code).condition == condition, "\(code)")
        }
        // Every code the service documents has a picture that exists on this Mac.
        for code in [0, 1, 2, 3, 45, 48, 51, 53, 55, 56, 57, 61, 63, 65, 66, 67, 71, 73, 75, 77, 80, 81, 82, 85, 86, 95, 96, 99] {
            for day in [true, false] {
                precondition(NSImage(systemSymbolName: snapshot(code, day: day).symbol, accessibilityDescription: nil) != nil, "\(code)")
            }
        }
        precondition(Set(WeatherCity.presets.map(\.id)).count == WeatherCity.presets.count)
        precondition(WeatherCity.presets.allSatisfy { abs($0.latitude) <= 90 && abs($0.longitude) <= 180 })
        precondition(WeatherCity(name: "Atlantis", country: "", latitude: 0, longitude: 0).displayName == "Atlantis")
        print("PASS: weather pictures and wording for every condition code, day and night, and city presets")
    }

    static func memories() throws {
        let dir = try scratch("memories")
        defer { try? FileManager.default.removeItem(at: dir) }
        let fm = FileManager.default
        let trip = dir.appendingPathComponent("Trip")
        try fm.createDirectory(at: trip.appendingPathComponent("Day 2"), withIntermediateDirectories: true)
        let old = Date(timeIntervalSince1970: 1_500_000_000), mid = Date(timeIntervalSince1970: 1_600_000_000)
        func make(_ url: URL, modified: Date? = nil) throws {
            try Data("x".utf8).write(to: url)
            if let modified { try fm.setAttributes([.modificationDate: modified], ofItemAtPath: url.path) }
        }
        try make(trip.appendingPathComponent("beach.JPG"), modified: old)
        try make(trip.appendingPathComponent("Day 2/walk.mov"), modified: mid)
        try make(trip.appendingPathComponent("ticket.pdf"))
        try make(trip.appendingPathComponent(".DS_Store"))
        let single = dir.appendingPathComponent("portrait.heic")
        try make(single, modified: mid)

        // The temporary folder is also reachable without its /private prefix.
        let otherSpelling = trip.appendingPathComponent("beach.JPG").path.replacingOccurrences(of: "/private/var/", with: "/var/")
        let loaded = MemoryItem.load([trip.path, single.path, trip.appendingPathComponent("beach.JPG").path, otherSpelling,
                                      dir.appendingPathComponent("gone.jpg").path])
        precondition(loaded.missing == 1)
        let byName = Dictionary(uniqueKeysWithValues: loaded.items.map { ($0.url.lastPathComponent, $0) })
        precondition(Set(byName.keys) == ["beach.JPG", "walk.mov", "ticket.pdf", "portrait.heic"], "hidden files are left out, nothing is listed twice")
        precondition(byName["beach.JPG"]?.kind == .photo && byName["walk.mov"]?.kind == .video)
        precondition(byName["ticket.pdf"]?.kind == .other && byName["portrait.heic"]?.kind == .photo)
        precondition(byName["walk.mov"]?.source == trip.path && byName["portrait.heic"]?.source == single.path)
        // A copied picture keeps the day it was taken as its modification date.
        precondition(byName["beach.JPG"]?.date == old)
        precondition(loaded.items.map(\.date) == loaded.items.map(\.date).sorted(by: >), "newest first")
        precondition(MemoryItem.load([]).items.isEmpty && MemoryItem.load([]).missing == 0)
        print("PASS: memories read files and nested folders once, newest first, with kinds, original dates and missing items counted")
    }

    @MainActor static func listings() async throws {
        let dir = try scratch("listing")
        defer { try? FileManager.default.removeItem(at: dir) }
        let fm = FileManager.default
        try Data(count: 60_000).write(to: dir.appendingPathComponent("b.txt"))
        try Data(count: 100).write(to: dir.appendingPathComponent("a.txt"))
        try Data(count: 20_000).write(to: dir.appendingPathComponent("c.png"))
        try Data(count: 5).write(to: dir.appendingPathComponent(".secret"))
        try fm.createDirectory(at: dir.appendingPathComponent("Sub"), withIntermediateDirectories: false)

        let loaded = DirectoryLoader.load(dir, showHidden: false)
        precondition(Set(loaded.map(\.name)) == ["a.txt", "b.txt", "c.png", "Sub"])
        precondition(Set(DirectoryLoader.load(dir, showHidden: true).map(\.name)).contains(".secret"))
        let a = loaded.first { $0.name == "a.txt" }!
        // Sizes are the space taken on disk, so only their order is certain.
        precondition(a.size > 0 && a.size < loaded.first { $0.name == "c.png" }!.size && !a.isDirectory && a.modified != nil && !a.kind.isEmpty && a.tags.isEmpty)
        precondition(loaded.first { $0.name == "Sub" }!.isBrowsable)
        precondition(DirectoryLoader.load(dir.appendingPathComponent("missing"), showHidden: false).isEmpty)
        precondition(DirectoryLoader.load(dir.appendingPathComponent("a.txt"), showHidden: false).isEmpty)

        let browser = BrowserModel(directory: dir, autoLoad: false)
        precondition(browser.items.isEmpty)
        await browser.reload()
        // Icons mix folders with files; the other views keep folders first.
        precondition(browser.viewMode == .icons)
        precondition(browser.items.map(\.name) == ["a.txt", "b.txt", "c.png", "Sub"] && !browser.isLoading)
        browser.viewMode = .list
        await browser.reload()
        precondition(browser.items.map(\.name) == ["Sub", "a.txt", "b.txt", "c.png"])
        precondition(browser.files.map(\.name) == ["a.txt", "b.txt", "c.png"])

        browser.sortKey = .size
        await browser.reload()
        precondition(browser.items.map(\.name) == ["Sub", "a.txt", "c.png", "b.txt"])
        browser.sortAscending = false
        await browser.reload()
        precondition(browser.items.map(\.name) == ["b.txt", "c.png", "a.txt", "Sub"])
        browser.sortKey = .name
        browser.sortAscending = true
        browser.filter = "TXT"
        await browser.reload()
        precondition(browser.items.map(\.name) == ["a.txt", "b.txt"], "the filter ignores letter case")
        browser.filter = ""
        await browser.reload()
        precondition(browser.items.count == 4)

        // A refresh that finds the same files leaves the listing as it is.
        let before = browser.items
        await browser.reload()
        await browser.reload()
        precondition(browser.items == before && !browser.isLoading)

        // Changes on disk show up, and a removed file does not stay selected.
        browser.selection = [dir.appendingPathComponent("a.txt"), dir.appendingPathComponent("b.txt")]
        try fm.removeItem(at: dir.appendingPathComponent("a.txt"))
        try Data(count: 1).write(to: dir.appendingPathComponent("d.txt"))
        await browser.reload()
        precondition(browser.items.map(\.name) == ["Sub", "b.txt", "c.png", "d.txt"])
        precondition(browser.selection == [dir.appendingPathComponent("b.txt")])
        let sizeBefore = browser.items.first { $0.name == "b.txt" }!.size
        try Data(count: 400_000).write(to: dir.appendingPathComponent("b.txt"))
        await browser.reload()
        precondition(browser.items.first { $0.name == "b.txt" }!.size > sizeBefore, "a changed file is not mistaken for an unchanged listing")

        // The switch reloads by itself; nothing else has to ask.
        func hiddenShown() -> Bool { browser.items.contains { $0.name == ".secret" } }
        browser.showHidden = true
        for _ in 0..<100 where !hiddenShown() { try? await Task.sleep(nanoseconds: 50_000_000) }
        precondition(hiddenShown() && browser.items.count == 5)
        browser.showHidden = false
        for _ in 0..<100 where hiddenShown() { try? await Task.sleep(nanoseconds: 50_000_000) }
        precondition(!hiddenShown() && browser.items.count == 4)

        // Moving to another folder never shows the previous folder's files.
        browser.directory = dir.appendingPathComponent("Sub")
        precondition(browser.items.isEmpty)
        await browser.reload()
        precondition(browser.items.isEmpty && !browser.isLoading)

        // Tags of folders macOS guards are read after the listing, not during it.
        let home = FileManager.default.homeDirectoryForCurrentUser
        for name in ["Desktop", "Documents", "Downloads", "Pictures", "Movies", "Music", "Library"] {
            precondition(DirectoryLoader.defersTags(home.appendingPathComponent(name)), name)
        }
        precondition(DirectoryLoader.defersTags(URL(fileURLWithPath: "/Volumes/Backup")))
        precondition(!DirectoryLoader.defersTags(URL(fileURLWithPath: "/Volumes/Backup/Photos")))
        precondition(!DirectoryLoader.defersTags(home.appendingPathComponent("Documents/Projects")))
        precondition(!DirectoryLoader.defersTags(home.appendingPathComponent("Projects")) && !DirectoryLoader.defersTags(home))
        let tagged = dir.appendingPathComponent("c.png")
        try FinderTag.set(FinderTagDefinition(name: "Keep", colorIndex: 2), enabled: true, on: tagged)
        let plain = item("c.png")
        let withTags = DirectoryLoader.tags(for: FileItem(url: tagged, name: plain.name, isDirectory: false, isPackage: false,
                                                          isHidden: false, size: 20, modified: nil, created: nil, kind: "Image", tags: ["Old"]))
        precondition(withTags.tags == ["Keep"] && withTags.tagColorIndices == ["Keep": 2] && withTags.size == 20 && withTags.kind == "Image")
        try FinderTag.set(FinderTagDefinition(name: "Keep", colorIndex: 2), enabled: false, on: tagged)
        precondition(DirectoryLoader.tags(for: withTags).tags.isEmpty, "a tag removed in Finder does not linger")
        print("PASS: folder listing, hidden files, sort and filter changes, unchanged refresh, disk changes, pruned selection and deferred tags")
    }

    @MainActor static func folderSizes() async throws {
        let dir = try scratch("sizes")
        defer { try? FileManager.default.removeItem(at: dir) }
        let fm = FileManager.default
        var folders: [URL] = []
        for index in 0..<6 {
            let folder = dir.appendingPathComponent("folder-\(index)")
            try fm.createDirectory(at: folder.appendingPathComponent("inner"), withIntermediateDirectories: true)
            for file in 0..<index { try Data(count: 1000).write(to: folder.appendingPathComponent("photo-\(file).jpg")) }
            try Data(count: 1000).write(to: folder.appendingPathComponent("inner/deep.txt"))
            try Data(count: 1000).write(to: folder.appendingPathComponent(".hidden"))
            folders.append(folder)
        }
        let stats = FolderStats()
        func settle(_ done: @MainActor () -> Bool) async {
            for _ in 0..<100 where !done() { try? await Task.sleep(nanoseconds: 50_000_000) }
        }
        for folder in folders { stats.request(folder) }
        for folder in folders { stats.request(folder) }
        precondition(stats.stats.isEmpty, "nothing is measured on the main thread")
        await settle { stats.stats.count == folders.count }
        precondition(stats.stats.count == folders.count)
        for (index, folder) in folders.enumerated() {
            let stat = stats.stats[folder]!
            precondition(stat.count == index + 1, "visible items directly inside: \(stat.count)")
            precondition(stat.size > 0 && !stat.symbol.isEmpty)
            precondition(stat.dominant == (index == 0 ? .folders : .images))
        }
        precondition(stats.stats[folders[5]]!.size > stats.stats[folders[0]]!.size)

        // Asking again changes nothing, unless the folder's date says it changed.
        let first = Date(timeIntervalSince1970: 1_700_000_000)
        stats.request(folders[1], modified: first)
        try Data(count: 1000).write(to: folders[1].appendingPathComponent("new.jpg"))
        stats.request(folders[1], modified: first)
        try? await Task.sleep(nanoseconds: 400_000_000)
        precondition(stats.stats[folders[1]]!.count == 2)
        stats.request(folders[1], modified: first.addingTimeInterval(60))
        await settle { stats.stats[folders[1]]?.count == 3 }
        precondition(stats.stats[folders[1]]!.count == 3, "a changed folder is measured again")

        // No folder is left out: home, its standard folders and drives are measured too.
        let home = FileManager.default.homeDirectoryForCurrentUser
        // The account's own home, which the test's home setting does not change.
        precondition(home.path != String(cString: getpwuid(getuid()).pointee.pw_dir), "tests need a home folder of their own")
        let documents = home.appendingPathComponent("Documents"), caches = home.appendingPathComponent("Library/Caches")
        for folder in [documents, caches] {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(count: 1000).write(to: folder.appendingPathComponent("qa-size.txt"))
        }
        let drive = URL(fileURLWithPath: "/")
        for url in [home, documents, caches, drive] { stats.request(url) }
        await settle { [home, documents, caches, drive].allSatisfy { stats.stats[$0] != nil } }
        for url in [home, documents, caches, drive] {
            precondition(stats.stats[url]!.count > 0 && stats.stats[url]!.size > 0, url.path)
        }
        precondition(stats.stats[drive]!.size > 1_000_000_000, "a drive shows the space in use")

        // A folder that cannot be read says so instead of claiming to be empty.
        let closed = dir.appendingPathComponent("closed")
        try fm.createDirectory(at: closed, withIntermediateDirectories: true)
        try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: closed.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: closed.path) }
        stats.request(closed)
        await settle { stats.stats[closed] != nil }
        precondition(stats.stats[closed]?.readable == false && stats.stats[closed]?.summary == L("No access"))
        precondition(stats.stats[documents]!.readable && stats.stats[documents]!.summary.contains(stats.stats[documents]!.sizeText))
        let missing = dir.appendingPathComponent("missing")
        stats.request(missing)
        await settle { stats.stats[missing] != nil }
        precondition(stats.stats[missing]?.count == 0 && stats.stats[missing]?.size == 0)

        // Leaving a folder gives up those that wait: only what is on screen is measured.
        let left = FolderStats()
        // Nothing starts meanwhile: a small folder could be measured before its view goes.
        left.maxConcurrent = 0
        let views = folders.map { folder in Task { await left.measure(folder) } }
        await Task.yield()
        views.forEach { $0.cancel() }
        for view in views { await view.value }
        left.maxConcurrent = 2
        let shown = Task { await left.measure(folders[5]) }
        await shown.value
        await settle { left.stats[folders[5]] != nil }
        try? await Task.sleep(nanoseconds: 300_000_000)
        precondition(left.stats[folders[5]]!.size == stats.stats[folders[5]]!.size, "asked for again, it is measured in full")
        precondition(left.stats.count == 1, "measured although nobody waits: \(left.stats.count)")
        // One view leaving doesn't stop what another still waits for.
        let first1 = Task { await left.measure(folders[4]) }, second = Task { await left.measure(folders[4]) }
        await Task.yield()
        first1.cancel()
        await second.value
        await settle { left.stats[folders[4]] != nil }
        precondition(left.stats[folders[4]] != nil)

        // Without sizes only the items are counted; turned on again, the size comes back.
        left.measuresSizes = false
        precondition(left.stats[folders[5]]!.size == 0 && left.stats[folders[5]]!.count == 6)
        await left.measure(folders[3])
        await settle { left.stats[folders[3]] != nil }
        precondition(left.stats[folders[3]]!.count == 4 && left.stats[folders[3]]!.size == 0 && !left.stats[folders[3]]!.summary.contains("·"))
        left.measuresSizes = true
        await left.measure(folders[3])
        await settle { left.stats[folders[3]]?.size ?? 0 > 0 }
        precondition(left.stats[folders[3]]!.size > 0)
        // Changed while it is measured: done anew, the other way.
        let turned = Task { await left.measure(folders[2]) }
        await Task.yield()
        left.measuresSizes = false
        await turned.value
        await settle { left.stats[folders[2]] != nil }
        precondition(left.stats[folders[2]]!.count == 3 && left.stats[folders[2]]!.size == 0)
        print("PASS: folder sizes given up when their view goes, and turned off and on")
        print("PASS: folder sizes measured in the background, item counts, main file kind, re-measure on change, protected folders, drives and unreadable folders")
    }

    @MainActor static func iconSizes() {
        let store = AppStore()
        let previous = (store.iconDensity, store.showItemCards)
        precondition(AppStore.iconSizeSteps.count == 7 && Set(AppStore.iconSizeSteps).count == 7)
        var sizes: [CGFloat] = []
        for step in AppStore.iconSizeSteps.indices {
            store.iconSizeStep = step
            precondition(store.iconSizeStep == step && store.iconDensity == AppStore.iconSizeSteps[step])
            precondition(store.iconGridMin == store.iconPx + 24)
            sizes.append(store.iconPx)
        }
        precondition(sizes == sizes.sorted() && Set(sizes).count == sizes.count, "each step is larger than the one before")
        store.iconSizeStep = 99
        precondition(store.iconSizeStep == 6)
        store.iconSizeStep = -5
        precondition(store.iconSizeStep == 0)
        store.iconDensity = "something saved by an older version"
        precondition(store.iconSizeStep == 3 && store.iconPx == sizes[3], "an unknown saved size reads as medium")

        store.iconSizeStep = 5
        store.showItemCards = false
        store.flushState()
        let reopened = AppStore()
        precondition(reopened.iconSizeStep == 5 && !reopened.showItemCards)
        store.iconDensity = previous.0
        store.showItemCards = previous.1
        store.flushState()

        let terminals = store.installedApps(named: AppStore.terminalCandidates)
        precondition(terminals.contains("Terminal") && terminals == store.installedApps(named: AppStore.terminalCandidates))
        precondition(Set(terminals).isSubset(of: AppStore.terminalCandidates))
        let editors = store.installedApps(named: AppStore.editorCandidates)
        precondition(AppStore.editorCandidates.suffix(3) == ["Antigravity", "Claude", "ChatGPT"], "the AI apps never replace a default editor")
        precondition(editors == AppStore.editorCandidates.filter { store.appURL(named: $0) != nil }, "only installed editors, in order")
        precondition(store.installedApps(named: ["No Such App 4f1c"]).isEmpty && store.installedApps(named: []).isEmpty)
        print("PASS: seven icon sizes, limits, unknown saved value, saved icon size and item backgrounds, installed app lookup")
    }

    @MainActor static func tags() async throws {
        let dir = try scratch("tags")
        defer { try? FileManager.default.removeItem(at: dir) }
        func file(_ name: String, _ raw: [String]) throws -> URL {
            let url = dir.appendingPathComponent(name)
            try Data("x".utf8).write(to: url)
            for value in raw { try FinderTag.set(FinderTag.decode(value), enabled: true, on: url) }
            return url
        }
        // Colours offered here, and any other colour, are stored as 0xRRGGBB.
        precondition(Set(FinderTag.palette.map(\.hex)).count == FinderTag.palette.count)
        precondition(Set(FinderTag.palette.map(\.name)).count == FinderTag.palette.count && FinderTag.palette.count >= 8)
        for entry in FinderTag.palette {
            precondition(FinderTag.hex(of: Color(hex: UInt32(entry.hex))) == entry.hex, entry.name)
        }
        precondition(FinderTag.isValidName("Work") && FinderTag.isValidName("Két szó"))
        for bad in ["", " padded", "two\nlines", "tab\r"] { precondition(!FinderTag.isValidName(bad), bad) }

        // Renaming on one item keeps the other tags and what Finder stored with them.
        let one = try file("one.txt", ["Work\n6", "Home\n2", "Plain"])
        let renamed = try FinderTag.replace("Work", with: "Office", on: one)
        let stored = try FinderTag.rawTags(on: one)
        precondition(renamed && stored == ["Office\n6", "Home\n2", "Plain\n0"])
        let absent = try FinderTag.replace("Work", with: "Other", on: one)
        precondition(!absent, "an item without the tag is left alone")
        let merged = try FinderTag.replace("Plain", with: "Home", on: one)
        precondition(merged, "renaming onto a tag the item has merges them")
        precondition(FinderTag.names(on: one) == ["Office", "Home"])
        let removed = try FinderTag.replace("Home", with: nil, on: one)
        precondition(removed)
        precondition(FinderTag.names(on: one) == ["Office"])
        precondition((try? FinderTag.replace("Office", with: "X", on: dir.appendingPathComponent("missing"))) == nil)

        let two = try file("two.txt", ["Office\n4"])
        let three = try file("three.txt", ["Elsewhere\n1"])
        let tagged = FinderTag.items(tagged: "Office", known: [one, two, three, one, dir.appendingPathComponent("missing")])
        precondition(Set(tagged.map(\.lastPathComponent)).isSuperset(of: ["one.txt", "two.txt"]))
        precondition(!tagged.contains { $0.lastPathComponent == "three.txt" } && Set(tagged).count == tagged.count)
        precondition(FinderTag.items(tagged: "Odd \"quote\" \\ name", known: [three]).isEmpty)

        // Colours belong to Finder Plus: Finder's stored colour is never shown.
        let store = AppStore()
        let catalog = FinderTagCatalog.shared
        await catalog.registerURLs([one, two, three])
        precondition(catalog.tags.contains { $0.name == "Office" } && catalog.tags.allSatisfy { $0.colorIndex == nil })
        precondition(FinderTag.color(for: "Office") == nil && FinderTag.color(for: "Elsewhere") == nil, "tags start without a colour")
        store.setTagColor("Office", 0x12AB34)
        precondition(store.tagColors["Office"] == 0x12AB34 && FinderTag.color(for: "Office") != nil)
        precondition(FinderTag.hex(of: FinderTag.color(for: "Office")!) == 0x12AB34)
        precondition(FinderTag.colorIndices(on: two) == ["Office": 4], "choosing a colour here writes nothing to the file")
        store.setTagColor("Elsewhere", 0x0A84FF)
        store.setTagColor("Elsewhere", nil)
        precondition(store.tagColors["Elsewhere"] == nil && FinderTag.color(for: "Elsewhere") == nil)
        store.flushState()
        precondition(AppStore().tagColors == ["Office": 0x12AB34])
        // Reopening the store above handed the shared tag list to it; hand it back.
        store.setTagColor("Office", nil)
        store.setTagColor("Office", 0x12AB34)

        // Renaming everywhere carries the colour, the sidebar place and the hidden state.
        store.sidebarGroupOrders["tags"] = ["Elsewhere", "Office"]
        store.hideSidebarItem("tags", "Office")
        var outcome = await TagActions.replace("Office", with: "Studio", store: store, window: nil)
        precondition(outcome == TagActions.Outcome(changed: 2, failed: 0))
        precondition(FinderTag.names(on: one) == ["Studio"] && FinderTag.colorIndices(on: two) == ["Studio": 4])
        precondition(store.tagColors == ["Studio": 0x12AB34])
        precondition(store.sidebarGroupOrders["tags"] == ["Elsewhere", "Studio"])
        precondition(store.isSidebarHidden("tags", "Studio") && !store.isSidebarHidden("tags", "Office"))
        precondition(catalog.tags.contains { $0.name == "Studio" } && !catalog.tags.contains { $0.name == "Office" })
        precondition(catalog.registeredURLs(for: "Office").isEmpty && catalog.registeredURLs(for: "Studio").count == 2)

        // Deleting removes it from every item and from the list; the files stay.
        outcome = await TagActions.replace("Studio", with: nil, store: store, window: nil)
        precondition(outcome.changed == 2 && outcome.failed == 0)
        precondition(FinderTag.names(on: one).isEmpty && FinderTag.names(on: two).isEmpty)
        precondition(FileManager.default.fileExists(atPath: one.path) && FinderTag.names(on: three) == ["Elsewhere"])
        precondition(store.tagColors.isEmpty && store.sidebarGroupOrders["tags"] == ["Elsewhere"])
        precondition(!store.isSidebarHidden("tags", "Studio") && store.deletedTags.contains("Studio"))
        precondition(!catalog.tags.contains { $0.name == "Studio" })
        // A deleted tag that is put on a file again comes back, without its old colour.
        try FinderTag.set(FinderTagDefinition(name: "Studio", colorIndex: nil), enabled: true, on: three)
        await catalog.registerURLs([three])
        precondition(!store.deletedTags.contains("Studio") && catalog.tags.contains { $0.name == "Studio" })
        precondition(FinderTag.color(for: "Studio") == nil)

        // A tag can be made without any file, and stays through a restart, a rename and a deletion of another.
        func listed(_ name: String) -> Bool { catalog.tags.contains { $0.name == name } }
        store.createTag("Someday", color: 0x30D158)
        store.createTag("Someday", color: 0x30D158)
        precondition(store.createdTags == ["Someday"] && listed("Someday") && FinderTag.color(for: "Someday") != nil)
        precondition(catalog.registeredURLs(for: "Someday").isEmpty)
        store.flushState()
        precondition(AppStore().createdTags == ["Someday"] && listed("Someday"))
        outcome = await TagActions.replace("Someday", with: "Later", store: store, window: nil)
        precondition(outcome == TagActions.Outcome() && store.createdTags == ["Later"])
        precondition(listed("Later") && !listed("Someday") && store.tagColors["Later"] == 0x30D158)
        await TagActions.replace("Later", with: nil, store: store, window: nil)
        precondition(store.createdTags.isEmpty && !listed("Later"))
        store.createTag("Later", color: nil)
        precondition(listed("Later") && !store.deletedTags.contains("Later") && FinderTag.color(for: "Later") == nil)
        // Taking it off its last file leaves it listed.
        try FinderTag.set(FinderTagDefinition(name: "Later", colorIndex: nil), enabled: true, on: one)
        await catalog.registerURLs([one])
        try FinderTag.set(FinderTagDefinition(name: "Later", colorIndex: nil), enabled: false, on: one)
        await catalog.registerURLs([one])
        precondition(listed("Later"))
        print("PASS: tags made without a file, kept across restart, renamed, deleted and made again")
        print("PASS: tag colours kept in the app only, rename and delete across files, sidebar place and deleted tags returning")
    }

    static func fullDiskAccess() throws {
        let dir = try scratch("access")
        defer { try? FileManager.default.removeItem(at: dir) }
        let readable = dir.appendingPathComponent("open.db").path
        try Data("x".utf8).write(to: URL(fileURLWithPath: readable))
        let missing = dir.appendingPathComponent("missing.db").path
        // Access is on when any file that needs it can be opened.
        precondition(FullDiskAccess.isGranted(probes: [readable]))
        precondition(FullDiskAccess.isGranted(probes: [missing, readable]))
        precondition(!FullDiskAccess.isGranted(probes: [missing]) && !FullDiskAccess.isGranted(probes: []))
        precondition(FullDiskAccess.probes.count >= 2 && FullDiskAccess.probes.allSatisfy { $0.hasPrefix("/") })
        // The first-start screen shows until access is on or the user says "Not Now".
        precondition(FullDiskAccess.shouldAsk(declined: false, granted: false))
        precondition(!FullDiskAccess.shouldAsk(declined: true, granted: false))
        precondition(!FullDiskAccess.shouldAsk(declined: false, granted: true))
        precondition(!FullDiskAccess.shouldAsk(declined: true, granted: true))
        print("PASS: Full Disk Access check and when the first-start screen is shown")
    }

    /// What the inspector lists about a file, and the tags it offers.
    @MainActor static func inspector() throws {
        let dir = try scratch("inspector")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("note.txt")
        try Data(repeating: 65, count: 1234).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: file.path)
        let details = InspectorDetails.read(file)
        precondition(details.size == 1234, "the full size, not the space taken on the disk")
        precondition(details.created != nil && details.modified != nil && details.owner == NSUserName())
        precondition(details.access == .read && !details.locked && details.downloaded == nil)
        try FileInfo.setLocked(true, on: [file])
        let locked = InspectorDetails.read(file).locked
        try FileInfo.setLocked(false, on: [file])
        precondition(locked && InspectorDetails.read(dir).size == nil)
        precondition(InspectorDetails.read(dir.appendingPathComponent("gone")).created == nil)
        precondition(InspectorDetails.duration(0) == nil && InspectorDetails.duration(.nan) == nil && InspectorDetails.duration(0.2) == "0:01")
        precondition(InspectorDetails.duration(65) == "1:05" && InspectorDetails.duration(3725) == "1:02:05")

        let all = ["Work", "Házi", "Homework", "Red"].map { FinderTagDefinition(name: $0, colorIndex: nil) }
        func offered(_ typed: String, _ assigned: [String] = []) -> [String] {
            InspectorTagsSection.suggestions(all, for: typed, assigned: assigned).map(\.name)
        }
        precondition(offered("") == all.map(\.name) && offered("", ["Red"]) == ["Work", "Házi", "Homework"])
        precondition(offered("work") == ["Work", "Homework"] && offered("hazi") == ["Házi"] && offered("x").isEmpty)
        precondition(InspectorTagsSection.tag(named: "red", in: all).name == "Red", "typing a known tag does not make a second one")
        precondition(InspectorTagsSection.tag(named: "Trip", in: all).name == "Trip")
        print("PASS: inspector details, durations and tag suggestions")
    }

    /// The translation files shipped in the app: the same texts in every
    /// language, with the placeholders the code fills in left intact.
    static func translations() throws {
        guard let root = ProcessInfo.processInfo.environment["FINDER_PLUS_ROOT"] else {
            preconditionFailure("FINDER_PLUS_ROOT must point at the project folder")
        }
        let languages = ["hu", "de", "es", "fr", "it", "pt", "pl", "ja", "zh-Hans"]
        let placeholder = try NSRegularExpression(pattern: "%(?:\\d+\\$)?(?:\\.\\d+)?(l{0,2}[@dfs])")
        func placeholders(_ text: String) -> [String] {
            let range = NSRange(text.startIndex..., in: text)
            return placeholder.matches(in: text, range: range).map { (text as NSString).substring(with: $0.range(at: 1)) }.sorted()
        }
        var tables: [String: [String: String]] = [:]
        for language in languages {
            let file = URL(fileURLWithPath: root).appendingPathComponent("Resources/\(language).lproj/Localizable.strings")
            let data = try Data(contentsOf: file)
            guard let table = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String] else {
                preconditionFailure("\(language): not a strings file")
            }
            tables[language] = table
        }
        let reference = Set(tables["hu"]!.keys)
        precondition(reference.count > 100)
        var problems: [String] = []
        for language in languages {
            let table = tables[language]!
            let keys = Set(table.keys)
            for key in reference.subtracting(keys).sorted() { problems.append("\(language): missing \"\(key)\"") }
            for key in keys.subtracting(reference).sorted() { problems.append("\(language): only here \"\(key)\"") }
            for (key, value) in table.sorted(by: { $0.key < $1.key }) {
                if value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { problems.append("\(language): empty \"\(key)\"") }
                if placeholders(key) != placeholders(value) { problems.append("\(language): placeholders differ in \"\(key)\" → \"\(value)\"") }
            }
        }
        // Every text in the code has a translation. Those without words, such as "%@ · %@" or "⌥Space", need none.
        if let texts = ProcessInfo.processInfo.environment["FINDER_PLUS_TEXTS"] {
            let files = try FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: texts), includingPropertiesForKeys: nil)
                .filter { $0.pathExtension == "stringsdata" && !$0.lastPathComponent.contains("RegressionTests") }
            precondition(files.count > 50, "the compiler listed no texts")
            let wordless: Set<String> = ["⌥Space"]
            var used: Set<String> = []
            for file in files {
                let listed = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]
                for entries in (listed?["tables"] as? [String: [[String: Any]]] ?? [:]).values { used.formUnion(entries.compactMap { $0["key"] as? String }) }
            }
            precondition(used.count > 500, "the compiler listed too few texts")
            for key in used.subtracting(reference).subtracting(wordless).sorted() {
                let words = placeholder.stringByReplacingMatches(in: key, range: NSRange(key.startIndex..., in: key), withTemplate: "")
                if words.range(of: "[A-Za-z]{2}", options: .regularExpression) != nil { problems.append("not translated: \"\(key)\"") }
            }
        }
        for variant in AppIconVariant.allCases where !reference.contains(variant.title) { problems.append("app icon name \"\(variant.title)\"") }
        for category in SidebarIcons.categories where !reference.contains(category.title) { problems.append("icon category \"\(category.title)\"") }
        // What macOS shows from Info.plist: permission requests and the name of the file type.
        func plist(_ path: String) throws -> [String: Any] {
            let data = try Data(contentsOf: URL(fileURLWithPath: root).appendingPathComponent("Resources/\(path)"))
            return try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] ?? [:]
        }
        let asked = try plist("Info.plist").keys.filter { $0.hasSuffix("UsageDescription") } + ["Finder Plus Protected Item"]
        for language in languages {
            let table = try plist("\(language).lproj/InfoPlist.strings")
            for key in asked where (table[key] as? String ?? "").isEmpty { problems.append("\(language): InfoPlist.strings lacks \"\(key)\"") }
        }
        if !problems.isEmpty {
            print(problems.joined(separator: "\n"))
            preconditionFailure("\(problems.count) translation problems")
        }
        print("PASS: all nine translation files hold the same \(reference.count) texts, none empty, placeholders intact")
    }
}
