import AppKit
import Foundation

enum AppIconVariant: String, CaseIterable, Identifiable {
    case finderPlus
    case finderDark
    case midnightFinder
    case sunsetFinder
    case emeraldFinder
    case glassFolder
    case filesLight
    case filesDark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .finderPlus: return "Finder Light"
        case .finderDark: return "Finder Dark"
        case .midnightFinder: return "Midnight"
        case .sunsetFinder: return "Sunset"
        case .emeraldFinder: return "Emerald"
        case .glassFolder: return "Glass Folder"
        case .filesLight: return "Files Light"
        case .filesDark: return "Files Dark"
        }
    }

    static func from(_ raw: String) -> AppIconVariant {
        AppIconVariant(rawValue: raw) ?? .finderPlus
    }

    /// `edgeToEdge` fills the whole square, without the margin, the shadow and the
    /// rim of a Mac icon: iOS cuts the corners of an icon itself.
    func image(size px: Int = 512, edgeToEdge: Bool = false) -> NSImage {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else {
            return NSImage()
        }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        if edgeToEdge, let context = NSGraphicsContext.current?.cgContext {
            context.scaleBy(x: 1024 / 824, y: 1024 / 824)
            context.translateBy(x: -100 * CGFloat(px) / 1024, y: -100 * CGFloat(px) / 1024)
        }
        switch self {
        case .glassFolder:
            drawGlassFolder(px: px, edgeToEdge: edgeToEdge)
        case .finderPlus:
            drawFinderVariant(
                px: px,
                edgeToEdge: edgeToEdge,
                leftTop: NSColor(srgbRed: 0.275, green: 0.720, blue: 1.000, alpha: 1),
                leftBottom: NSColor(srgbRed: 0.075, green: 0.455, blue: 0.960, alpha: 1),
                rightTop: NSColor(srgbRed: 0.965, green: 0.985, blue: 1.000, alpha: 1),
                rightBottom: NSColor(srgbRed: 0.855, green: 0.925, blue: 0.995, alpha: 1),
                feature: NSColor(srgbRed: 0.08, green: 0.13, blue: 0.22, alpha: 0.92)
            )
        case .finderDark:
            drawFinderVariant(
                px: px,
                edgeToEdge: edgeToEdge,
                // The colors of Finder's own dark icon: a dark left half with blue
                // features, a blue right half with black ones.
                leftTop: NSColor(srgbRed: 0.130, green: 0.130, blue: 0.130, alpha: 1),
                leftBottom: NSColor(srgbRed: 0.052, green: 0.052, blue: 0.052, alpha: 1),
                rightTop: NSColor(srgbRed: 0.000, green: 0.780, blue: 1.000, alpha: 1),
                rightBottom: NSColor(srgbRed: 0.000, green: 0.535, blue: 0.855, alpha: 1),
                feature: NSColor(srgbRed: 0.000, green: 0.745, blue: 0.990, alpha: 1),
                rightFeature: .black,
                sheen: 0,
                rim: 0.16
            )
        case .midnightFinder:
            drawFinderVariant(
                px: px,
                edgeToEdge: edgeToEdge,
                leftTop: NSColor(srgbRed: 0.16, green: 0.21, blue: 0.36, alpha: 1),
                leftBottom: NSColor(srgbRed: 0.08, green: 0.11, blue: 0.21, alpha: 1),
                rightTop: NSColor(srgbRed: 0.11, green: 0.14, blue: 0.22, alpha: 1),
                rightBottom: NSColor(srgbRed: 0.05, green: 0.07, blue: 0.12, alpha: 1),
                feature: NSColor(srgbRed: 0.39, green: 0.83, blue: 1.00, alpha: 0.96)
            )
        case .sunsetFinder:
            drawFinderVariant(
                px: px,
                edgeToEdge: edgeToEdge,
                leftTop: NSColor(srgbRed: 1.00, green: 0.47, blue: 0.38, alpha: 1),
                leftBottom: NSColor(srgbRed: 0.91, green: 0.24, blue: 0.48, alpha: 1),
                rightTop: NSColor(srgbRed: 1.00, green: 0.96, blue: 0.94, alpha: 1),
                rightBottom: NSColor(srgbRed: 1.00, green: 0.86, blue: 0.82, alpha: 1),
                feature: NSColor(srgbRed: 0.24, green: 0.08, blue: 0.16, alpha: 0.92)
            )
        case .emeraldFinder:
            drawFinderVariant(
                px: px,
                edgeToEdge: edgeToEdge,
                leftTop: NSColor(srgbRed: 0.20, green: 0.83, blue: 0.60, alpha: 1),
                leftBottom: NSColor(srgbRed: 0.02, green: 0.59, blue: 0.41, alpha: 1),
                rightTop: NSColor(srgbRed: 0.93, green: 0.99, blue: 0.96, alpha: 1),
                rightBottom: NSColor(srgbRed: 0.82, green: 0.97, blue: 0.90, alpha: 1),
                feature: NSColor(srgbRed: 0.05, green: 0.20, blue: 0.16, alpha: 0.92)
            )
        case .filesLight:
            drawFilesFolder(
                px: px,
                edgeToEdge: edgeToEdge,
                backgroundTop: .white,
                backgroundBottom: .white,
                rim: NSColor.black.withAlphaComponent(0.13),
                paper: .white
            )
        case .filesDark:
            drawFilesFolder(
                px: px,
                edgeToEdge: edgeToEdge,
                backgroundTop: NSColor(srgbRed: 0.20, green: 0.20, blue: 0.21, alpha: 1),
                backgroundBottom: NSColor(srgbRed: 0.07, green: 0.07, blue: 0.08, alpha: 1),
                rim: NSColor.white.withAlphaComponent(0.16),
                paper: NSColor(srgbRed: 0.90, green: 0.94, blue: 0.98, alpha: 1)
            )
        }
        NSGraphicsContext.restoreGraphicsState()
        let img = NSImage(size: NSSize(width: px, height: px))
        img.addRepresentation(rep)
        return img
    }

    private func drawFinderVariant(
        px: Int,
        edgeToEdge: Bool,
        leftTop: NSColor,
        leftBottom: NSColor,
        rightTop: NSColor,
        rightBottom: NSColor,
        feature: NSColor,
        rightFeature: NSColor? = nil,
        sheen sheenAlpha: CGFloat = 0.24,
        rim rimAlpha: CGFloat = 0.32
    ) {
        let ctx = NSGraphicsContext.current!.cgContext
        let s = CGFloat(px) / 1024.0
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * s, y: y * s) }
        func rc(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSRect {
            NSRect(x: x * s, y: y * s, width: w * s, height: h * s)
        }

        let iconRect = rc(100, 100, 824, 824)
        let squircle = outline(s, edgeToEdge: edgeToEdge)

        ctx.saveGState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
        shadow.shadowOffset = NSSize(width: 0, height: -18 * s)
        shadow.shadowBlurRadius = 36 * s
        shadow.set()
        NSColor.white.setFill()
        squircle.fill()
        ctx.restoreGState()

        NSGraphicsContext.saveGraphicsState()
        squircle.addClip()

        NSGradient(colors: [rightTop, rightBottom])!.draw(in: iconRect, angle: -90)

        let leftFace = NSBezierPath()
        leftFace.move(to: pt(100, 924))
        leftFace.line(to: pt(555, 924))
        leftFace.curve(to: pt(474, 488), controlPoint1: pt(512, 760), controlPoint2: pt(474, 620))
        leftFace.line(to: pt(556, 488))
        leftFace.curve(to: pt(532, 100), controlPoint1: pt(538, 350), controlPoint2: pt(522, 220))
        leftFace.line(to: pt(100, 100))
        leftFace.close()

        ctx.saveGState()
        let faceShadow = NSShadow()
        faceShadow.shadowColor = NSColor.black.withAlphaComponent(0.22)
        faceShadow.shadowOffset = NSSize(width: 14 * s, height: -8 * s)
        faceShadow.shadowBlurRadius = 26 * s
        faceShadow.set()
        leftBottom.setFill()
        leftFace.fill()
        ctx.restoreGState()

        NSGradient(colors: [leftTop, leftBottom])!.draw(in: leftFace, angle: -90)

        let sheen = NSGradient(colors: [NSColor.white.withAlphaComponent(sheenAlpha), NSColor.white.withAlphaComponent(0)])!
        sheen.draw(in: rc(100, 740, 824, 184), angle: -90)

        feature.setFill()
        NSBezierPath(roundedRect: rc(306, 566, 52, 120), xRadius: 26 * s, yRadius: 26 * s).fill()
        (rightFeature ?? feature).setFill()
        NSBezierPath(roundedRect: rc(666, 566, 52, 120), xRadius: 26 * s, yRadius: 26 * s).fill()

        let smile = NSBezierPath()
        smile.move(to: pt(268, 356))
        smile.curve(to: pt(756, 356), controlPoint1: pt(390, 212), controlPoint2: pt(634, 212))
        smile.lineWidth = 46 * s
        smile.lineCapStyle = .round
        if let rightFeature {
            // The smile changes color where it crosses from one half to the other.
            let rightFace = NSBezierPath(rect: iconRect)
            rightFace.append(leftFace)
            rightFace.windingRule = .evenOdd
            for (half, color) in [(leftFace, feature), (rightFace, rightFeature)] {
                NSGraphicsContext.saveGraphicsState()
                half.addClip()
                color.setStroke()
                smile.stroke()
                NSGraphicsContext.restoreGraphicsState()
            }
        } else {
            feature.setStroke()
            smile.stroke()
        }

        NSGraphicsContext.restoreGraphicsState()

        guard !edgeToEdge else { return }
        NSColor.white.withAlphaComponent(rimAlpha).setStroke()
        squircle.lineWidth = max(1, 4 * s)
        squircle.stroke()
    }

    /// The shape of the icon, in a picture `s` times 1024 pixels wide.
    private func outline(_ s: CGFloat, edgeToEdge: Bool) -> NSBezierPath {
        // A little over the edge, so that no pixel at the border is half empty.
        if edgeToEdge { return NSBezierPath(rect: NSRect(x: 96 * s, y: 96 * s, width: 832 * s, height: 832 * s)) }
        return NSBezierPath(roundedRect: NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s), xRadius: 188 * s, yRadius: 188 * s)
    }

    private func drawGlassFolder(px: Int, edgeToEdge: Bool) {
        let s = CGFloat(px) / 1024.0
        func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSRect {
            NSRect(x: x * s, y: y * s, width: w * s, height: h * s)
        }
        let bg = outline(s, edgeToEdge: edgeToEdge)
        NSGradient(colors: [
            NSColor(srgbRed: 0.424, green: 0.361, blue: 0.906, alpha: 1),
            NSColor(srgbRed: 0.282, green: 0.204, blue: 0.831, alpha: 1),
        ])!.draw(in: bg, angle: -90)

        NSGraphicsContext.saveGraphicsState()
        bg.addClip()
        NSGradient(colors: [NSColor.white.withAlphaComponent(0.28), NSColor.white.withAlphaComponent(0)])!
            .draw(in: r(100, 660, 824, 264), angle: -90)
        NSGraphicsContext.restoreGraphicsState()

        if !edgeToEdge {
            NSColor.white.withAlphaComponent(0.24).setStroke()
            bg.lineWidth = max(1, 3 * s)
            bg.stroke()
        }

        NSColor(srgbRed: 0.86, green: 0.84, blue: 1.0, alpha: 0.92).setFill()
        NSBezierPath(roundedRect: r(235, 550, 230, 145), xRadius: 38 * s, yRadius: 38 * s).fill()
        NSColor(srgbRed: 0.80, green: 0.77, blue: 1.0, alpha: 0.90).setFill()
        NSBezierPath(roundedRect: r(235, 320, 554, 330), xRadius: 52 * s, yRadius: 52 * s).fill()

        NSColor.white.withAlphaComponent(0.75).setFill()
        NSBezierPath(roundedRect: r(278, 392, 468, 240), xRadius: 26 * s, yRadius: 26 * s).fill()
        NSColor.white.withAlphaComponent(0.96).setFill()
        NSBezierPath(roundedRect: r(264, 364, 496, 245), xRadius: 26 * s, yRadius: 26 * s).fill()

        let frontPath = NSBezierPath(roundedRect: r(216, 280, 592, 318), xRadius: 56 * s, yRadius: 56 * s)
        NSGradient(colors: [
            NSColor(srgbRed: 0.67, green: 0.62, blue: 1.0, alpha: 0.88),
            NSColor(srgbRed: 0.45, green: 0.37, blue: 0.94, alpha: 0.95),
        ])!.draw(in: frontPath, angle: -90)

        NSColor.white.withAlphaComponent(0.50).setStroke()
        frontPath.lineWidth = max(1, 5 * s)
        frontPath.stroke()
    }

    /// A blue folder with a sheet of paper showing, in the style of Apple's Files app.
    private func drawFilesFolder(
        px: Int,
        edgeToEdge: Bool,
        backgroundTop: NSColor,
        backgroundBottom: NSColor,
        rim: NSColor,
        paper: NSColor
    ) {
        let ctx = NSGraphicsContext.current!.cgContext
        let s = CGFloat(px) / 1024.0
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * s, y: y * s) }
        func rc(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSRect {
            NSRect(x: x * s, y: y * s, width: w * s, height: h * s)
        }

        let squircle = outline(s, edgeToEdge: edgeToEdge)

        ctx.saveGState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
        shadow.shadowOffset = NSSize(width: 0, height: -18 * s)
        shadow.shadowBlurRadius = 36 * s
        shadow.set()
        backgroundBottom.setFill()
        squircle.fill()
        ctx.restoreGState()

        NSGradient(colors: [backgroundTop, backgroundBottom])!.draw(in: squircle, angle: -90)
        if !edgeToEdge {
            rim.setStroke()
            squircle.lineWidth = max(1, 4 * s)
            squircle.stroke()
        }

        // Back of the folder, with its tab on the left
        let back = NSBezierPath()
        back.move(to: pt(209, 600))
        back.line(to: pt(209, 707))
        back.curve(to: pt(249, 747), controlPoint1: pt(209, 731), controlPoint2: pt(225, 747))
        back.line(to: pt(362, 747))
        back.curve(to: pt(432, 707), controlPoint1: pt(394, 747), controlPoint2: pt(400, 707))
        back.line(to: pt(775, 707))
        back.curve(to: pt(815, 667), controlPoint1: pt(799, 707), controlPoint2: pt(815, 691))
        back.line(to: pt(815, 600))
        back.close()
        NSGradient(
            starting: NSColor(srgbRed: 0.098, green: 0.710, blue: 0.973, alpha: 1),
            ending: NSColor(srgbRed: 0.106, green: 0.560, blue: 0.965, alpha: 1)
        )!.draw(in: back, angle: -90)

        // Sheet of paper between the back and the front
        paper.setFill()
        NSBezierPath(roundedRect: rc(232, 600, 560, 71), xRadius: 14 * s, yRadius: 14 * s).fill()

        // Front of the folder: nearly square on top, rounded at the bottom
        let front = NSBezierPath()
        front.move(to: pt(209, 636))
        front.curve(to: pt(221, 648), controlPoint1: pt(209, 643), controlPoint2: pt(214, 648))
        front.line(to: pt(803, 648))
        front.curve(to: pt(815, 636), controlPoint1: pt(810, 648), controlPoint2: pt(815, 643))
        front.line(to: pt(815, 317))
        front.curve(to: pt(775, 277), controlPoint1: pt(815, 293), controlPoint2: pt(799, 277))
        front.line(to: pt(249, 277))
        front.curve(to: pt(209, 317), controlPoint1: pt(225, 277), controlPoint2: pt(209, 293))
        front.close()

        // The front casts a faint shadow on the paper
        NSGraphicsContext.saveGraphicsState()
        back.addClip()
        let frontShadow = NSShadow()
        frontShadow.shadowColor = NSColor(srgbRed: 0.05, green: 0.35, blue: 0.70, alpha: 0.35)
        frontShadow.shadowOffset = NSSize(width: 0, height: 3 * s)
        frontShadow.shadowBlurRadius = 10 * s
        frontShadow.set()
        NSColor(srgbRed: 0.094, green: 0.761, blue: 0.984, alpha: 1).setFill()
        front.fill()
        NSGraphicsContext.restoreGraphicsState()

        NSGradient(
            starting: NSColor(srgbRed: 0.094, green: 0.761, blue: 0.984, alpha: 1),
            ending: NSColor(srgbRed: 0.114, green: 0.455, blue: 0.949, alpha: 1)
        )!.draw(in: front, angle: -90)
    }
}
