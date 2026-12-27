import SwiftUI
import Foundation

/// A share operation always targets the file URLs supplied by the active view.
/// Never use a hidden tab's selection or resolve a selected symbolic link.
enum FileShareTargets {
    static func files(_ urls: [URL]) -> [URL] {
        var seen = Set<URL>()
        return urls.filter { $0.isFileURL && seen.insert($0.standardizedFileURL).inserted }
            .sorted { $0.path < $1.path }
    }

    /// Right-clicking an item within a multi-selection shares the selection.
    /// Right-clicking any other item shares that item alone.
    static func context(clicked: URL, selection: Set<URL>) -> [URL] {
        let isSelected = selection.contains { $0.standardizedFileURL == clicked.standardizedFileURL }
        return files(isSelected ? Array(selection) : [clicked])
    }

    @MainActor
    static func toolbar(in window: WindowState, browser: BrowserModel? = nil) -> [URL] {
        if let previewURL = window.peekState?.url { return files([previewURL]) }
        guard !window.showSearch else { return [] }
        if case .markdown(let url) = window.selection {
            return files([url])
        }
        guard window.isBrowsingFolder, window.activeTab != nil else { return [] }
        let focused = window.focusedBrowser
        guard browser == nil || browser === focused else { return [] }
        return files(Array(focused.selection))
    }
}

/// ShareLink presents macOS's system-provided sharing UI. Pass file URLs
/// together as a single ShareLink so the chosen service gets the entire batch.
struct FileShareMenuItem: View {
    let urls: [URL]
    var title = "Share"

    var body: some View {
        let items = FileShareTargets.files(urls)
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
    let urls: [URL]
    var title = "Share"
    @State private var hovering = false

    var body: some View {
        let items = FileShareTargets.files(urls)
        Group {
            if items.isEmpty {
                Button {} label: { icon }
                    .disabled(true)
            } else {
                ShareLink(items: items) { icon }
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
