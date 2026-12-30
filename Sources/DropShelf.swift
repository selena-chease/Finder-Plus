import SwiftUI
import AppKit
import Carbon.HIToolbox

@MainActor
final class ShelfController: NSObject, ObservableObject {
    static let shared = ShelfController()

    @Published var holding: [URL] = []
    @Published var status: String?
    @Published var lastJournal: [FileJournalEntry] = []

    private var panel: NSPanel?
    private var hotKeyRef: EventHotKeyRef?
    private var store: AppStore?
    private var registered = false

    func attach(store: AppStore) {
        self.store = store
        guard !registered else { return }
        registered = true
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ -> OSStatus in
            DispatchQueue.main.async { ShelfController.shared.toggle() }
            return noErr
        }, 1, &eventType, nil, nil)
        let hotKeyID = EventHotKeyID(signature: OSType(0x464C5348), id: 1)
        RegisterEventHotKey(UInt32(kVK_Space), UInt32(optionKey), hotKeyID, GetApplicationEventTarget(), 0, &hotKeyRef)
    }

    func toggle() {
        if let panel, panel.isVisible {
            panel.orderOut(nil)
        } else {
            show()
        }
    }

    private func show() {
        guard let store else { return }
        let width: CGFloat = 540
        let height: CGFloat = 290
        if panel == nil {
            let p = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.level = .statusBar
            p.isFloatingPanel = true
            p.hidesOnDeactivate = false
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            p.isReleasedWhenClosed = false
            let view = ShelfView()
                .environmentObject(self)
                .environmentObject(store)
            p.contentView = NSHostingView(rootView: view)
            panel = p
        }
        // Position anchored centered at top edge of the active screen (notch drawer style)
        if let screen = NSScreen.main ?? NSScreen.screens.first {
            let frame = screen.frame
            let x = frame.midX - width / 2
            let y = frame.maxY - height
            panel?.setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
        }
        panel?.makeKeyAndOrderFront(nil)
    }

    func hold(_ urls: [URL]) {
        for url in urls where url.isFileURL && !holding.contains(url) { holding.append(url) }
    }

    func dropOnPinned(_ urls: [URL], folder: URL, copy option: Bool) {
        let command = NSEvent.modifierFlags.contains(.command)
        // Apps of macOS shown in Applications are already there, though on another volume.
        let urls = option ? urls : urls.filter { !SystemApplications.isListed($0, in: folder) }
        Task {
            let copy = await Task.detached(priority: .userInitiated) {
                FileOps.dropCopies(urls, to: folder, option: option, command: command)
            }.value
            do {
                if copy {
                    let journal = try await Task.detached(priority: .userInitiated) {
                        try FileOps.copy(urls, to: folder)
                    }.value
                    lastJournal = journal
                    status = L("Copied \(journal.count) item\(L10n.s(journal.count)) to \(folder.displayName)")
                } else {
                    let journal = try await Task.detached(priority: .userInitiated) {
                        try FileOps.move(urls, to: folder)
                    }.value
                    lastJournal = journal
                    status = L("Moved \(journal.count) item\(L10n.s(journal.count)) to \(folder.displayName)")
                }
            } catch {
                if let partial = error as? TransferBatchError, !partial.journal.isEmpty {
                    lastJournal = partial.journal
                }
                status = error.localizedDescription
            }
        }
    }

    func undoLast() {
        let journal = lastJournal
        guard !journal.isEmpty else { return }
        lastJournal = []
        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    _ = try FileOps.undo(journal)
                }.value
                status = L("Undid last action")
            } catch {
                if let partial = error as? UndoBatchError, lastJournal.isEmpty {
                    lastJournal = partial.remaining
                }
                status = error.localizedDescription
            }
        }
    }
}

/// A held file: drag it out to use it, or click it where `copy` is given.
struct ShelfTile: View {
    let url: URL
    let size: CGFloat
    var copy: (() -> Void)?

    var body: some View {
        thumbnail
            .help(copy == nil ? url.labelName : "\(url.labelName)\n\(L("Click to copy"))")
            .accessibilityLabel(url.labelName)
            .draggable(url)
            .contextMenu {
                if let copy { Button("Copy", action: copy) }
                Button("Open") { NSWorkspace.shared.openInBackground(url) }
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                Button("Remove") { ShelfController.shared.holding.removeAll { $0 == url } }
            }
    }

    @ViewBuilder private var thumbnail: some View {
        let image = FileThumbnail(url: url, size: size, corner: 6).contentShape(Rectangle())
        if let copy { Button(action: copy) { image }.buttonStyle(.plain) } else { image }
    }
}

