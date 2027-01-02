import AppKit
import UniformTypeIdentifiers

/// A document as web pages for the phone: Word, Excel and PowerPoint as macOS
/// itself converts them, and formatted text, tables, Markdown and the contents
/// of archives. The pages hold everything they show, and are only ever shown in
/// a frame that runs no scripts and loads nothing.
struct PhoneDocument {
    enum Layout { case flowing, text, table, slides(Double) }
    struct Part { let name: String; let html: String; let layout: Layout }

    /// The worksheets of a workbook; of any other document there is one.
    let parts: [Part]

    static let maximumBytes = 40 << 20
    private static let maximumRows = 2_000, maximumColumns = 100, maximumArchiveEntries = 2_000

    private static let office: Set<String> = ["doc", "docx", "docm", "dot", "dotx", "xls", "xlsx", "xlsm", "xlt", "xltx", "ppt", "pptx", "pptm", "pps", "ppsx"]
    private static let formatted: [String: NSAttributedString.DocumentType] = ["rtf": .rtf, "rtfd": .rtfd, "odt": .openDocument]
    private static let tables: Set<String> = ["csv", "tsv"], markdown: Set<String> = ["md", "markdown"]

    static func canRead(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return office.contains(ext) || formatted[ext] != nil || tables.contains(ext) || markdown.contains(ext) || ArchiveFormat.isArchive(url)
    }

    /// Takes a moment for a long document. Nil if it can't be read.
    static func read(_ url: URL) -> PhoneDocument? {
        let ext = url.pathExtension.lowercased()
        if office.contains(ext) { return converted(url) }
        if let type = formatted[ext] { return formatted(url, type) }
        if tables.contains(ext) {
            return FilePreviewPayload.boundedText(url).map { PhoneDocument(parts: [Part(name: "", html: table(rows(of: $0, tabs: ext == "tsv")), layout: .table)]) }
        }
        if markdown.contains(ext) {
            return FilePreviewPayload.boundedText(url).map { PhoneDocument(parts: [Part(name: "", html: html(of: MarkdownParser.parse($0)), layout: .text)]) }
        }
        guard ArchiveFormat.isArchive(url), let names = try? FileOps.archiveContents(url, limit: maximumArchiveEntries) else { return nil }
        let list = names.map { "<li>\(escaped($0))</li>" }.joined()
        return PhoneDocument(parts: [Part(name: "", html: "<ul class=\"files\">\(list)</ul>", layout: .text)])
    }

    /// The whole page, for a screen of the given width.
    static func page(_ part: Part, width: Int) -> Data {
        var style = "html{background:#fff;color:#000;color-scheme:light;-webkit-text-size-adjust:100%}a{pointer-events:none}"
        switch part.layout {
        // The pages of a letter become one column as wide as the screen.
        case .flowing: style += "html{zoom:1.25}body{margin:0!important}body>div{width:auto!important;min-height:0!important;padding:14px!important;overflow-x:auto!important}img{max-width:100%!important;height:auto!important}"
        case .text: style += "html{zoom:1.1}body{margin:14px;font-family:-apple-system,sans-serif;overflow-wrap:anywhere}img{max-width:100%;height:auto}img[src^=\"file:\"]{display:none}"
        case .table: style += "html{zoom:1.2}body{margin:0}"
        case .slides(let wide): style += String(format: "html{zoom:%.4f}body{margin:0}", locale: Locale(identifier: "en_US_POSIX"), Double(width) / max(wide, 100))
        }
        return Data(("<meta charset=\"utf-8\">" + part.html + "<style>\(style)</style>").utf8)
    }

    // MARK: Word, Excel and PowerPoint

