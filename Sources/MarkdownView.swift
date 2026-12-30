import SwiftUI
import AppKit

struct MDBlock: Identifiable {
    enum Kind {
        case heading(Int, String)
        case paragraph(String)
        case bullet(String)
        case checkbox(Int, Bool, String)
        case numbered(Int, String)
        case code(String)
        case quote(String)
        case image(src: String, alt: String, maxWidth: CGFloat?)
        case divider
    }
    /// Source line index: stable across re-parses, so views keep their identity
    /// and table-of-contents jumps find their heading.
    let id: Int
    let kind: Kind
}

enum MarkdownParser {
    static func parse(_ text: String) -> [MDBlock] {
        var blocks: [MDBlock] = []
        var inCode = false
        var codeLines: [String] = []
        var codeID = 0
        let lines = text.components(separatedBy: "\n")
        for (lineIdx, rawLine) in lines.enumerated() {
            if rawLine.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                if !inCode { codeID = lineIdx }
                if inCode {
                    appendCode(codeLines, id: codeID, to: &blocks)
                    codeLines = []
                }
                inCode.toggle()
                continue
            }
            if inCode {
                codeLines.append(rawLine.hasSuffix("\r") ? String(rawLine.dropLast()) : rawLine)
                continue
            }
            // Also strips the "\r" that CRLF files leave on every line.
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            if trimmed == "<p align=\"center\">" || trimmed == "<p>" || trimmed == "</p>" { continue }
            if let img = parseImage(trimmed) {
                blocks.append(MDBlock(id: lineIdx, kind: .image(src: img.src, alt: img.alt, maxWidth: img.maxWidth)))
                continue
            }
            if let htmlHeading = parseHTMLHeading(trimmed) {
                blocks.append(MDBlock(id: lineIdx, kind: .heading(htmlHeading.level, htmlHeading.title)))
                continue
            }
            if trimmed == "---" || trimmed == "***" {
                blocks.append(MDBlock(id: lineIdx, kind: .divider))
                continue
            }
            if trimmed.hasPrefix("#") {
                let level = trimmed.prefix { $0 == "#" }.count
                let title = trimmed.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)
                blocks.append(MDBlock(id: lineIdx, kind: .heading(min(level, 6), title)))
                continue
            }
            if trimmed.hasPrefix("- [x] ") || trimmed.hasPrefix("- [X] ") {
                blocks.append(MDBlock(id: lineIdx, kind: .checkbox(lineIdx, true, String(trimmed.dropFirst(6)))))
                continue
            }
            if trimmed.hasPrefix("- [ ] ") {
                blocks.append(MDBlock(id: lineIdx, kind: .checkbox(lineIdx, false, String(trimmed.dropFirst(6)))))
                continue
            }
            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                blocks.append(MDBlock(id: lineIdx, kind: .bullet(String(trimmed.dropFirst(2)))))
                continue
            }
            if trimmed.hasPrefix("> ") {
                blocks.append(MDBlock(id: lineIdx, kind: .quote(String(trimmed.dropFirst(2)))))
                continue
            }
            if let dot = trimmed.firstIndex(of: "."),
               let num = Int(trimmed[trimmed.startIndex..<dot]),
               trimmed.index(after: dot) < trimmed.endIndex,
               trimmed[trimmed.index(after: dot)] == " " {
                let rest = String(trimmed[trimmed.index(dot, offsetBy: 2)...])
                blocks.append(MDBlock(id: lineIdx, kind: .numbered(num, rest)))
                continue
            }
            blocks.append(MDBlock(id: lineIdx, kind: .paragraph(trimmed)))
        }
        if inCode && !codeLines.isEmpty {
            appendCode(codeLines, id: codeID, to: &blocks)
        }
        return blocks
    }

    /// Very long listings are split up, so that only the visible part is laid out.
    private static func appendCode(_ lines: [String], id: Int, to blocks: inout [MDBlock]) {
        let limit = 200
        for start in stride(from: 0, to: max(1, lines.count), by: limit) {
            let part = lines[start..<min(lines.count, start + limit)]
            blocks.append(MDBlock(id: id + start, kind: .code(part.joined(separator: "\n"))))
        }
    }

    static func inline(_ text: String) -> AttributedString {
        (try? AttributedString(
            markdown: text,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(text)
    }

    private static func parseImage(_ line: String) -> (src: String, alt: String, maxWidth: CGFloat?)? {
        // Markdown syntax: ![alt](path "optional title")
        if line.hasPrefix("!["),
           let closeBracket = line.firstIndex(of: "]"),
           line.index(after: closeBracket) < line.endIndex,
           line[line.index(after: closeBracket)] == "(",
           let closeParen = line.lastIndex(of: ")"),
           closeParen > line.index(after: closeBracket) {
            let alt = String(line[line.index(line.startIndex, offsetBy: 2)..<closeBracket])
            let inner = String(line[line.index(closeBracket, offsetBy: 2)..<closeParen])
                .trimmingCharacters(in: .whitespaces)
            let src = inner.split(separator: " ", maxSplits: 1).first.map(String.init) ?? inner
            let cleaned = src.trimmingCharacters(in: CharacterSet(charactersIn: "<>"))
            if !cleaned.isEmpty {
                return (cleaned, alt, nil)
            }
        }
        // HTML syntax: <img src="..." width="128" alt="...">
        if line.lowercased().contains("<img"),
           let src = htmlAttr("src", in: line), !src.isEmpty {
            let alt = htmlAttr("alt", in: line) ?? ""
            let width = htmlAttr("width", in: line).flatMap { Double($0) }.map { CGFloat($0) }
            return (src, alt, width)
        }
        return nil
    }

    private static func parseHTMLHeading(_ line: String) -> (level: Int, title: String)? {
        let lower = line.lowercased()
        for level in 1...6 {
            let open = "<h\(level)"
            let close = "</h\(level)>"
            if lower.hasPrefix(open), lower.hasSuffix(close),
               let gt = line.firstIndex(of: ">") {
                let start = line.index(after: gt)
                let end = line.index(line.endIndex, offsetBy: -close.count)
                if start <= end {
                    let title = String(line[start..<end]).trimmingCharacters(in: .whitespaces)
                    return (level, title)
                }
            }
        }
        return nil
    }

    private static func htmlAttr(_ name: String, in tag: String) -> String? {
        let pattern = #"\#(name)\s*=\s*["']([^"']+)["']"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: tag, range: NSRange(tag.startIndex..., in: tag)),
              let range = Range(match.range(at: 1), in: tag) else { return nil }
        return String(tag[range])
    }
}

struct MarkdownRenderedView: View {
    let text: String
    var baseURL: URL? = nil
    var scrollToHeadingID: Int?
    var onToggleCheckbox: ((Int) -> Void)?

    // Parsed once per text change, not on every render.
    @State private var blocks: [MDBlock] = []

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 9) {
                    ForEach(blocks) { block in
                        view(for: block)
                            .id(block.id)
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .task(id: text) {
                // Typing restarts this; the preview follows once it pauses.
                if !blocks.isEmpty { try? await Task.sleep(nanoseconds: 120_000_000) }
                guard !Task.isCancelled else { return }
                let text = text
                let parsed = await Task.detached(priority: .userInitiated) { MarkdownParser.parse(text) }.value
                guard !Task.isCancelled else { return }
                blocks = parsed
            }
            // Links in a previewed document may only open web or mail targets,
            // never local files, apps or custom URL schemes.
            .environment(\.openURL, OpenURLAction { url in
                ["http", "https", "mailto"].contains(url.scheme?.lowercased() ?? "") ? .systemAction : .discarded
            })
            .onChange(of: scrollToHeadingID) { _, id in
                if let id {
                    withAnimation(Theme.motion(.easeInOut(duration: 0.2))) {
                        proxy.scrollTo(id, anchor: .top)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func view(for block: MDBlock) -> some View {
        switch block.kind {
        case .heading(let level, let title):
            Text(MarkdownParser.inline(title))
                .font(font(for: level))
                .foregroundStyle(Theme.text)
                .padding(.top, level <= 2 ? 10 : 4)
        case .paragraph(let text):
            Text(MarkdownParser.inline(text))
                .font(.system(size: 13.5))
                .foregroundStyle(Theme.text.opacity(0.92))
                .textSelection(.enabled)
        case .bullet(let text):
            HStack(alignment: .top, spacing: 8) {
                Text("•").foregroundStyle(Theme.accentText)
                Text(MarkdownParser.inline(text))
                    .font(.system(size: 13.5))
                    .foregroundStyle(Theme.text.opacity(0.92))
                    .textSelection(.enabled)
            }
        case .checkbox(let lineIdx, let done, let title):
            Button {
                onToggleCheckbox?(lineIdx)
            } label: {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: done ? "checkmark.square.fill" : "square")
                        .foregroundStyle(done ? Theme.accentText : Theme.tertiary)
                        .font(.system(size: 14))
                    Text(MarkdownParser.inline(title))
                        .font(.system(size: 13.5))
                        .strikethrough(done)
                        .foregroundStyle(done ? Theme.secondary : Theme.text)
                }
            }
            .buttonStyle(.plain)
        case .numbered(let num, let text):
            HStack(alignment: .top, spacing: 8) {
                Text("\(num).").foregroundStyle(Theme.tertiary).font(.system(size: 13.5, weight: .medium))
                Text(MarkdownParser.inline(text))
                    .font(.system(size: 13.5))
                    .foregroundStyle(Theme.text.opacity(0.92))
                    .textSelection(.enabled)
            }
        case .code(let code):
            ScrollView(.horizontal, showsIndicators: false) {
                Text(code)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Theme.text)
                    .textSelection(.enabled)
                    .padding(12)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.subtleFill))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.stroke))
        case .quote(let text):
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 2).fill(Theme.accent).frame(width: 3)
                Text(MarkdownParser.inline(text))
                    .font(.system(size: 13.5))
                    .foregroundStyle(Theme.secondary)
            }
            .padding(.vertical, 2)
        case .image(let src, let alt, let maxWidth):
            MarkdownImageView(src: src, alt: alt, maxWidth: maxWidth, baseURL: baseURL)
        case .divider:
            Divider().overlay(Theme.stroke)
        }
    }

    private func font(for level: Int) -> Font {
        switch level {
        case 1: return .system(size: 24, weight: .bold)
        case 2: return .system(size: 18, weight: .bold)
        case 3: return .system(size: 15, weight: .semibold)
        default: return .system(size: 13.5, weight: .semibold)
        }
    }
}

