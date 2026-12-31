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
        try betweenDrives(in: folder("drives", in: root))
        try batchRename(in: folder("rename", in: root))
        try sync(in: folder("sync", in: root))
        try syncTags(in: folder("sync-tags", in: root))
        try syncFilters(in: folder("sync-filters", in: root))
        syncSchedule()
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

        // macOS says that the folder can't be accessed, which sends people the wrong way.
        let lockedDir = try folder("locked", in: root)
        let kept = try file("kept.txt", in: lockedDir)
        try FileInfo.setLocked(true, on: [kept])
        let refused = [Unit.error { _ = try FileOps.rename(kept, to: "new.txt") },
                       Unit.error { try FileOps.explainingLock(of: kept) { try fm.moveItem(at: kept, to: b.appendingPathComponent("kept.txt")) } }]
        try FileInfo.setLocked(false, on: [kept])
        let other = Unit.error { try FileOps.explainingLock(of: kept) { throw CocoaError(.fileWriteOutOfSpace) } }
        Unit.check("FO-36", refused.allSatisfy { if case FileOpsError.locked("kept.txt")? = $0 { return true } else { return false } }
            && names(lockedDir) == ["kept.txt"] && (other as? CocoaError)?.code == .fileWriteOutOfSpace, [refused, [other]])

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

        // A downloaded archive with read-only items in it, as every git repository has:
        // each item gets the archive's mark, which a read-only one doesn't take as it is.
        let locked = try folder("Locked", in: root), inner = try folder("objects", in: locked)
        let object = try file("pack", in: inner, "p")
        try fm.setAttributes([.posixPermissions: 0o444], ofItemAtPath: object.path)
        try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: inner.path)
        let lockedZip = try FileOps.compress([locked])[0]
        let mark = Data("0083;00000000;Safari;".utf8)
        try ArchiveQuarantine.apply(mark, to: lockedZip)
        let extractError = Unit.error { _ = try FileOps.extract(lockedZip) }
        let copy = root.appendingPathComponent("Locked 2/Locked/objects/pack")
        let mode = (try? fm.attributesOfItem(atPath: copy.path))?[.posixPermissions] as? Int
        Unit.check("FO-17", extractError == nil && (try? ArchiveQuarantine.read(from: copy)) == mark && mode == 0o444
            && !names(root).contains { $0.hasPrefix(".finderplus-") }, [extractError as Any, mode as Any, names(root)])
        for url in [inner, copy.deletingLastPathComponent()] { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path) }

        let stage = root.appendingPathComponent(".finderplus-extract-" + UUID().uuidString)
        Unit.check("FO-18 only working folders are swept", Unfinished.isStage(stage)
            && !Unfinished.isStage(root.appendingPathComponent(".finderplus-rename-" + UUID().uuidString))
            && !Unfinished.isStage(root.appendingPathComponent(".finderplus-extract-notes")) && !Unfinished.isStage(root))
        let noTrash = TrashBatchError(journal: [], cause: CocoaError(.featureUnsupported))
        Unit.check("FO-19", FileOps.hasNoTrash(noTrash) && !FileOps.hasNoTrash(CocoaError(.fileNoSuchFile)))

        let sized = try folder("size", in: root)
        try Data(count: 10_000).write(to: sized.appendingPathComponent("f"))
        Unit.check("FO-16", FileOps.directorySize(root.appendingPathComponent("missing")) == 0
            && FileOps.directorySize(sized) >= 10_000, FileOps.directorySize(sized))
        for name in ["g", "h", "i"] { try Data(count: 10_000).write(to: sized.appendingPathComponent(name)) }
        let part = FileOps.measure(sized, maxFiles: 2), whole = FileOps.measure(sized)
        Unit.check("FO-16 a size that was not counted to the end says so", !part.complete && whole.complete && part.size < whole.size
            && Formatters.atLeast(whole.size, exact: false) == "≥ " + Formatters.atLeast(whole.size, exact: true), [part.size, whole.size])

        // Saving a text keeps the file's permissions, and what it holds is replaced whole.
        let note = try file("note.md", in: root, "old")
        try fm.setAttributes([.posixPermissions: 0o640], ofItemAtPath: note.path)
        try MarkdownPageView.write("new ő", to: note, encoding: .utf8)
        let kept = (try? fm.attributesOfItem(atPath: note.path))?[.posixPermissions] as? Int
        Unit.check("MD-01", text(note) == "new ő" && kept == 0o640 && !names(root).contains { $0.contains("note") && $0 != "note.md" },
                   [kept as Any, names(root)])
        // A text cut off in the middle of a letter still reads as UTF-8.
        let cut = Data("abc é".utf8).dropLast(1)
        Unit.check("PV-01", FilePreviewPayload.decoded(Data(cut), cutShort: true) == "abc " && FilePreviewPayload.decoded(Data("ő".utf8)) == "ő",
                   FilePreviewPayload.decoded(Data(cut), cutShort: true))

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

    // MARK: Copying between drives

    /// Mounts a small disk image, so a copy can't be a clone and a move can't be a rename.
    static func withDrive(in root: URL, megabytes: Int, _ body: (URL) throws -> Void) throws {
        func hdiutil(_ arguments: [String]) throws -> Bool {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
            process.arguments = arguments
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        }
        let image = root.appendingPathComponent("drive.dmg"), mount = try folder("drive", in: root)
        let ready = try hdiutil(["create", "-size", "\(megabytes)m", "-fs", "APFS", "-volname", "FinderPlusTest", image.path])
            && hdiutil(["attach", image.path, "-nobrowse", "-owners", "on", "-mountpoint", mount.path])
        Unit.check("FO-30 test drive", ready)
        guard ready else { return }
        defer { _ = try? hdiutil(["detach", mount.path, "-force"]) }
        try body(mount)
    }

    /// Everything a copy has to keep, by path.
    static func details(_ root: URL) -> [String: String] {
        let paths = ["."] + ((try? fm.subpathsOfDirectory(atPath: root.path)) ?? [])
        return Dictionary(uniqueKeysWithValues: paths.map { path in
            let full = root.path + "/" + path
            var info = stat()
            lstat(full, &info)
            let isFile = info.st_mode & S_IFMT == S_IFREG
            let content = isFile ? (fm.contents(atPath: full) ?? Data()).hashValue : 0
            let link = (try? fm.destinationOfSymbolicLink(atPath: full)) ?? ""
            let tags = link.isEmpty ? FinderTag.definitions(on: URL(fileURLWithPath: full)).map(\.name) : []
            let flags = info.st_flags & UInt32(UF_IMMUTABLE | UF_HIDDEN)
            return (path, "\(info.st_mode) \(flags) \(info.st_mtimespec.tv_sec) \(isFile ? info.st_size : 0) \(content) \(link) \(tags)")
        })
    }

    static func unlock(_ root: URL) {
        for path in [""] + ((try? fm.subpathsOfDirectory(atPath: root.path)) ?? []) {
            let full = root.path + "/" + path
            guard (try? fm.destinationOfSymbolicLink(atPath: full)) == nil else { continue }
            chflags(full, 0)
            chmod(full, 0o755)
        }
    }

    /// Bytes that differ from one megabyte to the next.
    static func bytes(_ megabytes: Int, seed: Int = 0) -> Data {
        var data = Data(capacity: megabytes << 20)
        for index in 0..<megabytes { data.append(Data(repeating: UInt8(truncatingIfNeeded: index * 7 + seed), count: 1 << 20)) }
        return data
    }

    static func betweenDrives(in root: URL) throws {
        try withDrive(in: root, megabytes: 60) { drive in
            let home = try folder("home", in: root)
            let tree = try folder("Tree é", in: home), inner = try folder("inner.app/Contents", in: tree)
            let big = tree.appendingPathComponent("big.bin")
            try bytes(8, seed: 1).write(to: big)
            try file("run.sh", in: inner, "echo")
            chmod(inner.appendingPathComponent("run.sh").path, 0o750)
            try fm.createSymbolicLink(atPath: tree.appendingPathComponent("broken").path, withDestinationPath: "/no/such")
            try FinderTag.set(FinderTagDefinition(name: "Red", colorIndex: 6), enabled: true, on: big)
            try FinderTag.set(FinderTagDefinition(name: "Blue", colorIndex: 4), enabled: true, on: tree)
            let locked = try file("locked", in: tree)
            for url in [big, inner, tree] { try fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_600_000_000)], ofItemAtPath: url.path) }
            chflags(locked.path, UInt32(UF_IMMUTABLE))
            chmod(inner.path, 0o555)
            let before = details(tree), size = try FileCopier.size(of: tree)

            var reports: [(Int64, Int64)] = []
            let copied = try FileOps.copy([tree], to: drive, onBytes: { done, total, _ in reports.append((done, total)) })
            let copy = drive.appendingPathComponent("Tree é")
            Unit.check("FO-30 copy keeps everything", details(copy) == before && copied.count == 1,
                       details(copy).filter { before[$0.key] != $0.value })
            Unit.check("FO-30 progress", reports.count >= 8 && reports.first?.0 == 0 && reports.last?.0 == size
                && reports.allSatisfy { $0.1 == size } && zip(reports, reports.dropFirst()).allSatisfy { $0.0 <= $1.0 }, reports)
            unlock(copy)
            try fm.removeItem(at: copy)

            // A lock or a read-only folder is found before anything is copied.
            let refused = Unit.error { _ = try FileOps.move([tree], to: drive) }
            Unit.check("FO-33 locked", (refused as? CocoaError)?.code == .fileWriteNoPermission && !FileOps.itemExists(copy) && details(tree) == before, refused as Any)
            chflags(locked.path, 0)
            let readOnly = Unit.error { _ = try FileOps.move([tree], to: drive) }
            Unit.check("FO-33 read-only folder", (readOnly as? CocoaError)?.code == .fileWriteNoPermission && !FileOps.itemExists(copy), readOnly as Any)
            chmod(inner.path, 0o755)

            // Cancelled inside the big file: no partial copy, and the replaced folder is back.
            let old = try folder("Tree é", in: drive)
            try file("old", in: old)
            for move in [false, true] {
                let flag = CancellationFlag(), trash = bin(try folder(".bin", in: drive)), start = details(tree)
                var seen: Int64 = 0
                let stop: (Int64, Int64, String) -> Void = { done, _, _ in seen = done; if done > 100 { flag.cancel() } }
                let stopped = Unit.error {
                    _ = move ? try FileOps.move([tree], to: drive, resolution: .replace, cancelFlag: flag, moveToTrash: trash, onBytes: stop)
                             : try FileOps.copy([tree], to: drive, resolution: .replace, cancelFlag: flag, moveToTrash: trash, onBytes: stop)
                }
                Unit.check("FO-32 \(move ? "move" : "copy")", { if case FileOpsError.cancelled? = stopped { return true }; return false }()
                    && seen < size && names(copy) == ["old"] && details(tree) == start, [stopped as Any, seen, names(copy)])
            }
            try fm.removeItem(at: old)

            // A file that appears in the folder while it is being moved is not lost.
            var added = false
            let late = Unit.error {
                _ = try FileOps.move([tree], to: drive, onBytes: { done, _, _ in
                    if done > 100, !added { added = true; try? "late".write(to: tree.appendingPathComponent("late"), atomically: false, encoding: .utf8) }
                })
            }
            let kept = text(tree.appendingPathComponent("late")) ?? text(copy.appendingPathComponent("late"))
            Unit.check("FO-31 late file", added && kept == "late" && fm.fileExists(atPath: copy.appendingPathComponent("big.bin").path), late as Any)
            try? fm.removeItem(at: copy)

            let plain = try folder("plain", in: home)
            try file("a", in: plain); try file(".DS_Store", in: plain)
            let moved = try FileOps.move([plain], to: drive)
            Unit.check("FO-31 move", names(drive.appendingPathComponent("plain")).contains("a") && !FileOps.itemExists(plain) && moved.map(\.kind) == [.moved])
            try FileOps.undo(moved)
            Unit.check("FO-31 undo", names(plain).contains("a") && !FileOps.itemExists(drive.appendingPathComponent("plain")))

            // Too large for the drive.
            let huge = try folder("huge", in: home)
            for index in 0..<8 { try bytes(10, seed: index).write(to: huge.appendingPathComponent("\(index).bin")) }
            let full = Unit.error { _ = try FileOps.copy([huge], to: drive) }
            Unit.check("FO-35", (full as? CocoaError)?.code == .fileWriteOutOfSpace && !FileOps.itemExists(drive.appendingPathComponent("huge")), full as Any)
        }

        // On one drive a copy is a clone, but the bytes still add up; a rename copies none.
        let here = try folder("here", in: root), there = try folder("there", in: root)
        try file("one", in: here, "12345"); try file("two", in: here, "123")
        var last: (Int64, Int64)?
        let items = ["one", "two"].map { here.appendingPathComponent($0) }
        _ = try FileOps.copy(items, to: there, onBytes: { done, total, _ in last = (done, total) })
        Unit.check("FO-34 copy", last?.0 == 8 && last?.1 == 8, last as Any)
        last = nil
        _ = try FileOps.copy(items, to: there, resolution: .skip, onBytes: { done, total, _ in last = (done, total) })
        Unit.check("FO-34 skipped files count as done", last?.0 == 8 && names(there) == ["one", "two"], last as Any)
        last = nil
        _ = try FileOps.move(items, to: there, onBytes: { done, total, _ in last = (done, total) })
        Unit.check("FO-34 rename", last == nil && names(here).isEmpty, last as Any)
    }

    static func syncTags(in root: URL) throws {
        let source = try folder("s é", in: root), target = try folder("target", in: root)
        let odd = "odd\n\\#012 name"
        let sub = try folder("sub", in: source), a = try file("a", in: source), b = try file(odd, in: sub), skipped = try file("c.tmp", in: source)
        let red = FinderTagDefinition(name: "Red", colorIndex: 6), own = FinderTagDefinition(name: "Mine", colorIndex: nil)
        for url in [a, b, sub, skipped] { try FinderTag.set(red, enabled: true, on: url) }
        chmod(b.path, 0o444)
        try ArchiveQuarantine.apply(Data("0081;0;x;".utf8), to: a)

        var job = SyncAutomation(name: "n", source: source.path, target: target.path)
        let copy = job.destinationURL
        func tags(_ path: String) -> [FinderTagDefinition] { FinderTag.definitions(on: copy.appendingPathComponent(path)) }
        let plain = try SyncJob().run(job)
        Unit.check("SY-04 off by default", plain == 3 && tags("a").isEmpty && tags("sub").isEmpty, plain)

        // Nothing changed but the option: only the tags follow.
        job.copyTags = true
        job.excludes.append("*.tmp")
        func run() throws -> [Int] { let sync = SyncJob(); return [try sync.run(job), sync.tagsUpdated] }
        let first = try run(), second = try run()
        var info = stat()
        stat(copy.appendingPathComponent("sub/" + odd).path, &info)
        Unit.check("SY-04 tags", first == [0, 3] && second == [0, 0] && tags("a") == [red] && tags("sub") == [red] && tags("sub/" + odd) == [red]
            && info.st_mode & 0o777 == 0o444, [first, second, tags("a"), tags("sub"), tags("sub/" + odd)])
        Unit.check("SY-04 only tags", try ArchiveQuarantine.read(from: copy.appendingPathComponent("a")) == nil)
        Unit.check("SY-04 excluded", tags("c.tmp").isEmpty)

        // A tag removed at the source goes, and so does one added only to the copy.
        try FinderTag.set(red, enabled: false, on: a)
        try FinderTag.set(own, enabled: true, on: copy.appendingPathComponent("sub"))
        let mirrored = try run()
        Unit.check("SY-05 mirrors", mirrored == [0, 2] && tags("a").isEmpty && tags("sub") == [red], [mirrored, tags("a"), tags("sub")])

        // A copy kept because it is newer keeps its tags.
        job.keepNewer = true
        try FinderTag.set(own, enabled: true, on: copy.appendingPathComponent("a"))
        try fm.setAttributes([.modificationDate: Date().addingTimeInterval(3600)], ofItemAtPath: copy.appendingPathComponent("a").path)
        let newer = try run()
        Unit.check("SY-05 newer copy", newer == [0, 0] && tags("a").map(\.name) == ["Mine"], [newer, tags("a")])

        // Contents only: the target folder keeps its own tags.
        let flat = try folder("flat", in: root)
        try FinderTag.set(red, enabled: true, on: source)
        try FinderTag.set(own, enabled: true, on: flat)
        job = SyncAutomation(name: "n", source: source.path, target: flat.path, contentsOnly: true, copyTags: true)
        _ = try run()
        Unit.check("SY-06", FinderTag.names(on: flat) == ["Mine"] && FinderTag.names(on: flat.appendingPathComponent("sub")) == ["Red"], FinderTag.names(on: flat))

        // Syncs saved before the option existed still load.
        var saved = try JSONSerialization.jsonObject(with: JSONEncoder().encode(job)) as! [String: Any]
        saved["copyTags"] = nil
        let old = try JSONDecoder().decode(SyncAutomation.self, from: JSONSerialization.data(withJSONObject: saved))
        let again = try JSONDecoder().decode(SyncAutomation.self, from: JSONEncoder().encode(job))
        Unit.check("SY-07", !old.copyTags && old.contentsOnly && old.source == job.source && again == job, old)
    }

    static func syncFilters(in root: URL) throws {
        let source = try folder("src", in: root), target = try folder("target", in: root)
        let sub = try folder("sub", in: source), deep = try folder("deep", in: sub), modules = try folder("node_modules", in: source)
        _ = try folder("empty", in: source)
        let odd = "#odd\n[1] *.JPG"
        for (name, place) in [("a.jpg", source), (odd, sub), ("e\u{301}.jpg", deep), ("b.txt", deep), ("c.jpg", modules), ("z.txt", source)] { try file(name, in: place, "12345") }
        try fm.createSymbolicLink(atPath: source.path + "/gone.jpg", withDestinationPath: "nowhere")
        var job = SyncAutomation(name: "n", source: source.path, target: target.path, excludes: ["node_modules"])
        /// Copies into an empty target and returns the paths of what is there then, without folders that have content.
        func copies(_ filter: SyncFilter) throws -> [String] {
            for name in names(target) { try fm.removeItem(at: target.appendingPathComponent(name)) }
            job.filter = filter
            _ = try SyncJob().run(job)
            let all = fm.enumerator(atPath: target.path)!.compactMap { $0 as? String }
            return all.filter { path in !all.contains { $0.hasPrefix(path + "/") } }.map(\.precomposedStringWithCanonicalMapping).sorted()
        }

        let pictures = try copies(SyncFilter(name: "^(a|é|#odd\\n.*|gone)\\.jpg$|\\*\\.jpg$"))
        let again = SyncJob()
        Unit.check("SY-12", try pictures == ["src/a.jpg", "src/gone.jpg", "src/sub/" + odd, "src/sub/deep/é.jpg"].sorted()
            && again.run(job) == 0 && again.matched == 4, pictures)

        let red = FinderTagDefinition(name: "Red", colorIndex: 6)
        try FinderTag.set(red, enabled: true, on: source.appendingPathComponent("z.txt"))
        try FinderTag.set(red, enabled: true, on: deep)
        let tagged = try copies(SyncFilter(tags: ["Other", "Red"])), both = try copies(SyncFilter(name: "txt", tags: ["Red"]))
        let none = try copies(SyncFilter(tags: ["Other"])), unmatched = SyncJob()
        Unit.check("SY-13", try tagged == ["src/sub/deep/b.txt", "src/sub/deep/é.jpg", "src/z.txt"] && both == ["src/sub/deep/b.txt", "src/z.txt"]
            && none.isEmpty && unmatched.run(job) == 0 && unmatched.matched == 0, [tagged, both, none])

        let big = try file("big.txt", in: source, String(repeating: "x", count: 100))
        try fm.setAttributes([.modificationDate: Date().addingTimeInterval(-3 * 86_400)], ofItemAtPath: source.appendingPathComponent("z.txt").path)
        let small = try copies(SyncFilter(name: "txt", maxBytes: 5)), recent = try copies(SyncFilter(name: "txt", days: 1)), week = try copies(SyncFilter(name: "txt", days: 7, maxBytes: 99))
        Unit.check("SY-14", small == ["src/sub/deep/b.txt", "src/z.txt"] && recent == ["src/big.txt", "src/sub/deep/b.txt"]
            && week == ["src/sub/deep/b.txt", "src/z.txt"], [small, recent, week])
        try fm.removeItem(at: big)

        let app = try folder("Contents", in: folder("My.app", in: sub))
        for name in ["one.txt", "two.jpg"] { try file(name, in: app, "12345") }
        job.contentsOnly = true
        let whole = try copies(SyncFilter(name: "\\.app$", maxBytes: 10)), over = try copies(SyncFilter(name: "\\.app$", maxBytes: 9)), text = try copies(SyncFilter(name: "^one"))
        Unit.check("SY-15", whole == ["sub/My.app/Contents/one.txt", "sub/My.app/Contents/two.jpg"] && over.isEmpty && text.isEmpty, [whole, over, text])

        let invalid = Unit.error { _ = try copies(SyncFilter(name: "(")) } as? SyncError
        Unit.check("SY-16", invalid?.message.contains("regular expression") == true && names(target).isEmpty, invalid as Any)

        let shut = try folder("shut", in: source), locked = try file("locked.txt", in: source)
        chmod(locked.path, 0)
        let quiet = try copies(SyncFilter(name: "^a"))
        chmod(shut.path, 0)
        defer { chmod(shut.path, 0o755); chmod(locked.path, 0o644) }
        let partly = Unit.error { _ = try copies(SyncFilter(name: "^a")) } as? SyncError
        Unit.check("SY-17", quiet == ["a.jpg"] && partly?.message == "Some files were not copied: shut: Permission denied" && names(target) == ["a.jpg"], [quiet, partly as Any])
        chmod(shut.path, 0o755)

        _ = try copies(SyncFilter(name: "nothing"))
        let mine = try file("sub", in: target, "mine")
        job.filter = SyncFilter(name: "^b")
        let clash = Unit.error { _ = try SyncJob().run(job) } as? SyncError
        job.filter = SyncFilter(name: "^a")
        Unit.check("SY-18", try clash?.message.contains("“sub”") == true && SyncJob().run(job) == 1 && String(contentsOf: mine, encoding: .utf8) == "mine", clash as Any)

        job.filter = SyncFilter(name: "x", tags: ["Red"], days: 7, maxBytes: 1)
        var saved = try JSONSerialization.jsonObject(with: JSONEncoder().encode(job)) as! [String: Any]
        let same = try JSONDecoder().decode(SyncAutomation.self, from: JSONEncoder().encode(job))
        saved["filter"] = nil
        let old = try JSONDecoder().decode(SyncAutomation.self, from: JSONSerialization.data(withJSONObject: saved))
        Unit.check("SY-19", same == job && !old.filter.isActive && old.source == job.source, old)

        job.schedule = SyncSchedule(interval: .weekly, hour: 7, minute: 30, weekday: 6)
        var timed = try JSONSerialization.jsonObject(with: JSONEncoder().encode(job)) as! [String: Any]
        let kept = try JSONDecoder().decode(SyncAutomation.self, from: JSONEncoder().encode(job))
        timed["schedule"] = nil
        let untimed = try JSONDecoder().decode(SyncAutomation.self, from: JSONSerialization.data(withJSONObject: timed))
        Unit.check("SY-23", kept.schedule?.matches(job.schedule!) == true && kept.schedule?.weekday == 6 && untimed.schedule == nil && untimed.source == job.source, kept)

        // Names long enough for a second run of rsync.
        let many = try folder("many", in: source), long = String(repeating: "n", count: 200)
        for index in 0..<1300 { try file("\(index)" + long, in: many) }
        try FinderTag.set(red, enabled: true, on: many.appendingPathComponent("1299" + long))
        try fm.removeItem(at: mine)
        job.copyTags = true
        job.filter = SyncFilter(name: "nnn")
        let runs = SyncJob.batches((0..<1300).map { "many/\($0)" + long }).count
        let copied = try SyncJob().run(job)
        Unit.check("SY-20", runs == 2 && copied == 1300 && FinderTag.names(on: target.appendingPathComponent("many/1299" + long)) == ["Red"], [runs, copied])
    }

    static func syncSchedule() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Budapest")!
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX"); format.timeZone = calendar.timeZone; format.dateFormat = "yyyy-MM-dd HH:mm"
        func date(_ text: String) -> Date { format.date(from: text)! }
        func around(_ schedule: SyncSchedule, _ text: String) -> [String] {
            let times = schedule.times(around: date(text), calendar: calendar)
            return [times.last, times.next].map(format.string)
        }
        let daily = SyncSchedule(interval: .daily, hour: 9, minute: 5), friday = SyncSchedule(interval: .weekly, hour: 9, weekday: 6)
        let sunday = SyncSchedule(interval: .weekly, hour: 9, weekday: 1), end = SyncSchedule(interval: .monthly, hour: 9, day: 31)
        let night = SyncSchedule(interval: .daily, hour: 2, minute: 30)
        // 31 December 2026 is a Thursday.
        let got = [around(daily, "2026-12-31 09:04"), around(daily, "2026-12-31 09:05"), around(friday, "2026-12-31 12:00"), around(sunday, "2026-12-31 12:00"),
                   around(friday, "2027-01-01 08:59"), around(end, "2027-02-10 12:00"), around(end, "2027-02-28 09:00"), around(end, "2026-12-31 10:00")]
        let expected = [["2026-12-30 09:05", "2026-12-31 09:05"], ["2026-12-31 09:05", "2027-01-01 09:05"], ["2026-12-25 09:00", "2027-01-01 09:00"],
                        ["2026-12-27 09:00", "2027-01-03 09:00"], ["2026-12-25 09:00", "2027-01-01 09:00"], ["2027-01-31 09:00", "2027-02-28 09:00"],
                        ["2027-02-28 09:00", "2027-03-31 09:00"], ["2026-12-31 09:00", "2027-01-31 09:00"]]
        // On 28 March 2027 the clocks go from 2:00 to 3:00.
        let changed = night.times(around: date("2027-03-28 12:00"), calendar: calendar)
        Unit.check("SY-21", got == expected && calendar.isDate(changed.last, inSameDayAs: date("2027-03-28 12:00")) && format.string(from: changed.next) == "2027-03-29 02:30", [got, changed] as [Any])

        var schedule = daily
        schedule.since = date("2026-12-31 15:00")
        func due(_ lastRun: String?, _ now: String) -> Bool { schedule.isDue(lastRun: lastRun.map(date), now: date(now), calendar: calendar) }
        let answers = [due(nil, "2026-12-31 15:01"), due(nil, "2027-01-01 09:04"), due(nil, "2027-01-01 09:05"), due("2027-01-01 08:00", "2027-01-01 09:05"),
                       due("2027-01-01 09:06", "2027-01-01 20:00"), due("2027-01-01 09:06", "2028-01-01 08:00")]
        Unit.check("SY-22", answers == [false, false, true, true, false, true], answers)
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
        Unit.check("SY-01", SyncJob.arguments(for: job) == ["-a", "-K", "-i", "--exclude=.git", from, to + "/"], SyncJob.arguments(for: job))
        job.contentsOnly = true; job.keepNewer = true; job.excludes = []
        Unit.check("SY-02", SyncJob.arguments(for: job) == ["-a", "-K", "-i", "--update", from + "/", to + "/"], SyncJob.arguments(for: job))

        let secret = try file("secret", in: source), plain = try file("plain", in: source, "p")
        try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: secret.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: secret.path) }
        let error = Unit.error { _ = try SyncJob().run(job) } as? SyncError
        Unit.check("SY-03", error?.message.hasPrefix("Some files were not copied: ") == true
            && names(target) == ["plain"] && text(plain) == "p", error as Any)

        // A file in the target where the source has a folder: rsync would delete the file.
        let sub = try folder("sub", in: source)
        _ = try file("inner", in: sub)
        let mine = try file("sub", in: target, "mine")
        let clash = Unit.error { _ = try SyncJob().run(job) } as? SyncError
        Unit.check("SY-04", SyncJob.clash(in: job) == "sub" && clash?.message.contains("“sub”") == true && text(mine) == "mine",
                   [SyncJob.clash(in: job) as Any, clash as Any])
        job.excludes = ["sub"]
        Unit.check("SY-05", SyncJob.clash(in: job) == nil, SyncJob.clash(in: job) as Any)
    }
}
