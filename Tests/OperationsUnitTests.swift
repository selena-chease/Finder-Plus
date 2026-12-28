import Foundation

/// File operations, archives, batch rename and sync. Case IDs: Tests/Plans/1-unit-testing.md
@main struct OperationsUnitTests {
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
    static func names(_ dir: URL) -> [String] { ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []).sorted() }
    /// Every path below a folder with its text, to compare whole trees.
    static func tree(_ dir: URL) -> [String: String] {
        Dictionary(uniqueKeysWithValues: ((try? fm.subpathsOfDirectory(atPath: dir.path)) ?? [])
            .map { ($0, text(dir.appendingPathComponent($0)) ?? "/") })
    }
    /// A stand-in Trash: the real one is never touched.
    static func bin(_ dir: URL) -> (URL) throws -> URL {
        { url in
            let dest = dir.appendingPathComponent(UUID().uuidString)
            try fm.moveItem(at: url, to: dest)
            return dest
        }
    }
    static func isInvalidName(_ error: Error?) -> Bool {
        if case FileOpsError.invalidName? = error { return true }
        return false
    }
    static func isExisting(_ error: Error?, _ name: String) -> Bool {
        if case FileOpsError.destinationExists(name)? = error { return true }
        return false
    }

    static func main() throws {
        L10n.setActive(language: "en")
        let root = try Unit.scratch("operations")
        try naming(in: folder("naming", in: root))
        try archives(in: folder("archives", in: root))
        try transfers(in: folder("transfers", in: root))
        try undoAndRedo(in: folder("undo", in: root))
        try batchRename(in: folder("rename", in: root))
        try sync(in: folder("sync", in: root))
        try fm.removeItem(at: root)
        Unit.finish()
    }

    static func naming(in root: URL) throws {
        let a = try folder("a", in: root), b = try folder("b", in: root)
        func unique(_ name: String) -> String {
            FileOps.uniqueDestination(for: a.appendingPathComponent(name), in: a).lastPathComponent
        }
        let r = try file("r.txt", in: a, "r")
        Unit.check("FO-01", unique("new.txt") == "new.txt", unique("new.txt"))
        Unit.check("FO-02", unique("r.txt") == "r 2.txt", unique("r.txt"))
        let r2 = try file("r 2.txt", in: a, "r2")
        Unit.check("FO-03", unique("r.txt") == "r 3.txt", unique("r.txt"))
        _ = try folder("Folder", in: a)
        Unit.check("FO-04", unique("Folder") == "Folder 2", unique("Folder"))
        _ = try folder("Trip v1.2", in: a)
        Unit.check("FO-05", unique("Trip v1.2") == "Trip v1.2 2", unique("Trip v1.2"))
        // A folder in the way doesn't change how a file is numbered.
        _ = try folder("made.txt", in: a)
        let created = try FileOps.newFile(in: a, named: "made.txt").to.lastPathComponent
        Unit.check("FO-05 file blocked by a folder", created == "made 2.txt", created)

        try file("r.txt", in: b)
        let clashes = FileOps.detectConflicts(urls: [r, r2], destination: b).map(\.lastPathComponent)
        Unit.check("FO-06", clashes == ["r.txt"], clashes)
        Unit.check("FO-07", FileOps.detectConflicts(urls: [r], destination: a).isEmpty)

        let before = names(a)
        for bad in ["", "   ", "a/b", "a:b"] {
            Unit.check("FO-08 rename to '\(bad)'", isInvalidName(Unit.error { _ = try FileOps.rename(r, to: bad) }))
            Unit.check("FO-08 new folder '\(bad)'", isInvalidName(Unit.error { _ = try FileOps.newFolder(in: a, named: bad) }))
        }
        Unit.check("FO-08 nothing changed", names(a) == before, names(a))
        Unit.check("FO-09", isExisting(Unit.error { _ = try FileOps.rename(r, to: "r 2.txt") }, "r 2.txt")
            && text(r) == "r" && text(r2) == "r2")
        _ = try FileOps.rename(r2, to: "R 2.TXT")
        Unit.check("FO-10", names(a).contains("R 2.TXT") && !names(a).contains("r 2.txt"), names(a))
        let trimmed = try FileOps.rename(r, to: "  z.txt "), made = try FileOps.newFolder(in: a, named: " New ")
        Unit.check("FO-11", trimmed.lastPathComponent == "z.txt" && made.lastPathComponent == "New", [trimmed, made])
        Unit.check("FO-12", isExisting(Unit.error { _ = try FileOps.newFolder(in: a, named: "New") }, "New"))

        let dotted = try folder("Trip v1.2", in: folder("copies", in: root))
        let copies = try FileOps.duplicate([dotted, dotted]).map(\.to.lastPathComponent)
        Unit.check("FO-26", copies == ["Trip v1.2 copy", "Trip v1.2 copy 2"], copies)
        let nested = FileOps.withoutNested(["/p/a/b", "/p/a", "/p/ab"].map { URL(fileURLWithPath: $0) }).map(\.path)
        Unit.check("FO-27", nested == ["/p/a", "/p/ab"], nested)
    }

    static func archives(in root: URL) throws {
        let data = try folder("Data", in: root)
        try file("árvíz 🔍.txt", in: data, "héllo")
        let zip = try FileOps.compress([data]), out = try FileOps.extract(zip[0])
        Unit.check("FO-13", zip.map(\.lastPathComponent) == ["Data.zip"] && out.lastPathComponent == "Data 2"
            && text(out.appendingPathComponent("Data/árvíz 🔍.txt")) == "héllo", tree(out))
        let dotted = try folder("Trip v1.2", in: root)
        try file("a", in: dotted)
        let dottedZip = try FileOps.compress([dotted])[0].lastPathComponent
        Unit.check("FO-14", dottedZip == "Trip v1.2.zip", dottedZip)
        let again = try FileOps.extract(root.appendingPathComponent(dottedZip)).lastPathComponent
        Unit.check("FO-14 extract beside the original", again == "Trip v1.2 2", again)
        let plain = try FileOps.compress([file("notes.txt", in: dotted)])[0].lastPathComponent
        Unit.check("FO-14 files lose their extension", plain == "notes.zip", plain)

        let bad = try file("bad.zip", in: root, "not a zip"), before = names(root)
        Unit.check("FO-15", Unit.error { _ = try FileOps.extract(bad) } != nil && names(root) == before, names(root))

        let sized = try folder("size", in: root)
        try Data(count: 10_000).write(to: sized.appendingPathComponent("f"))
        Unit.check("FO-16", FileOps.directorySize(root.appendingPathComponent("missing")) == 0
            && FileOps.directorySize(sized) >= 10_000, FileOps.directorySize(sized))

        let found = ["a.tar.gz", "A.ZIP", "a.gz", "a.v1.7z", ".zip", "a.rar", "a.tar.bz2"].map { name in
            ArchiveFormat.detect(root.appendingPathComponent(name)).map { "\($0.format) \($0.base)" } ?? "none"
        }
        Unit.check("FO-24", found == ["tar a", "zip A", "gzip a", "tar a.v1", "none", "none", "tar a"], found)

        let one = try file("x.txt", in: folder("one", in: root), "1"), two = try file("x.txt", in: folder("two", in: root), "2")
        let both = try FileOps.compress([one, two]), unpacked = try FileOps.extract(both[0])
        let files = tree(unpacked).filter { $0.value != "/" }
        Unit.check("FO-25", both.map(\.lastPathComponent) == ["Archive.zip"]
            && Set(files.map { ($0.key as NSString).lastPathComponent }) == ["x.txt", "x 2.txt"]
            && Set(files.values) == ["1", "2"], files)
    }

    static func transfers(in root: URL) throws {
        let throttle = ProgressThrottle()
        let emitted = [throttle.shouldEmit(final: false), throttle.shouldEmit(final: false), throttle.shouldEmit(final: true)]
        Unit.check("FO-17", emitted == [true, false, true], emitted)
        let x = URL(fileURLWithPath: "/x")
        func count(_ kinds: [FileJournalEntry.Kind]) -> Int { kinds.map { FileJournalEntry(from: x, to: x, kind: $0) }.itemCount }
        Unit.check("FO-18", count([.trashed, .moved]) == 1 && count([.trashed, .trashed]) == 2)

        let trash = bin(try folder("bin", in: root))
        let own = try folder("own", in: root), name = try file("name.txt", in: own, "keep")
        var trashed = 0
        let journal = try FileOps.copy([name], to: own, resolution: .replace, moveToTrash: { trashed += 1; return try trash($0) })
        Unit.check("FO-19", trashed == 0 && text(name) == "keep" && text(own.appendingPathComponent("name 2.txt")) == "keep"
            && journal.map(\.kind) == [.copied], names(own))

        let outer = try folder("outer", in: root), inner = try folder("inner", in: outer)
        try file("f", in: outer)
        let before = tree(outer), refused = Unit.error { _ = try FileOps.copy([outer], to: inner) }
        Unit.check("FO-20", { if case FileOpsError.intoItself? = refused { return tree(outer) == before }; return false }(), refused as Any)

        // Progress is reported after the cancel check, so the item it names still finishes.
        let from = try folder("from", in: root), to = try folder("to", in: root), flag = CancellationFlag()
        let items = try ["1", "2", "3"].map { try file($0, in: from, $0) }
        let stopped = Unit.error {
            _ = try FileOps.move(items, to: to, cancelFlag: flag, onProgress: { index, _, _ in if index == 2 { flag.cancel() } })
        } as? TransferBatchError
        Unit.check("FO-21", stopped?.isCancellation == true && stopped?.journal.map(\.to.lastPathComponent) == ["1", "2"]
            && names(to) == ["1", "2"] && names(from) == ["3"], stopped as Any)

        let links = try folder("links", in: root), moved = try folder("links-to", in: root), target = try file("target", in: root, "t")
        let broken = links.appendingPathComponent("broken"), live = links.appendingPathComponent("live")
        try fm.createSymbolicLink(atPath: broken.path, withDestinationPath: "/no/such/item")
        try fm.createSymbolicLink(at: live, withDestinationURL: target)
        func linked(_ url: URL) -> String? { try? fm.destinationOfSymbolicLink(atPath: url.path) }
        let copied = try FileOps.copy([broken, live], to: moved, moveToTrash: trash)
        Unit.check("FO-23 copy", copied.count == 2 && linked(moved.appendingPathComponent("broken")) == "/no/such/item"
            && linked(moved.appendingPathComponent("live")) == target.path, names(moved))
        try FileOps.undo(copied, moveToTrash: trash)
        Unit.check("FO-23 undo copy", names(moved).isEmpty && names(links) == ["broken", "live"])
        let shifted = try FileOps.move([broken, live], to: moved)
        Unit.check("FO-23 move", linked(moved.appendingPathComponent("broken")) == "/no/such/item" && names(links).isEmpty)
        try FileOps.undo(shifted)
        Unit.check("FO-23 undo move", linked(broken) == "/no/such/item" && linked(live) == target.path && text(target) == "t")
    }

    static func undoAndRedo(in root: URL) throws {
        let trash = bin(try folder("bin", in: root))
        let from = try folder("from", in: root), to = try folder("to", in: root)
        let moved = try FileOps.move([file("1", in: from), file("2", in: from)], to: to)
        try fm.removeItem(at: to.appendingPathComponent("2"))
        let redo = try FileOps.undo(moved)
        Unit.check("FO-22", redo.count == 1 && names(from) == ["1"] && names(to).isEmpty, names(from))

        let copies = try folder("copies", in: root)
        let copied = try FileOps.copy([from.appendingPathComponent("1")], to: copies, moveToTrash: trash)
        let step = try FileOps.undo(copied, moveToTrash: trash)
        if let trashed = step.first?.trashedAt { try fm.removeItem(at: trashed) }
        let blocked = Unit.error { _ = try FileOps.redo(step, moveToTrash: trash) } as? RedoBatchError
        Unit.check("FO-28", {
            guard let blocked, case FileOpsError.noLongerInTrash("1") = blocked.cause else { return false }
            return blocked.journal.isEmpty && blocked.remaining.count == 1 && names(copies).isEmpty
        }(), blocked as Any)

        // Cancelled while the first clash steps aside, so the rest of the folder stays behind.
        let left = try folder("left", in: root), right = try folder("right", in: root)
        for (side, value) in [(left, "l"), (right, "r")] {
            let shared = try folder("Shared", in: side)
            for name in ["a", "b", "c"] { try file(name, in: shared, value) }
        }
        let leftBefore = tree(left), rightBefore = tree(right), flag = CancellationFlag()
        let stopped = Unit.error {
            _ = try FileOps.move([left.appendingPathComponent("Shared")], to: right, resolution: .replace, cancelFlag: flag, merge: true,
                                 moveToTrash: { flag.cancel(); return try trash($0) })
        } as? TransferBatchError
        Unit.check("FO-29 cancel", stopped?.isCancellation == true && stopped?.journal.itemCount == 1
            && text(right.appendingPathComponent("Shared/a")) == "l" && text(right.appendingPathComponent("Shared/b")) == "r", tree(right))
        try FileOps.undo(stopped?.journal ?? [], moveToTrash: trash)
        Unit.check("FO-29 undo", tree(left) == leftBefore && tree(right) == rightBefore, [tree(left), tree(right)])
    }

    static func batchRename(in root: URL) throws {
        let item = BatchRenameItem(url: root.appendingPathComponent("a.txt"))
        func renamed(_ stem: String) -> BatchRenameEntry {
            BatchRename.plan([item], rule: BatchRenameRule(mode: .replace, find: "a", replacement: stem))[0]
        }
        let longest = renamed(String(repeating: "n", count: 251)), tooLong = renamed(String(repeating: "n", count: 252))
        Unit.check("BR-01", longest.newName.utf8.count == 255 && longest.problem == nil
            && tooLong.newName.utf8.count == 256 && tooLong.problem == .invalid, [longest.problem as Any, tooLong.problem as Any])
        Unit.check("BR-02", renamed(".hidden").problem == .invalid)
        let items = ["w", "x", "y", "z"].map { BatchRenameItem(url: root.appendingPathComponent($0 + ".jpg")) }
        let plan = BatchRename.plan(items, rule: BatchRenameRule(mode: .number, baseName: "P", start: 998, digits: 3)).map(\.newName)
        Unit.check("BR-03", plan == ["P 998.jpg", "P 999.jpg", "P 1000.jpg", "P 1001.jpg"], plan)
    }

    static func sync(in root: URL) throws {
        let source = try folder("source", in: root), target = try folder("target", in: root)
        let from = source.resolvingSymlinksInPath().path, to = target.resolvingSymlinksInPath().path
        var job = SyncAutomation(name: "n", source: source.path, target: target.path)
        Unit.check("SY-01", SyncJob.arguments(for: job) == ["-a", "-i", "--exclude=.git", from, to + "/"], SyncJob.arguments(for: job))
        job.contentsOnly = true; job.keepNewer = true; job.excludes = []
        Unit.check("SY-02", SyncJob.arguments(for: job) == ["-a", "-i", "--update", from + "/", to + "/"], SyncJob.arguments(for: job))

        let secret = try file("secret", in: source), plain = try file("plain", in: source, "p")
        try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: secret.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: secret.path) }
        let error = Unit.error { _ = try SyncJob().run(job) } as? SyncError
        Unit.check("SY-03", error?.message.hasPrefix("Some files were not copied: ") == true
            && names(target) == ["plain"] && text(plain) == "p", error as Any)
    }
}
