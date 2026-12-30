import Foundation

/// Scanners, formatting, chart layout and translations. Case IDs: Tests/Plans/1-unit-testing.md
@main struct ToolsUnitTests {
    static let fm = FileManager.default
    static let home = fm.homeDirectoryForCurrentUser

    static func folder(_ path: String, in parent: URL) throws -> URL {
        let url = parent.appendingPathComponent(path, isDirectory: true)
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    @discardableResult
    static func file(_ name: String, in parent: URL, _ text: String = "x", daysOld: Double = 0) throws -> URL {
        let url = parent.appendingPathComponent(name)
        try text.write(to: url, atomically: true, encoding: .utf8)
        if daysOld > 0 { try fm.setAttributes([.modificationDate: Date().addingTimeInterval(-daysOld * 86_400)], ofItemAtPath: url.path) }
        return url
    }

    /// Sets the date an item was added to its folder, which only the system writes otherwise.
    static func arrived(_ url: URL, daysAgo: Double) {
        var attributes = attrlist()
        attributes.bitmapcount = UInt16(ATTR_BIT_MAP_COUNT)
        attributes.commonattr = attrgroup_t(ATTR_CMN_ADDEDTIME)
        var time = timespec(tv_sec: Int(Date().timeIntervalSince1970 - daysAgo * 86_400), tv_nsec: 0)
        setattrlist(url.path, &attributes, &time, MemoryLayout<timespec>.size, 0)
    }

    static func main() throws {
        L10n.setActive(language: "en")
        let root = try Unit.scratch("tools")
        try cleaning()
        charts()
        try agents()
        network()
        try scripts(in: root)
        formatting()
        notes()
        try languages()
        try fm.removeItem(at: root)
        Unit.finish()
    }

    // MARK: Smart Clean. Only scans; nothing is cleaned.

    static func cleaning() throws {
        let downloads = try folder("Downloads", in: home)
        for (names, size) in [(["1.bin", "2.bin"], 1_000_000), (["s1.bin", "s2.bin"], 999_999)] {
            for name in names { try Data(repeating: 7, count: size).write(to: downloads.appendingPathComponent(name)) }
        }
        let spares = CleanScanner.findDuplicates(in: [downloads])
        Unit.check("CL-01", spares.count == 1 && spares.first?.key.lastPathComponent == "2.bin" && spares.first?.value.lastPathComponent == "1.bin", spares)

        // Old is what arrived long ago. A file's own date says little: one copied
        // from a drive or taken out of an archive today keeps its old date.
        for (name, days) in [("qa-old.dmg", 31.0), ("qa-recent.dmg", 29), ("qa-stale.txt", 91), ("qa-fresh.txt", 89)] {
            arrived(try file(name, in: downloads, daysOld: days), daysAgo: days)
        }
        try file("qa-copied.dmg", in: downloads, daysOld: 400)
        try file("qa-copied.txt", in: downloads, daysOld: 400)
        let early = Date(timeIntervalSince1970: 1_000), late = Date(timeIntervalSince1970: 2_000)
        Unit.check("CL-02 the later of the two dates", CleanScanner.lastTouched(added: late, modified: early) == late
            && CleanScanner.lastTouched(added: early, modified: late) == late
            && CleanScanner.lastTouched(added: nil, modified: early) == early && CleanScanner.lastTouched(added: late, modified: nil) == late)
        try file("loose", in: folder(".Trash", in: home))
        try file("cache", in: folder("Library/Caches/qa.app", in: home))
        let found = Dictionary(uniqueKeysWithValues: CleanScanner.scan().map { ($0.id, $0) })
        func names(_ id: String) -> [String] { (found[id]?.urls ?? []).map(\.lastPathComponent).sorted() }
        Unit.check("CL-02", names("installers") == ["qa-old.dmg"] && names("old_downloads") == ["qa-stale.txt"],
                   [names("installers"), names("old_downloads")])
        let inside = home.resolvingSymlinksInPath().path + "/"
        let outside = found.values.filter { $0.id != "unused_apps" }.flatMap(\.urls).filter { !$0.resolvingSymlinksInPath().path.hasPrefix(inside) }
        Unit.check("CL-03 only this home folder", outside.isEmpty, outside)
        Unit.check("CL-03 only the Trash is emptied", found["trash"] != nil && found["caches"] != nil
            && found.values.allSatisfy { ($0.id == "trash") == ($0.mode == .empty) }, found.mapValues { "\($0.mode)" })
    }

    // MARK: Space Lens

    static func charts() {
        Unit.check("SL-01", BubblePacker.pack(radii: [], padding: 1).isEmpty && BubblePacker.pack(radii: [3], padding: 1) == [.zero])
        let radii: [CGFloat] = [1, 0.8, 0.7, 0.6, 0.5, 0.4, 0.3, 0.2, 0.2, 0.2]
        let centers = BubblePacker.pack(radii: radii, padding: 0.05)
        Unit.check("SL-02", centers.count == 10 && !overlap(centers, radii))

        let entries = (0..<20).map { index in
            SpaceEntry(url: URL(fileURLWithPath: "/s/\(index)"), name: "\(index)", size: Int64(2_000 - index * 100), isDirectory: false, itemCount: 0, skipped: false)
        }
        let items = BubbleLayout.items(from: entries)
        Unit.check("SL-03", items.count == 15 && items.last?.id == "__other__" && items.last?.size == entries.dropFirst(14).reduce(0) { $0 + $1.size }
            && items.reduce(0) { $0 + $1.size } == entries.reduce(0) { $0 + $1.size }, items.map(\.size))
        let size = CGSize(width: 600, height: 400), placed = BubbleLayout.place(items, in: size)
        let inside = zip(placed.centers, placed.radii).allSatisfy { center, radius in
            radius > 0 && center.x - radius >= 0 && center.y - radius >= 0 && center.x + radius <= size.width && center.y + radius <= size.height
        }
        Unit.check("SL-04", placed.centers.count == 15 && inside && !overlap(placed.centers, placed.radii)
            && BubbleLayout.place(items, in: .zero).centers.isEmpty)
    }

    static func overlap(_ centers: [CGPoint], _ radii: [CGFloat]) -> Bool {
        centers.indices.contains { i in
            centers.indices.contains { j in
                j > i && hypot(centers[i].x - centers[j].x, centers[i].y - centers[j].y) < radii[i] + radii[j] - 0.001
            }
        }
    }

    // MARK: AI Agents

    static func agents() throws {
        let tokens = [999, 1_000, 1_500_000].map(AgentScanner.formatTokens)
        Unit.check("AG-01", tokens == ["999", "1.0K", "1.5M"], tokens)
        Unit.check("AG-02", [999_949, 999_950, 999_999].map(AgentScanner.formatTokens) == ["999.9K", "1.0M", "1.0M"])
        try file("s.jsonl", in: folder(".claude/projects/p", in: home),
                 #"{"message":{"usage":{"input_tokens":10,"output_tokens":5,"cache_read_input_tokens":100}}}"# + "\nnot json \"usage\"\n")
        let (week, claude, codex) = AgentScanner.usageBuckets(days: 7)
        Unit.check("AG-03", week.count == 7 && claude == 115 && codex == 0 && week.last?.claude == 115, [claude, codex])
        Unit.check("AG-04", AgentScanner.usageBuckets(days: 1).0.count == 1 && AgentScanner.usageBuckets(days: 30).0.count == 10)

        // The same reply in two files, as a subagent's log and a resumed session have it, counts once,
        // and on the day it was given.
        var counted: Set<String> = [], days: [Date: Int64] = [:]
        let first = #"{"timestamp":"2026-03-05T10:00:00.000Z","requestId":"r1","message":{"id":"m1","usage":{"input_tokens":10,"output_tokens":5}}}"#
        let second = #"{"timestamp":"2026-03-06T23:30:00.000Z","requestId":"r2","message":{"id":"m2","usage":{"input_tokens":1,"output_tokens":1}}}"#
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        for text in [first + "\n" + second + "\n", first + "\n"] {
            AgentScanner.addClaudeUsage(in: Data(text.utf8), fallback: Date(timeIntervalSince1970: 0), calendar: utc, counted: &counted, to: &days)
        }
        let perDay = days.sorted { $0.key < $1.key }.map { "\(utc.component(.day, from: $0.key)): \($0.value)" }
        Unit.check("AG-06", perDay == ["5: 15", "6: 2"], perDay)

        let project = try folder("qa-project", in: home)
        for name in ["CLAUDE.md", "AGENTS.md", ".mcp.json"] { try file(name, in: project, "{}") }
        let found = AgentScanner.projects(customPaths: [], servers: []).filter { $0.name == "qa-project" }
        Unit.check("AG-05", found.count == 1 && found[0].agents == ["Claude", "Codex"] && found[0].mcpCount == 1, found)
    }

    // MARK: Network addresses and scripts

    static func network() {
        Unit.check("NE-01", NetworkEndpoint("smb://u:p@h/s") == nil && NetworkEndpoint("http://h") == nil && NetworkEndpoint(" SMB://H/s ")?.scheme == "smb")
        let clean = NetworkEndpoint.sanitizedAddress("smb://u:p@h/s?x=1#y")
        Unit.check("NE-02", clean == "smb://h/s", clean)
        // A bare address is a Windows share, as in Finder; a name in it is still refused.
        let bare = NetworkEndpoint(" nas.local/share ")?.address
        Unit.check("NE-03", bare == "smb://nas.local/share" && NetworkEndpoint("user@nas.local/share") == nil && NetworkEndpoint("") == nil, bare as Any)
    }

    static func scripts(in root: URL) throws {
        Unit.check("SR-01", ScriptRunner.quoted("it's") == #"'it'\''s'"#, ScriptRunner.quoted("it's"))

        // Names that would run a command if they were not quoted.
        let folder = try folder("a $(touch pwned)`touch pwned`\nb", in: root)
        let script = try file("run.sh", in: folder, "echo ran > done.txt\n")
        let launcher = try file("launch.command", in: root, ScriptRunner.launcherText(for: script, executable: false, shebang: nil))
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-f", launcher.path]
        process.currentDirectoryURL = root
        process.environment = ["PATH": "/usr/bin:/bin", "TERM": "dumb"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        let everything = try fm.subpathsOfDirectory(atPath: root.path)
        Unit.check("SR-02", process.terminationStatus == 0 && fm.fileExists(atPath: folder.appendingPathComponent("done.txt").path)
            && !everything.contains { ($0 as NSString).lastPathComponent == "pwned" } && !fm.fileExists(atPath: launcher.path), everything)
        let refused = try ["#!/bin/sh; rm x\n", "#!python\n"].map { ScriptRunner.shebang(of: try file("s.sh", in: root, $0)) }
        Unit.check("SR-03", refused == [nil, nil], refused)
    }

    // MARK: Text

    static func formatting() {
        Unit.check("FM-01", Formatters.size(0).isEmpty && Formatters.amount(0).hasPrefix("0") && spaceSizeText(0).isEmpty
                   && FolderStats.Stat(count: 0, size: 0, dominant: .other, symbol: "folder").sizeText.isEmpty
                   && !FolderStats.Stat(count: 3, size: 0, dominant: .other, symbol: "folder").summary.contains("·"), Formatters.amount(0))
        let sizes: [(String, Int64)] = [("b", 1), ("a10", 2), ("c", 5), ("a2", 2)]
        let exact = Formatters.exact(354_123)
        Unit.check("FM-06", exact.filter(\.isNumber) == "354354123" && Formatters.exact(12).filter(\.isNumber) == "12", exact)
        // Compared without the decimal mark, which follows the language of the Mac.
        let short = [999, 1_234, 128_400_000, 999_960_000, 1_230_000_000, 12_300_000_000, 99_960_000_000, 123_400_000_000].map { Formatters.short($0) }
        let partial = FolderStats.Stat(count: 3, size: 1_234_567_890, dominant: .other, symbol: "folder", complete: false)
        Unit.check("FM-07", short.map { $0.filter(\.isNumber) } == ["999", "123", "128", "100", "123", "123", "100", "123"]
                   && short[3].hasSuffix("GB") && Formatters.short(0).isEmpty
                   && partial.summary.contains("≥") && !partial.iconSummary.contains("≥")
                   && partial.iconSummary.contains(Formatters.short(1_230_000_000)), short + [partial.iconSummary])
        Unit.check("FM-05", sizes.largestFirst { ($0.1, $0.0) }.map(\.0) == ["c", "a2", "a10", "b"])
        let now = Date(), yesterday = Calendar.current.date(byAdding: .day, value: -1, to: now)
        Unit.check("FM-02", RelativeDate.string(nil).isEmpty && RelativeDate.string(now).hasPrefix("Today, ")
            && RelativeDate.string(yesterday) == "Yesterday", RelativeDate.string(now))
        Unit.check("FM-03", home.shortPath == "~" && home.appendingPathComponent("a/b").shortPath == "~/a/b", home.shortPath)
        let neighbour = URL(fileURLWithPath: home.path + "bel/x")
        Unit.check("FM-04", neighbour.shortPath == neighbour.path)
    }

    static func notes() {
        let note = FolderNote(text: "Trip plan\n- [ ] pack\n- [x] book\n  - [X] pay")
        Unit.check("FN-01", note.todos.map(\.done) == [false, true, true] && note.todos.map(\.title) == ["pack", "book", "pay"], note.todos)
        Unit.check("FN-02", note.toggling(0).contains("- [x] pack") && note.toggling(1).contains("- [ ] book") && note.toggling(9) == note.text)
    }

    static func languages() throws {
        let endings = [L10n.s(1), L10n.s(2)]
        L10n.setActive(language: "es")
        let spanish = L10n.s(2)
        L10n.setActive(language: "en")
        Unit.check("LO-01", endings == ["", "s"] && spanish == "", endings)

        // Plural forms, read from the tables the app ships.
        let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
        func text(_ key: String.LocalizationValue, _ code: String) -> String {
            Bundle(url: resources.appendingPathComponent("\(code).lproj")).map { String(localized: key, bundle: $0, locale: Locale(identifier: code)) } ?? ""
        }
        let none = ""
        let counted = ["en", "de", "es", "fr", "it", "pt", "hu", "pl", "ja"].map { code in [1, 2].map { text("\($0) items", code) } }
        Unit.check("LO-05", counted == [["1 item", "2 items"], ["1 Objekt", "2 Objekte"], ["1 elemento", "2 elementos"], ["1 élément", "2 éléments"],
                                        ["1 elemento", "2 elementi"], ["1 elemento", "2 elementos"], ["1 elem", "2 elem"], ["Rzeczy: 1", "Rzeczy: 2"], ["1項目", "2項目"]], counted)
        let messages = [text("Copied \(1) item\(none) to \("A")", "it"), text("Copied \(2) item\(none) to \("A")", "fr"),
                        text("Moved \(1) item\(none) to Trash", "es"), text("Put back \(3) item\(none)", "es")]
        Unit.check("LO-06", messages == ["1 elemento copiato in A", "2 éléments copiés vers A", "1 elemento trasladado a la Papelera", "Elementos devueltos: 3"], messages)
        let pairs = ["en", "de", "fr"].flatMap { code in [(1, 1), (2, 1)].map { text("\($0.0) folders · \($0.1) loose files", code) } }
        Unit.check("LO-08", pairs == ["1 folder · 1 loose file", "2 folders · 1 loose file", "1 Ordner · 1 lose Datei", "2 Ordner · 1 lose Datei",
                                      "1 dossier · 1 fichier isolé", "2 dossiers · 1 fichier isolé"], pairs)
        let single = ["en", "de", "es", "fr", "it", "pt"].map { code in
            [text("\(1) added items are no longer available.", code), text("\(1) of \(1) items completed", code), text("\(1) of \(3) items completed", code)]
        }
        Unit.check("LO-09", single == [
            ["1 added item is no longer available.", "1 of 1 item completed", "1 of 3 items completed"],
            ["1 hinzugefügtes Objekt ist nicht mehr verfügbar.", "1 von 1 Objekt abgeschlossen", "1 von 3 Objekten abgeschlossen"],
            ["1 elemento añadido ya no está disponible.", "1 de 1 elemento completado", "1 de 3 elementos completados"],
            ["1 élément ajouté n’est plus disponible.", "1 élément terminé sur 1", "1 élément terminé sur 3"],
            ["1 elemento aggiunto non è più disponibile.", "1 di 1 elemento completato", "1 di 3 elementi completati"],
            ["1 elemento adicionado já não está disponível.", "1 de 1 elemento concluído", "1 de 3 elementos concluídos"],
        ], single)
        let moved = [text("Move \(1) files into kind folders inside \("A")?", "de"), text("Move \(2) files into kind folders inside \("A")?", "es"), text("\(1) other files", "pt")]
        Unit.check("LO-10", moved == ["1 Datei in Ordner nach Art in A bewegen?", "¿Mover 2 archivos a carpetas por clase dentro de A?", "1 outro ficheiro"], moved)
        // The summary of a folder comparison, and texts whose ending comes after the noun.
        let compared = ["es", "fr", "it", "pt"].map { code in
            [1, 2].map { "\(text("\($0) newer in “\("A")”", code)), \(text("\($0) identical", code)), \(text("\($0) not compared", code))" }
        }
        Unit.check("LO-11", compared == [
            ["1 más reciente en “A”, 1 idéntico, 1 sin comparar", "2 más recientes en “A”, 2 idénticos, 2 sin comparar"],
            ["1 plus récent dans « A », 1 identique, 1 non comparé", "2 plus récents dans « A », 2 identiques, 2 non comparés"],
            ["1 più recente in “A”, 1 identico, 1 non confrontato", "2 più recenti in “A”, 2 identici, 2 non confrontati"],
            ["1 mais recente em “A”, 1 idêntico, 1 por comparar", "2 mais recentes em “A”, 2 idênticos, 2 por comparar"],
        ], compared)
        let italian = [1, 2].map { "\(text("Extracted \($0) archive\(none)", "it")), \(text("\($0) folder\(none)", "it"))" }
        Unit.check("LO-12", italian == ["1 archivio estratto, 1 cartella", "2 archivi estratti, 2 cartelle"], italian)
        // The form for “more” is the text of the plain table.
        let differing = try ["de", "es", "fr", "it", "pt"].flatMap { code in
            func table(_ name: String) throws -> [String: Any] {
                try PropertyListSerialization.propertyList(from: Data(contentsOf: resources.appendingPathComponent("\(code).lproj/\(name)")), format: nil) as? [String: Any] ?? [:]
            }
            let plain = try table("Localizable.strings")
            return try table("Localizable.stringsdict").compactMap { key, value -> String? in
                guard let entry = value as? [String: Any], var whole = entry["NSStringLocalizedFormatKey"] as? String else { return code + " " + key }
                for (name, forms) in entry { whole = whole.replacingOccurrences(of: "%#@\(name)@", with: (forms as? [String: String])?["other"] ?? "") }
                return whole == plain[key] as? String ? nil : code + " " + key
            }
        }
        Unit.check("LO-07", differing.isEmpty, differing)

        Unit.check("LO-02 codes", AppLanguage.allCases.allSatisfy { $0 == .system || $0.resolvedCode == $0.rawValue }
            && AppLanguage.allCases.map(\.rawValue).contains(AppLanguage.system.resolvedCode))
        // Every key such as "sidebar.trash" that the code asks for must have a text.
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources")
        let pattern = try NSRegularExpression(pattern: #"\bt\("([a-z][A-Za-z]*\.[A-Za-z.]+)""#)
        var keys: Set<String> = []
        for url in try fm.contentsOfDirectory(at: sources, includingPropertiesForKeys: nil) where url.pathExtension == "swift" {
            let code = try String(contentsOf: url, encoding: .utf8)
            for match in pattern.matches(in: code, range: NSRange(code.startIndex..., in: code)) {
                if let range = Range(match.range(at: 1), in: code) { keys.insert(String(code[range])) }
            }
        }
        let raw = AppLanguage.allCases.flatMap { language in
            keys.filter { L10n.t($0, language: language.rawValue) == $0 }.map { "\(language.rawValue) \($0)" }
        }
        Unit.check("LO-02 no key shown raw", keys.count > 50 && raw.isEmpty, raw.isEmpty ? "\(keys.count) keys" : raw.sorted())
    }
}