struct MarkdownPageView: View {
    let url: URL
    let onBack: () -> Void
    @State private var originalText = ""
    @State private var text = ""
    @State private var mode = 2 // 0 Preview, 1 Edit, 2 Split
    @State private var dirty = false
    @State private var showTOC = false
    @State private var jumpID: Int?
    @State private var loaded = false
    @State private var loadFailed = false
    @State private var encoding = String.Encoding.utf8
    @State private var modifiedText = ""
    /// The file's date when it was read or saved here; another one on disk means
    /// that another app has changed the file since.
    @State private var diskModified: Date?
    @State private var showConflict = false
    @EnvironmentObject private var window: WindowState

    @State private var tooLarge = false
    @State private var headings: [(id: Int, level: Int, title: String)] = []
    /// The editor would take minutes to lay out anything much longer.
    private static let maximumBytes = 8 * 1024 * 1024

    private func updateHeadings() async {
        let text = text
        let found = await Task.detached(priority: .utility) {
            MarkdownParser.parse(text).compactMap { block -> (id: Int, level: Int, title: String)? in
                if case .heading(let level, let title) = block.kind { return (block.id, level, title) }
                return nil
            }
        }.value
        if !Task.isCancelled { headings = found }
    }

    /// Asked fresh each time: a URL remembers the values it was asked for before.
    private var modifiedOnDisk: Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.resolvingSymlinksInPath().path))?[.modificationDate] as? Date
    }

    private var changedOnDisk: Bool {
        guard loaded, !loadFailed, let diskModified, let now = modifiedOnDisk else { return false }
        return abs(now.timeIntervalSince(diskModified)) > 0.001
    }

    private func refreshModified() {
        diskModified = modifiedOnDisk
        modifiedText = RelativeDate.string(diskModified)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button(action: onBack) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.secondary)
                        .frame(width: 26, height: 24)
                        .background(Circle().fill(Theme.subtleFill))
                }
                .buttonStyle(.plain)
                .help("Back")
                .accessibilityLabel("Back")

                VStack(alignment: .leading, spacing: 1) {
                    Text(url.labelName)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Theme.text)
                    Text("\(url.deletingLastPathComponent().labelName) · changed \(modifiedText)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.tertiary)
                }

                Spacer()

                if dirty {
                    StatusPill(text: "Edited", color: Theme.orange)
                    Button("Revert") {
                        text = originalText
                        dirty = false
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Theme.subtleFill))
                }

                Button("Save") { save() }
                    .disabled(loadFailed)
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(dirty ? Theme.onAccent : Theme.tertiary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(dirty ? Theme.accent : Theme.subtleFill))
                    .disabled(!dirty)
                    .keyboardShortcut("s")

                HStack(spacing: 1) {
                    ForEach([(0, "Preview"), (1, "Edit"), (2, "Split")], id: \.0) { idx, label in
                        Button(L10n.ui(label)) { mode = idx }
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: mode == idx ? .semibold : .medium))
                            .foregroundStyle(mode == idx ? Theme.text : Theme.secondary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(mode == idx ? Theme.strongFill : Color.clear))
                    }
                }
                .padding(2)
                .background(Capsule().fill(Theme.subtleFill))

                Button {
                    showTOC.toggle()
                } label: {
                    Image(systemName: "list.bullet.indent")
                        .font(.system(size: 12))
                        .foregroundStyle(showTOC ? Theme.accentText : Theme.secondary)
                        .frame(width: 26, height: 24)
                        .background(RoundedRectangle(cornerRadius: 6).fill(showTOC ? Theme.accentSoft : Theme.subtleFill))
                }
                .buttonStyle(.plain)
                .help("On This Page")
                .accessibilityLabel("On This Page")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Theme.sidebarBG.opacity(0.6))

            Divider().overlay(Theme.stroke)

            HStack(spacing: 0) {
                if mode == 1 || mode == 2 {
                    PlainTextEditor(text: $text, fontSize: 13)
                        .background(Theme.windowBG)
                        .onChange(of: text) { _, new in dirty = (new != originalText) }
                }
                if mode == 2 {
                    Divider().overlay(Theme.stroke)
                }
                if mode == 0 || mode == 2 {
                    MarkdownRenderedView(text: text, baseURL: url.deletingLastPathComponent(), scrollToHeadingID: jumpID) { lineIdx in
                        toggleCheckbox(atLine: lineIdx)
                    }
                    .background(Theme.card.opacity(0.4))
                }
                if showTOC {
                    Divider().overlay(Theme.stroke)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L("On This Page").uppercased())
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(Theme.tertiary)
                            .padding(.horizontal, 12)
                            .padding(.top, 12)
                        ScrollView {
                            VStack(alignment: .leading, spacing: 3) {
                                ForEach(headings, id: \.id) { heading in
                                    Button {
                                        jumpID = heading.id
                                    } label: {
                                        Text(heading.title)
                                            .font(.system(size: heading.level <= 2 ? 12 : 11, weight: heading.level <= 2 ? .semibold : .regular))
                                            .foregroundStyle(Theme.secondary)
                                            .padding(.leading, CGFloat(max(0, heading.level - 1)) * 10 + 12)
                                            .padding(.trailing, 10)
                                            .padding(.vertical, 3)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .frame(width: 190)
                    .background(Theme.sidebarBG.opacity(0.5))
                    .task(id: text) { await updateHeadings() }
                }
            }
        }
        .background(Theme.windowBG)
        .overlay {
            if loadFailed {
                Text(tooLarge ? "This file is too large to edit here." : "This file couldn’t be read as text, so it can’t be edited here.")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Theme.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.windowBG)
            } else if !loaded {
                // Covers the editor, so nothing can be typed that loading would replace.
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.windowBG)
            }
        }
        .task {
            // Load once: a re-appear must not discard unsaved edits.
            guard !loaded else { return }
            await load()
        }
        // Leaving the page (Back, another sidebar item, another file) keeps edits.
        .onDisappear { saveOnLeaving() }
        // Quitting doesn't make the page disappear first.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in saveOnLeaving() }
        // Edited in another app meanwhile: show that text, unless there are edits here.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if !dirty, changedOnDisk { Task { await load() } }
        }
        .confirmationDialog(Text("“\(url.lastPathComponent)” was changed by another app."), isPresented: $showConflict, titleVisibility: .visible) {
            Button("Keep My Version") { save(overwriting: true) }
            Button("Load the Changed File", role: .destructive) { Task { await load() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Keeping your version replaces the other app’s changes. Loading the changed file discards your edits.")
        }
    }

    private func load() async {
        let url = url
        let limit = Self.maximumBytes
        let result = await Task.detached(priority: .userInitiated) { () -> (text: String?, encoding: String.Encoding, tooLarge: Bool, modified: Date?) in
            let real = url.resolvingSymlinksInPath()
            let attributes = try? FileManager.default.attributesOfItem(atPath: real.path)
            let modified = attributes?[.modificationDate] as? Date
            if ((attributes?[.size] as? NSNumber)?.intValue ?? 0) > limit { return (nil, .utf8, true, modified) }
            var used = String.Encoding.utf8
            let content = (try? String(contentsOf: url, encoding: .utf8)) ?? (try? String(contentsOf: url, usedEncoding: &used))
            return (content, used, false, modified)
        }.value
        guard !Task.isCancelled else { return }
        if let content = result.text {
            encoding = result.encoding
            originalText = content
            text = content
            loadFailed = false
        } else {
            // Never present an unreadable file as empty: saving would wipe it.
            tooLarge = result.tooLarge
            loadFailed = true
        }
        dirty = false
        loaded = true
        diskModified = result.modified
        modifiedText = RelativeDate.string(result.modified)
    }

    /// Edits are kept when the page goes away. If another app changed the file
    /// meanwhile, neither version is thrown away: the edits go into a file beside it.
    private func saveOnLeaving() {
        guard dirty, loaded, !loadFailed else { return }
        guard changedOnDisk else { save(); return }
        let real = url.resolvingSymlinksInPath()
        let copy = FileOps.uniqueDestination(for: real, in: real.deletingLastPathComponent())
        do {
            try Self.write(text, to: copy, encoding: text.canBeConverted(to: encoding) ? encoding : .utf8)
            dirty = false
            window.errorMessage = L("Another app changed “\(url.lastPathComponent)”, so your edits were saved as “\(copy.lastPathComponent)”.")
        } catch {
            window.errorMessage = L("Your edits to “\(url.lastPathComponent)” could not be saved: \(error.localizedDescription)")
        }
    }

    private func toggleCheckbox(atLine idx: Int) {
        guard !loadFailed else { return }
        // The lines on screen are no longer the file's: show those first.
        if !dirty, changedOnDisk { Task { await load() }; return }
        var lines = text.components(separatedBy: "\n")
        guard lines.indices.contains(idx) else { return }
        if lines[idx].contains("- [ ] ") {
            lines[idx] = lines[idx].replacingOccurrences(of: "- [ ] ", with: "- [x] ")
        } else if lines[idx].contains("- [x] ") {
            lines[idx] = lines[idx].replacingOccurrences(of: "- [x] ", with: "- [ ] ")
        } else if lines[idx].contains("- [X] ") {
            lines[idx] = lines[idx].replacingOccurrences(of: "- [X] ", with: "- [ ] ")
        }
        text = lines.joined(separator: "\n")
        save()
    }

    private func save(overwriting: Bool = false) {
        guard loaded, !loadFailed else { return }
        // Saving would silently replace what another app wrote since.
        if !overwriting, changedOnDisk { showConflict = true; return }
        do {
            // Keep the file's own encoding unless the text no longer fits it.
            let target = text.canBeConverted(to: encoding) ? encoding : .utf8
            try Self.write(text, to: url, encoding: target)
            encoding = target
            originalText = text
            dirty = false
            refreshModified()
        } catch {
            window.errorMessage = L("Your edits to “\(url.lastPathComponent)” could not be saved: \(error.localizedDescription)")
        }
    }

    /// Replaces the file's text and nothing else. `String.write(atomically:)` puts
    /// a new file in its place, which loses the Finder tags, the comment and the
    /// date created, and turns a link into a copy of what it pointed to.
    static func write(_ text: String, to url: URL, encoding: String.Encoding) throws {
        guard let data = text.data(using: encoding) else { throw CocoaError(.fileWriteInapplicableStringEncoding) }
        let fm = FileManager.default
        let real = url.resolvingSymlinksInPath()
        if fm.fileExists(atPath: real.path),
           let stage = try? fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: real, create: true) {
            defer { try? fm.removeItem(at: stage) }
            let draft = stage.appendingPathComponent(real.lastPathComponent)
            do {
                try data.write(to: draft)
                // The replacement keeps the tags and dates of the file, but not who may read it.
                if let mode = (try? fm.attributesOfItem(atPath: real.path))?[.posixPermissions] {
                    try? fm.setAttributes([.posixPermissions: mode], ofItemAtPath: draft.path)
                }
                _ = try fm.replaceItemAt(real, withItemAt: draft)
                return
            } catch {
                // Such as a folder that takes no new files: write into the file itself.
            }
        }
        try data.write(to: real, options: [])
    }
}



