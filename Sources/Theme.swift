import SwiftUI
import AppKit
import QuickLookThumbnailing
import UniformTypeIdentifiers
import AVFoundation
import Observation

@Observable final class AccentPalette {
    var hex: UInt32 = 0x7C6AF2
    static let shared = AccentPalette()
}

/// How folders are drawn. Observable, so every open window follows a change in
/// Settings at once.
enum FolderIconStyle: String, CaseIterable {
    case glass, finder
}

@Observable final class FolderIconSettings {
    var style: FolderIconStyle = .glass
    static let shared = FolderIconSettings()
}

/// How files look in icon view: filled previews, or drawn as Finder draws them.
enum FilePreviewStyle: String, CaseIterable {
    case filled, finder
}

/// Counts up when the app comes to the front, so icons on screen are checked
/// again: an app's icon may have been replaced in Finder meanwhile.
@MainActor @Observable final class IconRefresh {
    static let shared = IconRefresh()
    private(set) var generation = 0

    func refresh() { generation += 1 }

    private init() {
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.generation += 1 }
        }
        // Folders follow the colors chosen in System Settings.
        NotificationCenter.default.addObserver(forName: NSColor.systemColorsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                ThumbnailCache.shared.forgetIcons()
                self?.generation += 1
            }
        }
    }
}

/// What an icon view loads: again for another file, and after `IconRefresh`.
struct IconRequest: Equatable {
    let url: URL?
    let generation: Int
    var modified: Date? = nil
}

/// Window background palette options for Dark and Light modes.
enum DarkWindowBackground: String, CaseIterable, Identifiable {
    case finder
    case classic
    case warmGrey

    var id: String { rawValue }
    var title: String {
        switch self {
        case .finder: return "Default"
        case .classic: return "Dark"
        case .warmGrey: return "Light"
        }
    }
    var windowBG: UInt32 {
        switch self {
        case .finder: return 0x1E1E1E
        case .classic: return 0x141417
        case .warmGrey: return 0x3B3934
        }
    }
    var sidebarBG: UInt32 {
        switch self {
        case .finder: return 0x262626
        case .classic: return 0x1C1C21
        case .warmGrey: return 0x32302B
        }
    }
    var card: UInt32 {
        switch self {
        case .finder: return 0x2A2A2A
        case .classic: return 0x202026
        case .warmGrey: return 0x45433D
        }
    }
    var cardHover: UInt32 {
        switch self {
        case .finder: return 0x323232
        case .classic: return 0x26262E
        case .warmGrey: return 0x4E4B44
        }
    }
    var elevated: UInt32 {
        switch self {
        case .finder: return 0x363636
        case .classic: return 0x2A2A32
        case .warmGrey: return 0x535049
        }
    }
    var listRowAlt: UInt32 {
        switch self {
        case .finder: return 0x292929
        case .classic: return 0x222228
        case .warmGrey: return 0x44423C
        }
    }
}

enum LightWindowBackground: String, CaseIterable, Identifiable {
    case finder
    case lightBeige
    case classic

    var id: String { rawValue }
    var title: String {
        switch self {
        case .finder: return "Default"
        case .lightBeige: return "Dark"
        case .classic: return "Light"
        }
    }
    var windowBG: UInt32 {
        switch self {
        case .finder: return 0xFFFFFF
        case .classic: return 0xF6F6F9
        case .lightBeige: return 0xF5EFE6
        }
    }
    var sidebarBG: UInt32 {
        switch self {
        case .finder: return 0xF2F2F2
        case .classic: return 0xECECF2
        case .lightBeige: return 0xECE4D8
        }
    }
    var card: UInt32 {
        switch self {
        case .finder: return 0xFFFFFF
        case .classic: return 0xFFFFFF
        case .lightBeige: return 0xFCF9F4
        }
    }
    var cardHover: UInt32 {
        switch self {
        case .finder: return 0xF0F0F2
        case .classic: return 0xF0F0F5
        case .lightBeige: return 0xEFE8DC
        }
    }
    var elevated: UInt32 {
        switch self {
        case .finder: return 0xFFFFFF
        case .classic: return 0xFFFFFF
        case .lightBeige: return 0xFCF9F4
        }
    }
    var listRowAlt: UInt32 {
        switch self {
        case .finder: return 0xF4F5F7
        case .classic: return 0xEAEAF0
        case .lightBeige: return 0xEAE2D5
        }
    }
}

@Observable final class WindowBackgroundPalette {
    var dark: DarkWindowBackground = .finder
    var light: LightWindowBackground = .finder
    static let shared = WindowBackgroundPalette()
}

/// How well one color (0xRRGGBB) can be read on another, as WCAG measures it.
enum Contrast {
    private static let linear: [Double] = (0..<256).map { value in
        let c = Double(value) / 255
        return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }

    static func luminance(_ hex: UInt32) -> Double {
        0.2126 * linear[Int(hex >> 16 & 0xFF)] + 0.7152 * linear[Int(hex >> 8 & 0xFF)] + 0.0722 * linear[Int(hex & 0xFF)]
    }

