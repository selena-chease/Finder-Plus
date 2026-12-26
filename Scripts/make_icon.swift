import AppKit
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: make_icon.swift <output_iconset_dir>\n", stderr)
    exit(1)
}

let iconsetURL = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

func png(_ px: Int) -> Data? {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ) else { return nil }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    let s = CGFloat(px) / 1024.0
    func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * s, y: y * s) }
    func rc(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSRect {
        NSRect(x: x * s, y: y * s, width: w * s, height: h * s)
    }

    // macOS Big Sur–Sequoia squircle icon bounds (824x824 centered in 1024x1024)
    let iconRect = rc(100, 100, 824, 824)
    let squircle = NSBezierPath(roundedRect: iconRect, xRadius: 188 * s, yRadius: 188 * s)

    // Subtle drop shadow
    ctx.saveGState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
    shadow.shadowOffset = NSSize(width: 0, height: -18 * s)
    shadow.shadowBlurRadius = 36 * s
    shadow.set()
    NSColor.white.setFill()
    squircle.fill()
    ctx.restoreGState()

    // Clip to squircle for Finder two-tone face
    NSGraphicsContext.saveGraphicsState()
    squircle.addClip()

    // Right half: crisp ice-white to soft sky-blue gradient
    let rightGrad = NSGradient(colors: [
        NSColor(srgbRed: 0.965, green: 0.985, blue: 1.000, alpha: 1.0),
        NSColor(srgbRed: 0.855, green: 0.925, blue: 0.995, alpha: 1.0),
    ])!
    rightGrad.draw(in: iconRect, angle: -90)

    // Left half with classic macOS Finder curved nose contour
    let leftFace = NSBezierPath()
    leftFace.move(to: pt(100, 924))
    leftFace.line(to: pt(555, 924))
    // Curve gently left down toward the nose bridge, then jut right for nose tip, then tuck back under
    leftFace.curve(
        to: pt(474, 488),
        controlPoint1: pt(512, 760),
        controlPoint2: pt(474, 620)
    )
    leftFace.line(to: pt(556, 488))
    leftFace.curve(
        to: pt(532, 100),
        controlPoint1: pt(538, 350),
        controlPoint2: pt(522, 220)
    )
    leftFace.line(to: pt(100, 100))
    leftFace.close()

    // Soft cast shadow from the blue left face onto the white right face
    ctx.saveGState()
    let faceShadow = NSShadow()
    faceShadow.shadowColor = NSColor(srgbRed: 0.04, green: 0.20, blue: 0.48, alpha: 0.24)
    faceShadow.shadowOffset = NSSize(width: 14 * s, height: -8 * s)
    faceShadow.shadowBlurRadius = 26 * s
    faceShadow.set()
    NSColor(srgbRed: 0.14, green: 0.56, blue: 0.98, alpha: 1.0).setFill()
    leftFace.fill()
    ctx.restoreGState()

    // Vibrant macOS Finder blue gradient on the left face
    let leftGrad = NSGradient(colors: [
        NSColor(srgbRed: 0.275, green: 0.720, blue: 1.000, alpha: 1.0),
        NSColor(srgbRed: 0.075, green: 0.455, blue: 0.960, alpha: 1.0),
    ])!
    leftGrad.draw(in: leftFace, angle: -90)

    // Subtle top glossy highlight across the whole squircle
    let sheen = NSGradient(colors: [
        NSColor.white.withAlphaComponent(0.28),
        NSColor.white.withAlphaComponent(0.0),
    ])!
    sheen.draw(in: rc(100, 740, 824, 184), angle: -90)

    // Eyes (dark navy vertical rounded pills, slightly taller like macOS Finder)
    let featureColor = NSColor(srgbRed: 0.08, green: 0.13, blue: 0.22, alpha: 0.92)
    featureColor.setFill()
    let leftEye = NSBezierPath(roundedRect: rc(306, 566, 52, 120), xRadius: 26 * s, yRadius: 26 * s)
    let rightEye = NSBezierPath(roundedRect: rc(666, 566, 52, 120), xRadius: 26 * s, yRadius: 26 * s)
    leftEye.fill()
    rightEye.fill()

    // Wide friendly Finder smile arc
    let smile = NSBezierPath()
    smile.move(to: pt(268, 356))
    smile.curve(
        to: pt(756, 356),
        controlPoint1: pt(390, 212),
        controlPoint2: pt(634, 212)
    )
    smile.lineWidth = 46 * s
    smile.lineCapStyle = .round
    featureColor.setStroke()
    smile.stroke()

    NSGraphicsContext.restoreGraphicsState()

    // Subtle crisp glass rim border on squircle
    NSColor.white.withAlphaComponent(0.35).setStroke()
    squircle.lineWidth = max(1, 4 * s)
    squircle.stroke()

    // "Plus" badge in the bottom-right corner (vibrant indigo-violet circle with crisp white +)
    let badgeRect = rc(656, 86, 286, 286)
    let badgeCircle = NSBezierPath(ovalIn: badgeRect)

    ctx.saveGState()
    let badgeShadow = NSShadow()
    badgeShadow.shadowColor = NSColor.black.withAlphaComponent(0.32)
    badgeShadow.shadowOffset = NSSize(width: 0, height: -10 * s)
    badgeShadow.shadowBlurRadius = 22 * s
    badgeShadow.set()
    NSColor(srgbRed: 0.44, green: 0.36, blue: 0.94, alpha: 1.0).setFill()
    badgeCircle.fill()
    ctx.restoreGState()

    let badgeGrad = NSGradient(colors: [
        NSColor(srgbRed: 0.54, green: 0.46, blue: 0.98, alpha: 1.0),
        NSColor(srgbRed: 0.34, green: 0.25, blue: 0.85, alpha: 1.0),
    ])!
    badgeGrad.draw(in: badgeCircle, angle: -90)

    NSColor.white.withAlphaComponent(0.45).setStroke()
    badgeCircle.lineWidth = max(1, 6 * s)
    badgeCircle.stroke()

    // White "+" symbol inside badge
    NSColor.white.setFill()
    let cx = badgeRect.midX
    let cy = badgeRect.midY
    let armLen = 148 * s
    let armThick = 34 * s
    let hBar = NSBezierPath(roundedRect: NSRect(x: cx - armLen / 2, y: cy - armThick / 2, width: armLen, height: armThick), xRadius: armThick / 2, yRadius: armThick / 2)
    let vBar = NSBezierPath(roundedRect: NSRect(x: cx - armThick / 2, y: cy - armLen / 2, width: armThick, height: armLen), xRadius: armThick / 2, yRadius: armThick / 2)
    hBar.fill()
    vBar.fill()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

for (filename, px) in specs {
    guard let data = png(px) else {
        fputs("Failed to render \(filename)\n", stderr)
        exit(1)
    }
    try data.write(to: iconsetURL.appendingPathComponent(filename))
}
