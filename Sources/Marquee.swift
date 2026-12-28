import AppKit
import SwiftUI

/// The rectangle being dragged over the icon view. Only its overlay watches it,
/// so moving the pointer does not redraw the cards.
@MainActor
final class Marquee: ObservableObject {
    @Published fileprivate(set) var area: CGRect?
}

struct MarqueeOverlay: View {
    @ObservedObject var marquee: Marquee

    var body: some View {
        if let area = marquee.area {
            Rectangle()
                .fill(Theme.accent.opacity(0.14))
                .overlay(Rectangle().strokeBorder(Theme.accent.opacity(0.6)))
                .frame(width: area.width, height: area.height)
                .offset(x: area.minX, y: area.minY)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

/// The part of an icon view card that takes the pointer: the icon and the name.
/// The margin around them belongs to the empty space, so a drag can start there.
struct IconHitArea: Shape {
    static let verticalPadding: CGFloat = 12
    let iconWidth: CGFloat
    /// Unused space above the icon, for a folder in a card as tall as a file's.
    var topGap: CGFloat = 0

    func path(in rect: CGRect) -> Path { Path(area(in: rect)) }

    func area(in rect: CGRect) -> CGRect {
        let width = min(iconWidth, rect.width)
        let top = Self.verticalPadding + topGap
        return CGRect(x: rect.midX - width / 2, y: rect.minY + top,
                      width: width, height: max(0, rect.height - top - Self.verticalPadding))
    }
}

/// The empty space around the icons: a click clears the selection, a drag
/// selects every card it touches, as in Finder.
struct MarqueeArea: NSViewRepresentable {
    let marquee: Marquee
    let browser: BrowserModel
    /// Called on the press; true if the current selection is to be kept.
    let press: (Bool) -> Void

    func makeNSView(context: Context) -> MarqueeView { MarqueeView() }

    func updateNSView(_ view: MarqueeView, context: Context) {
        view.marquee = marquee
        view.browser = browser
        view.press = press
    }
}

final class MarqueeView: NSView {
    weak var marquee: Marquee?
    weak var browser: BrowserModel?
    var press: (Bool) -> Void = { _ in }

    private struct Card: Hashable {
        let url: URL
        let x, y, width, height: CGFloat
        var frame: CGRect { CGRect(x: x, y: y, width: width, height: height) }
    }

    private var origin: CGPoint?
    private var lastDrag: NSEvent?
    private var before: Set<URL> = []
    /// Cards seen since the press. The grid drops cards that scroll out of sight.
    private var cards: Set<Card> = []
    private var timer: Timer?

    override var isFlipped: Bool { true }

    /// Only plain presses land here; menus, scrolling and drops go to SwiftUI.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let event = NSApp.currentEvent, event.type == .leftMouseDown, !event.modifierFlags.contains(.control) else { return nil }
        return super.hitTest(point)
    }

    override func mouseDown(with event: NSEvent) {
        let keeps = !event.modifierFlags.isDisjoint(with: [.shift, .command])
        press(keeps)
        before = keeps ? browser?.selection ?? [] : []
        origin = convert(event.locationInWindow, from: nil)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let origin else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard timer != nil || hypot(point.x - origin.x, point.y - origin.y) >= 3 else { return }
        lastDrag = event
        update()
        guard timer == nil else { return }
        // Keeps scrolling while the pointer rests outside the view.
        let timer = Timer(timeInterval: 1 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let event = self.lastDrag else { return }
                self.autoscroll(with: event)
                self.update()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    override func mouseUp(with event: NSEvent) { finish() }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { finish() }
    }

    private func finish() {
        timer?.invalidate()
        timer = nil
        origin = nil
        lastDrag = nil
        cards = []
        if marquee?.area != nil { marquee?.area = nil }
    }

    private func update() {
        guard let origin, let event = lastDrag, let browser, let marquee else { return }
        let point = convert(event.locationInWindow, from: nil)
        let area = CGRect(x: min(origin.x, point.x), y: min(origin.y, point.y),
                          width: abs(point.x - origin.x), height: abs(point.y - origin.y)).intersection(bounds)
        for view in DragSourceView.live.allObjects where view.browser === browser && view.window === window {
            guard let url = view.url, view.isDescendant(of: enclosingScrollView ?? self) else { continue }
            let bounds = view.convert(view.bounds, to: self)
            let frame = view.hitArea?.area(in: bounds) ?? bounds
            cards.insert(Card(url: url, x: frame.minX, y: frame.minY, width: frame.width, height: frame.height))
        }
        let touched = Set(cards.lazy.filter { $0.frame.intersects(area) }.map(\.url))
        let selection = event.modifierFlags.contains(.command) ? before.symmetricDifference(touched) : before.union(touched)
        if browser.selection != selection { browser.selection = selection }
        if marquee.area != area { marquee.area = area }
    }
}