    static func ratio(_ a: UInt32, _ b: UInt32) -> Double {
        let (a, b) = (luminance(a), luminance(b))
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    static func mix(_ a: UInt32, _ b: UInt32, _ share: Double) -> UInt32 {
        var result: UInt32 = 0
        for shift: UInt32 in [16, 8, 0] {
            let ca = Double((a >> shift) & 0xFF)
            let cb = Double((b >> shift) & 0xFF)
            let mixed = UInt32((ca * (1.0 - share) + cb * share).rounded())
            result |= mixed << shift
        }
        return result
    }

    /// The color itself, or as little darker or lighter as text in it needs.
    static func readable(_ color: UInt32, on background: UInt32) -> UInt32 {
        let end: UInt32 = luminance(background) > 0.18 ? 0x000000 : 0xFFFFFF
        return stride(from: 0, to: 1, by: 0.04).lazy.map { mix(color, end, $0) }.first { ratio($0, background) >= 4.5 } ?? end
    }

    /// White, unless the fill is too light for it.
    static func text(onFill fill: UInt32) -> UInt32 { ratio(0xFFFFFF, fill) >= 3 ? 0xFFFFFF : 0x18181D }
}

enum Theme {
    private static func dynamic(light: UInt32, dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let hex = isDark ? dark : light
            let alpha = isDark ? darkAlpha : lightAlpha
            return NSColor(
                srgbRed: CGFloat((hex >> 16) & 0xFF) / 255.0,
                green: CGFloat((hex >> 8) & 0xFF) / 255.0,
                blue: CGFloat(hex & 0xFF) / 255.0,
                alpha: alpha
            )
        })
    }

    static var windowBG: Color {
        let p = WindowBackgroundPalette.shared
        return dynamic(light: p.light.windowBG, dark: p.dark.windowBG)
    }
    static var sidebarBG: Color {
        let p = WindowBackgroundPalette.shared
        return dynamic(light: p.light.sidebarBG, dark: p.dark.sidebarBG)
    }
    static var card: Color {
        let p = WindowBackgroundPalette.shared
        return dynamic(light: p.light.card, dark: p.dark.card)
    }
    static var cardHover: Color {
        let p = WindowBackgroundPalette.shared
        return dynamic(light: p.light.cardHover, dark: p.dark.cardHover)
    }
    static var elevated: Color {
        let p = WindowBackgroundPalette.shared
        return dynamic(light: p.light.elevated, dark: p.dark.elevated)
    }
    static let stroke = dynamic(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.09, darkAlpha: 0.08)
    static let hairline = dynamic(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.06, darkAlpha: 0.05)
    static let text = dynamic(light: 0x18181D, dark: 0xF2F2F5)
    static var secondary: Color { gray(0x5B5B66, 0x9A9AA5) }
    static var tertiary: Color { gray(0x8A8A96, 0x6E6E7A) }

    private static func gray(_ light: UInt32, _ dark: UInt32) -> Color {
        let p = WindowBackgroundPalette.shared
        return dynamic(light: Contrast.readable(light, on: p.light.sidebarBG), dark: Contrast.readable(dark, on: p.dark.card))
    }
    static let subtleFill = dynamic(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.05, darkAlpha: 0.06)
    static let strongFill = dynamic(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.09, darkAlpha: 0.10)

    // Finder-style tabs: the capsule behind all tabs, the selected tab and its rim.
    static let tabTrack = dynamic(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.07, darkAlpha: 0.09)
    static let tabSelected = dynamic(light: 0xFFFFFF, dark: 0xFFFFFF, darkAlpha: 0.07)
    /// Darkens the bar behind the inactive tabs of the Legacy style.
    static let tabLegacyTrack = dynamic(light: 0x000000, dark: 0x000000, lightAlpha: 0.08, darkAlpha: 0.30)
    static let tabRim = dynamic(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.10, darkAlpha: 0.28)

    // Slightly stronger zebra striping while retaining the browser's base
    // surface and the native selection highlight.
    static func listRowBackground(alternate: Bool, dark: Bool) -> NSColor {
        let p = WindowBackgroundPalette.shared
        let hex: UInt32 = dark
            ? (alternate ? p.dark.listRowAlt : p.dark.windowBG)
            : (alternate ? p.light.listRowAlt : p.light.windowBG)
        return NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255,
                       green: CGFloat((hex >> 8) & 255) / 255,
                       blue: CGFloat(hex & 255) / 255, alpha: 1)
    }

    static let defaultAccent: UInt32 = 0x7C6AF2
    static var accent: Color { Color(hex: AccentPalette.shared.hex) }

    /// The accent as the color of text, and of text on the accent.
    static var accentText: Color { readable(AccentPalette.shared.hex) }
    static var onAccent: Color { Color(hex: Contrast.text(onFill: AccentPalette.shared.hex)) }

    /// A color that can be read as text, also on a light tint of itself.
    static func readable(_ hex: UInt32) -> Color {
        let p = WindowBackgroundPalette.shared
        return dynamic(light: Contrast.readable(hex, on: Contrast.mix(p.light.windowBG, hex, 0.14)),
                       dark: Contrast.readable(hex, on: Contrast.mix(p.dark.card, hex, 0.14)))
    }
    static func readable(_ color: Color) -> Color { readable(color.hex) }
    static func text(onFill color: Color) -> Color { Color(hex: Contrast.text(onFill: color.hex)) }
    static var greenText: Color { readable(0x30D158) }
    static var orangeText: Color { readable(0xFF9F0A) }
    static var redText: Color { readable(0xFF453A) }

    static var accentSoft: Color { accent.opacity(0.20) }

    /// An animation that is left out while Reduce Motion is on in System Settings.
    static func motion(_ animation: Animation, reduce: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion) -> Animation? {
        reduce ? nil : animation
    }
    /// The accent color chosen in System Settings.
    static var systemAccent: UInt32 { Color(nsColor: .controlAccentColor).hex }
    static func setAccent(_ hex: UInt32) { AccentPalette.shared.hex = hex & 0xFFFFFF }
    static let green = Color(hex: 0x30D158)
    static let yellow = Color(hex: 0xFFD60A)
    static let orange = Color(hex: 0xFF9F0A)
    static let red = Color(hex: 0xFF453A)
    static let blue = Color(hex: 0x0A84FF)
    static let pink = Color(hex: 0xFF375F)
    static let teal = Color(hex: 0x64D2FF)

    static let cardRadius: CGFloat = 12
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }

    /// The opaque color as 0xRRGGBB.
    var hex: UInt32 {
        guard let c = NSColor(self).usingColorSpace(.sRGB) else { return 0x808080 }
        return [c.redComponent, c.greenComponent, c.blueComponent].reduce(0) { $0 << 8 | UInt32((min(max($1, 0), 1) * 255).rounded()) }
    }
}

// MARK: - Kind classification

enum FileKindGroup: String, CaseIterable, Identifiable {
    case folders = "Folders"
    case images = "Images"
    case videos = "Videos"
    case music = "Music"
    case documents = "Documents"
    case pdfs = "PDFs"
    case archives = "Archives"
    case installers = "Installers"
    case code = "Code"
    case other = "Other"

    var id: String { rawValue }