    /// Quick Look makes web pages of these, with their pictures and styles beside them.
    private static func converted(_ url: URL) -> PhoneDocument? {
        let fm = FileManager.default, folder = fm.temporaryDirectory.appendingPathComponent("finderplus-phone-\(UUID().uuidString)", isDirectory: true)
        guard (try? fm.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])) != nil else { return nil }
        defer { try? fm.removeItem(at: folder) }
        guard Shell.run("/usr/bin/qlmanage", ["-p", "-o", folder.path, url.path], timeout: 20) != nil,
              let result = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).first(where: { $0.pathExtension == "qlpreview" }) else { return nil }
        return PhoneDocument(converted: result, isSlides: ["ppt", "pptx", "pptm", "pps", "ppsx"].contains(url.pathExtension.lowercased()),
                             isWorkbook: url.pathExtension.lowercased().hasPrefix("xl"))
    }

    init?(converted folder: URL, isSlides: Bool, isWorkbook: Bool) {
        var room = Self.maximumBytes
        func whole(_ name: String) -> String? { Self.whole(name, in: folder, room: &room) }
        guard let first = whole("Preview.html") else { return nil }
        if isSlides {
            let wide = Self.matches(#"<meta name="viewport" content="width=(\d+)"#, in: first).first.flatMap { Double($0[1]) } ?? 736
            parts = [Part(name: "", html: first, layout: .slides(wide))]
            return
        }
        // Several worksheets are pages of their own, behind tabs that need a script.
        let sheets = Self.matches(#"<div class="TabHeader">([^<]*)</div><a href="(Attachment\d+\.html)">"#, in: first)
        let pages = sheets.compactMap { sheet in whole(sheet[2]).map { Part(name: Self.plain(sheet[1]), html: $0, layout: .table) } }
        parts = pages.isEmpty ? [Part(name: "", html: first, layout: isWorkbook ? .table : .flowing)] : pages
    }

    private init(parts: [Part]) { self.parts = parts }

    /// A page with its styles and pictures put into it, and without its scripts.
    private static func whole(_ name: String, in folder: URL, room: inout Int) -> String? {
        func read(_ name: String) -> Data? {
            guard let data = try? Data(contentsOf: folder.appendingPathComponent(name)), data.count <= room else { return nil }
            room -= data.count
            return data
        }
        guard var html = read(name).map({ String(decoding: $0, as: UTF8.self) }) else { return nil }
        html = replaced(#"(?s)<script\b.*?</script>"#, in: html) { _ in "" }
        html = replaced(#"<link\b[^>]*href="(Attachment\d+\.css)"[^>]*>"#, in: html) { found in
            "<style>" + (read(found[1]).map { String(decoding: $0, as: UTF8.self) } ?? "") + "</style>"
        }
        var known: [String: String] = [:]
        return replaced(#"(["'(])(Attachment\d+\.(\w+))(?=["')])"#, in: html) { found in
            // Other attachments, such as the worksheets, stay as they are.
            guard let type = UTType(filenameExtension: found[3])?.preferredMIMEType, type.hasPrefix("image/") || type == "application/pdf" else { return found[0] }
            if known[found[2]] == nil { known[found[2]] = read(found[2]).map { "data:\(type);base64," + $0.base64EncodedString() } ?? "" }
            return found[1] + (known[found[2]] ?? "")
        }
    }

    // MARK: Formatted text

    private static func formatted(_ url: URL, _ type: NSAttributedString.DocumentType) -> PhoneDocument? {
        // The type is given, so that nothing in the file makes it a web page that loads something.
        guard let text = try? NSAttributedString(url: url, options: [.documentType: type], documentAttributes: nil), text.length > 0,
              let data = try? text.data(from: NSRange(location: 0, length: text.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.html]),
              data.count <= maximumBytes else { return nil }
        return PhoneDocument(parts: [Part(name: "", html: String(decoding: data, as: UTF8.self), layout: .text)])
    }

    // MARK: Tables

    /// The cells of a CSV file. What separates them is found in the first line: in many countries it is a semicolon.
    static func rows(of text: String, tabs: Bool = false) -> [[String]] {
        var separator: Character = tabs ? "\t" : ","
        if !tabs {
            var isQuoted = false, counts: [Character: Int] = [:]
            for character in text {
                if character == "\"" { isQuoted.toggle() }
                if !isQuoted, character.isNewline { break }
                if !isQuoted, ",;\t|".contains(character) { counts[character, default: 0] += 1 }
            }
            separator = ",;\t|".max { counts[$0, default: 0] < counts[$1, default: 0] }.flatMap { counts[$0] == nil ? nil : $0 } ?? ","
        }
        var rows: [[String]] = [], row: [String] = [], cell = "", isQuoted = false, mayClose = false
        func endRow() { row.append(cell); cell = ""; if row != [""] { rows.append(row) }; row = [] }
        for character in text {
            if isQuoted {
                if mayClose {
                    mayClose = false
                    if character == "\"" { cell.append("\""); continue }
                    isQuoted = false
                } else {
                    if character == "\"" { mayClose = true } else { cell.append(character) }
                    continue
                }
            }
            if character == "\"", cell.isEmpty { isQuoted = true }
            else if character == separator { row.append(cell); cell = "" }
            else if character.isNewline { endRow(); if rows.count == maximumRows { return rows } }
            else { cell.append(character) }
        }
        if !cell.isEmpty || !row.isEmpty { endRow() }
        return rows
    }

    private static let tableStyle = "<style>table{border-collapse:collapse;font:13px -apple-system,sans-serif}td{border:1px solid #d5d5da;padding:5px 8px;max-width:280px;vertical-align:top}table.wide td{white-space:nowrap;overflow:hidden;text-overflow:ellipsis}tr:first-child td{background:#f2f2f7;font-weight:600}</style>"

    private static func table(_ rows: [[String]], cell: (String) -> String = escaped, style: String = "wide") -> String {
        tableStyle + "<table class=\"\(style)\">" + rows.map { row in "<tr>" + row.prefix(maximumColumns).map { "<td>\(cell($0))</td>" }.joined() + "</tr>" }.joined() + "</table>"
    }

    // MARK: Markdown

    static func html(of blocks: [MDBlock]) -> String {
        var html = "<style>h1,h2{border-bottom:1px solid #d5d5da;padding-bottom:4px}pre{background:#f2f2f7;padding:10px;border-radius:6px;white-space:pre-wrap;font:12px ui-monospace,monospace}code{background:#f2f2f7;border-radius:3px;padding:0 3px;font:.9em ui-monospace,monospace}blockquote{margin:8px 0;padding-left:10px;border-left:3px solid #c7c7cc;color:#555}.row{margin:4px 0 4px 20px;text-indent:-16px}a{color:#0a64d6}td{white-space:normal}</style>"
        var rows: [[String]] = []
        func endTable() {
            if !rows.isEmpty { html += table(rows, cell: inline, style: "") }
            rows = []
        }
        for block in blocks {
            // The parser of the app has no tables: their lines are paragraphs.
            if case .paragraph(let text) = block.kind, text.hasPrefix("|"), text.hasSuffix("|"), text.count > 1 {
                let cells = text.dropFirst().dropLast().split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
                if !cells.allSatisfy({ !$0.isEmpty && $0.allSatisfy { "-:".contains($0) } }) { rows.append(cells) }
                continue
            }
            endTable()
            switch block.kind {
            case .heading(let level, let text): html += "<h\(level)>\(inline(text))</h\(level)>"
            case .paragraph(let text): html += "<p>\(inline(text))</p>"
            case .bullet(let text): html += "<div class=\"row\">•&ensp;\(inline(text))</div>"
            case .checkbox(_, let isOn, let text): html += "<div class=\"row\">\(isOn ? "☑" : "☐")&ensp;\(inline(text))</div>"
            case .numbered(let number, let text): html += "<div class=\"row\">\(number).&ensp;\(inline(text))</div>"
            case .code(let text): html += "<pre>\(escaped(text))</pre>"
            case .quote(let text): html += "<blockquote>\(inline(text))</blockquote>"
            case .image(_, let alt, _): html += alt.isEmpty ? "" : "<p><i>\(escaped(alt))</i></p>"
            case .divider: html += "<hr>"
            }
        }
        endTable()
        return html
    }

    private static func inline(_ text: String) -> String {
        let styled = MarkdownParser.inline(text)
        return styled.runs.map { run in
            var part = escaped(String(styled[run.range].characters))
            let intent = run.inlinePresentationIntent ?? []
            for (kind, tag) in [(InlinePresentationIntent.code, "code"), (.emphasized, "em"), (.stronglyEmphasized, "strong"), (.strikethrough, "s")] where intent.contains(kind) {
                part = "<\(tag)>\(part)</\(tag)>"
            }
            return run.link == nil ? part : "<a href=\"#\">\(part)</a>"
        }.joined()
    }

    // MARK: Text

    static func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">").replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'").replacingOccurrences(of: "&amp;", with: "&")
    }

    private static func matches(_ pattern: String, in text: String) -> [[String]] {
        var found: [[String]] = []
        _ = replaced(pattern, in: text) { found.append($0); return "" }
        return found
    }

    private static func replaced(_ pattern: String, in text: String, with replacement: ([String]) -> String) -> String {
        guard let expression = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return text }
        let source = text as NSString
        var result = "", end = 0
        for match in expression.matches(in: text, range: NSRange(location: 0, length: source.length)) {
            result += source.substring(with: NSRange(location: end, length: match.range.location - end))
            result += replacement((0..<match.numberOfRanges).map { match.range(at: $0).location == NSNotFound ? "" : source.substring(with: match.range(at: $0)) })
            end = match.range.location + match.range.length
        }
        return result + source.substring(from: end)
    }
}

