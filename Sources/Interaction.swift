import SwiftUI
import AppKit
import UniformTypeIdentifiers

// Small answers to the pointer that every screen shares: what lights up under
// it, what takes a drop, and which pointer is shown.

// MARK: - Hover

/// Lightens a control while the pointer is over it. A dimmed control stays as it is.
private struct HoverFill<S: Shape>: ViewModifier {
    let shape: S
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content
            .overlay { if hovering, isEnabled { shape.fill(Theme.subtleFill).allowsHitTesting(false) } }
            .onHover { hovering = $0 }
    }
}

/// The background and edge of a card that opens something, which answer the
/// pointer as the widgets on Home do.
private struct HoverCard<S: InsettableShape>: ViewModifier {
    let shape: S
    let opacity: Double
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .background(shape.fill((hovering ? Theme.cardHover : Theme.card).opacity(opacity)))
            .overlay(shape.strokeBorder(hovering ? Theme.accent.opacity(0.55) : Theme.stroke).allowsHitTesting(false))
            .onHover { hovering = $0 }
    }
}

extension View {
    func hoverFill(_ shape: some Shape = Capsule()) -> some View { modifier(HoverFill(shape: shape)) }
    func hoverCard(_ shape: some InsettableShape = RoundedRectangle(cornerRadius: Theme.cardRadius), opacity: Double = 1) -> some View {
        modifier(HoverCard(shape: shape, opacity: opacity))
    }
}

// MARK: - Dropping files

private struct FileDropTarget<S: InsettableShape>: ViewModifier {
    let shape: S
    let filled: Bool
    let opens: SpringTarget?
    let action: ([URL]) -> Bool
    @State private var targeted = false

    func body(content: Content) -> some View {
        content
            .overlay { if targeted { SpringHighlight(shape: shape, filled: filled, target: opens) } }
            // Files only: a link dragged from a browser is a URL too, and its path
            // would be taken for one on this Mac.
            .dropDestination(for: URL.self) { urls, _ in
                let files = urls.filter(\.isFileURL)
                return !files.isEmpty && action(files)
            } isTargeted: { targeted = $0 }
    }
}

/// Opens for the files held over it, but takes none itself.
private struct FileSpring<S: InsettableShape>: ViewModifier {
    let shape: S
    let target: SpringTarget?
    @State private var targeted = false

    private struct Drop: DropDelegate {
        @Binding var targeted: Bool
        func dropEntered(info: DropInfo) { targeted = true }
        func dropExited(info: DropInfo) { targeted = false }
        func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .cancel) }
        func performDrop(info: DropInfo) -> Bool { targeted = false; return false }
    }

    func body(content: Content) -> some View {
        content
            .overlay { if targeted { SpringHighlight(shape: shape, target: target) } }
            .onDrop(of: [.fileURL], delegate: Drop(targeted: $targeted))
    }
}

/// Marks what takes the files that are held over it.
struct DropHighlight<S: InsettableShape>: View {
    let shape: S
    var filled = true

    var body: some View {
        shape.fill(filled ? Theme.accentSoft : Color.clear)
            .overlay(shape.strokeBorder(Theme.accent, lineWidth: 2))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// What opens while files are held over it, so they can be dropped further inside.
struct SpringTarget {
    /// Nil for a page that is not a folder.
    let url: URL?
    let open: @MainActor () -> Void
}

/// Folders and drives open while files are held over them, as in Finder.
@MainActor
enum SpringLoading {
    /// The speed and the switch under System Settings → Accessibility → Pointer Control.
    static var systemDelay: Duration {
        let seconds = (UserDefaults.standard.object(forKey: "com.apple.springing.delay") as? NSNumber)?.doubleValue ?? 0.5
        return .milliseconds(Int(min(max(seconds, 0.2), 3) * 1000))
    }
    private static var isOn: Bool { (UserDefaults.standard.object(forKey: "com.apple.springing.enabled") as? NSNumber)?.boolValue ?? true }

    static let blink: Duration = .milliseconds(80)
    /// Replaced by tests, which move no pointer.
    static var pointer: () -> NSPoint = { NSEvent.mouseLocation }
    static var pasteboard = NSPasteboard(name: .drag)
    /// Where the pointer was when something opened, and in which drag.
    private static var opened: (place: NSPoint, drag: Int)?

    /// A folder can't be put into itself, so it doesn't open while it is dragged.
    private static func isDragged(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        let dragged = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return dragged.contains { let own = $0.standardizedFileURL.path; return path == own || path.hasPrefix(own + "/") }
    }

    /// True once files were held long enough. What appears under a pointer at
    /// rest waits for it to move: it would open one folder after the other.
    static func held(over url: URL?) async -> Bool {
        guard isOn, url.map(isDragged) != true else { return false }
        while let last = opened, last.drag == pasteboard.changeCount {
            let now = pointer()
            guard hypot(now.x - last.place.x, now.y - last.place.y) < 4 else { break }
            guard (try? await Task.sleep(for: .milliseconds(50))) != nil else { return false }
        }
        return (try? await Task.sleep(for: WindowState.springDelay)) != nil
    }

    static func open(_ target: SpringTarget) {
        opened = (pointer(), pasteboard.changeCount)
        target.open()
    }
}

/// The mark of what takes files. What can also open blinks twice before it does.
/// It is only there while files are over it, so it costs nothing while scrolling.
struct SpringHighlight<S: InsettableShape>: View {
    let shape: S
    var filled = true
    var target: SpringTarget?
    @State private var dimmed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        DropHighlight(shape: shape, filled: filled)
            .opacity(dimmed ? 0.15 : 1)
            .task {
                guard let target, await SpringLoading.held(over: target.url) else { return }
                for step in 0..<4 {
                    withAnimation(Theme.motion(.easeInOut(duration: 0.08), reduce: reduceMotion)) { dimmed = !reduceMotion && step % 2 == 0 }
                    guard (try? await Task.sleep(for: SpringLoading.blink)) != nil else { return }
                }
                SpringLoading.open(target)
            }
    }
}

extension View {
    /// Takes dropped files, and shows that it would while they are held over it.
    /// Large areas only get an outline, so what is in them keeps its colors.
    func takesFiles(_ shape: some InsettableShape = RoundedRectangle(cornerRadius: Theme.cardRadius), filled: Bool = true,
                    opens: SpringTarget? = nil, action: @escaping ([URL]) -> Bool) -> some View {
        modifier(FileDropTarget(shape: shape, filled: filled, opens: opens, action: action))
    }

