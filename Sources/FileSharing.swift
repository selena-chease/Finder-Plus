import SwiftUI
import Foundation

/// A share operation always targets the file URLs supplied by the active view.
/// Never use a hidden tab's selection or resolve a selected symbolic link.
enum FileShareTargets {
    static func files(_ urls: [URL]) -> [URL] {
        var seen = Set<String>()
        // Standardizing is slow for thousands of files and only matters for
        // paths that contain relative parts.
        return urls.filter { url in
            guard url.isFileURL else { return false }
            let path = url.path
            let plain = !path.contains("/./") && !path.contains("/../") && !path.hasSuffix("/..")
            return seen.insert(plain ? path : url.standardizedFileURL.path).inserted
        }
        .map { ($0.path, $0) }.sorted { $0.0 < $1.0 }.map(\.1)
    }

    /// Right-clicking an item within a multi-selection shares the selection.
    /// Right-clicking any other item shares that item alone.
    static func context(clicked: URL, selection: Set<URL>) -> [URL] {
        let isSelected = selection.contains(clicked) || selection.contains { $0.standardizedFileURL == clicked.standardizedFileURL }
        return files(isSelected ? Array(selection) : [clicked])
    }

    @MainActor
    static func toolbar(in window: WindowState, browser: BrowserModel? = nil) -> [URL] {
        // A whole drive can't be sent, but a file inside one can.
        if window.selection == .computer { return window.peekState == nil ? files(window.selectedFiles) : [] }
        if let previewURL = window.peekState?.url { return files([previewURL]) }
        guard !window.showSearch else { return [] }
        if case .markdown(let url) = window.selection {
            return files([url])
        }
        guard window.isBrowsingFolder || window.showsTag, window.activeTab != nil else { return [] }
        let focused = window.shownBrowser
        guard browser == nil || browser === focused else { return [] }
        return focused.shareTargets
    }
}

/// ShareLink presents macOS's system-provided sharing UI. Pass file URLs
/// together as a single ShareLink so the chosen service gets the entire batch.
struct FileShareMenuItem: View {
    /// One file, or a list already prepared by `FileShareTargets`.
    let urls: [URL]
    let title: String

    var body: some View {
        let items = urls.filter(\.isFileURL)
        if items.isEmpty {
            Button(title) {}.disabled(true)
        } else {
            ShareLink(items: items) {
                Label(title, systemImage: "square.and.arrow.up")
            }
        }
    }
}

struct FileShareToolbarButton: View {
    /// Already prepared by `FileShareTargets`: the toolbar redraws often.
    let urls: [URL]
    let title: String
    @State private var hovering = false

    var body: some View {
        Group {
            if urls.isEmpty {
                Button {} label: { icon }
                    .disabled(true)
            } else {
                ShareLink(items: urls) { icon }
            }
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(title)
        .accessibilityLabel(title)
    }

    private var icon: some View {
        Image(systemName: "square.and.arrow.up")
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(urls.isEmpty ? Theme.tertiary : Theme.secondary)
            .frame(width: 32, height: 30)
            .background(RoundedRectangle(cornerRadius: 6).fill(hovering && !urls.isEmpty ? Theme.strongFill : .clear))
            .contentShape(Rectangle())
    }
}

/// Beside Share, as in Finder. Sends the files, or with none opens the AirDrop screen.
struct AirDropToolbarButton: View {
    @EnvironmentObject private var window: WindowState
    /// Already prepared by `FileShareTargets`: the toolbar redraws often.
    let urls: [URL]
    @State private var hovering = false
    @Environment(\.locale) private var locale

    var body: some View {
        let title = L10n.ui("AirDrop", locale)
        Button { AirDrop.start(urls, in: window) } label: {
            AirDropIcon()
                .frame(width: 15, height: 15)
                .foregroundStyle(Theme.secondary)
                .frame(width: 32, height: 30)
                .background(RoundedRectangle(cornerRadius: 6).fill(hovering ? Theme.strongFill : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(title)
        .accessibilityLabel(title)
    }
}

/// The AirDrop sign, which macOS doesn't offer as a symbol: a dot within three
/// rings that are open at the bottom.
struct AirDropIcon: Shape {
    /// Stands for this sign where a row of the sidebar names a symbol.
    static let symbol = "finderplus.airdrop"

    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        let center = CGPoint(x: rect.midX, y: rect.midY)
        var rings = Path()
        for (radius, gap) in [(0.46, 28.0), (0.32, 32.0), (0.18, 40.0)] {
            let start = Angle.degrees(90 + gap)
            rings.move(to: CGPoint(x: center.x + side * radius * cos(start.radians), y: center.y + side * radius * sin(start.radians)))
            rings.addArc(center: center, radius: side * radius, startAngle: start, endAngle: .degrees(450 - gap), clockwise: false)
        }
        var path = rings.strokedPath(StrokeStyle(lineWidth: side * 0.075, lineCap: .round))
        path.addEllipse(in: CGRect(x: center.x, y: center.y, width: 0, height: 0).insetBy(dx: -side * 0.075, dy: -side * 0.075))
        return path
    }
}
