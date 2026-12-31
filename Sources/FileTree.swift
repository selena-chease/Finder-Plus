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
    /// `scattered` items come from many folders, and one can be inside another.
    static func rows(root: [FileItem], children: [URL: [FileItem]], expanded: Set<URL>,
                     filter term: String, by key: SortKey, ascending: Bool, scattered: Bool = false) -> [TreeRow] {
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
        if scattered {
            // While a folder is open, an item inside it is shown there only: two lines
            // can't stand for one file. A search and a folder can spell a path differently.
            let nested = Set(rows.lazy.filter { $0.depth > 0 }.map(\.item.url.standardizedFileURL.path))
            var isInside = false
            if !nested.isEmpty {
                rows = rows.filter { row in
                    if row.depth == 0 { isInside = nested.contains(row.item.url.standardizedFileURL.path) }
                    return !isInside
                }
            }
        }
        for index in rows.indices { rows[index].alternate = index % 2 == 1 }
        return rows
    }

    /// Reads these folders and the expanded folders inside them.
    static func load(_ folders: [URL], expanded: Set<URL>, showHidden: Bool, details: Set<SortKey> = []) -> [URL: [FileItem]] {
        var found: [URL: [FileItem]] = [:]
        var waiting = folders
        while let folder = waiting.popLast() {
            guard found[folder] == nil else { continue }
            let items = DirectoryLoader.load(folder, showHidden: showHidden, details: details)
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
        FileTable(browser: browser, rows: browser.treeRows, nameWidth: (240, 360)) { nameCell($0) }
            .onKeyPress(.rightArrow) { browser.expandSelection() ? .handled : .ignored }
            .onKeyPress(.leftArrow) { browser.collapseSelection() ? .handled : .ignored }
    }

    private func opening(_ row: TreeRow) -> (@MainActor () -> Void)? {
        if row.isExpanded { return nil }
        return { browser.setExpanded(row.item.url, true) }
    }

    private func nameCell(_ row: TreeRow) -> some View {
        HStack(spacing: 3) {
            if row.item.isBrowsable {
                Button { browser.setExpanded(row.item.url, !row.isExpanded) } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Theme.secondary)
                        .rotationEffect(.degrees(row.isExpanded ? 90 : 0))
                        .animation(Theme.motion(.easeInOut(duration: 0.15)), value: row.isExpanded)
                        .frame(width: 16, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.ui(row.isExpanded ? "Collapse" : "Expand", store.locale) + " " + row.item.name)
            } else {
                Color.clear.frame(width: 16, height: 18)
            }
            NameCell(item: row.item, browser: browser)
        }
        .padding(.leading, CGFloat(row.depth) * 16)
        .background {
            FileListRowStripe(color: Theme.listRowBackground(alternate: row.alternate, dark: colorScheme == .dark))
                .allowsHitTesting(false)
        }
        // Opens in place, so the folders around it stay in reach.
        .folderDrop(row.item, in: browser, window, open: opening(row))
    }
}
