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
        // A whole drive can't be sent.
        guard window.selection != .computer else { return [] }
        if let previewURL = window.peekState?.url { return files([previewURL]) }
        guard !window.showSearch else { return [] }
        if case .markdown(let url) = window.selection {
            return files([url])
        }
        guard window.isBrowsingFolder, window.activeTab != nil else { return [] }
        let focused = window.focusedBrowser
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
