import SwiftUI

/// The built-in Home backdrops. `AppStore.homeWallpaperPath` holds one of these
/// names, "none", or the path of the user's own picture.
enum HomeBackdrop: String, CaseIterable, Identifiable {
    case aurora, meadow, midnight, sunset, ocean, forest, autumn, blossom, christmas

    var id: String { rawValue }

    /// English name, translated through the bundled strings.
    var title: String {
        switch self {
        case .aurora: return "Aurora"
        case .meadow: return "Meadow"
        case .midnight: return "Midnight"
        case .sunset: return "Sunset"
        case .ocean: return "Ocean"
        case .forest: return "Forest"
        case .autumn: return "Autumn"
        case .blossom: return "Cherry Blossom"
        case .christmas: return "Christmas"
        }
    }
}

/// Drawn rather than shipped as pictures, so every window size stays sharp.
/// Home shows white text on top: scenes stay dark enough to read it.
struct HomeBackdropView: View {
    let backdrop: HomeBackdrop

    var body: some View {
        switch backdrop {
        case .aurora:
            ZStack {
                gradient([0x1A1B3A, 0x2B2560, 0x182A3D], from: .topLeading, to: .bottomTrailing)
                RadialGradient(colors: [Theme.accent.opacity(0.45), .clear], center: .topTrailing, startRadius: 40, endRadius: 520)
                RadialGradient(colors: [Theme.teal.opacity(0.22), .clear], center: .bottomLeading, startRadius: 30, endRadius: 460)
                Color.black.opacity(0.18)
            }
        case .meadow:
            ZStack {
                gradient([0x3A4E6C, 0x6F8291, 0x2E4735])
                RadialGradient(colors: [Color(hex: 0xFFE8B5).opacity(0.28), .clear], center: .init(x: 0.72, y: 0.25), startRadius: 10, endRadius: 380)
                Color.black.opacity(0.22)
            }
        case .midnight:
            ZStack {
                gradient([0x0F0F18, 0x1E1B3A, 0x11121A])
                RadialGradient(colors: [Color(hex: 0x5B4FD0).opacity(0.35), .clear], center: .top, startRadius: 20, endRadius: 440)
            }
        case .sunset:
            scene([0x2A1B4A, 0x7A3358, 0xB0563F, 0x3A1D33]) { context, size in
                glow(context, size, x: 0.7, y: 0.62, radius: 0.45, color: 0xFFC27A, opacity: 0.45)
                hills(context, size, base: 0.80, height: 0.06, color: 0x35193A, seed: 3)
                hills(context, size, base: 0.89, height: 0.05, color: 0x211026, seed: 8)
            }
        case .ocean:
            scene([0x0B2A45, 0x14506B, 0x0F3D57, 0x071D30]) { context, size in
                glow(context, size, x: 0.25, y: 0.1, radius: 0.55, color: 0x7FE3F0, opacity: 0.25)
                for (index, color) in [0x176582, 0x115069, 0x0B3A50, 0x072A3C].enumerated() {
                    hills(context, size, base: 0.70 + Double(index) * 0.075, height: 0.018, color: UInt32(color), seed: index * 5 + 2, waves: 9, opacity: 0.8)
                }
            }
        case .forest:
            scene([0x16302D, 0x24504A, 0x17332C, 0x0A1A17]) { context, size in
                glow(context, size, x: 0.5, y: 0.35, radius: 0.5, color: 0xCDEBC4, opacity: 0.18)
                firs(context, size, base: 0.84, height: 0.20, count: 26, color: 0x1C423A, seed: 5)
                firs(context, size, base: 0.94, height: 0.26, count: 18, color: 0x122D28, seed: 9)
                firs(context, size, base: 1.05, height: 0.30, count: 13, color: 0x0A1C19, seed: 21)
            }
        case .autumn:
            scene([0x3B2230, 0x74402F, 0x8A5530, 0x2B1A1C]) { context, size in
                glow(context, size, x: 0.3, y: 0.3, radius: 0.5, color: 0xFFCF87, opacity: 0.25)
                hills(context, size, base: 0.86, height: 0.05, color: 0x3A1F1D, seed: 4)
                petals(context, size, count: 60, colors: [0xD9732B, 0xE0A03A, 0xB8432B, 0x9C5A2A], scale: 1.5, seed: 12)
            }
        case .blossom:
            scene([0x3A2747, 0x7A4568, 0x8F5B78, 0x33223F]) { context, size in
                glow(context, size, x: 0.75, y: 0.2, radius: 0.5, color: 0xFFD6E6, opacity: 0.28)
                hills(context, size, base: 0.88, height: 0.05, color: 0x3B2545, seed: 7)
                petals(context, size, count: 80, colors: [0xF7B9D0, 0xFFDCE8, 0xE891B4], scale: 1, seed: 31)
            }
        case .christmas:
            scene([0x0B1B33, 0x16324F, 0x1D4250, 0x14293A]) { context, size in
                glow(context, size, x: 0.8, y: 0.14, radius: 0.4, color: 0xFFF2CC, opacity: 0.22)
                dots(context, size, count: 70, below: 0.5, radius: 0.3...1.1, opacity: 0.55, seed: 2)
                hills(context, size, base: 0.80, height: 0.05, color: 0x35556D, seed: 6)
                firs(context, size, base: 0.90, height: 0.20, count: 15, color: 0x153B35, seed: 14, snow: true)
                hills(context, size, base: 0.91, height: 0.035, color: 0x46687F, seed: 17)
                christmasTree(context, size)
                lights(context, size)
                dots(context, size, count: 130, below: 1, radius: 0.8...2.6, opacity: 0.6, seed: 44)
            }
        }
    }