    static func of(_ item: FileItem) -> FileKindGroup {
        if item.isBrowsable { return .folders }
        switch item.ext {
        case "png", "jpg", "jpeg", "heic", "gif", "webp", "tiff", "bmp", "svg", "ico": return .images
        case "mp4", "mov", "mkv", "avi", "webm", "m4v", "mpg", "mpeg": return .videos
        case "mp3", "m4a", "flac", "wav", "aac", "ogg", "aiff": return .music
        case "pdf": return .pdfs
        case "zip", "tar", "gz", "tgz", "7z", "rar", "bz2", "xz", "finderlock": return .archives
        case "dmg", "pkg", "mpkg", "iso": return .installers
        case "swift", "py", "js", "ts", "tsx", "jsx", "json", "html", "css", "sh", "c", "h", "m", "rs", "go", "rb", "toml", "yml", "yaml": return .code
        case "doc", "docx", "xls", "xlsx", "ppt", "pptx", "pages", "numbers", "key", "csv", "txt", "md", "markdown", "rtf", "text", "log": return .documents
        default: return .other
        }
    }

    var color: Color {
        switch self {
        case .folders: return Theme.accent
        case .images: return Theme.orange
        case .videos: return Theme.teal
        case .music: return Theme.pink
        case .documents: return Theme.blue
        case .pdfs: return Color(hex: 0xE5484D)
        case .archives: return Color(hex: 0xA78BFA)
        case .installers: return Color(hex: 0x8E8E99)
        case .code: return Color(hex: 0x5E5CE6)
        case .other: return Color(hex: 0x7A7A88)
        }
    }

    var symbol: String {
        switch self {
        case .folders: return "folder.fill"
        case .images: return "photo"
        case .videos: return "film"
        case .music: return "music.note"
        case .documents: return "doc.text"
        case .pdfs: return "doc.richtext"
        case .archives: return "archivebox"
        case .installers: return "shippingbox"
        case .code: return "chevron.left.forwardslash.chevron.right"
        case .other: return "doc"
        }
    }

    var badge: String {
        switch self {
        case .folders: return ""
        case .images: return "IMG"
        case .videos: return "VID"
        case .music: return "AUD"
        case .documents: return "DOC"
        case .pdfs: return "PDF"
        case .archives: return "ZIP"
        case .installers: return "DMG"
        case .code: return "</>"
        case .other: return "FILE"
        }
    }
}

// MARK: - Folder icons

/// The macOS folder icon. With a URL it is that folder's own icon, including
/// the Downloads or Pictures emblem, custom icons set in Finder, and the sheet
/// of paper in a folder that is not empty.
struct FinderFolderImage: View {
    var url: URL?
    let size: CGFloat
    /// The folder's date of change where the caller knows it: the icon then
    /// follows a folder that is filled or emptied while it is in view.
    var modified: Date? = nil
    @State private var loaded: (URL, NSImage)?

    private static let generic = NSWorkspace.shared.icon(for: .folder)

    private var image: NSImage {
        guard let url else { return sized(Self.generic) }
        if let loaded, loaded.0 == url { return sized(loaded.1) }
        return sized(ThumbnailCache.shared.cachedIcon(for: url) ?? Self.generic)
    }

    // System icons report 32 points, and SwiftUI would scale that artwork up.
    // The copy shares the artwork and leaves the cached icon unchanged.
    private func sized(_ icon: NSImage) -> NSImage {
        guard let copy = icon.copy() as? NSImage else { return icon }
        copy.size = NSSize(width: size, height: size)
        return copy
    }

    var body: some View {
        Image(nsImage: image)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
            .task(id: IconRequest(url: url, generation: IconRefresh.shared.generation, modified: modified)) {
                guard let url else { return }
                let icon = await ThumbnailCache.shared.nativeIcon(for: url)
                if !Task.isCancelled { loaded = (url, icon) }
            }
    }
}

/// A small folder in rows: a tinted symbol, or the macOS icon when chosen.
struct FolderGlyph<Tint: ShapeStyle>: View {
    let url: URL?
    let size: CGFloat
    let color: Tint

    init(url: URL?, size: CGFloat, color: Tint) {
        self.url = url
        self.size = size
        self.color = color
    }

    init(url: URL?, size: CGFloat) where Tint == Color {
        self.init(url: url, size: size, color: Theme.accent)
    }

    var body: some View {
        if FolderIconSettings.shared.style == .finder {
            FinderFolderImage(url: url, size: size * 1.25)
        } else {
            Image(systemName: "folder.fill").font(.system(size: size)).foregroundStyle(color)
        }
    }
}

/// A folder in the style chosen in Settings. Pass `url` for a folder on disk;
/// categories and workspaces have none and keep their symbol in both styles.
struct FolderIcon: View {
    var url: URL?
    var color: Color = Theme.accent
    var symbol: String = "folder.fill"
    var countText: String?
    var sizeText: String?
    var infoAction: (() -> Void)?
    var width: CGFloat = 150
    var modified: Date? = nil

    var body: some View {
        if FolderIconSettings.shared.style == .finder {
            finderIcon
        } else {
            GlassFolderIcon(color: color, symbol: symbol, countText: countText,
                            sizeText: sizeText, infoAction: infoAction, width: width)
        }
    }

    // Same footprint as the glass folder, so layouts don't move.
    private var finderIcon: some View {
        FinderFolderImage(url: url, size: width, modified: modified)
            .overlay {
                if url == nil, symbol != "folder.fill" {
                    Image(systemName: symbol)
                        .font(.system(size: max(8, width * 0.2), weight: .semibold))
                        .foregroundStyle(Color(hex: 0x1A6FA8).opacity(0.85))
                        .offset(y: width * 0.06)
                }
            }
            .frame(width: width, height: width * 0.72)
            .overlay(alignment: .topTrailing) {
                if width >= 56, let infoAction {
                    Button(action: infoAction) {
                        Image(systemName: "info.circle.fill")
                            .font(.system(size: max(14, width * 0.09)))
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, .black.opacity(0.45))
                            .frame(width: 30, height: 30)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Show Folder Info")
                    .accessibilityLabel("Show Folder Info")
                }
            }
    }
}

