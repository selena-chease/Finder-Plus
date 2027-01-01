import SwiftUI
import AppKit

/// The Drop Area page: the files held on the Drop Shelf, with room to collect many.
/// Both show the same files, which stay where they are on the disk.
struct DropAreaView: View {
    static let symbol = "tray.and.arrow.down"

    @EnvironmentObject var window: WindowState
    @ObservedObject private var shelf = ShelfController.shared
    /// Held files that were moved or deleted since, for example by dragging them out of here.
    @State private var missing: Set<URL> = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ToolPageHeader(
                    title: "Drop Area",
                    subtitle: "Collect files here, then drag them where you need them. The Drop Shelf holds the same files."
                )
                dropCard
                if !shelf.holding.isEmpty { held }
            }
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.windowBG)
        // The whole page takes files, so a long list doesn't push the place to drop them away.
        .takesFiles(Rectangle(), filled: false) { urls in
            shelf.hold(urls)
            return true
        }
        .task(id: shelf.holding) { await watchFiles() }
    }

    private var dropCard: some View {
        VStack(spacing: 12) {
            Image(systemName: Self.symbol)
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(Theme.accentText)
                .frame(height: 64)
                .accessibilityHidden(true)
            Text("Drop files here to hold them for later")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.text)
            FileOSPillButton(title: "Choose…", symbol: "plus", action: choose)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
        .background(RoundedRectangle(cornerRadius: Theme.cardRadius).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius)
            .strokeBorder(Theme.stroke, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
    }

    private var held: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                SectionHeader(title: "Held Files", count: shelf.holding.count)
                FileOSPillButton(title: "Clear") { shelf.holding = [] }
                FileOSPillButton(title: "Copy All", symbol: "doc.on.doc") {
                    window.copyToClipboard(urls: shelf.holding.filter { !missing.contains($0) }, cut: false)
                }
                .disabled(shelf.holding.allSatisfy(missing.contains))
            }
            LazyVStack(spacing: 0) {
                ForEach(shelf.holding, id: \.self) { row($0) }
            }
            .padding(.vertical, 4)
            .fileOSCard()
        }
    }

    private func row(_ url: URL) -> some View {
        let isMissing = missing.contains(url)
        let folder = (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
        return TrayFileRow(url: url, detail: isMissing ? L("No longer there") : folder, dimmed: isMissing) {
            FileOSPillButton(title: "Show in Folder", symbol: "folder", iconOnly: true) { window.showInFolder(url, isFolder: false) }
                .disabled(isMissing)
            FileOSPillButton(title: "Remove", symbol: "xmark", iconOnly: true) { remove(url) }
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { if !isMissing { window.open([url]) } }
        .draggable(url)
        .accessibilityAction(named: Text("Open")) { if !isMissing { window.open([url]) } }
        .contextMenu {
            Group {
                Button("Open") { window.open([url]) }
                Button("Copy") { window.copyToClipboard(urls: [url], cut: false) }
                Button("Show in Folder") { window.showInFolder(url, isFolder: false) }
            }
            .disabled(isMissing)
            Divider()
            Button("Remove") { remove(url) }
        }
    }

    private func remove(_ url: URL) {
        shelf.holding.removeAll { $0 == url }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK { shelf.hold(panel.urls) }
    }

    /// Looks again while the page is open: a file dragged to a folder of the same drive is moved.
    private func watchFiles() async {
        let urls = shelf.holding
        while !Task.isCancelled, !urls.isEmpty {
            let gone = await Task.detached(priority: .utility) { Set(urls.filter { !FileOps.itemExists($0) }) }.value
            if Task.isCancelled { return }
            if gone != missing { missing = gone }
            try? await Task.sleep(for: .seconds(2))
        }
    }
}

/// How many files are held, at the end of the row in the sidebar.
struct DropAreaCount: View {
    @ObservedObject private var shelf = ShelfController.shared

    var body: some View {
        if !shelf.holding.isEmpty {
            Text("\(shelf.holding.count)").font(.system(size: 10.5)).foregroundStyle(Theme.tertiary)
        }
    }
}
