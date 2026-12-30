import SwiftUI

/// The item being dragged in a page, and where it would go.
struct ReorderDrag: Equatable {
    var source: String?
    var target: SidebarInsertion?
}

/// Puts items of a page in another order by drag and drop, as the rows of the
/// sidebar do. `ids` are the items this one can change places with.
private struct Reorderable: ViewModifier {
    let id: String
    let ids: [String]
    /// Horizontal where items stand side by side.
    let axis: Axis
    /// The space between items; half of it belongs to each neighbour, so a drop there counts.
    let spacing: CGFloat
    @Binding var drag: ReorderDrag
    let onMove: (_ source: String, _ target: SidebarInsertion) -> Void
    @State private var size = CGSize.zero

    private func line(_ edge: SidebarInsertionEdge) -> some View {
        Capsule().fill(Theme.accent)
            .frame(width: axis == .horizontal ? 3 : nil, height: axis == .vertical ? 3 : nil)
            .offset(x: axis == .horizontal ? (spacing + 3) / (edge == .before ? -2 : 2) : 0,
                    y: axis == .vertical ? (spacing + 3) / (edge == .before ? -2 : 2) : 0)
            .opacity(drag.target == SidebarInsertion(row: id, edge: edge) ? 1 : 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    func body(content: Content) -> some View {
        content
            .opacity(drag.source == id ? 0.45 : 1)
            .overlay(alignment: axis == .horizontal ? .leading : .top) { line(.before) }
            .overlay(alignment: axis == .horizontal ? .trailing : .bottom) { line(.after) }
            .onDrag {
                drag = ReorderDrag(source: id)
                let state = $drag
                SidebarRowDrag.afterDrag { state.wrappedValue = ReorderDrag() }
                return SidebarRowDrag(group: "page", id: id).provider
            }
            .padding(spacing / 2)
            .contentShape(Rectangle())
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .onDrop(of: [SidebarRowDrag.type], delegate: ReorderDrop(id: id, ids: ids, axis: axis, size: size, drag: $drag, onMove: onMove))
            .padding(-spacing / 2)
    }
}

private struct ReorderDrop: DropDelegate {
    let id: String
    let ids: [String]
    let axis: Axis
    let size: CGSize
    @Binding var drag: ReorderDrag
    let onMove: (String, SidebarInsertion) -> Void

    /// Nil for anything but an item of the same list, such as a row of the sidebar.
    private var source: String? { drag.source.flatMap { ids.contains($0) ? $0 : nil } }

    private func target(_ info: DropInfo) -> SidebarInsertion {
        SidebarInsertion(row: id, edge: axis == .horizontal ? .at(y: info.location.x, height: size.width) : .at(y: info.location.y, height: size.height))
    }

    private func show(_ target: SidebarInsertion?) {
        if drag.target != target { drag.target = target }
    }

    func validateDrop(info: DropInfo) -> Bool { source != nil }

    func dropEntered(info: DropInfo) { if source != nil { show(source == id ? nil : target(info)) } }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        guard let source else { return DropProposal(operation: .forbidden) }
        show(source == id ? nil : target(info))
        return DropProposal(operation: .move)
    }

    // The next item may already show its line.
    func dropExited(info: DropInfo) { if drag.target?.row == id { drag.target = nil } }

    func performDrop(info: DropInfo) -> Bool {
        guard let source else { return false }
        let target = target(info)
        withAnimation(Theme.motion(.easeInOut(duration: 0.18))) {
            drag = ReorderDrag()
            if source != id { onMove(source, target) }
        }
        return true
    }
}

extension View {
    func reorderable(_ id: String, in ids: [String], axis: Axis = .horizontal, spacing: CGFloat, drag: Binding<ReorderDrag>,
                     onMove: @escaping (_ source: String, _ target: SidebarInsertion) -> Void) -> some View {
        modifier(Reorderable(id: id, ids: ids, axis: axis, spacing: spacing, drag: drag, onMove: onMove))
    }
}

/// A plain button inside a larger item that can be dragged. With the styles of the
/// system the button keeps the mouse, and the item only moves from the area around it.
struct DraggableButtonStyle: PrimitiveButtonStyle {
    @ViewBuilder func makeBody(configuration: Configuration) -> some View {
        let button = configuration.label.onTapGesture { configuration.trigger() }
        // With Keyboard Navigation on, Tab reaches it and Space presses it, as other buttons.
        if NSApp?.isFullKeyboardAccessEnabled == true {
            button.focusable(interactions: .activate)
                .onKeyPress(.space) { configuration.trigger(); return .handled }
        } else {
            button
        }
    }
}