struct GlassFolderIcon: View {
    var color: Color = Theme.accent
    var symbol: String = "folder.fill"
    var countText: String?
    var sizeText: String?
    var infoAction: (() -> Void)?
    var width: CGFloat = 150

    private var height: CGFloat { width * 0.72 }
    private var isMini: Bool { width < 56 }

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Back tab
            RoundedRectangle(cornerRadius: max(2, width * 0.05))
                .fill(color.opacity(0.88))
                .frame(width: width * 0.39, height: height * 0.24)
                .offset(x: width * 0.015, y: 0)
            // Back wall
            RoundedRectangle(cornerRadius: max(2.5, width * 0.06))
                .fill(color.opacity(0.76))
                .frame(width: width, height: height * 0.72)
                .offset(y: height * 0.12)
            // Paper sheets peeking out
            RoundedRectangle(cornerRadius: max(1.5, width * 0.03))
                .fill(Color.white.opacity(0.95))
                .frame(width: width * 0.84, height: height * 0.48)
                .offset(x: width * 0.08, y: height * 0.09)
            RoundedRectangle(cornerRadius: max(1.5, width * 0.03))
                .fill(Color.white.opacity(0.68))
                .frame(width: width * 0.78, height: height * 0.45)
                .offset(x: width * 0.11, y: height * 0.15)
            // Front translucent glass panel
            RoundedRectangle(cornerRadius: max(3, width * 0.068))
                .fill(
                    LinearGradient(
                        colors: [color.opacity(0.96), color.opacity(0.74)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: max(3, width * 0.068))
                        .fill(
                            LinearGradient(
                                colors: [Color.white.opacity(0.28), Color.white.opacity(0.0)],
                                startPoint: .top, endPoint: .center
                            )
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: max(3, width * 0.068))
                        .strokeBorder(Color.white.opacity(0.30), lineWidth: isMini ? 0.5 : 0.9)
                )
                .frame(width: width, height: height * 0.76)
                .overlay(alignment: .center) {
                    if symbol != "folder.fill" || !isMini {
                        Image(systemName: symbol)
                            .font(.system(size: max(8, width * (isMini ? 0.28 : 0.16)), weight: .medium))
                            .foregroundStyle(.white.opacity(0.92))
                    }
                }
                .overlay(alignment: .topLeading) {
                    if !isMini, let countText {
                        Text(countText)
                            .font(.system(size: max(8, width * 0.064), weight: .semibold))
                            .foregroundStyle(.white.opacity(0.95))
                            .padding(.horizontal, width * 0.048)
                            .padding(.vertical, width * 0.022)
                            .background(Capsule().fill(Color.black.opacity(0.22)))
                            .padding(width * 0.05)
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    if !isMini, let sizeText, !sizeText.isEmpty {
                        Text(sizeText)
                            .font(.system(size: max(8, width * 0.062), weight: .medium))
                            .foregroundStyle(.white.opacity(0.85))
                            .padding(width * 0.055)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if !isMini, let infoAction {
                        Button(action: infoAction) {
                            Image(systemName: "info.circle.fill")
                                .font(.system(size: max(14, width * 0.09)))
                                .foregroundStyle(.white)
                                .frame(width: 30, height: 30)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .padding(3)
                        .help("Show Folder Info")
                        .accessibilityLabel("Show Folder Info")
                    }
                }
                .offset(y: height * 0.24)
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .shadow(color: color.opacity(isMini ? 0.18 : 0.28), radius: max(2, width * 0.055), y: max(1, width * 0.025))
    }
}

// MARK: - Thumbnail loading

@MainActor
final class ThumbnailCache {
    static let shared = ThumbnailCache()
    private let cache = NSCache<NSString, NSImage>()
    private let icons = NSCache<NSURL, CachedIcon>()
    private var pending: [NSString: Task<NSImage?, Never>] = [:]
    private var durations: [String: String] = [:]
    /// The request behind each pending thumbnail, and how many views wait for it.
    private var requests: [NSString: (id: UUID, request: QLThumbnailGenerator.Request, waiting: Int)] = [:]
    private var abandoned: Set<UUID> = []
    /// Files that have no thumbnail, by path and date of change, so they are
    /// not asked for again each time they scroll into view.
    private let without = NSCache<NSString, NSNumber>()

    /// The last thumbnail shown for a file, without asking the disk whether it
    /// is still current; `load` finds that out.
    private let latest = NSCache<NSString, NSImage>()

    func image(for url: URL, size: CGFloat, style: FilePreviewStyle = .filled) -> NSImage? {
        latest.object(forKey: Self.shownKey(url, size, style))
    }

    private static func shownKey(_ url: URL, _ size: CGFloat, _ style: FilePreviewStyle) -> NSString {
        "\(url.path)|\(Int(size))|\(style.rawValue)" as NSString
    }

    private final class CachedIcon {
        let image: NSImage
        let stamp: Date?
        init(_ image: NSImage, stamp: Date?) { self.image = image; self.stamp = stamp }
    }

    /// Resolved alias info cached by path + mtime so views don't hit disk in `body`.
    struct AliasInfo: Equatable, Sendable {
        let isAlias: Bool
        let target: URL?
        let targetIsFolder: Bool
    }

    private var aliasCache: [String: AliasInfo] = [:]

    func cachedAliasInfo(for url: URL) -> AliasInfo? { aliasCache[url.path] }

    func aliasInfo(for url: URL) async -> AliasInfo {
        if let hit = aliasCache[url.path] { return hit }
        let info = await Task.detached(priority: .utility) { () -> AliasInfo in
            guard NativeFileIcon.isAlias(url) else {
                return AliasInfo(isAlias: false, target: nil, targetIsFolder: false)
            }
            let target = FileOps.aliasTarget(url)
            let isFolder = target?.isBrowsableDirectory ?? false
            return AliasInfo(isAlias: true, target: target, targetIsFolder: isFolder)
        }.value
        aliasCache[url.path] = info
        return info
    }

    /// The last icon shown for a file; `nativeIcon` finds out whether it is still current.
    func cachedIcon(for url: URL) -> NSImage? { icons.object(forKey: url as NSURL)?.image }

    func forgetIcons() { icons.removeAllObjects() }

    func nativeIcon(for url: URL) async -> NSImage {
        let hit = icons.object(forKey: url as NSURL)
        let known = hit?.stamp
        let (stamp, icon) = await Task.detached(priority: .utility) { () -> (Date?, NSImage?) in
            let stamp = NativeFileIcon.changed(url)
            if stamp != nil, stamp == known { return (stamp, nil) }
            return (stamp, await FolderLook.icon(for: url) ?? NativeFileIcon.resolveIcon(for: url))
        }.value
        guard let icon else { return hit?.image ?? NSWorkspace.shared.icon(forFile: url.path) }
        icons.setObject(CachedIcon(icon, stamp: stamp), forKey: url as NSURL)
        return icon
    }

    func load(_ url: URL, size: CGFloat, style: FilePreviewStyle = .filled) async -> NSImage? {
        let keyString = await Task.detached(priority: .userInitiated) { Self.key(url, size, style) }.value
        let k = keyString as NSString
        let shown = Self.shownKey(url, size, style)
        if let hit = cache.object(forKey: k) { latest.setObject(hit, forKey: shown); return hit }
        // Tried again after a while: a failure can also be the system's, under load.
        if let failed = without.object(forKey: k), Date().timeIntervalSinceReferenceDate - failed.doubleValue < 120 { return nil }
        if let existing = pending[k], let id = requests[k]?.id {
            requests[k]?.waiting += 1
            return await withTaskCancellationHandler { await existing.value } onCancel: { Task { @MainActor in self.leave(keyString as NSString, id) } }
        }
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: CGSize(width: size, height: size),
            scale: scale,
            representationTypes: .thumbnail
        )
        // Finder's own look: the whole picture, with its frame and shadow.
        request.iconMode = style == .finder
        let task = Task {
            await withCheckedContinuation { (cont: CheckedContinuation<NSImage?, Never>) in
                QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { rep, _ in
                    cont.resume(returning: rep?.nsImage)
                }
            }
        }
        let id = UUID()
        pending[k] = task
        requests[k] = (id, request, 1)
        let image = await withTaskCancellationHandler { await task.value } onCancel: { Task { @MainActor in self.leave(keyString as NSString, id) } }
        if requests[k]?.id == id { requests[k] = nil; pending[k] = nil }
        let given = abandoned.remove(id) == nil
        if let image { cache.setObject(image, forKey: k); latest.setObject(image, forKey: shown) }
        else if given { without.setObject(NSNumber(value: Date().timeIntervalSinceReferenceDate), forKey: k) }
        return image
    }

    /// A view stopped waiting, usually because it scrolled out of sight. Once
    /// nobody waits, the request is withdrawn: after a quick scroll through a
    /// large folder the visible files would otherwise wait behind thousands.
    private func leave(_ key: NSString, _ id: UUID) {
        guard var entry = requests[key], entry.id == id else { return }
        entry.waiting -= 1
        guard entry.waiting <= 0 else { requests[key] = entry; return }
        requests[key] = nil
        pending[key] = nil
        abandoned.insert(id)
        QLThumbnailGenerator.shared.cancel(entry.request)
    }

    func duration(for url: URL) async -> String? {
        let k = url.path
        if let hit = durations[k] { return hit }
        let asset = AVURLAsset(url: url)
        guard let seconds = try? await asset.load(.duration).seconds, seconds.isFinite, seconds > 0 else { return nil }
        let total = Int(seconds.rounded())
        let text = total >= 3600
            ? String(format: "%d:%02d:%02d", total / 3600, (total % 3600) / 60, total % 60)
            : String(format: "%d:%02d", total / 60, total % 60)
        durations[k] = text
        return text
    }

    // The modification time is part of the key, so a file overwritten in
    // place gets a fresh thumbnail instead of the cached one.
    nonisolated private static func key(_ url: URL, _ size: CGFloat, _ style: FilePreviewStyle) -> String {
        var info = stat()
        let stamp = lstat(url.path, &info) == 0 ? info.st_mtimespec.tv_sec : 0
        return "\(url.path)|\(Int(size))|\(stamp)|\(style.rawValue)"
    }
}

/// Native icons already include their silhouette and shadows. In particular,
/// do not ask Quick Look to put an application icon on a thumbnail plate.
enum FileThumbnailStyle: Equatable {
    case nativeIcon, media, document

    static func forURL(_ url: URL) -> Self {
        let ext = url.pathExtension.lowercased()
        if ["app", "appex", "bundle", "plugin", "prefpane", "framework", "kext"].contains(ext) {
            return .nativeIcon
        }
        // Launch Services type lookup is not always available (e.g. on
        // disconnected volumes). Common filename extensions remain reliable.
        if ["png", "jpg", "jpeg", "heic", "heif", "gif", "webp", "tif", "tiff",
            "bmp", "svg", "ico", "avif", "dng", "raw", "cr2", "nef", "arw",
            "mp4", "mov", "m4v", "mpeg", "mpg", "avi", "mkv", "webm"].contains(ext) {
            return .media
        }
        let type = ext.isEmpty ? nil : UTType(filenameExtension: ext)
        if type?.conforms(to: .applicationBundle) == true { return .nativeIcon }
        if type?.conforms(to: .image) == true || type?.conforms(to: .movie) == true { return .media }
        return .document
    }
}

/// Icons as macOS draws them. The .icns file inside an app is not used: current
/// apps keep only a leftover there (blank in Books, unmasked in Phone), and it
/// misses an icon the user has put on the app.
enum NativeFileIcon {
    /// macOS Finder's standard curved alias arrow badge (full-canvas 1:1 overlay).
    static let aliasBadge: NSImage? = NSImage(
        contentsOfFile: "/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/AliasBadgeIcon.icns"
    )

    static func isAlias(_ url: URL) -> Bool {
        guard let rv = try? url.resourceValues(forKeys: [.isAliasFileKey, .isSymbolicLinkKey]) else { return false }
        return rv.isAliasFile == true || rv.isSymbolicLink == true
    }

    /// When an item last changed in any way. Replacing its icon counts, also for a folder or app.
    static func changed(_ url: URL) -> Date? {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return nil }
        return Date(timeIntervalSince1970: Double(info.st_ctimespec.tv_sec) + Double(info.st_ctimespec.tv_nsec) / 1e9)
    }

    /// Resolves the icon for a file, app, folder, or alias. For Finder aliases and
    /// symlinks, NSWorkspace often returns a blank document icon (especially for
    /// folder or extensionless app aliases), so we resolve the target without UI
    /// or mounting and composite the system alias arrow badge onto it.
    static func resolveIcon(for url: URL) -> NSImage {
        if isAlias(url) {
            if let target = FileOps.aliasTarget(url) {
                return badgedAliasIcon(NSWorkspace.shared.icon(forFile: target.path))
            }
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        return NSWorkspace.shared.icon(forFile: url.path)
    }

    /// Composites macOS's alias arrow badge onto `base` at crisp high resolution.
    static func badgedAliasIcon(_ base: NSImage, size: CGFloat = 128) -> NSImage {
        let canvasSize = NSSize(width: size, height: size)
        return NSImage(size: canvasSize, flipped: false) { rect in
            base.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1.0)
            if let badge = aliasBadge {
                badge.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1.0)
            } else {
                let b = size * 0.28
                let box = NSRect(x: size * 0.04, y: size * 0.04, width: b, height: b)
                NSColor.white.withAlphaComponent(0.95).setFill()
                NSBezierPath(roundedRect: box, xRadius: b * 0.24, yRadius: b * 0.24).fill()
                if let arrow = NSImage(systemSymbolName: "arrow.uturn.right", accessibilityDescription: nil) {
                    arrow.draw(in: box.insetBy(dx: b * 0.18, dy: b * 0.18))
                }
            }
            return true
        }
    }
}

