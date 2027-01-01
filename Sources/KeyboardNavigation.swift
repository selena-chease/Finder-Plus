import SwiftUI
import AppKit

/// Who has the keyboard in the window in front.
@MainActor
enum Keyboard {
    /// Replaced by tests, whose windows are never shown.
    static var window: () -> NSWindow? = { NSApp.keyWindow }
    /// A pane gets the keys of a field inside it first, and must leave them to it.
    /// Text that can only be selected, as in a preview, is not typed in.
    static var isTyping: Bool { (window()?.firstResponder as? NSText)?.isEditable == true }
}

extension View {
    /// For the preview of a gallery: one that was clicked has the keyboard, and
    /// takes it along when that of another item replaces it. A field in it does so too.
    func returnsKeyboard(whenReplaced url: URL?, to pane: @escaping () -> Void) -> some View {
        modifier(PreviewKeyboard(url: url, giveBack: pane))
    }
}

private struct PreviewKeyboard: ViewModifier {
    let url: URL?
    let giveBack: () -> Void
    @FocusState private var hasKeyboard: Bool

    func body(content: Content) -> some View {
        content
            .focused($hasKeyboard)
            .onChange(of: url) { _, _ in if hasKeyboard { giveBack() } }
            .onChange(of: hasKeyboard) { _, has in
                // Escape in the tag field leaves the keyboard to nobody.
                guard !has else { return }
                Task { if let window = Keyboard.window(), window.firstResponder === window { giveBack() } }
            }
    }
}

/// What an arrow key, Home or End asks for.
enum KeyMove {
    case left, right, up, down, first, last

    init?(_ key: KeyEquivalent) {
        switch key {
        case .leftArrow: self = .left
        case .rightArrow: self = .right
        case .upArrow: self = .up
        case .downArrow: self = .down
        case .home: self = .first
        case .end: self = .last
        default: return nil
        }
    }

    /// Towards the start of the list.
    var isBackward: Bool { self == .left || self == .up || self == .first }

    /// With nothing selected, whether the key leads to the last item.
    var startsAtEnd: Bool { self == .left || self == .up || self == .last }
}

/// A place in a view whose items are laid out in sections of equally wide rows.
struct GridPosition: Equatable {
    var section: Int
    var index: Int
}

enum GridNavigation {
    /// Columns an adaptive grid makes of this width.
    static func columns(width: CGFloat, minimum: CGFloat, spacing: CGFloat) -> Int {
        max(1, Int((width + spacing) / (minimum + spacing)))
    }

    /// Where a key leads from `position`; `position` itself at the edges.
    /// `counts` are the numbers of items in the sections, none of them empty.
    static func target(from position: GridPosition, _ move: KeyMove, counts: [Int], columns: Int) -> GridPosition {
        let (section, index) = (position.section, position.index)
        let lastRow = { (count: Int) in (count - 1) / columns * columns }
        switch move {
        case .first: return GridPosition(section: 0, index: 0)
        case .last: return GridPosition(section: counts.count - 1, index: counts[counts.count - 1] - 1)
        case .left:
            if index > 0 { return GridPosition(section: section, index: index - 1) }
            return section > 0 ? GridPosition(section: section - 1, index: counts[section - 1] - 1) : position
        case .right:
            if index + 1 < counts[section] { return GridPosition(section: section, index: index + 1) }
            return section + 1 < counts.count ? GridPosition(section: section + 1, index: 0) : position
        case .up:
            if index >= columns { return GridPosition(section: section, index: index - columns) }
            guard section > 0 else { return position }
            let count = counts[section - 1]
            return GridPosition(section: section - 1, index: min(lastRow(count) + index % columns, count - 1))
        case .down:
            // The last row may be shorter than the one above it.
            if index < lastRow(counts[section]) {
                return GridPosition(section: section, index: min(index + columns, counts[section] - 1))
            }
            guard section + 1 < counts.count else { return position }
            return GridPosition(section: section + 1, index: min(index % columns, counts[section + 1] - 1))
        }
    }
}

/// Letters typed in quick succession spell the start of a name.
struct TypeSelect {
    static let pause: TimeInterval = 1
    private var text = ""
    private var last = Date.distantPast