    /// A folder or a drive takes dropped files, and opens when they are held over it.
    /// `open` replaces showing it in its pane; nil when it is already open.
    @ViewBuilder func takesFiles(into item: FileItem, _ shape: some InsettableShape = RoundedRectangle(cornerRadius: Theme.cardRadius),
                                 in browser: BrowserModel, _ window: WindowState, open: (@MainActor () -> Void)?) -> some View {
        let target = open.map { SpringTarget(url: item.url, open: $0) }
        if item.drive?.takesFiles == false, item.isBrowsable {
            // The startup disk and read-only drives only lead to their folders.
            modifier(FileSpring(shape: shape, target: target))
        } else if item.isBrowsable {
            takesFiles(shape, opens: target) { urls in
                window.drop(urls, onto: item.url, copy: NSEvent.modifierFlags.contains(.option))
                return true
            }
        } else { self }
    }
    func takesFiles(into item: FileItem, _ shape: some InsettableShape = RoundedRectangle(cornerRadius: Theme.cardRadius),
                    in browser: BrowserModel, _ window: WindowState) -> some View {
        takesFiles(into: item, shape, in: browser, window) { window.springOpen(item.url, in: browser) }
    }
}

// MARK: - Pointer

/// The pointer style is only there while the pointer is over the line. Measured:
/// a style that is always there makes every scroll step in the window 0.45 ms longer.
private struct ColumnResizePointer: ViewModifier {
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .overlay {
                if #available(macOS 15.0, *), hovering {
                    Color.clear.contentShape(Rectangle()).pointerStyle(.columnResize)
                }
            }
            .onHover { inside in
                hovering = inside
                if #unavailable(macOS 15.0) { (inside ? NSCursor.resizeLeftRight : .arrow).set() }
            }
    }
}

extension View {
    /// The pointer of a line between two columns. Goes before the gestures of the line.
    func columnResizePointer() -> some View { modifier(ColumnResizePointer()) }
}

// MARK: - Waiting

/// A spinner for work that is usually done at once: it only appears after a
/// moment, so a folder that opens quickly doesn't flicker.
struct LateSpinner: View {
    @State private var shown = false

    var body: some View {
        ProgressView().controlSize(.small)
            .opacity(shown ? 1 : 0)
            .task {
                try? await Task.sleep(for: .milliseconds(250))
                if !Task.isCancelled { shown = true }
            }
    }
}

// MARK: - Names

/// Placed behind the text field of a sheet: selects the part of the name that
/// is usually changed once the field has the keyboard, as Finder does.
struct NameSelection: NSViewRepresentable {
    let name: String
    let isFolder: Bool

    func makeNSView(context: Context) -> NSView { Probe(name: name, isFolder: isFolder) }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class Probe: NSView {
        let name: String
        let isFolder: Bool

        init(name: String, isFolder: Bool) {
            self.name = name
            self.isFolder = isFolder
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            select(attempts: 10)
        }

        /// The field takes the keyboard shortly after the sheet appears.
        private func select(attempts: Int) {
            guard attempts > 0 else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self] in
                guard let self, let window = self.window else { return }
                guard let editor = window.firstResponder as? NSTextView, editor.string == self.name else {
                    return self.select(attempts: attempts - 1)
                }
                editor.selectedRange = RenameTextField.stem(of: self.name, isFolder: self.isFolder)
            }
        }
    }
}
