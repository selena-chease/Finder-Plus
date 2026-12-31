import SwiftUI
import AppKit
import Carbon.HIToolbox
import Combine

/// macOS keeps windows below the menu bar; the drawer has to reach the notch in it.
private final class DrawerPanel: NSPanel {
    var coversMenuBar = false

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        coversMenuBar ? frameRect : super.constrainFrameRect(frameRect, to: screen)
    }
}

/// Lies over the notch, where there is nothing to see or click, and tells when
/// the pointer or dragged files get there. Costs nothing while the pointer is elsewhere.
private final class NotchSensor: NSPanel {
    init(frame: NSRect, entered: @escaping (_ dragging: Bool) -> Void) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .statusBar
        hidesOnDeactivate = false
        ignoresMouseEvents = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        let view = NotchSensorView(frame: NSRect(origin: .zero, size: frame.size))
        view.entered = entered
        contentView = view
        setFrame(frame, display: false)
    }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

private final class NotchSensorView: NSView {
    var entered: (Bool) -> Void = { _ in }

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { nil }

    override func mouseEntered(with event: NSEvent) { entered(false) }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        entered(true)
        return []
    }
}

@MainActor
final class ShelfController: NSObject, ObservableObject {
    static let shared = ShelfController()

    @Published var holding: [URL] = []
    @Published var status: String?
    @Published var lastJournal: [FileJournalEntry] = []

    /// The size of the notch the drawer comes out of; nil on a screen without one.
    @Published private(set) var notch: CGSize?
    @Published private(set) var expanded = true

    nonisolated static let drawerWidth: CGFloat = 540
    /// Room for the drawer with everything in it.
    nonisolated static let panelHeight: CGFloat = 340
    private var drawerHeight: CGFloat = 0
    private var panel: DrawerPanel?
    private var isOpen = false
    /// Counts openings and closings, so that an interrupted one doesn't finish later.
    private var turn = 0
    private var sensor: NotchSensor?
    private var sensing: Set<AnyCancellable> = []
    private var leaving: Timer?
    private var closedAt = Date.distantPast
    private var hotKeyRef: EventHotKeyRef?
    private var store: AppStore?
    private var registered = false