    func isActive(at now: Date = .now) -> Bool { !text.isEmpty && now.timeIntervalSince(last) < Self.pause }

    /// The text typed so far, including these characters.
    mutating func add(_ characters: String, at now: Date = .now) -> String {
        text = isActive(at: now) ? text + characters : characters
        last = now
        return text
    }

    /// What `add` would give, without adding.
    func preview(_ characters: String) -> String { text + characters }

    static func startsWith(_ name: String, _ typed: String) -> Bool {
        name.range(of: typed, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) != nil
    }

    /// The first name starting with the text, otherwise the one that follows it alphabetically.
    static func match(_ typed: String, in names: [String]) -> Int? {
        if let index = names.firstIndex(where: { startsWith($0, typed) }) { return index }
        return names.indices.filter { names[$0].localizedStandardCompare(typed) == .orderedDescending }
            .min { names[$0].localizedStandardCompare(names[$1]) == .orderedAscending }
    }
}

/// Asks the view to scroll to an item. Each request differs, so the same item can be asked for again.
struct RevealRequest: Equatable {
    let id = UUID()
    let url: URL
}

extension BrowserModel {
    /// The items as laid out, in sections. Under Tags an item can be in several.
    private var keySections: [[FileItem]] {
        guard viewMode == .icons else { return [visibleItems] }
        switch grouping {
        case .none: return [items]
        case .tags: return tagGroups.map(\.items)
        default: return (grouping == .date ? dateGroups : itemGroups).map(\.items)
        }
    }

    /// Where the next key starts from: the item last reached, or else the edge
    /// of the selection that lies in the direction of the move.
    private func keyPosition(in sections: [[FileItem]], for move: KeyMove) -> GridPosition? {
        func find(_ url: URL, section: Int) -> GridPosition? {
            sections[section].firstIndex { $0.url == url }.map { GridPosition(section: section, index: $0) }
        }
        if let cursor, selection.contains(cursor.url) {
            if sections.indices.contains(cursor.section), let found = find(cursor.url, section: cursor.section) { return found }
            for section in sections.indices { if let found = find(cursor.url, section: section) { return found } }
        }
        guard !selection.isEmpty else { return nil }
        let selected = sections.indices.lazy.flatMap { section in
            sections[section].indices.lazy.filter { self.selection.contains(sections[section][$0].url) }
                .map { GridPosition(section: section, index: $0) }
        }
        return move.isBackward ? selected.first { _ in true } : Array(selected).last
    }

    /// Selects the item an arrow key, Home or End leads to; with `extend`
    /// everything from where the selection started. False if the key means nothing here.
    func moveSelection(_ move: KeyMove, extend: Bool, columns: Int = 1) -> Bool {
        switch (viewMode, move) {
        case (.columns, _), (.list, .left), (.list, .right), (.gallery, .up), (.gallery, .down): return false
        case (.tree, .left): return collapseSelection()
        case (.tree, .right): return expandSelection()
        default: break
        }
        let sections = keySections.filter { !$0.isEmpty }
        guard !sections.isEmpty else { return false }
        let counts = sections.map(\.count)
        // With nothing selected the gallery shows the first item, so the keys go on from there.
        let start = keyPosition(in: sections, for: move) ?? (viewMode == .gallery ? GridPosition(section: 0, index: 0) : nil)
        let target: GridPosition
        if let start {
            target = GridNavigation.target(from: start, move, counts: counts, columns: viewMode == .icons ? columns : 1)
        } else {
            target = GridNavigation.target(from: GridPosition(section: 0, index: 0), move.startsAtEnd ? .last : .first,
                                           counts: counts, columns: columns)
        }
        let url = sections[target.section][target.index].url
        if extend, let start {
            if anchor.map({ !selection.contains($0) }) ?? true { anchor = sections[start.section][start.index].url }
            let shown = sections.flatMap { $0 }
            let end = counts[..<target.section].reduce(0, +) + target.index
            // Of an item listed more than once, the nearest one counts.
            let from = shown.indices.filter { shown[$0].url == anchor }.min { abs($0 - end) < abs($1 - end) } ?? end
            selection = Set(shown[min(from, end)...max(from, end)].map(\.url))
        } else {
            anchor = url
            selection = [url]
        }
        cursor = (url, target.section)
        reveal = RevealRequest(url: url)
        return true
    }

