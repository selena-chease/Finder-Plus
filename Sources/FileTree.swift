import SwiftUI
import AppKit

/// One visible line of the tree view.
struct TreeRow: Identifiable, Equatable {
    let item: FileItem
    let depth: Int
    let isExpanded: Bool
    var alternate = false
    var id: URL { item.url }
}

enum FileTree {
    /// The lines to show: each folder's items sorted on their own, with the
    /// contents of expanded folders right below them. A filter keeps what
    /// matches, the folders leading to it, and everything in a matching folder.
    static func rows(root: [FileItem], children: [URL: [FileItem]], expanded: Set<URL>,
                     filter term: String, by key: SortKey, ascending: Bool) -> [TreeRow] {
        var rows: [TreeRow] = []
        func visit(_ items: [FileItem], depth: Int, showAll: Bool) {
            for item in DirectoryLoader.sort(items, by: key, ascending: ascending) {
                if Task.isCancelled { return }
                let shown = showAll || item.name.localizedCaseInsensitiveContains(term)
                let isExpanded = item.isBrowsable && expanded.contains(item.url)
                let position = rows.count
                rows.append(TreeRow(item: item, depth: depth, isExpanded: isExpanded))
                if isExpanded, let inside = children[item.url] {
                    visit(inside, depth: depth + 1, showAll: shown)
                }
                if !shown, rows.count == position + 1 { rows.removeLast() }
            }
        }
        visit(root, depth: 0, showAll: term.isEmpty)
        for index in rows.indices { rows[index].alternate = index % 2 == 1 }
        return rows
    }

    /// Reads these folders and the expanded folders inside them.
    static func load(_ folders: [URL], expanded: Set<URL>, showHidden: Bool) -> [URL: [FileItem]] {
        var found: [URL: [FileItem]] = [:]
        var waiting = folders
        while let folder = waiting.popLast() {
            guard found[folder] == nil else { continue }
            let items = DirectoryLoader.load(folder, showHidden: showHidden)
            found[folder] = items
            waiting += items.filter { $0.isBrowsable && expanded.contains($0.url) }.map(\.url)
        }
        return found
    }
}

/// The list view with folders that open in place.
struct FileTreeView: View {
    @ObservedObject var browser: BrowserModel
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ScrollViewReader { proxy in
        Table(of: TreeRow.self, selection: $browser.selection) {
            TableColumn(store.t("browser.name")) { row in
                nameCell(row)
            }
            .width(min: 240, ideal: 360)
            TableColumn(store.t("browser.dateModified")) { row in
                detail(row.item.modified.map(RelativeDate.string) ?? "—")
            }
            .width(min: 120, ideal: 150)
            TableColumn(store.t("browser.size")) { row in
                if row.item.isBrowsable { FolderItemCount(url: row.item.url) }
                else { detail(Formatters.size(row.item.size)) }
            }
            .width(min: 70, ideal: 140)
            TableColumn(store.t("browser.kind")) { row in
                detail(L10n.ui(row.item.kind))
            }
            .width(min: 90, ideal: 130)
        } rows: {
            // Dragging a selected row takes the whole selection along.
            ForEach(browser.treeRows) { row in
                TableRow(row).itemProvider { NSItemProvider(object: row.item.url as NSURL) }
            }
        }
        .alternatingRowBackgrounds(.disabled)
        .scrollContentBackground(.hidden)
        .background(Theme.windowBG)
        .onKeyPress(.rightArrow) { browser.expandSelection() ? .handled : .ignored }
        .onKeyPress(.leftArrow) { browser.collapseSelection() ? .handled : .ignored }
        .contextMenu(forSelectionType: URL.self) { urls in
            if urls.isEmpty { FolderContextMenu(directory: browser.directory) }
            else { ItemContextMenu(urls: Array(urls), browser: browser) }
        } primaryAction: { urls in
            window.open(Array(urls), in: browser)
        }
        .onChange(of: browser.reveal) { _, request in if let request { proxy.reveal(row: request.url) } }
        }
    }

    private func detail(_ text: String) -> some View {
        Text(text).font(.system(size: 11.5)).foregroundStyle(Theme.secondary)
    }

    private func nameCell(_ row: TreeRow) -> some View {
        HStack(spacing: 3) {
            if row.item.isBrowsable {
                Button { browser.setExpanded(row.item.url, !row.isExpanded) } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Theme.secondary)
                        .rotationEffect(.degrees(row.isExpanded ? 90 : 0))
                        .frame(width: 16, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.ui(row.isExpanded ? "Collapse" : "Expand", store.locale) + " " + row.item.name)
            } else {
                Color.clear.frame(width: 16, height: 18)
            }
            NameCell(item: row.item)
        }
        .padding(.leading, CGFloat(row.depth) * 16)
        .background {
            FileListRowStripe(color: Theme.listRowBackground(alternate: row.alternate, dark: colorScheme == .dark))
                .allowsHitTesting(false)
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard row.item.isBrowsable else { return false }
            window.drop(urls, onto: row.item.url, copy: NSEvent.modifierFlags.contains(.option))
            return true
        }
    }
}