/// Draws the macOS alias arrow badge in the bottom-left of an icon or thumbnail.
struct AliasBadgeOverlay: View {
    let size: CGFloat

    private var sizedBadge: NSImage? {
        guard let badge = NativeFileIcon.aliasBadge, let copy = badge.copy() as? NSImage else { return nil }
        copy.size = NSSize(width: size, height: size)
        return copy
    }

    var body: some View {
        if let badge = sizedBadge {
            Image(nsImage: badge)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
                .allowsHitTesting(false)
        } else {
            let b = max(14, size * 0.24)
            Image(systemName: "arrow.uturn.right")
                .font(.system(size: b * 0.56, weight: .bold))
                .foregroundStyle(.black)
                .frame(width: b, height: b)
                .background(RoundedRectangle(cornerRadius: b * 0.24).fill(.white.opacity(0.95)))
                .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                .frame(width: size, height: size, alignment: .bottomLeading)
                .padding(size * 0.04)
                .allowsHitTesting(false)
        }
    }
}

struct FileThumbnail: View {
    let url: URL
    var size: CGFloat = 120
    var corner: CGFloat = 8
    var previews = FilePreviewStyle.filled
    /// For a picture made at once, which can't wait for the thumbnail to load.
    var still = false
    /// The file's date of change where the caller knows it: a file written over
    /// in place then gets a new thumbnail without first scrolling out of view.
    var modified: Date? = nil
    @State private var image: NSImage?
    @State private var loadedRequest: Request?
    @State private var aliasInfo: ThumbnailCache.AliasInfo?

