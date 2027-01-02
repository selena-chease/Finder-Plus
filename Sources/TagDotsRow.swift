import AppKit

/// Draws the row of tags in the context menu. The palettes of macOS give every item the
/// same 41 points, so more tags would only widen the menu, and they don't show names.
/// SwiftUI makes a "Tags" submenu instead, and this takes its place when the menu opens:
/// dots close together, with the name of the one under the pointer below them. The
/// items of the submenu still say what is shown and do the work.
final class TagDotsRow: NSView {
    private static var observers: [NSObjectProtocol] = []
    private static weak var open: NSMenu?

    static func install() {
        guard observers.isEmpty else { return }
        func observe(_ name: Notification.Name, _ action: @escaping @MainActor (NSMenu) -> Void) {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { note in
                guard let menu = note.object as? NSMenu, Thread.isMainThread else { return }
                MainActor.assumeIsolated { action(menu) }
            })
        }
        observe(NSMenu.didBeginTrackingNotification) { open = $0; replaceTags(in: $0) }
        // A right-click also selects the item, and then SwiftUI makes the items of the
        // open menu again.
        observe(NSMenu.didAddItemNotification) { if $0 === open { replaceTags(in: $0) } }
        observe(NSMenu.didEndTrackingNotification) { if $0 === open { open = nil } }
    }

    static func replaceTags(in menu: NSMenu) {
        for item in menu.items {
            guard let tags = item.submenu, isRow(tags) else { continue }
            item.submenu = nil
            item.view = TagDotsRow(tags)
        }
    }

    /// Tells the submenu from "All Tags" and every other one by its larger dots.
    static func isRow(_ menu: NSMenu) -> Bool {
        !menu.items.isEmpty && menu.items.allSatisfy { $0.image?.size.width == TagDotsMenuItem.dotSize }
    }

    private static let margin: CGFloat = 16, pitch: CGFloat = 26, top: CGFloat = 4, rowHeight: CGFloat = 26, captionHeight: CGFloat = 16
    private static let dotSize = TagDotsMenuItem.dotSize, hoveredSize: CGFloat = 24

    private let tags: NSMenu
    private let caption = NSTextField(labelWithString: "")
    /// Where the pointer was when the menu opened.
    private var start = NSPoint.zero
    private var pressed = false
    private(set) var hovered: Int? {
        didSet { if hovered != oldValue { showName(); needsDisplay = true } }
    }
    var shownName: String { caption.stringValue }

    init(_ tags: NSMenu) {
        self.tags = tags
        let width = Self.margin * 2 + Self.pitch * CGFloat(max(tags.items.count, 1))
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: Self.top + Self.rowHeight + Self.captionHeight + 2))
        autoresizingMask = .width
        caption.font = .menuFont(ofSize: 11)
        caption.lineBreakMode = .byTruncatingMiddle
        caption.frame = NSRect(x: Self.margin - 2, y: Self.top + Self.rowHeight, width: width - 2 * Self.margin + 4, height: Self.captionHeight)
        caption.autoresizingMask = .width
        caption.setAccessibilityElement(false)
        addSubview(caption)
        showName()
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(L10n.ui("Tags"))
        setAccessibilityChildren(tags.items.indices.map { TagDotElement(row: self, index: $0) })
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .enabledDuringMouseDrag, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        start = NSEvent.mouseLocation
        pressed = false
        hovered = nil
    }

    /// The row says what it is until the pointer is on a tag.
    private func showName() {
        caption.stringValue = hovered.map { tags.items[$0].title } ?? L10n.ui("Tags")
        caption.textColor = hovered == nil ? .secondaryLabelColor : .labelColor
    }

    // MARK: Drawing

    /// The dots have no gaps between them, so that the name doesn't flicker on the way.
    fileprivate func slot(_ index: Int) -> NSRect {
        NSRect(x: Self.margin - 3 + CGFloat(index) * Self.pitch, y: Self.top, width: Self.pitch, height: Self.rowHeight)
    }

    func index(at point: NSPoint) -> Int? { tags.items.indices.first { slot($0).contains(point) } }

    override func draw(_ dirtyRect: NSRect) {
        for (index, item) in tags.items.enumerated() {
            let inset = (Self.pitch - (index == hovered ? Self.hoveredSize : Self.dotSize)) / 2
            item.image?.draw(in: slot(index).insetBy(dx: inset, dy: inset), from: .zero, operation: .sourceOver, fraction: 1,
                             respectFlipped: true, hints: nil)
        }
    }

    // MARK: Pointer

    private func track(_ event: NSEvent) { hovered = index(at: convert(event.locationInWindow, from: nil)) }

    override func mouseEntered(with event: NSEvent) { track(event) }
    override func mouseMoved(with event: NSEvent) { track(event) }
    override func mouseExited(with event: NSEvent) { hovered = nil }
    override func mouseDragged(with event: NSEvent) { track(event) }
    override func rightMouseDragged(with event: NSEvent) { track(event) }
    override func mouseDown(with event: NSEvent) { pressed = true; track(event) }
    override func rightMouseDown(with event: NSEvent) { pressed = true; track(event) }
    override func mouseUp(with event: NSEvent) { released(event) }
    override func rightMouseUp(with event: NSEvent) { released(event) }

    private func released(_ event: NSEvent) {
        // The menu can open with the row under the pointer. Letting go of the button
        // that opened it chooses nothing; dragging to a tag first does.
        let now = NSEvent.mouseLocation
        let chosen = pressed || hypot(now.x - start.x, now.y - start.y) > 4
        pressed = false
        track(event)
        if chosen, let hovered { choose(hovered) }
    }

    func choose(_ index: Int) {
        enclosingMenuItem?.menu?.cancelTracking()
        tags.performActionForItem(at: index)
    }

    fileprivate func item(_ index: Int) -> NSMenuItem { tags.items[index] }
}

/// A tag for VoiceOver: a checkbox with its name.
private final class TagDotElement: NSAccessibilityElement {
    private weak var row: TagDotsRow?
    private let index: Int

    init(row: TagDotsRow, index: Int) {
        self.row = row
        self.index = index
        super.init()
        setAccessibilityRole(.checkBox)
        setAccessibilityParent(row)
        setAccessibilityLabel(row.item(index).title)
        setAccessibilityValue(row.item(index).state.rawValue as NSNumber)
        setAccessibilityFrameInParentSpace(row.slot(index))
    }

    override func accessibilityPerformPress() -> Bool {
        row?.choose(index)
        return row != nil
    }
}
