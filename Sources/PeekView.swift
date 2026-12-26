import SwiftUI
import AppKit
import PDFKit
import AVKit
import CoreServices
import UniformTypeIdentifiers

struct PeekView: View {
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore
    @State private var showInfo = true
    @State private var pdf: PDFDocument?
    @State private var image: NSImage?
    @State private var text: String?
    @State private var whereFrom: String?
    @State private var created: Date?

    private var state: PeekState? { window.peekState }
    private var url: URL? { state?.url }

    var body: some View {
        ZStack {
            Color.black.opacity(0.55)
                .ignoresSafeArea()
                .onTapGesture { window.peekState = nil }
            if let state, let url {
                VStack(spacing: 0) {
                    header(state: state, url: url)
                    Divider().overlay(Theme.stroke)
                    HStack(spacing: 0) {
                        preview(url: url)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        if showInfo {
                            Divider().overlay(Theme.stroke)
                            infoPanel(url: url)
                                .frame(width: 240)
                        }
                    }
                    Divider().overlay(Theme.stroke)
                    footer(state: state)
                }
                .frame(maxWidth: 920, maxHeight: 650)
                .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.stroke))
                .shadow(color: .black.opacity(0.42), radius: 32, y: 12)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .padding(30)
                .task(id: url) { await load(url) }
            }
        }
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.escape) { window.peekState = nil; return .handled }
        .onKeyPress(.space) { window.peekState = nil; return .handled }
        .onKeyPress(.leftArrow) { step(-1); return .handled }
        .onKeyPress(.rightArrow) { step(1); return .handled }
    }

    private func header(state: PeekState, url: URL) -> some View {
        HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable().frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(url.displayName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                Text(subtitle(url))
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.secondary)
            }
            Spacer()
            Button("Open") {
                NSWorkspace.shared.open(url)
                store.addRecent(url)
            }
            .buttonStyle(.plain)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 12).padding(.vertical, 5)
            .background(Capsule().fill(Theme.accent))

            Menu("Open With") {
                ForEach(NSWorkspace.shared.urlsForApplications(toOpen: url), id: \.path) { app in
                    Button(app.deletingPathExtension().lastPathComponent) {
                        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
                    }
                }
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .font(.system(size: 11.5))

            ShareLink(item: url) {
                Text("Share")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.secondary)
            }
            .buttonStyle(.plain)

            Menu("Add to Workspace") {
                ForEach(store.workspaces) { ws in
                    Button(ws.name) {
                        if let idx = store.workspaces.firstIndex(where: { $0.id == ws.id }),
                           !store.workspaces[idx].paths.contains(url.path) {
                            store.workspaces[idx].paths.append(url.path)
                            window.statusMessage = "Added to \(ws.name)"
                        }
                    }
                }
                if store.workspaces.isEmpty {
                    Text("No workspaces yet")
                }
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .font(.system(size: 11.5))

            Button("Show in Folder") {
                window.peekState = nil
                window.openFolder(url.deletingLastPathComponent())
                window.activeBrowser?.selection = [url]
            }
            .buttonStyle(.plain)
            .font(.system(size: 11.5))
            .foregroundStyle(Theme.secondary)

            Button {
                showInfo.toggle()
            } label: {
                Image(systemName: "info.circle")
                    .foregroundStyle(showInfo ? Theme.accent : Theme.secondary)
            }
            .buttonStyle(.plain)
            .help("Info")

            Button {
                window.peekState = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private func preview(url: URL) -> some View {
        let ext = url.pathExtension.lowercased()
        if let pdf {
            PDFKitView(document: pdf)
                .background(Theme.subtleFill)
        } else if ["mp4", "mov", "m4v", "mpg", "mpeg"].contains(ext) {
            VideoPlayer(player: AVPlayer(url: url))
        } else if let image {
            ScrollView([.horizontal, .vertical]) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .padding(16)
            }
        } else if ["md", "markdown"].contains(ext), let text {
            MarkdownRenderedView(text: text, baseURL: url.deletingLastPathComponent())
        } else if let text {
            ScrollView {
                Text(text)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(Theme.text)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
            }
        } else {
            VStack(spacing: 10) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable().frame(width: 96, height: 96)
                Text("No preview available")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func infoPanel(url: URL) -> some View {
        let rv = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .typeIdentifierKey])
        let kind = rv?.typeIdentifier.flatMap { UTType($0)?.localizedDescription } ?? url.pathExtension.uppercased()
        return ScrollView {
            VStack(alignment: .leading, spacing: 9) {
                Text("Info")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.text)
                infoRow("Kind", kind)
                infoRow("Size", Formatters.size(Int64(rv?.fileSize ?? 0)))
                if let pdf {
                    infoRow("Pages", "\(pdf.pageCount)")
                    if let title = pdf.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String, !title.isEmpty {
                        infoRow("Title", title)
                    }
                    if let author = pdf.documentAttributes?[PDFDocumentAttribute.authorAttribute] as? String, !author.isEmpty {
                        infoRow("Author", author)
                    }
                    if let creator = pdf.documentAttributes?[PDFDocumentAttribute.creatorAttribute] as? String, !creator.isEmpty {
                        infoRow("Made with", creator)
                    }
                }
                if let image {
                    infoRow("Dimensions", "\(Int(image.size.width)) × \(Int(image.size.height))")
                }
                if let whereFrom {
                    infoRow("Where from", whereFrom)
                }
                if let created {
                    infoRow("Created", Formatters.date.string(from: created))
                }
                if let modified = rv?.contentModificationDate {
                    infoRow("Modified", RelativeDate.string(modified))
                }
                infoRow("Where", url.deletingLastPathComponent().breadcrumb)
                let tags = (try? url.resourceValues(forKeys: [.tagNamesKey]))?.tagNames ?? []
                if !tags.isEmpty {
                    HStack(spacing: 4) {
                        Text("Tags")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.tertiary)
                            .frame(width: 66, alignment: .leading)
                        ForEach(tags, id: \.self) { tag in
                            Text(tag)
                                .font(.system(size: 10))
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Capsule().fill((FinderTag.color(for: tag, on: url) ?? Theme.tertiary).opacity(0.25)))
                                .foregroundStyle(Theme.text)
                        }
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.sidebarBG.opacity(0.5))
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(Theme.tertiary)
                .frame(width: 66, alignment: .leading)
            Text(value)
                .font(.system(size: 10.5))
                .foregroundStyle(Theme.text)
                .textSelection(.enabled)
                .lineLimit(3)
        }
    }

    private func footer(state: PeekState) -> some View {
        HStack(spacing: 10) {
            Button { step(-1) } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Theme.secondary)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(Theme.strongFill))
            }
            .buttonStyle(.plain)
            .disabled(state.index == 0)
            Text("\(state.index + 1) of \(state.urls.count)")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.secondary)
            Button { step(1) } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Theme.secondary)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(Theme.strongFill))
            }
            .buttonStyle(.plain)
            .disabled(state.index >= state.urls.count - 1)
            Spacer()
            Text("← → to move · Space or Esc to close")
                .font(.system(size: 10.5))
                .foregroundStyle(Theme.tertiary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private func subtitle(_ url: URL) -> String {
        let rv = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        let size = Formatters.size(Int64(rv?.fileSize ?? 0))
        let mod = RelativeDate.string(rv?.contentModificationDate)
        return "\(url.pathExtension.uppercased()) · \(size) · \(mod)"
    }

    private func step(_ delta: Int) {
        guard var state = window.peekState else { return }
        let next = state.index + delta
        guard state.urls.indices.contains(next) else { return }
        state.index = next
        window.peekState = state
    }

    private func load(_ url: URL) async {
        pdf = nil
        image = nil
        text = nil
        whereFrom = nil
        created = nil
        let ext = url.pathExtension.lowercased()
        if ext == "pdf" {
            pdf = PDFDocument(url: url)
        } else if ["png", "jpg", "jpeg", "gif", "heic", "tiff", "bmp", "webp"].contains(ext) {
            image = NSImage(contentsOf: url)
        } else if ["md", "markdown", "txt", "text", "log", "json", "xml", "yml", "yaml", "swift", "py", "js", "ts", "sh", "c", "h", "m", "csv", "toml", "ini", "conf", "html", "css"].contains(ext) {
            text = await Task.detached(priority: .userInitiated) {
                try? String(contentsOf: url, encoding: .utf8)
            }.value
        }
        created = (try? url.resourceValues(forKeys: [.creationDateKey]))?.creationDate
        if let item = MDItemCreate(nil, url.path as CFString),
           let from = MDItemCopyAttribute(item, kMDItemWhereFroms) as? [String],
           let first = from.first {
            whereFrom = URL(string: first)?.host ?? first
        }
    }
}

struct PDFKitView: NSViewRepresentable {
    let document: PDFDocument

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.backgroundColor = .clear
        view.document = document
        return view
    }

    func updateNSView(_ nsView: PDFView, context: Context) {
        if nsView.document !== document {
            nsView.document = document
        }
    }
}