/// The held files at the top of the sidebar, shared with the notch shelf.
/// A click copies a file; a click beside the files copies all of them.
struct SidebarShelf: View {
    @EnvironmentObject var window: WindowState
    @ObservedObject private var shelf = ShelfController.shared
    @State private var targeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if shelf.holding.isEmpty {
                Button { shelf.toggle() } label: {
                    Label("Drop Shelf", systemImage: "tray.and.arrow.down")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("⌥Space")
            } else {
                HStack(spacing: 6) {
                    Button { shelf.toggle() } label: {
                        Label("Drop Shelf", systemImage: "tray.and.arrow.down")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.secondary)
                            .lineLimit(1)
                            .contentShape(Rectangle())
                    }
                    .help("⌥Space")
                    Spacer(minLength: 0)
                    Button("Clear") { shelf.holding = [] }
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.accent)
                }
                .buttonStyle(.plain)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(shelf.holding, id: \.self) { url in
                            ShelfTile(url: url, size: 34) { window.copyToClipboard(urls: [url], cut: false) }
                        }
                    }
                }
                .frame(height: 34)
            }
        }
        .padding(9)
        .background(RoundedRectangle(cornerRadius: 9).fill(targeted ? Theme.accentSoft : Theme.subtleFill))
        .overlay(RoundedRectangle(cornerRadius: 9)
            .strokeBorder(targeted ? Theme.accent : Theme.stroke, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
        .contentShape(Rectangle())
        .onTapGesture { window.copyToClipboard(urls: shelf.holding, cut: false) }
        .dropDestination(for: URL.self) { urls, _ in
            shelf.hold(urls)
            return urls.contains(where: \.isFileURL)
        } isTargeted: { targeted = $0 }
        .padding(.horizontal, 10)
        .padding(.top, 8)
        .padding(.bottom, 2)
    }
}

struct ShelfView: View {
    @EnvironmentObject var shelf: ShelfController
    @EnvironmentObject var store: AppStore

    private let drawerShape = UnevenRoundedRectangle(
        topLeadingRadius: 0,
        bottomLeadingRadius: 24,
        bottomTrailingRadius: 24,
        topTrailingRadius: 0
    )

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerRow
            pinnedSection
            holdingSection
            statusRow
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 16)
        .frame(width: 540, height: 290, alignment: .top)
        .background(drawerShape.fill(Color(hex: 0x0E0E12).opacity(0.96)))
        .overlay(drawerShape.strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
        .onKeyPress(.escape) {
            shelf.toggle()
            return .handled
        }
    }

    private var headerRow: some View {
        HStack {
            Text("Drop Shelf")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.white)
            Spacer()
            Text("Drop files here")
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.55))
            Button { shelf.toggle() } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(0.55))
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Close")
            .accessibilityLabel("Close")
        }
        .padding(.top, 22)
    }

    @ViewBuilder
    private var pinnedSection: some View {
        if store.pinnedFolders.isEmpty {
            Text("Pin folders from any folder’s context menu to see them in the notch.")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.6))
                .frame(maxWidth: .infinity, minHeight: 54)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(store.pinnedFolders, id: \.self) { path in
                        pinnedTarget(URL(fileURLWithPath: path))
                    }
                }
            }
        }
    }

    private func pinnedTarget(_ url: URL) -> some View {
        VStack(spacing: 5) {
            FolderIcon(url: url, color: Theme.accent, width: 48)
            Text(url.displayName)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.white)
                .lineLimit(1)
                .frame(width: 78)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 6)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.white.opacity(0.12)))
        .takesFiles(RoundedRectangle(cornerRadius: 10)) { urls in
            let isCopy = NSEvent.modifierFlags.contains(.option)
            shelf.dropOnPinned(urls, folder: url, copy: isCopy)
            return true
        }
    }

    private var holdingSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("HOLDING")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(.white.opacity(0.5))
                Spacer()
                if !shelf.holding.isEmpty {
                    Button("Clear") { shelf.holding = [] }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.65))
                }
            }
            if shelf.holding.isEmpty {
                Text("Drop files here to hold them for later")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.45))
                    .frame(maxWidth: .infinity, minHeight: 54)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(shelf.holding, id: \.self) { url in
                            holdingTile(url)
                        }
                    }
                }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.white.opacity(0.1), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
        .takesFiles(RoundedRectangle(cornerRadius: 10)) { urls in
            shelf.hold(urls)
            return true
        }
    }

    private func holdingTile(_ url: URL) -> some View {
        VStack(spacing: 4) {
            FileThumbnail(url: url, size: 42, corner: 6)
            Text(url.displayName)
                .font(.system(size: 9.5))
                .foregroundStyle(.white)
                .lineLimit(1)
                .frame(width: 58)
        }
        .draggable(url)
        .contextMenu {
            Button("Open") { NSWorkspace.shared.openInBackground(url) }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            Button("Remove") { shelf.holding.removeAll { $0 == url } }
        }
    }

    @ViewBuilder
    private var statusRow: some View {
        if let status = shelf.status {
            HStack {
                Text(status)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
                if !shelf.lastJournal.isEmpty {
                    Button("Undo") { shelf.undoLast() }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                }
                Spacer()
            }
        }
    }
}
