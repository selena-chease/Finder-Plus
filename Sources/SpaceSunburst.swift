import SwiftUI
import AppKit

/// One arc of the sunburst. Angles are clockwise turns from 12 o'clock, 0...1.
struct SunburstSegment: Identifiable {
    let id: String
    /// Nil for the small items grouped together in the first ring.
    let entry: SpaceEntry?
    let size: Int64
    let ring: Int
    let start: Double
    let end: Double
    /// Position of the first-ring ancestor, which sets the colour.
    let hue: Double
}

enum SunburstLayout {
    static let rings = 1 + SpaceScanner.detailLevels
    private static let smallest = 0.003

    /// Rings from the inside out: the folder's items, then what is inside them.
    static func segments(from entries: [SpaceEntry]) -> [SunburstSegment] {
        let sized = entries.filter { $0.size > 0 && !$0.skipped }.sorted { $0.size > $1.size }
        let total = sized.reduce(0.0) { $0 + Double($1.size) }
        guard total > 0 else { return [] }
        var result: [SunburstSegment] = []
        var angle = 0.0, other: Int64 = 0

        func add(_ entry: SpaceEntry, ring: Int, start: Double, span: Double, hue: Double) {
            result.append(SunburstSegment(id: entry.id, entry: entry, size: entry.size, ring: ring, start: start, end: start + span, hue: hue))
            guard ring + 1 < rings, entry.size > 0 else { return }
            var position = start
            for child in entry.children.sorted(by: { $0.size > $1.size }) {
                let width = span * Double(child.size) / Double(entry.size)
                guard width >= smallest else { break }
                add(child, ring: ring + 1, start: position, span: width, hue: hue)
                position += width
            }
        }

        for entry in sized {
            let span = Double(entry.size) / total
            if span < smallest { other += entry.size; continue }
            add(entry, ring: 0, start: angle, span: span, hue: angle + span / 2)
            angle += span
        }
        if other > 0 {
            result.append(SunburstSegment(id: "__other__", entry: nil, size: other, ring: 0, start: angle, end: 1, hue: 1))
        }
        return result
    }

    static func outerRadius(in size: CGSize) -> CGFloat { max(0, min(size.width, size.height) / 2 - 18) }

    /// Inner and outer radius of a ring; the middle disc is the current folder.
    static func radii(ring: Int, outer: CGFloat) -> (inner: CGFloat, outer: CGFloat) {
        let hole = outer * 0.28, width = (outer - hole) / CGFloat(rings)
        return (hole + CGFloat(ring) * width, hole + CGFloat(ring + 1) * width)
    }

    enum Hit: Equatable { case center, segment(String), nothing }

    static func hit(_ point: CGPoint, in size: CGSize, segments: [SunburstSegment]) -> Hit {
        let outer = outerRadius(in: size)
        let dx = point.x - size.width / 2, dy = point.y - size.height / 2
        let distance = hypot(dx, dy)
        if distance <= radii(ring: 0, outer: outer).inner { return .center }
        guard distance <= outer else { return .nothing }
        var turn = atan2(dx, -dy) / (2 * .pi)
        if turn < 0 { turn += 1 }
        let found = segments.first {
            let band = radii(ring: $0.ring, outer: outer)
            return distance > band.inner && distance <= band.outer && turn >= $0.start && turn < $0.end
        }
        return found.map { .segment($0.id) } ?? .nothing
    }

    static func path(_ segment: SunburstSegment, in size: CGSize) -> Path {
        let band = radii(ring: segment.ring, outer: outerRadius(in: size))
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let start = Angle(radians: segment.start * 2 * .pi - .pi / 2), end = Angle(radians: segment.end * 2 * .pi - .pi / 2)
        var path = Path()
        path.addArc(center: center, radius: band.outer, startAngle: start, endAngle: end, clockwise: false)
        path.addArc(center: center, radius: band.inner, startAngle: end, endAngle: start, clockwise: true)
        path.closeSubpath()
        return path
    }
}