    private struct Request: Hashable {
        let url: URL
        let size: CGFloat
        let previews: FilePreviewStyle
        var modified: Date? = nil
    }

    private var request: Request { Request(url: url, size: size, previews: previews, modified: modified) }
    private var resolvedAlias: ThumbnailCache.AliasInfo? { aliasInfo ?? ThumbnailCache.shared.cachedAliasInfo(for: url) }
    private var effectiveURL: URL { resolvedAlias?.target ?? url }
    private var isAlias: Bool { resolvedAlias?.isAlias == true }
    private var style: FileThumbnailStyle { FileThumbnailStyle.forURL(effectiveURL) }
    private var shown: NSImage? {
        if loadedRequest == request { return image }
        return still ? ThumbnailCache.shared.image(for: effectiveURL, size: size, style: previews) : nil
    }

    var body: some View {
        Group {
            if ProtectedArchive.isProtected(url) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: size * 0.64, weight: .semibold))
                    .foregroundStyle(Theme.accentText)
            } else if let info = resolvedAlias, info.isAlias, info.targetIsFolder, let target = info.target {
                FolderIcon(url: target, width: size)
                    .overlay { AliasBadgeOverlay(size: size) }
            } else if style != .nativeIcon, let image = shown {
                Group {
                    if style == .media, previews == .filled {
                        Image(nsImage: image)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: size, height: size)
                            .clipShape(RoundedRectangle(cornerRadius: corner))
                    } else {
                        Image(nsImage: image)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: size, height: size)
                    }
                }
                .overlay {
                    if isAlias { AliasBadgeOverlay(size: size) }
                }
            } else {
                // A transparent icon, not a second background or inner frame.
                AsyncFileIcon(url: url, size: size * 0.94)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: size * 0.94, height: size * 0.94)
            }
        }
        .frame(width: size, height: size)
        .task(id: request) {
            let current = request
            guard !ProtectedArchive.isProtected(url) else {
                image = nil
                loadedRequest = nil
                return
            }
            let info = await ThumbnailCache.shared.aliasInfo(for: current.url)
            guard !Task.isCancelled else { return }
            aliasInfo = info
            if info.isAlias && (info.targetIsFolder || info.target == nil) {
                image = nil
                loadedRequest = current
                return
            }
            let targetURL = info.target ?? current.url
            guard FileThumbnailStyle.forURL(targetURL) != .nativeIcon else {
                image = nil
                loadedRequest = current
                return
            }
            image = ThumbnailCache.shared.image(for: targetURL, size: current.size, style: current.previews)
            loadedRequest = current
            let loaded = await ThumbnailCache.shared.load(targetURL, size: current.size, style: current.previews)
            guard !Task.isCancelled else { return }
            image = loaded
            loadedRequest = current
        }
    }
}

