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
    let action: ([URL]) -> Bool
    @State private var targeted = false

    func body(content: Content) -> some View {
        content
            .overlay { if targeted { DropHighlight(shape: shape, filled: filled) } }
            .dropDestination(for: URL.self) { urls, _ in action(urls) } isTargeted: { targeted = $0 }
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

extension View {
    /// Takes dropped files, and shows that it would while they are held over it.
    /// Large areas only get an outline, so what is in them keeps its colors.
    func takesFiles(_ shape: some InsettableShape = RoundedRectangle(cornerRadius: Theme.cardRadius), filled: Bool = true,
                    action: @escaping ([URL]) -> Bool) -> some View {
        modifier(FileDropTarget(shape: shape, filled: filled, action: action))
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