struct SpaceSunburstField: View {
    @ObservedObject var model: SpaceLensModel
    let onReview: ([SpaceEntry]) -> Void
    @EnvironmentObject var window: WindowState
    @State private var hovered: SunburstLayout.Hit = .nothing
    // Worked out when the listing changes, not on every mouse move.
    @State private var segments: [SunburstSegment] = []

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if segments.isEmpty {
                    SpaceEmptyState(scanning: model.isScanning)
                } else {
                    Canvas { context, size in draw(segments, context, size) }
                    centerLabel(segment(hovered, in: segments), radius: SunburstLayout.radii(ring: 0, outer: SunburstLayout.outerRadius(in: geo.size)).inner)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                let next: SunburstLayout.Hit
                if case .active(let point) = phase { next = SunburstLayout.hit(point, in: geo.size, segments: segments) } else { next = .nothing }
                if next != hovered { hovered = next }
            }
            .onTapGesture { point in tap(SunburstLayout.hit(point, in: geo.size, segments: segments), segments) }
            .contextMenu {
                if let segment = segment(hovered, in: segments), let entry = segment.entry {
                    SpaceEntryMenu(entry: entry, isListed: segment.ring == 0, model: model, onReview: onReview)
                }
            }
            .accessibilityElement()
            .accessibilityLabel(Text("Sunburst chart"))
        }
        .onChange(of: model.current) { _, _ in hovered = .nothing }
        .onReceive(model.$entries) { segments = SunburstLayout.segments(from: $0) }
    }

    private func segment(_ hit: SunburstLayout.Hit, in segments: [SunburstSegment]) -> SunburstSegment? {
        guard case .segment(let id) = hit else { return nil }
        return segments.first { $0.id == id }
    }

    private func tap(_ hit: SunburstLayout.Hit, _ segments: [SunburstSegment]) {
        if hit == .center { model.goUp(); return }
        guard let segment = segment(hit, in: segments), let entry = segment.entry else { return }
        if entry.isDirectory { model.open(entry.url) }
        else if segment.ring == 0 { model.toggle(entry) }
        // A file deeper down: go to its folder, where it can be selected.
        else { model.open(entry.url.deletingLastPathComponent()) }
    }

    private func centerLabel(_ segment: SunburstSegment?, radius: CGFloat) -> some View {
        let size = segment?.size ?? model.totalSize
        return VStack(spacing: 3) {
            if segment == nil, model.canGoUp {
                Image(systemName: "chevron.up").font(.system(size: 10, weight: .bold)).foregroundStyle(.white.opacity(0.6))
            }
            Text(segment.map { $0.entry?.name ?? L10n.ui("Other items") } ?? model.current.displayName)
                .font(.system(size: 12.5, weight: .semibold))
                .lineLimit(2)
                .truncationMode(.middle)
                .multilineTextAlignment(.center)
            Text(spaceSizeText(size)).font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.85))
            if segment != nil, model.totalSize > 0 {
                Text((Double(size) / Double(model.totalSize)).formatted(.percent.precision(.fractionLength(1))))
                    .font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.6))
            }
        }
        .foregroundStyle(.white)
        .frame(width: radius * 1.55)
        .allowsHitTesting(false)
    }

    private func draw(_ segments: [SunburstSegment], _ context: GraphicsContext, _ size: CGSize) {
        for segment in segments {
            let path = SunburstLayout.path(segment, in: size)
            let selected = segment.ring == 0 && segment.entry.map { model.selection.contains($0.id) } == true
            context.fill(path, with: .color(color(segment)))
            if hovered == .segment(segment.id) { context.fill(path, with: .color(.white.opacity(0.28))) }
            context.stroke(path, with: .color(selected ? Color(hex: 0xFF4FB8) : Color(hex: 0x1A0A48)), lineWidth: selected ? 3 : 1)
        }
        for segment in segments { label(segment, context, size, segments) }
        let hole = SunburstLayout.radii(ring: 0, outer: SunburstLayout.outerRadius(in: size)).inner
        let disc = Path(ellipseIn: CGRect(x: size.width / 2 - hole, y: size.height / 2 - hole, width: hole * 2, height: hole * 2))
        context.fill(disc, with: .color(.white.opacity(hovered == .center && model.canGoUp ? 0.16 : 0.08)))
    }

    /// Names a segment only where the whole text fits inside it.
    private func label(_ segment: SunburstSegment, _ context: GraphicsContext, _ size: CGSize, _ segments: [SunburstSegment]) {
        guard let name = segment.entry?.name, segment.end - segment.start > 0.03 else { return }
        let band = SunburstLayout.radii(ring: segment.ring, outer: SunburstLayout.outerRadius(in: size))
        let angle = (segment.start + segment.end) * .pi, radius = (band.inner + band.outer) / 2
        let center = CGPoint(x: size.width / 2 + radius * sin(angle), y: size.height / 2 - radius * cos(angle))
        for text in [name, String(name.prefix(12)) + "…", String(name.prefix(7)) + "…"] where text.count <= name.count {
            let resolved = context.resolve(Text(text).font(.system(size: 10, weight: .semibold)).foregroundStyle(.white))
            let box = resolved.measure(in: size)
            let corners = [(-0.5, -0.5), (0.5, -0.5), (-0.5, 0.5), (0.5, 0.5)].map {
                CGPoint(x: center.x + box.width * $0.0, y: center.y + box.height * $0.1)
            }
            if corners.allSatisfy({ SunburstLayout.hit($0, in: size, segments: [segment]) == .segment(segment.id) }) {
                context.draw(resolved, at: center)
                return
            }
        }
    }

    private func color(_ segment: SunburstSegment) -> Color {
        guard let entry = segment.entry else { return Color.white.opacity(0.18) }
        let depth = Double(segment.ring)
        // Files are paler than folders, so it is clear what can be opened.
        return Color(hue: (0.55 + segment.hue * 0.85).truncatingRemainder(dividingBy: 1),
                     saturation: entry.isDirectory ? 0.62 - depth * 0.07 : 0.25,
                     brightness: (entry.isDirectory ? 0.80 : 0.62) - depth * 0.07)
    }
}
