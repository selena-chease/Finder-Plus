import SwiftUI
import AppKit
import PDFKit
import UniformTypeIdentifiers

struct PeekView: View {
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore
    @State private var showInfo = true
    @State private var payload: FilePreviewPayload?
    @State private var loadedURL: URL?
    // File facts for the header and info panel, read off the main thread once
    // per previewed file rather than on every render.
    @State private var facts: PeekFacts?
    private var currentFacts: PeekFacts? { facts?.url == url ? facts : nil }
    private var currentPayload: FilePreviewPayload? { loadedURL == url ? payload : nil }
    @FocusState private var focused: Bool

    private var state: PeekState? { window.peekState }
    private var url: URL? { state?.url }
    /// A drive has no folder around it to show, and can't be sent.
    private var isDrive: Bool { url.map(store.isDriveRoot) == true }

    var body: some View {
        ZStack {
            Color.black.opacity(0.4)
                .ignoresSafeArea()
                .onTapGesture { window.peekState = nil }
            if let state, let url {
                VStack(spacing: 0) {
                    header(state: state, url: url)
                    Divider().overlay(Theme.stroke)
                    HStack(spacing: 0) {
                        CommonFilePreview(url: url, payload: currentPayload)
                            .id(url)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            // The file itself is read on a plain background.
                            .background(Theme.card)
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
                // Gray text on clear glass is hard to read over the darkened window.
                .background(Theme.card.opacity(WindowChrome.cover))
                .clipShape(RoundedRectangle(cornerRadius: 20))
                .liquidGlass(RoundedRectangle(cornerRadius: 20), fill: Theme.card, floats: true)
                .padding(30)
                .task(id: url) { await load(url) }
            }
        }
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .task { await Task.yield(); focused = true }
        .background(PeekKeyMonitor(onOpen: { window.peekOpenedFromTable = $0 }, onKey: { code in
            switch code {
            case 53, 49: window.peekState = nil; return true
            case 123: window.stepPeek(-1); return true
            case 124: window.stepPeek(1); return true
            // A text or PDF that was clicked scrolls with these.
            case 125, 126:
                guard !PeekKeyMonitor.scrollsPreview(NSApp.keyWindow?.firstResponder) else { return false }
                window.stepPeek(code == 126 ? KeyMove.up : .down)
                return true
            default: return false
            }
        }))
        .onExitCommand { window.peekState = nil }
    }

    private func header(state: PeekState, url: URL) -> some View {
        HStack(spacing: 10) {
            AsyncFileIcon(url: url).frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(url.labelName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                Text(subtitle(url))
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.secondary)
            }
            Spacer()
            Button(ProtectedArchive.isProtected(url) ? "Unlock" : "Open") {
                if ProtectedArchive.isProtected(url) { window.peekState = nil; window.unlock([url]) }
                else if isDrive { window.peekState = nil; window.openFolder(url) }
                // The app's own way of opening: a folder opens here and not in Finder,
                // a Markdown file on its page, and an alias leads to its folder.
                else { window.peekState = nil; window.open([url], in: state.browser) }
            }
            .buttonStyle(.plain)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(Theme.onAccent)
            .padding(.horizontal, 12).padding(.vertical, 5)
            .background(Capsule().fill(Theme.accent))

            Menu("Open With") {
                ForEach(currentFacts?.apps ?? [], id: \.path) { app in
                    Button(app.deletingPathExtension().lastPathComponent) {
                        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
                    }
                }
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .font(.system(size: 11.5))

            if !isDrive {
                let shared = FileShareTargets.files([url])
                FileShareToolbarButton(urls: shared, title: store.t("browser.share"))
                AirDropToolbarButton(urls: shared)
            }

            if store.showWorkspaces {
                Menu("Add to Workspace") {
                    ForEach(store.workspaces) { ws in
                        Button(ws.name) {
                            if let idx = store.workspaces.firstIndex(where: { $0.id == ws.id }),
                               !store.workspaces[idx].paths.contains(url.path) {
                                store.workspaces[idx].paths.append(url.path)
                                window.statusMessage = L("Added to \(ws.name)")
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
            }

            if !isDrive {
                Button("Show in Folder") {
                    window.peekState = nil
                    window.showInFolder(url, isFolder: false)
                }
                .buttonStyle(.plain)
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.secondary)
            }

            Button {
                showInfo.toggle()
            } label: {
                Image(systemName: "info.circle")
                    .foregroundStyle(showInfo ? Theme.accentText : Theme.secondary)
                    .frame(minWidth: 20, minHeight: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Info")
            .accessibilityLabel("Info")

            Button {
                window.peekState = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.secondary)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
                    .hoverFill(Circle())
            }
            .buttonStyle(.plain)
            .help("Close")
            .accessibilityLabel("Close")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func infoPanel(url: URL) -> some View {
        let facts = currentFacts
        return ScrollView {
            VStack(alignment: .leading, spacing: 9) {
                Text("Info")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.text)
                infoRow("Kind", facts.map { L10n.ui($0.kind) } ?? url.pathExtension.uppercased())
                if let size = facts?.size, size > 0 { infoRow("Size", Formatters.size(size)) }
                if let payload = currentPayload, case .pdf(let pdf) = payload.content {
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
                if let dimensions = currentPayload?.dimensions { infoRow("Dimensions", dimensions) }
                if let whereFrom = currentPayload?.whereFrom {
                    infoRow("Where from", whereFrom)
                }
                if let created = currentPayload?.created {
                    infoRow("Created", Formatters.date(created))
                }
                if let modified = facts?.modified {
                    infoRow("Modified", RelativeDate.string(modified))
                }
                if !isDrive { infoRow("Where", url.deletingLastPathComponent().breadcrumb) }
                let tags = facts?.tags ?? []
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
                                .background(Capsule().fill((FinderTag.color(for: tag) ?? Theme.tertiary).opacity(0.25)))
                                .foregroundStyle(Theme.text)
                        }
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text(L10n.ui(label))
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
            Button { window.stepPeek(-1) } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Theme.secondary)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(Theme.strongFill))
                    .contentShape(Circle())
                    .hoverFill(Circle())
            }
            .buttonStyle(.plain)
            .disabled(state.index == 0)
            .help("Previous")
            .accessibilityLabel("Previous")
            Text("\(state.index + 1) of \(state.urls.count)")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.secondary)
            Button { window.stepPeek(1) } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Theme.secondary)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(Theme.strongFill))
                    .contentShape(Circle())
                    .hoverFill(Circle())
            }
            .buttonStyle(.plain)
            .disabled(state.index >= state.urls.count - 1)
            .help("Next")
            .accessibilityLabel("Next")
            Spacer()

        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private func subtitle(_ url: URL) -> String {
        [url.pathExtension.uppercased(), Formatters.size(currentFacts?.size ?? 0), RelativeDate.string(currentFacts?.modified)]
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func load(_ url: URL) async {
        payload = nil
        loadedURL = nil
        let read = await Task.detached(priority: .userInitiated) { PeekFacts.read(url) }.value
        guard !Task.isCancelled, self.url == url else { return }
        facts = read
        let loaded = await FilePreviewPayload.load(url)
        guard !Task.isCancelled, self.url == url else { return }
        payload = loaded
        loadedURL = url
    }

}

struct PeekFacts {
    let url: URL
    let kind: String
    let size: Int64
    let modified: Date?
    let tags: [String]
    let tagColors: [String: Int]
    let apps: [URL]

    static func read(_ url: URL) -> PeekFacts {
        let rv = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .isDirectoryKey, .isVolumeKey, .typeIdentifierKey])
        let kind = rv?.isDirectory == true && rv?.isVolume != true ? "Folder"
            : (rv?.typeIdentifier.flatMap { KindNames.description(for: $0) } ?? url.pathExtension.uppercased())
        return PeekFacts(url: url, kind: kind, size: Int64(rv?.fileSize ?? 0), modified: rv?.contentModificationDate,
                         tags: FinderTag.names(on: url), tagColors: FinderTag.colorIndices(on: url),
                         apps: NSWorkspace.shared.urlsForApplications(toOpen: url))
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

// A local monitor catches Peek controls even when a native PDF or Quick Look
// subview owns first responder. It is scoped to this window and removed on close.
// Closing also returns the keyboard to a table that had it before. The other
// folder views take it back themselves; see `BrowserPane`.
private struct PeekKeyMonitor: NSViewRepresentable {
    /// Told whether a table had the keyboard.
    let onOpen: (Bool) -> Void
    let onKey: (UInt16) -> Bool
    final class Coordinator {
        var monitor: Any?
        var onKey: ((UInt16) -> Bool)?
        weak var window: NSWindow?
        weak var previousTable: NSTableView?
    }
    final class Probe: NSView {
        var entered: ((NSWindow) -> Void)?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { entered?(window) }
        }
    }
    static func scrollsPreview(_ responder: NSResponder?) -> Bool {
        if let text = responder as? NSText { return text.enclosingScrollView != nil }
        return sequence(first: responder as? NSView, next: { $0?.superview }).prefix { $0 != nil }.contains { $0 is PDFView }
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSView {
        let view = Probe()
        let coordinator = context.coordinator
        coordinator.onKey = onKey
        view.entered = { [weak coordinator] window in
            guard let coordinator, coordinator.window == nil else { return }
            coordinator.window = window
            coordinator.previousTable = window.firstResponder as? NSTableView
            onOpen(coordinator.previousTable != nil)
        }
        coordinator.monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak view, weak coordinator] event in
            guard let view, let window = view.window, event.window === window,
                  event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty else { return event }
            return coordinator?.onKey?(event.keyCode) == true ? nil : event
        }
        return view
    }
    func updateNSView(_ view: NSView, context: Context) { context.coordinator.onKey = onKey }
    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
        if let monitor = coordinator.monitor { NSEvent.removeMonitor(monitor) }
        coordinator.monitor = nil
        guard let window = coordinator.window, let table = coordinator.previousTable else { return }
        // After SwiftUI has taken the preview, and its focus, out of the window.
        DispatchQueue.main.async { window.makeFirstResponder(table) }
    }
}