/// The document read last, as its parts are asked for one after the other.
final class PhonePages: @unchecked Sendable {
    struct Outline: Codable, Equatable {
        /// The names of the worksheets, or a single empty name.
        let parts: [String]
        /// Whether the page is drawn for the width of the screen, and has to be drawn again when that changes.
        let fitsWidth: Bool
    }

    private let queue = DispatchQueue(label: "com.kristof.finderplus.phone.pages", qos: .userInitiated)
    private var last: (key: String, document: PhoneDocument)?

    private func document(_ url: URL) -> PhoneDocument? {
        let changed = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
        let key = "\(url.path)|\(changed?.timeIntervalSince1970 ?? 0)"
        if let last, last.key == key { return last.document }
        guard PhoneDocument.canRead(url), !ProtectedArchive.isProtected(url), let document = PhoneDocument.read(url), !document.parts.isEmpty else { return nil }
        last = (key, document)
        return document
    }

    func outline(_ url: URL) async -> Outline? {
        await withCheckedContinuation { done in
            queue.async {
                done.resume(returning: autoreleasepool {
                    self.document(url).map { document in
                        var fits = false
                        if case .slides? = document.parts.first?.layout { fits = true }
                        return Outline(parts: document.parts.map(\.name), fitsWidth: fits)
                    }
                })
            }
        }
    }

    func page(_ index: Int, of url: URL, width: Int) async -> Data? {
        await withCheckedContinuation { done in
            queue.async {
                done.resume(returning: autoreleasepool {
                    guard let document = self.document(url), document.parts.indices.contains(index) else { return nil }
                    return PhoneDocument.page(document.parts[index], width: width)
                })
            }
        }
    }

    /// Forgets the document, when the phone is locked.
    func forget() { queue.async { self.last = nil } }
}