    /// Selects one item from the keyboard and scrolls to it.
    func selectFromKeyboard(_ url: URL) {
        anchor = url
        cursor = (url, 0)
        selection = [url]
        reveal = RevealRequest(url: url)
    }

    /// A preview opened from here moved to another item, and the selection goes with it.
    /// Several selected items stay selected.
    func followPreview(to url: URL) {
        guard selection.count < 2 else { return }
        if viewMode == .columns {
            columns?.follow(url, in: self)
            reveal = RevealRequest(url: url)
        } else if item(for: url) != nil { selectFromKeyboard(url) }
    }

    /// Where up or down leads in a preview: a row further among the icons, as in the
    /// view itself, and otherwise the item before or after. `nil` at the edges.
    func previewStep(from url: URL, _ move: KeyMove, among urls: [URL], columns: Int) -> URL? {
        guard viewMode == .icons else { return Self.neighbor(of: url, move, in: urls) }
        let sections = keySections.filter { !$0.isEmpty }
        // Under Tags an item can be in several sections; the one last reached counts.
        let near = cursor.flatMap { $0.url == url && sections.indices.contains($0.section) ? $0.section : nil }
        for section in [near].compactMap({ $0 }) + sections.indices {
            guard let index = sections[section].firstIndex(where: { $0.url == url }) else { continue }
            let target = GridNavigation.target(from: GridPosition(section: section, index: index), move, counts: sections.map(\.count), columns: columns)
            let next = sections[target.section][target.index].url
            return next != url && urls.contains(next) ? next : nil
        }
        return Self.neighbor(of: url, move, in: urls)
    }

    static func neighbor(of url: URL, _ move: KeyMove, in urls: [URL]) -> URL? {
        guard let index = urls.firstIndex(of: url) else { return nil }
        let next = index + (move.isBackward ? -1 : 1)
        return urls.indices.contains(next) ? urls[next] : nil
    }

    /// Typing part of a name selects that item.
    func typeSelect(_ characters: String) {
        let typed = typing.add(characters)
        let shown = visibleItems
        if let index = TypeSelect.match(typed, in: shown.map(\.name)) { selectFromKeyboard(shown[index].url) }
    }

    /// Whether a space belongs to the name being typed rather than asking for a preview.
    func continuesTyping(with characters: String, among items: [FileItem]) -> Bool {
        typing.isActive() && items.contains { TypeSelect.startsWith($0.name, typing.preview(characters)) }
    }
}

/// The open columns of the column view, and moving between them.
@MainActor
final class ColumnChain: ObservableObject {
    @Published private(set) var folders: [URL] = []
    @Published private var contents: [URL: [FileItem]] = [:]

    func items(_ column: Int, of browser: BrowserModel) -> [FileItem] {
        guard column > 0 else { return browser.items }
        let items = contents[folders[column]] ?? [], term = browser.filterTerm
        guard !term.isEmpty, browser.filteredColumn == folders[column] else { return items }
        return items.filter { $0.matches(filter: term) }
    }

    /// The folder of the column with the selection, unless that is the first column.
    func deeperColumn(in browser: BrowserModel) -> URL? {
        guard let column = position(in: browser, backward: true)?.column, column > 0 else { return nil }
        return folders[column]
    }

    /// The first item of the filtered column, for the keys to start from.
    func selectFirstFiltered(in browser: BrowserModel) {
        let column = browser.filteredColumn.flatMap(folders.firstIndex) ?? 0
        if let item = items(column, of: browser).first { show(item, atColumn: column, in: browser) }
    }

    /// Deselects what the filter hides, and closes the columns of a hidden folder.
    func deselectFilteredOut(in browser: BrowserModel) {
        let column = browser.filteredColumn.flatMap(folders.firstIndex) ?? 0
        let shown = Set(items(column, of: browser).map(\.url))
        if column + 1 < folders.count {
            guard !shown.contains(folders[column + 1]) else { return }
            close(after: column)
            browser.columnFolder = nil
            browser.deeperSelection = []
            browser.selection = []
        } else if !browser.selection.isSubset(of: shown) {
            browser.deeperSelection.removeAll { !shown.contains($0.url) }
            browser.selection.formIntersection(shown)
        }
    }

