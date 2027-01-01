import SwiftUI
import AppKit

// The look of the controls that float above the files: the toolbar, the sidebar,
// the tabs and short messages. The files themselves stay on a plain background, as
// Apple advises: glass is for what the files are handled with.

// MARK: - Glass

extension View {
    /// Liquid Glass in this shape. Before macOS 26, a plain fill with an edge.
    /// `fill` is the color of that plain version, and `floats` gives it the shadow that
    /// glass has by itself.
    func liquidGlass(_ shape: some InsettableShape = Capsule(), interactive: Bool = false,
                     fill: Color = Theme.elevated, floats: Bool = false) -> some View {
        modifier(LiquidGlass(shape: shape, interactive: interactive, fill: fill, floats: floats))
    }

    /// The background of the toolbar, the tabs and the sidebar.
    func windowChrome() -> some View { background(WindowChrome()) }
}

private struct LiquidGlass<S: InsettableShape>: ViewModifier {
    let shape: S
    let interactive: Bool
    let fill: Color
    let floats: Bool

    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            // macOS makes it opaque by itself under Reduce Transparency, and sets its
            // edges off under Increase Contrast.
            content.glassEffect(.regular.interactive(interactive), in: shape)
        } else {
            content
                .background(shape.fill(fill).shadow(color: .black.opacity(floats ? 0.25 : 0), radius: 10, y: 4))
                .overlay(shape.strokeBorder(Theme.stroke).allowsHitTesting(false))
        }
    }
}

/// Glass shapes near each other are drawn together, which is faster, and each sees
/// the window behind it rather than its neighbor.
struct GlassGroup<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        if #available(macOS 26, *) {
            GlassEffectContainer(spacing: 0) { content }
        } else {
            content
        }
    }
}

/// The color chosen for the sidebar with a little of the desktop shining through.
/// Under Reduce Transparency and Increase Contrast it is that color alone.
struct WindowChrome: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    /// How much of the color covers the desktop. Gray text needs most of it.
    static let cover = 0.72

    static func isTranslucent(reduceTransparency: Bool, increasedContrast: Bool) -> Bool {
        !reduceTransparency && !increasedContrast
    }

    var body: some View {
        if Self.isTranslucent(reduceTransparency: reduceTransparency, increasedContrast: contrast == .increased) {
            BehindWindow().overlay(Theme.sidebarBG.opacity(Self.cover))
        } else {
            Theme.sidebarBG
        }
    }
}

private struct BehindWindow: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

// MARK: - Switching

/// Brings in the content of another folder, tab, view or page: it fades in and, where
/// there is a direction, comes a few points from that side. Only the new content is
/// drawn, so nothing of the old one can be clicked and no time is lost with it.
private struct Arriving<Trigger: Equatable>: ViewModifier {
    let trigger: Trigger
    let direction: Arrival.Direction
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    fileprivate struct Pose {
        var opacity = 1.0
        var offset: CGFloat = 0
    }

    func body(content: Content) -> some View {
        let start = reduceMotion ? Pose() : Pose(opacity: 0, offset: ArrivalMotion.offset(direction))
        content
            .geometryGroup()
            .keyframeAnimator(initialValue: Pose(), trigger: trigger) { view, pose in
                view.opacity(pose.opacity).offset(x: pose.offset)
            } keyframes: { _ in
                KeyframeTrack(\.opacity) {
                    MoveKeyframe(start.opacity)
                    CubicKeyframe(1, duration: ArrivalMotion.duration * 0.8)
                }
                KeyframeTrack(\.offset) {
                    MoveKeyframe(start.offset)
                    CubicKeyframe(0, duration: ArrivalMotion.duration)
                }
            }
    }
}

enum ArrivalMotion {
    /// Short enough not to be waited for.
    static let duration = 0.2

    static func offset(_ direction: Arrival.Direction) -> CGFloat {
        switch direction {
        case .forward: return 18
        case .back: return -18
        case .elsewhere: return 0
        }
    }
}

extension View {
    /// Plays once for every change of `trigger`, and not when the view first appears.
    func arrives(_ trigger: some Equatable, from direction: Arrival.Direction = .elsewhere) -> some View {
        modifier(Arriving(trigger: trigger, direction: direction))
    }
}

/// The highlight of the chosen one in a row of controls, which slides there from the
/// one chosen before. Goes behind the row.
struct SlidingHighlight<Highlight: View>: View {
    /// Where the chosen control starts; `nil` when none is.
    let x: CGFloat?
    let width: CGFloat
    @ViewBuilder let highlight: Highlight
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .leading) {
            Color.clear
            if let x {
                highlight.frame(width: width).offset(x: x).transition(.opacity)
            }
        }
        .animation(Theme.motion(.smooth(duration: 0.26), reduce: reduceMotion), value: x)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