// MARK: - Segmented Storage Bar

struct StorageSegment: Identifiable {
    let id = UUID()
    let label: String
    let value: Double
    let color: Color
    var detail: String?
    var striped: Bool = false
}

struct SegmentedStorageBar: View {
    let segments: [StorageSegment]
    let total: Double
    var height: CGFloat = 14
    var showLegend = true

    private static let gap: CGFloat = 1.5

    /// Widths that fit the bar together with the gaps between them. A small
    /// segment stays visible; the widest ones make room for it.
    static func widths(of values: [Double], total: Double, in width: CGFloat) -> [CGFloat] {
        let room = max(0, width - gap * CGFloat(max(0, values.count - 1)))
        var widths = values.map { max(4, CGFloat($0 / total) * room) }
        while let excess = Optional(widths.reduce(0, +) - room), excess > 0.01,
              let widest = widths.indices.max(by: { widths[$0] < widths[$1] }), widths[widest] > 0 {
            widths[widest] = max(0, widths[widest] - excess)
        }
        return widths
    }

    private var safeTotal: Double {
        max(total, segments.reduce(0) { $0 + max(0, $1.value) }, 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GeometryReader { geo in
                let shown = segments.filter { $0.value > 0 }
                let widths = Self.widths(of: shown.map(\.value), total: safeTotal, in: geo.size.width)
                HStack(spacing: Self.gap) {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { index, seg in
                        ZStack {
                            seg.color
                            if seg.striped {
                                StripedOverlay()
                            }
                        }
                        .frame(width: widths[index], height: height)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.subtleFill)
                .clipShape(RoundedRectangle(cornerRadius: height / 3))
            }
            .frame(height: height)

            if showLegend {
                FlowLegend(segments: segments)
            }
        }
    }
}

struct StripedOverlay: View {
    var body: some View {
        Canvas { ctx, size in
            let stripeWidth: CGFloat = 5
            var x: CGFloat = -size.height
            while x < size.width + size.height {
                var path = Path()
                path.move(to: CGPoint(x: x, y: size.height))
                path.addLine(to: CGPoint(x: x + size.height, y: 0))
                path.addLine(to: CGPoint(x: x + size.height + stripeWidth, y: 0))
                path.addLine(to: CGPoint(x: x + stripeWidth, y: size.height))
                path.closeSubpath()
                ctx.fill(path, with: .color(.white.opacity(0.28)))
                x += stripeWidth * 2
            }
        }
    }
}

struct FlowLegend: View {
    let segments: [StorageSegment]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 8)], alignment: .leading, spacing: 6) {
            // Only what the bar shows, too.
            ForEach(segments.filter { $0.value > 0 }) { seg in
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 2.5)
                        .fill(seg.color)
                        .frame(width: 9, height: 9)
                    Text(L10n.ui(seg.label))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    if let detail = seg.detail {
                        Text(detail)
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.tertiary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }
}

// MARK: - Shared components

struct SectionHeader: View {
    @Environment(\.locale) private var locale
    let title: String
    var count: Int?

    var body: some View {
        HStack(spacing: 6) {
            Text(L10n.ui(title, locale))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.text)
            if let count {
                Text("\(count)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.tertiary)
            }
            Spacer()
        }
    }
}

struct Chip: View {
    @Environment(\.locale) private var locale
    let label: String
    var count: Int?
    var active = false
    var color: Color = Theme.accent
    var symbol: String?
    var action: () -> Void = {}

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(active ? color : color.opacity(0.9))
                }
                Text(L10n.ui(label, locale))
                    .font(.system(size: 11.5, weight: .medium))
                if let count {
                    Text("\(count)")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(active ? color : Theme.tertiary)
                }
            }
            .foregroundStyle(active ? Theme.text : Theme.secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 4.5)
            .background(
                Capsule().fill(active ? color.opacity(0.22) : Theme.subtleFill)
            )
            .overlay(
                Capsule().strokeBorder(active ? color.opacity(0.6) : Theme.stroke, lineWidth: 1)
            )
            .contentShape(Capsule())
            .hoverFill()
        }
        .buttonStyle(.plain)
    }
}

struct FileOSPillButton: View {
    @Environment(\.locale) private var locale
    let title: String
    var symbol: String?
    var prominent = false
    /// Shows only the symbol; the title becomes its tooltip.
    var iconOnly = false
    var color: Color = Theme.accent
    var action: () -> Void

    var body: some View {
        if iconOnly {
            button.help(L10n.ui(title, locale)).accessibilityLabel(L10n.ui(title, locale))
        } else {
            button
        }
    }

    private var button: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: iconOnly ? 13 : 11, weight: .semibold))
                        .frame(width: iconOnly ? 18 : nil, height: iconOnly ? 16 : nil)
                }
                if !iconOnly {
                    // Keeps its full width: long translations wrapped onto two lines beside a page title.
                    Text(L10n.ui(title, locale))
                        .font(.system(size: 11.5, weight: .semibold))
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .foregroundStyle(prominent ? Theme.text(onFill: color) : Theme.text)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                Capsule().fill(prominent ? color : Theme.subtleFill)
            )
            .overlay(
                Capsule().strokeBorder(prominent ? color.opacity(0.4) : Theme.stroke, lineWidth: 1)
            )
            .contentShape(Capsule())
            .hoverFill()
        }
        .buttonStyle(.plain)
    }
}

struct SectionPillTab: View {
    @Environment(\.locale) private var locale
    let title: String
    var count: Int?
    let active: Bool
    var color: Color = Theme.accent
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                HStack(spacing: 5) {
                    Text(L10n.ui(title, locale))
                        .font(.system(size: 12.5, weight: active ? .semibold : .medium))
                        .foregroundStyle(active || hovering ? Theme.text : Theme.secondary)
                    if let count {
                        Text("\(count)")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(active ? Theme.text : Theme.tertiary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Theme.subtleFill))
                    }
                }
                Rectangle()
                    .fill(active ? color : hovering ? Theme.stroke : Color.clear)
                    .frame(height: 2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

struct StatusPill: View {
    @Environment(\.locale) private var locale
    let text: String
    var color: Color = Theme.green
    var symbol: String?

    var body: some View {
        HStack(spacing: 4) {
            if let symbol {
                Image(systemName: symbol).font(.system(size: 9, weight: .semibold))
            }
            Text(L10n.ui(text, locale)).font(.system(size: 10.5, weight: .semibold))
        }
        .foregroundStyle(Theme.readable(color))
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Capsule().fill(color.opacity(0.14)))
        .overlay(Capsule().strokeBorder(color.opacity(0.35), lineWidth: 0.8))
    }
}