    func reset(to folder: URL) {
        folders = [folder]
        contents = [:]
    }

    func close(after column: Int) { folders = Array(folders.prefix(column + 1)) }

    /// A deeper column in the order chosen for the pane, like its first column.
    nonisolated private static func column(_ url: URL, hidden: Bool, by key: SortKey, ascending: Bool) -> [FileItem] {
        let details = DirectoryLoader.details.contains(key) ? Set([key]) : []
        return DirectoryLoader.sort(DirectoryLoader.load(url, showHidden: hidden, details: details), by: key, ascending: ascending)
    }

    func reloadDeeper(of browser: BrowserModel) {
        let showHidden = browser.showHidden, key = browser.sortKey, ascending = browser.sortAscending
        for url in folders.dropFirst() {
            Task {
                let loaded = await Task.detached(priority: .userInitiated) { () -> [FileItem]? in
                    guard FileManager.default.fileExists(atPath: url.path) else { return nil }
                    return Self.column(url, hidden: showHidden, by: key, ascending: ascending)
                }.value
                guard let position = folders.firstIndex(of: url) else { return }
                // A folder that no longer exists ends the chain there.
                if let loaded { contents[url] = loaded } else { folders = Array(folders.prefix(position)) }
            }
        }
    }

    /// A click with ⌘ or ⇧ adds to what is selected in the same column, as in
    /// the other views. Several selected items open no further column.
    func select(_ item: FileItem, atColumn column: Int, in browser: BrowserModel, flags: NSEvent.ModifierFlags) {
        let listed = items(column, of: browser)
        var picked = browser.selection
        guard flags.contains(.command) || flags.contains(.shift), !picked.isEmpty,
              picked.isSubset(of: Set(listed.map(\.url))) else {
            select(item, atColumn: column, in: browser)
            return
        }
        if flags.contains(.command) {
            if picked.contains(item.url) { picked.remove(item.url) } else { picked.insert(item.url) }
            browser.anchor = item.url
        } else if let from = listed.firstIndex(where: { $0.url == browser.anchor }), let to = listed.firstIndex(of: item) {
            picked.formUnion(listed[min(from, to)...max(from, to)].map(\.url))
        } else {
            picked.insert(item.url)
        }
        // One item left is selected the usual way, which opens its column again.
        if picked.count == 1, let only = listed.first(where: { picked.contains($0.url) }) {
            select(only, atColumn: column, in: browser)
            return
        }
        browser.cursor = (item.url, 0)
        browser.columnFolder = nil
        browser.deeperSelection = column > 0 ? listed.filter { picked.contains($0.url) } : []
        browser.selection = picked
        close(after: column)
    }

    func select(_ item: FileItem, atColumn column: Int, in browser: BrowserModel) {
        browser.columnFolder = item.isBrowsable ? item.url : nil
        browser.anchor = item.url
        browser.cursor = (item.url, 0)
        browser.deeperSelection = column > 0 ? [item] : []
        browser.selection = [item.url]
        close(after: column)
        guard item.isBrowsable else { return }
        let url = item.url, hidden = browser.showHidden, key = browser.sortKey, ascending = browser.sortAscending
        folders.append(url)
        Task {
            let loaded = await Task.detached(priority: .userInitiated) {
                Self.column(url, hidden: hidden, by: key, ascending: ascending)
            }.value
            contents[url] = loaded
        }
    }

    /// Selects an item that was asked for without being selected, as a preview does.
    func follow(_ url: URL, in browser: BrowserModel) {
        guard !browser.selection.contains(url) else { return }
        for column in folders.indices.reversed() {
            if let item = items(column, of: browser).first(where: { $0.url == url }) {
                select(item, atColumn: column, in: browser)
                return
            }
        }
    }

    /// The column with the selection, and the item in it the next key starts from.
    private func position(in browser: BrowserModel, backward: Bool) -> (column: Int, index: Int)? {
        for column in folders.indices.reversed() {
            let items = items(column, of: browser)
            if let cursor = browser.cursor, browser.selection.contains(cursor.url),
               let index = items.firstIndex(where: { $0.url == cursor.url }) { return (column, index) }
            let selected = items.indices.filter { browser.selection.contains(items[$0].url) }
            if let index = backward ? selected.first : selected.last { return (column, index) }
        }
        return nil
    }

