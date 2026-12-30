import Foundation
import AppKit

/// Clipboard, duplicate, alias, new folder with selection, drops between
/// drives, folder merge, Undo/Redo, Trash, archives, locks and permissions.
@main
struct FinderPlusFileOperationsRegressions {
    static let fm = FileManager.default

    @MainActor static func main() async throws {
        let base = fm.temporaryDirectory.appendingPathComponent("finder-plus-operations-" + UUID().uuidString)
        try fm.createDirectory(at: base, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: base) }
        guard let real = realpath(base.path, nil) else { fatalError("no real path") }
        defer { free(real) }
        let root = URL(fileURLWithPath: String(cString: real), isDirectory: true)

        try clipboard(in: folder("clipboard", root))
        try copies(in: folder("copies", root))
        try merge(in: folder("merge", root))
        try redo(in: folder("redo", root))
        try drops(in: folder("drops", root))
        try trash(in: folder("trash", root))
        try cleanSizes(in: folder("clean-sizes", root))
        try finderStore()
        try archives(in: folder("archives", root))
        try attributes(in: folder("attributes", root))
        try folderSets(in: folder("sets", root))
        try await window(in: folder("window", root))
        try await emptySet(in: folder("empty-set", root))
        try await treeSelection(in: folder("tree-selection", root))
    }

    // MARK: Set operations

    static func expect(_ condition: @autoclosure () throws -> Bool, line: UInt = #line) rethrows {
        let holds = try condition()
        precondition(holds, "line \(line)")
    }

    static func folderSets(in root: URL) throws {
        let a = try folder("A", root), b = try folder("B", root), stages = root.appendingPathComponent("stages")
        for side in [a, b] {
            try file("same.txt", side, "same")
            try file("changed.txt", side, "from \(side.lastPathComponent)")   // equal length, other content
            try file(".hidden", side, "h")
            try file(".DS_Store", side, side.path)
            let sub = try folder("Sub", side)
            try file("common.txt", sub, "c")
            try file("only\(side.lastPathComponent).txt", sub, "o")
            _ = try folder("Empty", side)
            try file("in\(side.lastPathComponent)", folder("NameOnly", side))
            try file("exe", folder("Tool.app", side), "e")
            try fm.createSymbolicLink(atPath: side.appendingPathComponent("link").path, withDestinationPath: "same.txt")
        }
        try file("deep.txt", folder("Deep", folder("OnlyA", a)), "d")
        try file("CASE.txt", a, "k"); try file("case.txt", b, "k")
        let before = tree(root)

        // Pastes the result, as Paste and Finder do, and returns the tree.
        func paste(_ operation: FolderSetOperation, _ urls: [URL], _ name: String) throws -> [String: String] {
            let files = try FolderSets.materialize(FolderSets.items(operation, of: urls), in: stages)
            precondition(Set(files.map { $0.lastPathComponent.lowercased() }).count == files.count, "names must not clash")
            let dest = try folder("out-" + name, root)
            defer { try? fm.removeItem(at: dest) }
            _ = try FileOps.copy(files, to: dest)
            return tree(dest).filter { !$0.key.hasSuffix(".DS_Store") }
        }
        let union = try paste(.union, [a, b], "union")
        precondition(union == [
            "same.txt": "same", "changed.txt": "from A", "changed 2.txt": "from B", ".hidden": "h", "link": "same", "CASE.txt": "k",
            "Sub": "/", "Sub/common.txt": "c", "Sub/onlyA.txt": "o", "Sub/onlyB.txt": "o", "Empty": "/",
            "NameOnly": "/", "NameOnly/inA": "x", "NameOnly/inB": "x", "Tool.app": "/", "Tool.app/exe": "e",
            "OnlyA": "/", "OnlyA/Deep": "/", "OnlyA/Deep/deep.txt": "d",
        ], "\(union)")
        let common = try paste(.intersection, [a, b], "intersection")
        precondition(common == [
            "same.txt": "same", ".hidden": "h", "link": "same", "CASE.txt": "k", "Sub": "/", "Sub/common.txt": "c",
            "Empty": "/", "Tool.app": "/", "Tool.app/exe": "e",
        ], "\(common)")
        let onlyA = try paste(.difference, [a, b], "difference")
        precondition(onlyA == [
            "changed.txt": "from A", "Sub": "/", "Sub/onlyA.txt": "o", "NameOnly": "/", "NameOnly/inA": "x",
            "OnlyA": "/", "OnlyA/Deep": "/", "OnlyA/Deep/deep.txt": "d",
        ], "\(onlyA)")
        let onlyB = try paste(.difference, [b, a], "difference-b")
        precondition(onlyB == ["changed.txt": "from B", "Sub": "/", "Sub/onlyB.txt": "o", "NameOnly": "/", "NameOnly/inB": "x"], "\(onlyB)")

        // Flat: every file once, no folders except packages, clashing names numbered.
        let flat = try paste(.flat, [a, b, a.appendingPathComponent("Sub")], "flat")
        precondition(flat == [
            "same.txt": "same", "same 2.txt": "same", "changed.txt": "from A", "changed 2.txt": "from B", ".hidden": "h", ".hidden 2": "h",
            "link": "same", "link 2": "same", "CASE.txt": "k", "case 2.txt": "k", "common.txt": "c", "common 2.txt": "c",
            "onlyA.txt": "o", "onlyB.txt": "o", "inA": "x", "inB": "x", "deep.txt": "d",
            "Tool.app": "/", "Tool.app/exe": "e", "Tool 2.app": "/", "Tool 2.app/exe": "e",
        ], "\(flat)")

        // Three folders, a taken number, and a difference that needs exactly two.
        let c = try folder("C", root)
        try file("same.txt", c, "same"); try file("changed 2.txt", c, "own")
        try expect(paste(.intersection, [a, b, c], "three") == ["same.txt": "same"])
        let three = try paste(.union, [a, b, c], "three-union")
        precondition(three["changed 2.txt"] == "own" && three["changed 3.txt"] == "from B" && three["changed.txt"] == "from A")
        try expect(FolderSets.items(.difference, of: [a, b, c]).isEmpty && FolderSets.items(.difference, of: [a, a]).isEmpty)

        // Whole items are the originals themselves; nothing is copied for them.
        let direct = try FolderSets.items(.difference, of: [a, b]).first { $0.name == "OnlyA" }!
        precondition(direct.children == nil && direct.url.lastPathComponent == "OnlyA")
        try expect(FolderSets.materialize([direct], in: root.appendingPathComponent("unused")) == [direct.url])
        precondition(!exists(root.appendingPathComponent("unused")))

        // Copies for the clipboard go away, locked ones too; recent ones stay.
        let locked = try file("locked.txt", folder("D", root), "l")
        try file("locked.txt", folder("E", root), "l")
        precondition(lchflags(locked.path, UInt32(UF_IMMUTABLE)) == 0)
        try expect(paste(.flat, [root.appendingPathComponent("E"), root.appendingPathComponent("D")], "locked").count == 2)
        lchflags(root.appendingPathComponent("out-locked/locked 2.txt").path, 0)
        try? fm.removeItem(at: root.appendingPathComponent("out-locked"))
        FolderSets.removeStages(olderThan: 3600, in: stages)
        try expect(!names(stages).isEmpty)
        FolderSets.removeStages(olderThan: 0, in: stages)
        try expect(names(stages).isEmpty)
        lchflags(locked.path, 0)

        // Cancelling and unreadable folders give no partial result.
        let flag = CancellationFlag(); flag.cancel()
        do { _ = try FolderSets.items(.union, of: [a, b], progress: .init(cancelFlag: flag)); preconditionFailure("not cancelled") }
        catch FileOpsError.cancelled {}
        let closed = try folder("Closed", c)
        chmod(closed.path, 0)
        do { _ = try FolderSets.items(.flat, of: [c]); preconditionFailure("unreadable folder skipped silently") } catch {}
        chmod(closed.path, 0o700)

        for name in ["C", "D", "E", "stages"] { try fm.removeItem(at: root.appendingPathComponent(name)) }
        precondition(tree(root) == before, "the folders themselves stay as they were")
        print("PASS: union, intersection, difference and flat copy of folders, pasted trees, name clashes, links, packages, cancelling and clean-up")
    }

    /// In the tree view a folder and its contents can be selected together.
    @MainActor static func treeSelection(in root: URL) async throws {
        let a = try folder("A", root), target = try folder("T", root)
        try file("in.txt", a); try file("b.txt", root)
        let state = WindowState(initialDirectory: root)
        func settle(_ done: () -> Bool) async {
            for _ in 0..<400 where !done() { try? await Task.sleep(nanoseconds: 10_000_000) }
            precondition(done(), "timed out")
        }
        state.selection = .folder(root.path)
        let browser = state.focusedBrowser
        browser.viewMode = .tree
        await settle { browser.treeRows.count == 3 }
        browser.setExpanded(browser.treeRows[0].id, true)
        await settle { browser.treeRows.count == 4 }
        browser.selectAll()
        precondition(browser.selection.count == 4, "nested rows are selected too")
        let clicked = browser.treeRows[1].id
        precondition(browser.targets(clicked: clicked) == browser.treeRows.map(\.id))
        let paths = { (urls: [URL]) in urls.map(\.lastPathComponent) }
        precondition(paths(FileOps.withoutNested(browser.treeRows.map(\.id))) == ["A", "T", "b.txt"])
        precondition(paths(FileOps.withoutNested([a, root.appendingPathComponent("A2")])) == ["A", "A2"])
        // Without that, moving the folder first would make its file go missing.
        state.drop([a, clicked, root.appendingPathComponent("b.txt")], onto: target, forceMove: true)
        await settle { state.undoSteps.count == 1 }
        precondition(state.errorMessage == nil && tree(target) == ["A": "/", "A/in.txt": "x", "b.txt": "x"])
        print("PASS: tree view Select All, and a folder selected with its contents moves once")
    }

    /// With no result the clipboard keeps what it holds.
    @MainActor static func emptySet(in root: URL) async throws {
        let a = try folder("a", root), b = try folder("b", root)
        try file("one", a)
        let state = WindowState(initialDirectory: root), count = NSPasteboard.general.changeCount
        state.copyFolderSet(.intersection, of: [a, b])
        for _ in 0..<200 where state.statusMessage == nil { try await Task.sleep(nanoseconds: 20_000_000) }
        precondition(state.statusMessage != nil && state.errorMessage == nil && state.transferProgress == nil)
        precondition(NSPasteboard.general.changeCount == count)
        print("PASS: an empty set result leaves the clipboard alone")
    }

    // MARK: Helpers

    @discardableResult
    static func folder(_ name: String, _ parent: URL) throws -> URL {
        let url = parent.appendingPathComponent(name, isDirectory: true)
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    @discardableResult
    static func file(_ name: String, _ parent: URL, _ text: String = "x") throws -> URL {
        let url = parent.appendingPathComponent(name)
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }
    static func text(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }
    static func exists(_ url: URL) -> Bool { FileOps.itemExists(url) }
    static func names(_ dir: URL) throws -> [String] { try fm.contentsOfDirectory(atPath: dir.path).sorted() }
    /// Every file below a folder with its text, to compare whole trees.
    static func tree(_ dir: URL) -> [String: String] {
        var found: [String: String] = [:]
        for case let path as String in fm.enumerator(atPath: dir.path)! {
            found[path] = text(dir.appendingPathComponent(path)) ?? "/"
        }
        return found
    }
    /// A stand-in Trash, so the tests never touch the real one.
    static func bin(_ dir: URL) -> (URL) throws -> URL {
        { url in
            let dest = dir.appendingPathComponent(UUID().uuidString)
            try fm.moveItem(at: url, to: dest)
            return dest
        }
    }

    // MARK: Tests

    static func clipboard(in dir: URL) throws {
        let board = NSPasteboard(name: .init("finder-plus-test-" + UUID().uuidString))
        defer { board.releaseGlobally() }
        let a = try file("á file.txt", dir), b = try file("b.txt", dir)
        precondition(FileClipboard.read(from: board) == nil)
        FileClipboard.write([a, b], cut: false, to: board)
        let copied = FileClipboard.read(from: board)!
        precondition(copied.urls.map(\.path) == [a.path, b.path] && !copied.cut)
        // What Finder and other apps look for.
        precondition(board.pasteboardItems?.count == 2 && board.types?.contains(.fileURL) == true)
        FileClipboard.write([a, b], cut: true, to: board)
        precondition(FileClipboard.read(from: board)?.cut == true && FileClipboard.read(from: board)?.urls.count == 2)
        FileClipboard.clearCut([a], in: board)
        precondition(FileClipboard.read(from: board) != nil, "moving other files leaves the clipboard alone")
        FileClipboard.clearCut([b, a], in: board)
        precondition(FileClipboard.read(from: board) == nil)
        FileClipboard.write([a], cut: false, to: board)
        FileClipboard.clearCut([a], in: board)
        precondition(FileClipboard.read(from: board) != nil, "copied files can be pasted again")
        board.clearContents()
        board.writeObjects([URL(string: "https://example.invalid")! as NSURL])
        precondition(FileClipboard.read(from: board) == nil, "web links are not files")
        print("PASS: files on the system clipboard, cut marker, clearing after a move, web links ignored")
    }

    static func copies(in dir: URL) throws {
        let report = try file("Report.final.txt", dir, "r"), plain = try file("README", dir), project = try folder("v1.2", dir)
        try file("inside", project)
        let first = try FileOps.duplicate([report, plain, project]).map(\.to.lastPathComponent)
        precondition(first == ["Report.final copy.txt", "README copy", "v1.2 copy"], "\(first)")
        let second = try FileOps.duplicate([report])
        precondition(second[0].to.lastPathComponent == "Report.final copy 2.txt" && text(second[0].to) == "r")
        precondition(text(dir.appendingPathComponent("v1.2 copy/inside")) == "x")

        let aliases = try FileOps.makeAliases([report, project])
        precondition(aliases.map(\.to.lastPathComponent) == ["Report.final alias.txt", "v1.2 alias"])
        let moved = dir.appendingPathComponent("moved")
        try fm.moveItem(at: project, to: moved)
        precondition(FileOps.aliasTarget(aliases[1].to)?.standardizedFileURL.path == moved.standardizedFileURL.path, "an alias follows its item")
        precondition(FileOps.aliasTarget(report) == nil)

        let created = try FileOps.newFile(in: dir, named: "untitled.txt"), again = try FileOps.newFile(in: dir, named: "untitled.txt")
        precondition(created.to != again.to && text(created.to) == "" && exists(again.to))

        let set = try folder("set", dir)
        let one = try file("1", set), two = try file("2", set), other = try file("3", set)
        let trashDir = try folder("bin", dir)
        let journal = try FileOps.newFolder(containing: [one, two], named: "New")
        precondition(journal.itemCount == 2)
        let after = try names(set), within = try names(set.appendingPathComponent("New"))
        precondition(after == ["3", "New"] && within == ["1", "2"])
        try FileOps.undo(journal, moveToTrash: bin(trashDir))
        let restored = try names(set)
        precondition(restored == ["1", "2", "3"] && exists(other))
        print("PASS: Duplicate and alias names, aliases follow moves, new files, New Folder with Selection and its Undo")
    }

    static func merge(in dir: URL) throws {
        let toBin = bin(try folder("bin", dir))
        func setUp(_ name: String) throws -> (source: URL, target: URL, from: URL, to: URL) {
            let from = try folder(name + "/from", dir), to = try folder(name + "/to", dir)
            let source = try folder("Photos", from), target = try folder("Photos", to)
            try file("new.jpg", source, "new"); try file("same.jpg", source, "theirs"); try file(".DS_Store", source, "s")
            try file("deep.jpg", folder("2025", source), "deep"); try file("only.jpg", folder("2026", source), "only")
            try file("old.jpg", target, "old"); try file("same.jpg", target, "mine"); try file(".DS_Store", target, "t")
            try file("kept.jpg", folder("2025", target), "kept")
            return (source, target, from, to)
        }
        for move in [true, false] {
            for resolution in ConflictResolution.allCases {
                let s = try setUp("\(move)-\(resolution)")
                let before = tree(s.from.deletingLastPathComponent())
                let clash = FileOps.mergeClashes([s.source], destination: s.to)
                precondition(clash.map(\.lastPathComponent) == ["same.jpg"], "only real clashes are asked about: \(clash)")
                precondition(FileOps.canMerge([s.source], into: s.to))
                let journal = move
                    ? try FileOps.move([s.source], to: s.to, resolution: resolution, merge: true, moveToTrash: toBin)
                    : try FileOps.copy([s.source], to: s.to, resolution: resolution, merge: true, moveToTrash: toBin)
                let merged = tree(s.target)
                precondition(merged["new.jpg"] == "new" && merged["old.jpg"] == "old" && merged["2025/deep.jpg"] == "deep"
                             && merged["2025/kept.jpg"] == "kept" && merged["2026/only.jpg"] == "only" && merged[".DS_Store"] == "t")
                switch resolution {
                case .replace: precondition(merged["same.jpg"] == "theirs" && merged["same 2.jpg"] == nil)
                case .keepBoth: precondition(merged["same.jpg"] == "mine" && merged["same 2.jpg"] == "theirs")
                case .skip: precondition(merged["same.jpg"] == "mine" && merged["same 2.jpg"] == nil)
                }
                // Moving everything leaves no empty folder; a skipped file keeps its place.
                precondition(exists(s.source) == (!move || resolution == .skip))
                if move, resolution == .skip { precondition(text(s.source.appendingPathComponent("same.jpg")) == "theirs") }
                try FileOps.undo(journal, moveToTrash: toBin)
                precondition(tree(s.from.deletingLastPathComponent()) == before, "Undo restores both folders exactly")
            }
        }
        // A file and a folder of one name can't be merged, nor can packages.
        let odd = try setUp("odd")
        let thing = try file("Thing", odd.from); try folder("Thing", odd.to)
        let app = try folder("Tool.app", odd.from); try folder("Tool.app", odd.to)
        precondition(!FileOps.canMerge([thing, app], into: odd.to))
        precondition(Set(FileOps.mergeClashes([thing, app], destination: odd.to)) == [thing, app])
        print("PASS: merging folders by move and copy with every answer, clashes found first, exact Undo, packages kept whole")
    }

    static func redo(in dir: URL) throws {
        let toBin = bin(try folder("bin", dir))
        let work = try folder("work", dir), target = try folder("target", dir)
        let a = try file("a", work, "new"); try file("a", target, "old")
        let start = tree(dir)
        var journal = try FileOps.move([a], to: target, resolution: .replace, moveToTrash: toBin)
        let made = try FileOps.newFolder(in: target, named: "Made")
        journal.append(FileJournalEntry(from: made, to: made, kind: .created))
        journal += try FileOps.duplicate([made])
        let end = (tree(work), tree(target))
        for _ in 0..<3 {
            let redo = try FileOps.undo(journal, moveToTrash: toBin)
            precondition(tree(work) == ["a": "new"] && tree(target) == ["a": "old"] && redo.count == journal.count)
            journal = try FileOps.redo(redo, moveToTrash: toBin)
            precondition(tree(work) == end.0 && tree(target) == end.1)
        }
        // Redo never overwrites something new, and can continue afterwards.
        let undone = try FileOps.undo(journal, moveToTrash: toBin)
        precondition(tree(dir).filter { !$0.key.hasPrefix("bin") } == start.filter { !$0.key.hasPrefix("bin") })
        let blocker = try file("Made", target, "blocker")
        do {
            _ = try FileOps.redo(undone, moveToTrash: toBin)
            preconditionFailure("Expected a blocked Redo")
        } catch let partial as RedoBatchError {
            precondition(text(blocker) == "blocker" && partial.journal.count == 2 && partial.remaining.count == 2)
            try fm.removeItem(at: blocker)
            _ = try FileOps.redo(partial.remaining, moveToTrash: toBin)
        }
        precondition(tree(target) == end.1)
        print("PASS: repeated Undo and Redo of replace, move, new folder and copy; blocked Redo keeps the rest")
    }

    static func drops(in dir: URL) throws {
        let item = try file("item", dir)
        // The device file system stands in for another drive.
        let other = URL(fileURLWithPath: "/dev", isDirectory: true)
        precondition(!FileOps.dropCopies([item], to: dir, option: false, command: false), "same drive: move")
        precondition(FileOps.dropCopies([item], to: dir, option: true, command: false), "⌥ copies")
        precondition(FileOps.dropCopies([item], to: other, option: false, command: false), "another drive: copy")
        precondition(!FileOps.dropCopies([item], to: other, option: false, command: true), "⌘ moves")
        print("PASS: drops move within a drive, copy to another, ⌥ copies and ⌘ moves")
    }

    static func trash(in dir: URL) throws {
        let trash = try folder("Trash", dir), home = try folder("home", dir)
        let store = dir.appendingPathComponent("support/origins.json")
        let records = TrashOrigins(file: store)
        func toss(_ url: URL) throws -> URL {
            let dest = trash.appendingPathComponent(url.lastPathComponent)
            try fm.moveItem(at: url, to: dest)
            records.record(original: url, trashed: dest)
            return dest
        }
        let a = try file("a.txt", home, "a"), b = try file("b.txt", home, "b")
        let trashedA = try toss(a), trashedB = try toss(b)
        try file("b.txt", home, "newer")
        // Records survive a restart, and the item keeps its number if its name was taken.
        // They are written a moment after a batch, or when the app quits.
        records.flush()
        let journal = try FileOps.putBack([trashedA, trashedB], records: TrashOrigins(file: store))
        precondition(text(a) == "a" && text(b) == "newer" && text(home.appendingPathComponent("b 2.txt")) == "b")
        try FileOps.undo(journal)
        precondition(exists(trashedA) && exists(trashedB))

        // Another item under the same Trash name is not mistaken for the old one.
        try fm.moveItem(at: trashedA, to: dir.appendingPathComponent("elsewhere"))
        let impostor = try file("a.txt", trash, "impostor")
        precondition(records.original(of: impostor) == nil && records.original(of: trashedB)?.path == b.path)
        do { _ = try FileOps.putBack([try file("unknown", trash)], records: records); preconditionFailure("Expected unknown origin") }
        catch FileOpsError.originUnknown(let name) { precondition(name == "unknown") }

        let gone = try folder("gone", home), c = try file("c", gone), trashedC = try toss(c)
        try fm.removeItem(at: gone)
        do { _ = try FileOps.putBack([trashedC], records: records); preconditionFailure("Expected missing folder") }
        catch FileOpsError.originMissing { precondition(exists(trashedC)) }

        // Finder's own record is used for items this app did not trash.
        let finder = ["report 2.pdf": FinderPutBack.Origin(folder: String(home.path.dropFirst()) + "/", name: "report.pdf"),
                      "evil": FinderPutBack.Origin(folder: "Users/../etc/", name: "evil")]
        let where_ = FileOps.originalLocation(of: trash.appendingPathComponent("report 2.pdf"), records: records, finder: finder)
        precondition(where_?.path == home.appendingPathComponent("report.pdf").path)
        precondition(FileOps.originalLocation(of: trash.appendingPathComponent("evil"), records: records, finder: finder) == nil)

        // Emptying deletes what was confirmed, keeps later arrivals and reports locked items.
        let locked = try file("locked", trash)
        try file(".DS_Store", trash)
        try FileInfo.setLocked(true, on: [locked])
        let confirmed = FileOps.trashContents([trash])!
        precondition(!confirmed.contains { $0.lastPathComponent == ".DS_Store" } && confirmed.count > 3)
        let late = try file("late", trash)
        let result = FileOps.deleteForever(confirmed)
        try FileInfo.setLocked(false, on: [locked])
        precondition(exists(late) && result.deleted + result.failed.count == confirmed.count)
        precondition(result.failed.isEmpty || result.failed == ["locked"])
        precondition(FileOps.trashContents([dir.appendingPathComponent("missing")]) == nil)
        print("PASS: Put Back with name clashes, unknown and missing folders, Finder records, and Empty Trash limits")
    }

    /// A minimal `.DS_Store` with a two-level tree, built by hand.
    static func finderStore() throws {
        func be(_ value: Int) -> [UInt8] { (0..<4).map { UInt8(truncatingIfNeeded: value >> (24 - $0 * 8)) } }
        func utf(_ text: String) -> [UInt8] { be(text.utf16.count) + text.utf16.flatMap { [UInt8($0 >> 8), UInt8($0 & 255)] } }
        func rec(_ name: String, _ key: String, _ type: String, _ value: [UInt8]) -> [UInt8] { utf(name) + Array(key.utf8) + Array(type.utf8) + value }
        let leaf = be(0) + be(3) + rec("á.txt", "Iloc", "blob", be(16) + [UInt8](repeating: 1, count: 16))
            + rec("á.txt", "ptbL", "ustr", utf("Users/me/Docs/")) + rec("á.txt", "ptbN", "ustr", utf("á.txt"))
        let right = be(0) + be(1) + rec("z 2", "ptbN", "ustr", utf("z"))
        // Internal node: last child, count, then child + record pairs.
        let inner = be(4) + be(1) + be(3) + rec("m", "ptbL", "ustr", utf("Users/me/"))
        let tree = be(2) + be(1) + be(5) + be(3) + be(0x1000)
        let offsets = [0x800, 0x20, 0x1000, 0x1400, 0x1800]
        let root = be(5) + be(0) + offsets.map { $0 | 10 }.flatMap(be) + [UInt8](repeating: 0, count: (256 - 5) * 4)
            + be(1) + [4] + Array("DSDB".utf8) + be(1)
        var bytes = [UInt8](repeating: 0, count: 0x1C04)
        func put(_ data: [UInt8], _ offset: Int) { bytes.replaceSubrange(offset + 4..<offset + 4 + data.count, with: data) }
        bytes.replaceSubrange(0..<4, with: be(1))
        put(Array("Bud1".utf8) + be(0x800) + be(0x800) + be(0x800), 0)
        for (data, offset) in zip([root, tree, inner, leaf, right], offsets) { put(data, offset) }
        let found = FinderPutBack.origins(in: bytes)
        precondition(found == ["á.txt": .init(folder: "Users/me/Docs/", name: "á.txt"), "m": .init(folder: "Users/me/", name: nil),
                               "z 2": .init(folder: nil, name: "z")], "\(found)")
        // Damaged files read as “unknown”, never as a crash or endless loop.
        precondition(FinderPutBack.origins(in: []).isEmpty && FinderPutBack.origins(in: Array(bytes.prefix(40))).isEmpty)
        var random = SystemRandomNumberGenerator()
        for _ in 0..<3_000 {
            var damaged = bytes
            for _ in 0..<6 { damaged[[0x804, 0x24, 0x1004, 0x1404, 0].randomElement(using: &random)! + Int.random(in: 0..<60, using: &random)] = UInt8.random(in: 0...255, using: &random) }
            _ = FinderPutBack.origins(in: damaged)
        }
        print("PASS: Finder's put-back records read from a tree, damaged stores ignored")
    }

    static func archives(in dir: URL) throws {
        let one = try file("Árvíz 1.txt", dir, "1"), two = try folder("two", dir)
        try file("inner.txt", two, "2")
        let zip = try FileOps.compress([one, two])
        precondition(zip.count == 1 && zip[0].lastPathComponent == "Archive.zip")
        let listed = try FileOps.archiveContents(zip[0])
        precondition(listed.contains { $0.precomposedStringWithCanonicalMapping == "Árvíz 1.txt" } && listed.contains("two/inner.txt"), "\(listed)")
        let out = try FileOps.extract(zip[0])
        precondition(tree(out).values.sorted() == ["/", "1", "2"] && out.lastPathComponent == "Archive")
        precondition(text(out.appendingPathComponent("Árvíz 1.txt")) == "1")
        let second = try FileOps.compress([one, two])
        precondition(second[0].lastPathComponent == "Archive 2.zip")

        let quarantine = Data("0081;00000000;FinderPlusTest;00000000-0000-0000-0000-000000000000".utf8)
        for (name, options) in [("a.tar", ["-cf"]), ("b.tar.gz", ["-czf"]), ("c.tgz", ["-czf"]), ("d.tar.bz2", ["-cjf"]),
                                ("e.tar.xz", ["-cJf"]), ("f.7z", ["--format", "7zip", "-cf"])] {
            let archive = dir.appendingPathComponent(name)
            let made = Shell.run("/usr/bin/tar", options + [archive.path, "-C", dir.path, "two"])
            precondition(made != nil, name)
            try ArchiveQuarantine.apply(quarantine, to: archive)
            let contents = try FileOps.archiveContents(archive)
            precondition(contents.contains("two/inner.txt"), "\(name): \(contents)")
            let output = try FileOps.extract(archive)
            precondition(output.lastPathComponent == String(name.prefix(1)) && text(output.appendingPathComponent("two/inner.txt")) == "2", name)
            let mark = try ArchiveQuarantine.read(from: output.appendingPathComponent("two/inner.txt"))
            precondition(mark != nil, "\(name): quarantine is passed on")
        }
        for tool in ["gzip", "bzip2"] {
            let note = try file("note-\(tool).txt", dir, "packed")
            _ = Shell.run("/usr/bin/" + tool, [note.path])
            let packed = dir.appendingPathComponent(note.lastPathComponent + (tool == "gzip" ? ".gz" : ".bz2"))
            let output = try FileOps.extract(packed)
            precondition(output == note && text(note) == "packed" && exists(packed))
        }
        // A broken archive fails cleanly and leaves nothing behind.
        let before = try names(dir)
        for name in ["bad.zip", "bad.7z", "bad.gz"] {
            let bad = try file(name, dir, "not an archive")
            do { _ = try FileOps.extract(bad); preconditionFailure(name) } catch FileOpsError.archiveFailed {}
            do { _ = try FileOps.archiveContents(bad); precondition(name == "bad.gz") } catch FileOpsError.archiveFailed {}
            try fm.removeItem(at: bad)
        }
        let after = try names(dir)
        precondition(before == after)
        precondition(ArchiveFormat.detect(URL(fileURLWithPath: "/x/.zip")) == nil && !ArchiveFormat.isArchive(one))

        // An archive can't write outside its own folder.
        let script = "import io,tarfile\nt=tarfile.open(r'\(dir.path)/evil.tar','w')\n"
            + "i=tarfile.TarInfo('../escaped.txt');i.size=1;t.addfile(i,io.BytesIO(b'e'))\nt.close()"
        if Shell.run("/usr/bin/python3", ["-c", script]) != nil {
            _ = try? FileOps.extract(dir.appendingPathComponent("evil.tar"))
            let escaped = fm.enumerator(atPath: dir.path)!.compactMap { $0 as? String }.filter { $0.hasSuffix("escaped.txt") }
            precondition(escaped.isEmpty)
        }
        print("PASS: one ZIP for a selection, tar, tgz, bz2, xz, 7z and gz with accents and quarantine, listings, broken and hostile archives")
    }

    /// Only reads what the scan lists; nothing is cleaned.
    static func cleanSizes(in dir: URL) throws {
        let content = String(repeating: "x", count: 10_000)
        let loose = try file("loose.txt", dir, content)
        precondition(FileOps.directorySize(loose) >= 10_000, "A file has a size of its own")
        try fm.createSymbolicLink(at: dir.appendingPathComponent("link"), withDestinationURL: loose)
        precondition(FileOps.directorySize(dir.appendingPathComponent("link")) == 0, "A link takes no space")
        let sub = try folder("sub", dir)
        try file("inside.txt", sub, content)
        precondition(FileOps.directorySize(sub) >= 10_000 && FileOps.directorySize(dir.appendingPathComponent("missing")) == 0)

        guard let fake = ProcessInfo.processInfo.environment["CFFIXED_USER_HOME"] else { fatalError("run through the script: this needs a home of its own") }
        let home = fm.homeDirectoryForCurrentUser
        precondition(home.standardizedFileURL.path == URL(fileURLWithPath: fake).standardizedFileURL.path)
        let trash = home.appendingPathComponent(".Trash"), mail = home.appendingPathComponent("Library/Mail Downloads")
        for folder in [trash, mail] {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            try file("loose.txt", folder, content)
        }
        defer { for folder in [trash, mail] { try? fm.removeItem(at: folder) } }
        let found = CleanScanner.scan()
        for id in ["trash", "mail"] {
            let category = found.first { $0.id == id }
            precondition((category?.size ?? 0) >= 10_000 && category?.urls.count == 1, "\(id) with only a loose file")
        }
        print("PASS: loose files count in folder sizes and in Smart Clean's Trash and Mail categories")
    }

    static func attributes(in dir: URL) throws {
        let doc = try file("doc.txt", dir), tool = try file("tool.sh", dir), sub = try folder("sub", dir), deep = try file("deep", sub)
        try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: doc.path)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
        func mode(_ url: URL) -> Int { ((try? fm.attributesOfItem(atPath: url.path))?[.posixPermissions] as? NSNumber)?.intValue ?? -1 }
        var info = FileInfo.read([doc, tool])
        precondition(info.access == [.owner: .readWrite, .group: .read, .everyone: .read] && info.locked == false && info.canChange)
        try FileInfo.setAccess(.none, for: .everyone, on: [doc, tool])
        try FileInfo.setAccess(.readWrite, for: .group, on: [doc])
        precondition(mode(doc) == 0o660 && mode(tool) == 0o751)
        info = FileInfo.read([doc, tool])
        precondition(info.access[.group] == nil && info.access[.everyone] == FileAccess.none, "mixed values are not shown as one")

        // Links inside a folder never carry a change to what they point at.
        let outside = try file("outside", dir)
        try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: outside.path)
        try fm.createSymbolicLink(at: sub.appendingPathComponent("link"), withDestinationURL: outside)
        let enclosed = FileInfo.enclosedItems([sub])
        precondition(enclosed.count == 2)
        try FileInfo.setAccess(.none, for: .everyone, on: [sub] + enclosed)
        precondition(mode(sub) & 7 == 0 && mode(deep) & 7 == 0 && mode(outside) == 0o644)
        try FileInfo.setAccess(.read, for: .everyone, on: [sub])
        precondition(mode(sub) & 7 == 5, "a readable folder can also be opened")

        try FileInfo.setLocked(true, on: [doc])
        precondition(FileInfo.read([doc]).locked == true && FileInfo.read([doc, tool]).locked == nil)
        var failed = false
        do { _ = try FileOps.rename(doc, to: "other") } catch { failed = true }
        precondition(failed && exists(doc))
        try FileInfo.setLocked(false, on: [doc])
        precondition(FileInfo.read([doc]).locked == false)

        let sized = try file("sized", sub, "12345")
        let measured = FileInfo.measure([sub, sized])!
        precondition(measured.count == 5 && measured.size == 11, "\(measured)")
        let hash = try FileInfo.sha256(file("abc", dir, "abc"))
        precondition(hash == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        print("PASS: permissions per class, mixed values, links untouched, lock and unlock, sizes and SHA-256")
    }

    @MainActor static func window(in dir: URL) async throws {
        let state = WindowState(initialDirectory: dir)
        func settle(_ done: () -> Bool) async {
            for _ in 0..<400 where !done() { try? await Task.sleep(nanoseconds: 10_000_000) }
            precondition(done(), "timed out")
        }
        let a = try file("a.txt", dir), b = try file("b.txt", dir)
        state.selection = .folder(dir.path)
        await state.focusedBrowser.reload()
        state.rename(a, to: "c.txt")
        await settle { state.undoSteps.count == 1 }
        state.newFolder(in: dir, named: "Made")
        await settle { state.undoSteps.count == 2 }
        await settle { state.focusedBrowser.selection.map(\.lastPathComponent) == ["Made"] }
        let c = dir.appendingPathComponent("c.txt"), made = dir.appendingPathComponent("Made")
        state.drop([b], onto: made, forceMove: false)
        await settle { state.undoSteps.count == 3 && exists(made.appendingPathComponent("b.txt")) }
        // Newest first; the new folder would go to the real Trash, so stop before it.
        state.undoLast()
        await settle { state.redoSteps.count == 1 && exists(b) }
        state.redoLast()
        await settle { state.undoSteps.count == 3 && exists(made.appendingPathComponent("b.txt")) && state.redoSteps.isEmpty }
        state.undoLast()
        await settle { state.redoSteps.count == 1 && exists(b) }
        await state.reloadAllPanes()
        // A new action ends the redo history.
        state.rename(c, to: "d.txt")
        await settle { state.undoSteps.count == 3 }
        precondition(state.redoSteps.isEmpty && !state.canRedo && state.canUndo)

        await state.reloadAllPanes()
        let browser = state.focusedBrowser
        browser.selectAll()
        precondition(browser.selection.count == browser.items.count && browser.items.count == 3)
        precondition(browser.targets(clicked: browser.items[1].url) == browser.items.map(\.url), "a selected item stands for the selection")
        browser.selection = [browser.items[0].url]
        precondition(browser.targets(clicked: browser.items[1].url) == [browser.items[1].url])
        print("PASS: window Undo and Redo over several steps, new items selected, Select All and multi-item targets")
    }
}