    // MARK: Drawing

    private func gradient(_ colors: [UInt32], from: UnitPoint = .top, to: UnitPoint = .bottom) -> LinearGradient {
        LinearGradient(colors: colors.map { Color(hex: $0) }, startPoint: from, endPoint: to)
    }

    private func scene(_ sky: [UInt32], draw: @escaping (GraphicsContext, CGSize) -> Void) -> some View {
        ZStack {
            gradient(sky)
            Canvas { context, size in draw(context, size) }
            Color.black.opacity(0.12)
        }
        .accessibilityHidden(true)
    }

    /// The same scene every time: a view that redraws must not reshuffle.
    private struct Seeded: RandomNumberGenerator {
        var state: UInt64
        init(_ seed: Int) { state = UInt64(seed) &* 0x9E37_79B9_7F4A_7C15 | 1 }
        mutating func next() -> UInt64 {
            state ^= state << 13; state ^= state >> 7; state ^= state << 17
            return state
        }
    }

    /// Details keep their proportions in the small picker previews.
    private func unit(_ size: CGSize) -> CGFloat { min(1.4, max(size.width, size.height) / 1000) }

    private func glow(_ context: GraphicsContext, _ size: CGSize, x: Double, y: Double, radius: Double, color: UInt32, opacity: Double) {
        let center = CGPoint(x: size.width * x, y: size.height * y)
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(
            Gradient(colors: [Color(hex: color).opacity(opacity), .clear]), center: center,
            startRadius: 0, endRadius: max(size.width, size.height) * radius))
    }

    private func hills(_ context: GraphicsContext, _ size: CGSize, base: Double, height: Double, color: UInt32,
                       seed: Int, waves: Double = 2, opacity: Double = 1) {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: size.height))
        for step in 0...80 {
            let x = Double(step) / 80
            let y = base - height * (sin(x * .pi * 2 * waves + Double(seed)) * 0.6 + sin(x * .pi * 3.4 * waves + Double(seed) * 2.1) * 0.4)
            path.addLine(to: CGPoint(x: size.width * x, y: size.height * y))
        }
        path.addLine(to: CGPoint(x: size.width, y: size.height))
        path.closeSubpath()
        context.fill(path, with: .color(Color(hex: color).opacity(opacity)))
    }

    private func fir(at foot: CGPoint, height: CGFloat) -> Path {
        var path = Path()
        for (top, bottom, width) in [(0.0, 0.42, 0.24), (0.24, 0.70, 0.36), (0.48, 1.0, 0.48)] {
            path.move(to: CGPoint(x: foot.x, y: foot.y - height * (1 - top)))
            path.addLine(to: CGPoint(x: foot.x + height * width / 2, y: foot.y - height * (1 - bottom)))
            path.addLine(to: CGPoint(x: foot.x - height * width / 2, y: foot.y - height * (1 - bottom)))
            path.closeSubpath()
        }
        return path
    }

    private func firs(_ context: GraphicsContext, _ size: CGSize, base: Double, height: Double, count: Int,
                      color: UInt32, seed: Int, snow: Bool = false) {
        var random = Seeded(seed)
        for index in 0..<count {
            let x = (Double(index) + .random(in: 0.1...0.9, using: &random)) / Double(count)
            let tall = size.height * height * .random(in: 0.65...1, using: &random)
            let foot = CGPoint(x: size.width * x, y: size.height * base)
            context.fill(fir(at: foot, height: tall), with: .color(Color(hex: color)))
            if snow {
                var cap = Path()
                cap.move(to: CGPoint(x: foot.x, y: foot.y - tall))
                cap.addLine(to: CGPoint(x: foot.x + tall * 0.05, y: foot.y - tall * 0.82))
                cap.addLine(to: CGPoint(x: foot.x - tall * 0.05, y: foot.y - tall * 0.82))
                cap.closeSubpath()
                context.fill(cap, with: .color(.white.opacity(0.55)))
            }
        }
    }

    private func dots(_ context: GraphicsContext, _ size: CGSize, count: Int, below: Double,
                      radius: ClosedRange<Double>, opacity: Double, seed: Int) {
        var random = Seeded(seed)
        for _ in 0..<count {
            let r = .random(in: radius, using: &random) * unit(size)
            let x = size.width * .random(in: 0...1, using: &random), y = size.height * .random(in: 0...below, using: &random)
            let alpha = opacity * .random(in: 0.4...1, using: &random)
            context.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(.white.opacity(alpha)))
        }
    }

    private func petals(_ context: GraphicsContext, _ size: CGSize, count: Int, colors: [UInt32], scale: Double, seed: Int) {
        var random = Seeded(seed)
        for _ in 0..<count {
            let length = .random(in: 6...13, using: &random) * scale * unit(size)
            var petal = context
            petal.translateBy(x: size.width * .random(in: 0...1, using: &random), y: size.height * .random(in: 0...1, using: &random))
            petal.rotate(by: .degrees(.random(in: 0...360, using: &random)))
            var path = Path()
            path.move(to: CGPoint(x: -length / 2, y: 0))
            path.addQuadCurve(to: CGPoint(x: length / 2, y: 0), control: CGPoint(x: 0, y: -length * 0.55))
            path.addQuadCurve(to: CGPoint(x: -length / 2, y: 0), control: CGPoint(x: 0, y: length * 0.55))
            let color = colors.randomElement(using: &random) ?? 0xFFFFFF
            petal.fill(path, with: .color(Color(hex: color).opacity(.random(in: 0.3...0.75, using: &random))))
        }
    }

    private static let lightColors: [UInt32] = [0xFF5A5A, 0xFFC94D, 0x5BD68A, 0x5AB4FF, 0xFF8AD0]

    private func bulb(_ context: GraphicsContext, at point: CGPoint, radius: CGFloat, color: UInt32) {
        func circle(_ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: point.x - r, y: point.y - r, width: r * 2, height: r * 2)) }
        context.fill(circle(radius * 3), with: .radialGradient(Gradient(colors: [Color(hex: color).opacity(0.55), .clear]),
                                                               center: point, startRadius: 0, endRadius: radius * 3))
        context.fill(circle(radius), with: .color(Color(hex: color)))
    }

    private func christmasTree(_ context: GraphicsContext, _ size: CGSize) {
        let height = size.height * 0.36
        let foot = CGPoint(x: size.width * 0.9, y: size.height * 0.95)
        context.fill(Path(CGRect(x: foot.x - height * 0.03, y: foot.y - height * 0.02, width: height * 0.06, height: height * 0.09)),
                     with: .color(Color(hex: 0x4A3024)))
        context.fill(fir(at: foot, height: height), with: .linearGradient(
            Gradient(colors: [Color(hex: 0x2F7A55), Color(hex: 0x17503A)]),
            startPoint: CGPoint(x: foot.x, y: foot.y - height), endPoint: foot))
        let bulbs: [(Double, Double)] = [(-0.03, 0.22), (0.05, 0.34), (-0.07, 0.38), (0, 0.50), (0.10, 0.60), (-0.10, 0.64),
                                         (0.02, 0.72), (-0.16, 0.90), (-0.05, 0.86), (0.08, 0.84), (0.17, 0.93)]
        for (index, (x, y)) in bulbs.enumerated() {
            bulb(context, at: CGPoint(x: foot.x + height * x, y: foot.y - height * (1 - y)), radius: height * 0.013,
                 color: Self.lightColors[index % Self.lightColors.count])
        }
        var star = Path()
        let center = CGPoint(x: foot.x, y: foot.y - height)
        for point in 0..<10 {
            let r = height * (point.isMultiple(of: 2) ? 0.055 : 0.024), angle = Double(point) * .pi / 5 - .pi / 2
            let position = CGPoint(x: center.x + r * cos(angle), y: center.y + r * sin(angle))
            if point == 0 { star.move(to: position) } else { star.addLine(to: position) }
        }
        star.closeSubpath()
        bulb(context, at: center, radius: height * 0.03, color: 0xFFD76A)
        context.fill(star, with: .color(Color(hex: 0xFFE08A)))
    }

    /// A string of lights along the top edge.
    private func lights(_ context: GraphicsContext, _ size: CGSize) {
        let swags = max(3, Int(size.width / (260 * unit(size))))
        let width = size.width / CGFloat(swags), sag = 34 * unit(size)
        var wire = Path()
        wire.move(to: .zero)
        for index in 0..<swags {
            let x = CGFloat(index) * width
            wire.addQuadCurve(to: CGPoint(x: x + width, y: 0), control: CGPoint(x: x + width / 2, y: sag * 2))
        }
        context.stroke(wire, with: .color(Color(hex: 0x0A1A22).opacity(0.9)), lineWidth: 1.6 * unit(size))
        for index in 0..<(swags * 6) {
            let t = (Double(index % 6) + 0.5) / 6
            let point = CGPoint(x: (Double(index / 6) + t) * width, y: 4 * t * (1 - t) * sag + 4 * unit(size))
            bulb(context, at: point, radius: 3.6 * unit(size), color: Self.lightColors[index % Self.lightColors.count])
        }
    }
}