    /// Up and down stay in a column, right enters the selected folder, left goes back out.
    func move(_ move: KeyMove, extend: Bool, in browser: BrowserModel) -> Bool {
        guard let (column, index) = position(in: browser, backward: move.isBackward) else {
            let items = browser.items
            guard let item = move.startsAtEnd ? items.last : items.first else { return false }
            show(item, atColumn: 0, in: browser)
            return true
        }
        let items = items(column, of: browser)
        switch move {
        case .left:
            guard column > 0, let folder = self.items(column - 1, of: browser).first(where: { $0.url == folders[column] }) else { return true }
            show(folder, atColumn: column - 1, in: browser)
        case .right:
            guard browser.selection.count == 1, items[index].isBrowsable, column + 1 < folders.count,
                  let first = self.items(column + 1, of: browser).first else { return true }
            show(first, atColumn: column + 1, in: browser)
        default:
            let target = GridNavigation.target(from: GridPosition(section: 0, index: index), move, counts: [items.count], columns: 1).index
            guard extend else { show(items[target], atColumn: column, in: browser); return true }
            let from = items.firstIndex { $0.url == browser.anchor && browser.selection.contains($0.url) } ?? index
            browser.anchor = items[from].url
            browser.cursor = (items[target].url, 0)
            browser.columnFolder = nil
            let range = items[min(from, target)...max(from, target)]
            browser.deeperSelection = column > 0 ? Array(range) : []
            browser.selection = Set(range.map(\.url))
            browser.reveal = RevealRequest(url: items[target].url)
            close(after: column)
        }
        return true
    }

    /// The column this item is in, the deepest one first. `nil` if none shows it.
    func items(beside url: URL, in browser: BrowserModel) -> [FileItem]? {
        folders.indices.reversed().lazy.map { self.items($0, of: browser) }.first { $0.contains { $0.url == url } }
    }

    /// The items typing chooses from: those of the column with the selection.
    func typingItems(in browser: BrowserModel) -> [FileItem] {
        items(position(in: browser, backward: true)?.column ?? 0, of: browser)
    }

    func typeSelect(_ characters: String, in browser: BrowserModel) {
        let column = position(in: browser, backward: true)?.column ?? 0
        let items = items(column, of: browser)
        let typed = browser.typing.add(characters)
        if let index = TypeSelect.match(typed, in: items.map(\.name)) { show(items[index], atColumn: column, in: browser) }
    }

    private func show(_ item: FileItem, atColumn column: Int, in browser: BrowserModel) {
        select(item, atColumn: column, in: browser)
        browser.reveal = RevealRequest(url: item.url)
    }
}

extension View {
    /// Scrolls to what the browser asks for, also when that was before this view
    /// was on screen: a file shown from Search is selected while Search covers the folder.
    func onReveal(in browser: BrowserModel, scroll: @escaping @MainActor (URL) -> Void) -> some View {
        modifier(Revealing(browser: browser, scroll: scroll))
    }
}

private struct Revealing: ViewModifier {
    @ObservedObject var browser: BrowserModel
    let scroll: @MainActor (URL) -> Void

    func body(content: Content) -> some View {
        content
            .onChange(of: browser.reveal) { _, request in
                guard let request else { return }
                scroll(request.url)
                finish(request)
            }
            .onAppear {
                guard let request = browser.reveal, request.id != browser.lastRevealed, browser.selection.contains(request.url) else { return }
                // Once the items are laid out.
                DispatchQueue.main.async { scroll(request.url) }
                finish(request)
            }
    }

    /// Later, since the column view has several of these for one request.
    private func finish(_ request: RevealRequest) {
        DispatchQueue.main.async { browser.lastRevealed = request.id }
    }
}

extension ScrollViewProxy {
    /// Scrolls a table to a row. After rows were added or removed the first jump
    /// can stop short, because the table still measures the old ones.
    @MainActor func reveal(row id: URL) {
        scrollTo(id)
        DispatchQueue.main.async { scrollTo(id) }
    }
}