    func attach(store: AppStore) {
        self.store = store
        guard !registered else { return }
        registered = true
        store.$openShelfAtNotch.removeDuplicates()
            .sink { [weak self] on in self?.placeSensor(on) }
            .store(in: &sensing)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.placeSensor(self?.store?.openShelfAtNotch == true) }
            .store(in: &sensing)
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ -> OSStatus in
            DispatchQueue.main.async { ShelfController.shared.toggle() }
            return noErr
        }, 1, &eventType, nil, nil)
        let hotKeyID = EventHotKeyID(signature: OSType(0x464C5348), id: 1)
        RegisterEventHotKey(UInt32(kVK_Space), UInt32(optionKey), hotKeyID, GetApplicationEventTarget(), 0, &hotKeyRef)
    }

    func toggle() {
        if isOpen { close() } else { show() }
    }

    private func placeSensor(_ on: Bool) {
        sensor?.orderOut(nil)
        sensor = nil
        guard on, let screen = NSScreen.screens.first(where: { Self.notchSize(of: $0) != nil }),
              let size = Self.notchSize(of: screen) else { return }
        let frame = NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height, width: size.width, height: size.height)
        let sensor = NotchSensor(frame: frame) { [weak self] dragging in self?.enteredNotch(frame, dragging: dragging, screen: screen) }
        sensor.orderFrontRegardless()
        self.sensor = sensor
    }

    /// A pointer that only crosses the notch doesn't open the shelf; dragged files do at once.
    private func enteredNotch(_ frame: NSRect, dragging: Bool, screen: NSScreen) {
        // When the shelf closes under the pointer, that is not a new arrival.
        guard !isOpen, Date().timeIntervalSince(closedAt) > 0.6 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + (dragging ? 0 : 0.15)) { [weak self] in
            // The top row of the screen is on the edge of the frame.
            guard let self, !self.isOpen, self.sensor != nil,
                  frame.insetBy(dx: -1, dy: -1).contains(NSEvent.mouseLocation) else { return }
            self.show(on: screen)
            self.closeWhenPointerLeaves()
        }
    }

    /// In the default mode of the run loop, so a menu or a drag from the shelf keeps it open.
    private func closeWhenPointerLeaves() {
        var outside = 0
        leaving?.invalidate()
        leaving = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isOpen, let panel = self.panel else { return }
                let drawer = NSRect(x: panel.frame.minX, y: panel.frame.maxY - self.drawerHeight, width: panel.frame.width, height: self.drawerHeight)
                let inside = drawer.insetBy(dx: -12, dy: -12).contains(NSEvent.mouseLocation)
                outside = inside || NSEvent.pressedMouseButtons != 0 ? 0 : outside + 1
                if outside >= 4 { self.close() }
            }
        }
    }

    private func close() {
        isOpen = false
        closedAt = Date()
        leaving?.invalidate()
        leaving = nil
        turn += 1
        guard notch != nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            panel?.orderOut(nil)
            return
        }
        let turn = turn
        panel?.hasShadow = false
        withAnimation(.smooth(duration: 0.26)) { expanded = false } completion: {
            if self.turn == turn { self.panel?.orderOut(nil) }
        }
    }

    private func show(on wanted: NSScreen? = nil) {
        guard let store else { return }
        isOpen = true
        turn += 1
        let panel = panel ?? makePanel(store: store)
        self.panel = panel
        // Interrupted while closing: it opens again from where it is.
        let closing = panel.isVisible
        if !closing, let screen = wanted ?? NSScreen.main ?? NSScreen.screens.first {
            notch = Self.notchSize(of: screen)
            panel.coversMenuBar = notch != nil
            panel.setFrame(Self.drawerFrame(on: screen.frame, height: Self.panelHeight), display: true)
        }
        guard notch != nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            expanded = true
            panel.hasShadow = true
            panel.makeKeyAndOrderFront(nil)
            return
        }
        if !closing { expanded = false }
        // The shadow is made from what is drawn, so it waits for the full size.
        panel.hasShadow = false
        panel.makeKeyAndOrderFront(nil)
        let turn = turn
        // The next pass, so that the closed drawer is drawn first.
        DispatchQueue.main.async {
            guard self.turn == turn else { return }
            withAnimation(.smooth(duration: 0.38)) { self.expanded = true } completion: {
                guard self.turn == turn else { return }
                panel.hasShadow = true
                panel.invalidateShadow()
            }
        }
    }

    private func makePanel(store: AppStore) -> DrawerPanel {
        let p = DrawerPanel(
            contentRect: NSRect(x: 0, y: 0, width: Self.drawerWidth, height: Self.panelHeight),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.level = .statusBar
        p.isFloatingPanel = true
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.isReleasedWhenClosed = false
        // The drawer moves by itself, not with the window animation of macOS.
        p.animationBehavior = .none
        // SwiftUI must not size this window: over the menu bar the two went on
        // correcting each other until macOS ended the app.
        let view = NSHostingView(rootView: ShelfView().environmentObject(self).environmentObject(store))
        view.sizingOptions = []
        view.safeAreaRegions = []
        view.autoresizingMask = [.width, .height]
        let container = NSView(frame: NSRect(x: 0, y: 0, width: Self.drawerWidth, height: Self.panelHeight))
        view.frame = container.bounds
        container.addSubview(view)
        p.contentView = container
        return p
    }

    /// The drawer is as high as what is in it; the window below it is clear and
    /// lets clicks through.
    func fit(height: CGFloat) {
        drawerHeight = height
        DispatchQueue.main.async { self.panel?.invalidateShadow() }
    }

    /// Centered at the top edge of the screen.
    nonisolated static func drawerFrame(on screen: NSRect, height: CGFloat) -> NSRect {
        NSRect(x: screen.midX - drawerWidth / 2, y: screen.maxY - height, width: drawerWidth, height: height)
    }

    /// The notch is what the two areas beside it leave free.
    nonisolated static func notchSize(screen: NSRect, top: CGFloat, left: NSRect?, right: NSRect?) -> CGSize? {
        guard top > 0, let left, let right else { return nil }
        let width = screen.width - left.width - right.width
        return width > 0 ? CGSize(width: width, height: top) : nil
    }

    private static func notchSize(of screen: NSScreen) -> CGSize? {
        notchSize(screen: screen.frame, top: screen.safeAreaInsets.top,
                  left: screen.auxiliaryTopLeftArea, right: screen.auxiliaryTopRightArea)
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

/// The outline of the drawer: from the notch, when `openness` is 0, to its full size.
private struct DrawerShape: Shape {
    var openness: CGFloat
    let notch: CGSize?

    var animatableData: CGFloat {
        get { openness }
        set { openness = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let from = notch ?? rect.size
        func between(_ start: CGFloat, _ end: CGFloat) -> CGFloat { start + (end - start) * openness }
        let width = between(from.width, rect.width), radius = between(10, 24)
        // The top edge is off the screen, so that no line is drawn beside the notch.
        let above: CGFloat = notch == nil ? 0 : 2
        return UnevenRoundedRectangle(bottomLeadingRadius: radius, bottomTrailingRadius: radius)
            .path(in: CGRect(x: rect.midX - width / 2, y: rect.minY - above, width: width, height: between(from.height, rect.height) + above))
    }
}

struct ShelfView: View {
    @EnvironmentObject var shelf: ShelfController
    @EnvironmentObject var store: AppStore

    var body: some View {
        let openness: CGFloat = shelf.expanded ? 1 : 0
        let shape = DrawerShape(openness: openness, notch: shelf.notch)
        VStack(alignment: .leading, spacing: 12) {
            headerRow
            pinnedSection
            holdingSection
            statusRow
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 18)
        .frame(width: ShelfController.drawerWidth)
        .fixedSize(horizontal: false, vertical: true)
        .opacity(openness)
        // Black beside the notch, so that the two are one.
        .background(shelf.notch == nil ? Color(hex: 0x0E0E12).opacity(0.96) : .black)
        // Half of the line is outside the shape.
        .overlay(shape.stroke(Color.white.opacity(0.12 * openness), lineWidth: 2))
        .clipShape(shape)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { shelf.fit(height: $0) }
        .frame(maxHeight: .infinity, alignment: .top)
        .onKeyPress(.escape) {
            shelf.toggle()
            return .handled
        }
    }

    private var headerRow: some View {
        // With a notch the two halves are beside it, in the height of the menu bar.
        HStack(spacing: 0) {
            Text("Drop Shelf")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
            Color.clear.frame(width: shelf.notch?.width ?? 0, height: 0)
            closingHalf.frame(maxWidth: .infinity, alignment: .trailing)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(height: shelf.notch?.height ?? 20)
        .padding(.top, shelf.notch == nil ? 22 : 0)
    }

    private var closingHalf: some View {
        HStack(spacing: 8) {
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