struct PanelCard<Content: View>: View {
    var padding: CGFloat = 16
    var minHeight: CGFloat? = nil
    var matchHeight = false
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            content
        }
        .padding(padding)
        .frame(maxWidth: .infinity, minHeight: minHeight, maxHeight: matchHeight ? .infinity : nil, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: Theme.cardRadius).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(Theme.stroke))
    }
}

struct ToolPageHeader: View {
    @Environment(\.locale) private var locale
    let title: String
    let subtitle: String
    var trailing: AnyView?

    var body: some View {
        if let trailing {
            // In a narrow window the buttons go below the title, where they have the whole width.
            WideWhileItFits {
                HStack(alignment: .top) {
                    titles.frame(minWidth: 260, alignment: .leading)
                    Spacer(minLength: 12)
                    trailing.fixedSize()
                }
            } otherwise: {
                VStack(alignment: .leading, spacing: 10) {
                    titles
                    trailing
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            HStack(alignment: .top) {
                titles
                Spacer(minLength: 12)
            }
        }
    }

    private var titles: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(L10n.ui(title, locale))
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(Theme.text)
            Text(L10n.ui(subtitle, locale))
                .font(.system(size: 12))
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct DonutChart: View {
    let fraction: Double
    var color: Color = Theme.orange
    var lineWidth: CGFloat = 10
    var center: AnyView?

    init(fraction: Double, color: Color = Theme.orange, lineWidth: CGFloat = 10) {
        self.fraction = fraction
        self.color = color
        self.lineWidth = lineWidth
        self.center = nil
    }

    init(fraction: Double, color: Color = Theme.orange, lineWidth: CGFloat = 10, @ViewBuilder center: () -> some View) {
        self.fraction = fraction
        self.color = color
        self.lineWidth = lineWidth
        self.center = AnyView(center())
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(Theme.strongFill, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.001, min(1, fraction)))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if let center { center }
        }
    }
}

struct RelativeDate {
    // Shared formatters: this runs once per visible row on every render.
    private static let time: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm"; return f }()

    /// Empty without a date.
    static func string(_ date: Date?) -> String {
        guard let date else { return "" }
        let cal = Calendar.current
        if cal.isDateInToday(date) { return L("Today, \(time.string(from: date))") }
        if cal.isDateInYesterday(date) { return L("Yesterday") }
        let days = cal.dateComponents([.day], from: date, to: .now).day ?? 0
        if days < 7 { return date.formatted(Date.FormatStyle(locale: L10n.locale).weekday(.wide)) }
        return date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: L10n.locale))
    }
}

extension View {
    /// `chrome: false` leaves an unselected item bare, as in Finder's icon view;
    /// the selection highlight stays either way.
    func fileOSCard(selected: Bool = false, chrome: Bool = true) -> some View {
        self
            .background(
                RoundedRectangle(cornerRadius: Theme.cardRadius)
                    .fill(selected ? Theme.accentSoft : (chrome ? Theme.card : Color.clear))
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.cardRadius)
                    .strokeBorder(selected ? Theme.accent.opacity(0.75) : (chrome ? Theme.stroke : Color.clear), lineWidth: selected ? 1.5 : 1)
            )
    }
}

/// Marks a selected item as Finder does, with a gray plate behind the icon and
/// the accent behind the name, for the folder icons drawn as in Finder.
/// Nothing here takes up space, so selecting an item doesn't move the others.
enum FinderSelection {
    static var isOn: Bool { FolderIconSettings.shared.style == .finder }
    /// How far the plate reaches past the icon. Fits above the name's highlight.
    static let plateMargin: CGFloat = 5
}

private struct SelectedNameHighlight: ViewModifier {
    let on: Bool
    @Environment(\.controlActiveState) private var windowState

    func body(content: Content) -> some View {
        // Gray in a window in the background, like the selection of a list.
        let active = windowState != .inactive
        content
            .foregroundStyle(on && active ? Theme.onAccent : Theme.text)
            .background {
                if on {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(active ? Theme.accent : Color(nsColor: .unemphasizedSelectedContentBackgroundColor))
                        .padding(.horizontal, -5)
                        .padding(.vertical, -1)
                }
            }
    }
}

extension View {
    /// The plate behind a selected icon; only with Finder's folder icons.
    func finderIconPlate(selected: Bool) -> some View {
        background {
            if selected && FinderSelection.isOn {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.primary.opacity(0.13))
                    .padding(-FinderSelection.plateMargin)
            }
        }
    }

    /// The color of a name under an icon, on the accent when `on`.
    func selectedNameHighlight(_ on: Bool) -> some View { modifier(SelectedNameHighlight(on: on)) }
}

/// Keep filesystem and bundle lookups out of SwiftUI body evaluation.
struct AsyncFileIcon: View {
    let url: URL
    var size: CGFloat? = nil
    @State private var loaded: (URL, NSImage)?

    private func sized(_ icon: NSImage) -> NSImage {
        guard let size, size > 32, let copy = icon.copy() as? NSImage else { return icon }
        copy.size = NSSize(width: size, height: size)
        return copy
    }

    var body: some View {
        Group {
            if let icon = loaded?.0 == url ? loaded?.1 : ThumbnailCache.shared.cachedIcon(for: url) {
                Image(nsImage: sized(icon)).resizable()
            } else {
                Image(systemName: "doc").resizable().foregroundStyle(.secondary)
            }
        }
        .task(id: IconRequest(url: url, generation: IconRefresh.shared.generation)) {
            let icon = await ThumbnailCache.shared.nativeIcon(for: url)
            if !Task.isCancelled { loaded = (url, icon) }
        }
    }
}
