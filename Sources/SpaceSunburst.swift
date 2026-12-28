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
    /// Which first-ring item this is, or is inside of. Sets the colour.
    let group: Int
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

        func add(_ entry: SpaceEntry, ring: Int, start: Double, span: Double, group: Int) {
            result.append(SunburstSegment(id: entry.id, entry: entry, size: entry.size, ring: ring, start: start, end: start + span, group: group))
            guard ring + 1 < rings, entry.size > 0 else { return }
            var position = start
            for child in entry.children.sorted(by: { $0.size > $1.size }) {
                let width = span * Double(child.size) / Double(entry.size)
                guard width >= smallest else { break }
                add(child, ring: ring + 1, start: position, span: width, group: group)
                position += width
            }
        }

        for (index, entry) in sized.enumerated() {
            let span = Double(entry.size) / total
            if span < smallest { other += entry.size; continue }
            add(entry, ring: 0, start: angle, span: span, group: index)
            angle += span
        }
        if other > 0 {
            result.append(SunburstSegment(id: "__other__", entry: nil, size: other, ring: 0, start: angle, end: 1, group: sized.count))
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

    /// Whether one of the two lies inside the other, or they are the same.
    static func related(_ a: SunburstSegment, _ b: SunburstSegment) -> Bool {
        guard a.group == b.group else { return false }
        if a.ring == b.ring { return a.id == b.id }
        let (outer, inner) = a.ring < b.ring ? (a, b) : (b, a)
        let middle = (inner.start + inner.end) / 2
        return middle >= outer.start && middle < outer.end
    }

    /// The arc as drawn: rounded corners, and a gap of even width around it.
    static func path(_ segment: SunburstSegment, in size: CGSize) -> Path {
        let band = radii(ring: segment.ring, outer: outerRadius(in: size))
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let inner = band.inner + 1, outer = max(band.inner + 1.5, band.outer - 1)
        let start = segment.start * 2 * .pi, end = segment.end * 2 * .pi, span = end - start

        func arc(_ path: inout Path, _ radius: CGFloat, _ from: Double, _ to: Double) {
            path.addArc(center: center, radius: radius, startAngle: .radians(from - .pi / 2),
                        endAngle: .radians(to - .pi / 2), clockwise: to < from)
        }
        func point(_ radius: CGFloat, _ angle: Double) -> CGPoint {
            CGPoint(x: center.x + radius * sin(angle), y: center.y - radius * cos(angle))
        }

        var path = Path()
        if span > 2 * .pi - 0.0001 {
            // A single item fills the ring: no sides, so no gap or corners.
            arc(&path, outer, start, end)
            arc(&path, inner, end, start)
            path.closeSubpath()
            return path
        }
        // Slivers keep most of their width, so they stay visible.
        let innerGap = min(1.25 / inner, span * 0.2), outerGap = min(1.25 / outer, span * 0.2)
        let corner = min(5, (outer - inner) * 0.3, inner * (span - 2 * innerGap) * 0.3)
        let innerTurn = corner / inner, outerTurn = corner / outer
        arc(&path, outer, start + outerGap + outerTurn, end - outerGap - outerTurn)
        path.addQuadCurve(to: point(outer - corner, end - outerGap), control: point(outer, end - outerGap))
        path.addLine(to: point(inner + corner, end - innerGap))
        path.addQuadCurve(to: point(inner, end - innerGap - innerTurn), control: point(inner, end - innerGap))
        arc(&path, inner, end - innerGap - innerTurn, start + innerGap + innerTurn)
        path.addQuadCurve(to: point(inner + corner, start + innerGap), control: point(inner, start + innerGap))
        path.addLine(to: point(outer - corner, start + outerGap))
        path.addQuadCurve(to: point(outer, start + outerGap + outerTurn), control: point(outer, start + outerGap))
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
            if radius > 52 { centerIcon(segment, size: min(34, radius * 0.36)).padding(.bottom, 2) }
            Text(segment.map { $0.entry?.name ?? L10n.ui("Other items") } ?? model.current.displayName)
                .font(.system(size: 12.5, weight: .semibold))
                .lineLimit(radius > 70 ? 2 : 1)
                .truncationMode(.middle)
                .multilineTextAlignment(.center)
            HStack(spacing: 4) {
                Text(spaceSizeText(size)).foregroundStyle(.white.opacity(0.85))
                if segment != nil, model.totalSize > 0 {
                    Text("· " + (Double(size) / Double(model.totalSize)).formatted(.percent.precision(.fractionLength(1)).locale(L10n.locale)))
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
            .font(.system(size: 11.5, weight: .medium))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
        .foregroundStyle(.white)
        .frame(width: radius * 1.6)
        .overlay(alignment: .top) {
            if segment == nil, model.canGoUp {
                Image(systemName: "chevron.up").font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white.opacity(hovered == .center ? 0.95 : 0.5))
                    .offset(y: -15)
            }
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder private func centerIcon(_ segment: SunburstSegment?, size: CGFloat) -> some View {
        Group {
            if let segment {
                if let entry = segment.entry {
                    if entry.isDirectory { FolderGlyph(url: entry.url, size: size * 0.8, color: lensFolderTint) }
                    else { AsyncFileIcon(url: entry.url).aspectRatio(contentMode: .fit).frame(width: size, height: size) }
                } else {
                    Image(systemName: "square.stack.3d.up.fill").font(.system(size: size * 0.7)).foregroundStyle(.white.opacity(0.7))
                }
            } else {
                FolderGlyph(url: model.current, size: size * 0.8, color: lensFolderTint)
            }
        }
        .frame(height: size)
    }

    private func draw(_ segments: [SunburstSegment], _ context: GraphicsContext, _ size: CGSize) {
        let center = CGPoint(x: size.width / 2, y: size.height / 2), outer = SunburstLayout.outerRadius(in: size)
        func disc(_ radius: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        }
        // The same light from the top left as on the bubbles and panels.
        func rim(_ radius: CGFloat, _ strength: Double) -> GraphicsContext.Shading {
            .linearGradient(Gradient(colors: [.white.opacity(strength), .white.opacity(strength * 0.15)]),
                            startPoint: CGPoint(x: center.x - radius, y: center.y - radius),
                            endPoint: CGPoint(x: center.x + radius, y: center.y + radius))
        }

        let plate = disc(outer + 7)
        context.fill(plate, with: .color(.white.opacity(0.05)))
        context.stroke(plate, with: rim(outer + 7, 0.22), lineWidth: 1)

        let focus = segment(hovered, in: segments)
        for segment in segments {
            var layer = context
            // Pointing at an item keeps what it is in and what it holds lit.
            if let focus, !SunburstLayout.related(focus, segment) { layer.opacity = 0.35 }
            let path = SunburstLayout.path(segment, in: size)
            let band = SunburstLayout.radii(ring: segment.ring, outer: outer)
            let tint = color(segment)
            layer.fill(path, with: .radialGradient(Gradient(colors: [tint.opacity(0.72), tint]), center: center,
                                                   startRadius: band.inner, endRadius: band.outer))
            if focus?.id == segment.id { layer.fill(path, with: .color(.white.opacity(0.22))) }
            layer.stroke(path, with: rim(outer, focus?.id == segment.id ? 0.95 : 0.5), lineWidth: 0.8)
        }
        for segment in segments where segment.ring == 0 && segment.entry.map({ model.selection.contains($0.id) }) == true {
            let path = SunburstLayout.path(segment, in: size)
            context.fill(path, with: .color(lensSelection.opacity(0.18)))
            context.stroke(path, with: .color(lensSelection), lineWidth: 2.5)
        }
        for segment in segments {
            var layer = context
            if let focus, !SunburstLayout.related(focus, segment) { layer.opacity = 0.45 }
            label(segment, layer, size)
        }

        let hole = SunburstLayout.radii(ring: 0, outer: outer).inner - 4
        let glass = disc(hole)
        context.fill(glass, with: .radialGradient(
            Gradient(colors: [.white.opacity(0.28), Color(hex: 0x9366FF).opacity(0.30), Color(hex: 0x4A2AB8).opacity(0.42)]),
            center: CGPoint(x: center.x - hole * 0.7, y: center.y - hole * 0.7), startRadius: 2, endRadius: hole * 2))
        if hovered == .center, model.canGoUp { context.fill(glass, with: .color(.white.opacity(0.10))) }
        context.stroke(glass, with: rim(hole, 0.6), lineWidth: 1.2)
    }

    /// Names a segment only where the whole text fits inside it.
    private func label(_ segment: SunburstSegment, _ context: GraphicsContext, _ size: CGSize) {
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

    /// Neighbours differ clearly. No pink: that marks the selection.
    private static let palette: [Color] = [0x8B6CFF, 0x2F93E6, 0x1FA898, 0xD98336, 0x5566F0, 0xA856D8, 0x4FA565, 0x3C9DB8]
        .map { Color(hex: $0) }

    private func color(_ segment: SunburstSegment) -> Color {
        // Files are plain glass and folders tinted, so it is clear what opens.
        guard let entry = segment.entry, entry.isDirectory else {
            return .white.opacity(segment.entry == nil ? 0.12 : 0.24 - Double(segment.ring) * 0.04)
        }
        return Self.palette[segment.group % Self.palette.count].opacity(0.95 - Double(segment.ring) * 0.17)
    }
}
