import AppKit
import SwiftUI

// What a right-click does to the selection. As in Finder, it depends on the view:
// icons and the gallery select the item, while rows leave the selection as it is and
// outline the item for as long as its menu is open. A right-click on an item that is
// selected already changes nothing, so its menu is for the whole selection.

extension View {
    /// Selects an item on a right-click. `select` does what a plain click does.
    /// With `⌘` held the selection stays, as in Finder.
    func selectsOnContextClick(hitArea: IconHitArea? = nil, isSelected: @escaping () -> Bool, select: @escaping () -> Void) -> some View {
        background(ContextClickHost(hitArea: hitArea, opened: { flags in
            if !flags.contains(.command), !isSelected() { select() }
        }))
    }

    /// The same for an item of a folder view. `select` may read `⇧` from the click;
    /// without an anchor it has no range to add, and selects this item alone.
    func selectsOnContextClick(_ item: FileItem, in browser: BrowserModel, hitArea: IconHitArea? = nil, select: @escaping () -> Void) -> some View {
        selectsOnContextClick(hitArea: hitArea, isSelected: { browser.selection.contains(item.url) }) {
            browser.anchor = nil
            select()
        }
    }

    /// Outlines a row while its menu is open, unless it is selected. `margin` is the
    /// empty space at its sides.
    func outlinedOnContextClick(cornerRadius: CGFloat, margin: CGFloat = 0, color: Color = Theme.accent, isSelected: @escaping () -> Bool) -> some View {
        modifier(ContextClickOutline(cornerRadius: cornerRadius, margin: margin, color: color, isSelected: isSelected))
    }
}

private struct ContextClickOutline: ViewModifier {
    let cornerRadius: CGFloat
    let margin: CGFloat
    let color: Color
    let isSelected: () -> Bool
    @State private var isOn = false

    func body(content: Content) -> some View {
        content
            .overlay {
                if isOn {
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .strokeBorder(color, lineWidth: 2)
                        .padding(.horizontal, margin)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .background(ContextClickHost(opened: { _ in isOn = !isSelected() }, closed: { isOn = false }))
    }
}

private struct ContextClickHost: NSViewRepresentable {
    var hitArea: IconHitArea?
    let opened: (NSEvent.ModifierFlags) -> Void
    var closed: () -> Void = {}

    func makeNSView(context: Context) -> ContextClickView { ContextClickView() }

    func updateNSView(_ view: ContextClickView, context: Context) {
        view.hitArea = hitArea
        view.opened = opened
        view.closed = closed
    }
}

/// Sits behind an item, with the same frame. SwiftUI doesn't say when a context menu
/// opens, so this finds the item under the click once AppKit does.
final class ContextClickView: NSView {
    private static let live = NSHashTable<ContextClickView>.weakObjects()
    private static weak var clicked: ContextClickView?
    private static let observers: [NSObjectProtocol] = [
        NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { _ in
            MainActor.assumeIsolated { if let event = NSApp.currentEvent { menuOpened(by: event) } }
        },
        NotificationCenter.default.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: nil) { _ in
            MainActor.assumeIsolated { menuClosed() }
        }
    ]

    fileprivate var hitArea: IconHitArea?
    fileprivate var opened: (NSEvent.ModifierFlags) -> Void = { _ in }
    fileprivate var closed: () -> Void = {}

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        _ = Self.observers
        if window == nil { Self.live.remove(self) } else { Self.live.add(self) }
    }

    /// Does nothing for a menu that was opened in another way, such as from the menu bar.
    static func menuOpened(by event: NSEvent) {
        guard event.type == .rightMouseDown || event.type == .leftMouseDown && event.modifierFlags.contains(.control),
              let window = event.window, let content = window.contentView else { return }
        // What lies over the items, such as the text in Peek, has menus of its own.
        guard let hit = content.hitTest(content.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow),
              let view = live.allObjects.first(where: {
                  $0.window === window && !$0.isHiddenOrHasHiddenAncestor && $0.contains(event) && $0.isDescendant(of: hit)
              }) else { return }
        clicked = view
        view.opened(event.modifierFlags)
    }

    static func menuClosed() {
        clicked?.closed()
        clicked = nil
    }

    private func contains(_ event: NSEvent) -> Bool {
        let point = convert(event.locationInWindow, from: nil)
        return visibleRect.contains(point) && (hitArea?.area(in: bounds) ?? bounds).contains(point)
    }
}