private struct MarkdownImageView: View {
    let src: String
    let alt: String
    let maxWidth: CGFloat?
    let baseURL: URL?

    @State private var approvedRemoteURL: URL?

    private var remoteURL: URL? { MarkdownImageSource.remoteURL(src) }

    private var resolvedLocalURL: URL? {
        guard MarkdownImageSource.isLocalPath(src) else { return nil }
        let decoded = src.removingPercentEncoding ?? src
        if decoded.hasPrefix("/") {
            return URL(fileURLWithPath: decoded)
        }
        if let baseURL {
            return baseURL.appendingPathComponent(decoded).standardizedFileURL
        }
        return URL(fileURLWithPath: decoded)
    }

    var body: some View {
        Group {
            if let local = resolvedLocalURL {
                DiskImage(path: local.path) { img in
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: maxWidth ?? .infinity, alignment: .leading)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.stroke))
                } placeholder: { placeholder }
            } else if let remote = remoteURL, approvedRemoteURL == remote {
                AsyncImage(url: remote) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(maxWidth: maxWidth ?? .infinity, alignment: .leading)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    default:
                        placeholder
                    }
                }
            } else if let remote = remoteURL {
                VStack(alignment: .leading, spacing: 6) {
                    placeholder
                    Text("Remote image from \(remote.host ?? "an external server") blocked for privacy.")
                        .font(.caption).foregroundStyle(Theme.secondary)
                    Button("Load Remote Image") { approvedRemoteURL = remote }
                        .help("Loading this image contacts the external server.")
                }
            } else {
                placeholder
            }
        }
        .padding(.vertical, 4)
    }

    private var placeholder: some View {
        HStack(spacing: 6) {
            Image(systemName: "photo")
                .foregroundStyle(Theme.tertiary)
            Text(alt.isEmpty ? src : alt)
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.subtleFill))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.stroke))
    }
}


// Classify source URLs without initiating any network request.
enum MarkdownImageSource {
    static func remoteURL(_ source: String) -> URL? {
        let input = source.hasPrefix("//") ? "https:" + source : source
        guard let url = URL(string: input), let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme), url.host != nil else { return nil }
        return url
    }
    static func isLocalPath(_ source: String) -> Bool {
        remoteURL(source) == nil && URLComponents(string: source)?.scheme == nil && !source.hasPrefix("//")
    }
}
