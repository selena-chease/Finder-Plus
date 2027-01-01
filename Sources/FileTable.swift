import SwiftUI
import AppKit

/// What a line of the table shows.
protocol FileRow: Identifiable where ID == URL {
    var item: FileItem { get }
}

extension FileItem: FileRow {
    var item: FileItem { self }
}

extension TreeRow: FileRow {}

/// Tells the table which column orders the listing. `BrowserModel` does the sorting itself.
struct FileColumnSort<Row: FileRow>: SortComparator, Hashable {
    let key: SortKey
    var order: SortOrder

    init(_ key: SortKey, _ order: SortOrder) {
        self.key = key
        self.order = order
    }

    /// The order the first click on a column gives.
    init(_ key: SortKey) { self.init(key, key.startsAscending ? .forward : .reverse) }

    func compare(_ lhs: Row, _ rhs: Row) -> ComparisonResult { .orderedSame }
}

extension SortKey {
    /// As in Finder, dates start with the latest and sizes with the largest.
    var startsAscending: Bool {
        switch self {
        case .date, .created, .opened, .added, .size: return false
        case .name, .location, .kind, .ext, .version, .comments, .tags: return true
        }
    }
}

/// Which columns the tree shows, and in what order. Every pane shares them; the Computer page and the pages of tags have choices of their own.
@MainActor
final class ListColumns: ObservableObject {
    static let files = ListColumns(key: "listColumns", offered: [.date, .created, .opened, .added, .size, .kind, .version, .comments, .tags])
    static let drives = ListColumns(key: "driveListColumns", offered: [.date, .created, .size, .kind])
    static let tagged = ListColumns(key: "tagListColumns", offered: [.location, .kind, .date, .created, .opened, .added, .size, .version, .comments, .tags],
                                    initial: [.location, .kind, .date, .size])
    /// Shown until another choice is made.
    nonisolated static let standard: Set<SortKey> = [.date, .size, .kind]

    let offered: [SortKey]
    let initial: Set<SortKey>
    @Published private(set) var layout: TableColumnCustomization<FileItem>
    private let key: String

    init(key: String, offered: [SortKey], initial: Set<SortKey> = standard) {
        self.key = key
        self.initial = initial
        self.offered = offered
        let saved = UserDefaults.standard.data(forKey: key)
        layout = saved.flatMap { try? JSONDecoder().decode(TableColumnCustomization<FileItem>.self, from: $0) } ?? .init()
    }

    /// The columns on screen, apart from the name, which can't be hidden.
    var shown: Set<SortKey> {
        Set(offered.filter { key in
            switch layout[visibility: key.rawValue] {
            case .visible: return true
            case .hidden: return false
            case .automatic: return initial.contains(key)
            }
        })
    }

    func layout<Row>(for row: Row.Type) -> TableColumnCustomization<Row> { Self.shared(layout) ?? .init() }

    func matches<Row>(_ other: TableColumnCustomization<Row>) -> Bool { Self.shared(other) == layout }

    func save<Row>(_ changed: TableColumnCustomization<Row>) {
        guard let next: TableColumnCustomization<FileItem> = Self.shared(changed), next != layout else { return }
        layout = next
        UserDefaults.standard.set(try? JSONEncoder().encode(next), forKey: key)
    }

    func reset() {
        UserDefaults.standard.removeObject(forKey: key)
        layout = .init()
    }

    /// The layout without the widths: those fit the pane they were made in, and
    /// would push columns out of a narrower one.
    private static func shared<From, To>(_ layout: TableColumnCustomization<From>) -> TableColumnCustomization<To>? {
        func withoutWidths(_ value: Any) -> Any {
            if let list = value as? [Any] { return list.map(withoutWidths) }
            guard var fields = value as? [String: Any] else { return value }
            fields["currentWidth"] = nil
            return fields.mapValues(withoutWidths)
        }
        guard let data = try? JSONEncoder().encode(layout), let content = try? JSONSerialization.jsonObject(with: data),
              let stripped = try? JSONSerialization.data(withJSONObject: withoutWidths(content)) else { return nil }
        return try? JSONDecoder().decode(TableColumnCustomization<To>.self, from: stripped)
    }
}

enum FileTableInset {
    /// What AppKit leaves free before the first column.
    static let leading: CGFloat = 10
}

/// The table of the tree. A click on a column's title sorts by it,
/// another one turns the order around; a right-click chooses the columns.
struct FileTable<Row: FileRow, Name: View>: View {
    @ObservedObject var browser: BrowserModel
    let rows: [Row]
    let nameWidth: (min: CGFloat, ideal: CGFloat)
    @ViewBuilder let name: (Row) -> Name
    @ObservedObject private var columns: ListColumns
    /// This pane's own layout, with its widths, once the table has set it.
    @State private var layout: TableColumnCustomization<Row>?
    @EnvironmentObject private var window: WindowState
    @EnvironmentObject private var store: AppStore

    init(browser: BrowserModel, rows: [Row], nameWidth: (min: CGFloat, ideal: CGFloat), @ViewBuilder name: @escaping (Row) -> Name) {
        self.browser = browser
        self.rows = rows
        self.nameWidth = nameWidth
        self.name = name
        columns = browser.listColumns
    }

    private typealias Sort = FileColumnSort<Row>

    private var sortOrder: Binding<[Sort]> {
        Binding(get: { [Sort(browser.sortKey, browser.sortAscending ? .forward : .reverse)] },
                set: { if let first = $0.first { browser.sort(by: first.key, ascending: first.order == .forward) } })
    }

    /// Without the keys that change a selection, a click on one of several selected rows
    /// selects that row only. On macOS 27.2 SwiftUI's table reports an empty selection instead.
    private var selection: Binding<Set<URL>> {
        Binding(get: { browser.selection }, set: { new in
            if new.isEmpty, browser.selection.count > 1, let url = clickedRow, browser.selection.contains(url) {
                browser.selection = [url]
            } else {
                browser.selection = new
            }
        })
    }

    /// The row under a plain click that is being handled.
    private var clickedRow: URL? {
        guard let event = NSApp.currentEvent, [.leftMouseDown, .leftMouseUp].contains(event.type),
              event.modifierFlags.isDisjoint(with: [.command, .shift, .control]),
              let content = event.window?.contentView else { return nil }
        var view = content.hitTest(content.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow)
        while let current = view, !(current is NSTableView) { view = current.superview }
        guard let table = view as? NSTableView else { return nil }
        let row = table.row(at: table.convert(event.locationInWindow, from: nil))
        return rows.indices.contains(row) ? rows[row].id : nil
    }

    private var customization: Binding<TableColumnCustomization<Row>> {
        Binding(get: { layout ?? columns.layout(for: Row.self) },
                set: { layout = $0; columns.save($0) })
    }

    var body: some View {
        ScrollViewReader { proxy in
            table
                // The table insets its rows, and draws a line there while it is sorted by the
                // first column. Both are cut off.
                .padding(.leading, -FileTableInset.leading)
                .clipped()
                // The custom colors belong only to real file rows, not AppKit's
                // synthetic empty stripes beneath the last item.
                .alternatingRowBackgrounds(.disabled)
                .scrollContentBackground(.hidden)
                .background(Theme.windowBG)
                .contextMenu(forSelectionType: URL.self) { urls in
                    if urls.isEmpty { FolderContextMenu(directory: browser.directory, browser: browser) }
                    else { ItemContextMenu(urls: browser.inOrder(urls), browser: browser) }
                } primaryAction: { urls in
                    window.open(browser.inOrder(urls), in: browser)
                }
                .onReveal(in: browser) { proxy.reveal(row: $0) }
                // Columns chosen in another pane.
                .onChange(of: columns.layout) { if let layout, !columns.matches(layout) { self.layout = nil } }
                .onChange(of: columns.shown, initial: true) { browser.loadDetails() }
        }
    }

    // A condition among the columns themselves needs macOS 14.4.
    @ViewBuilder private var table: some View {
        if browser.listsDrives {
            Table(of: Row.self, selection: selection, sortOrder: sortOrder, columnCustomization: customization) {
                nameColumn
                dateColumn
                createdColumn
                sizeColumn
                kindColumn
            } rows: { tableRows }
        } else if browser.listsTagged {
            Table(of: Row.self, selection: selection, sortOrder: sortOrder, columnCustomization: customization) {
                nameColumn
                locationColumn
                kindColumn
                dateColumn
                createdColumn
                openedColumn
                addedColumn
                sizeColumn
                versionColumn
                Group {
                    commentsColumn
                    tagsColumn
                }
            } rows: { tableRows }
        } else {
            Table(of: Row.self, selection: selection, sortOrder: sortOrder, columnCustomization: customization) {
                nameColumn
                dateColumn
                createdColumn
                openedColumn
                addedColumn
                sizeColumn
                kindColumn
                versionColumn
                commentsColumn
                tagsColumn
            } rows: { tableRows }
        }
    }

    // Dragging a selected row takes the whole selection along.
    private var tableRows: some TableRowContent<Row> {
        ForEach(rows) { row in
            TableRow(row).itemProvider { row.item.drive == nil ? NSItemProvider(object: row.item.url as NSURL) : nil }
        }
    }

    // MARK: Columns

    private var nameColumn: some TableColumnContent<Row, Sort> {
        TableColumn(Text(store.t("Name")), sortUsing: Sort(.name)) { row in name(row) }
            .width(min: nameWidth.min, ideal: nameWidth.ideal)
            .customizationID(SortKey.name.rawValue)
            // As in Finder, the name stays first and can't be hidden.
            .disabledCustomizationBehavior([.visibility, .reorder])
    }

    private var dateColumn: some TableColumnContent<Row, Sort> {
        textColumn(.date, title: store.t("Date Modified"), min: 120, ideal: 150) { RelativeDate.string($0.modified) }
    }

    private var createdColumn: some TableColumnContent<Row, Sort> {
        textColumn(.created, min: 100, ideal: 130) { RelativeDate.string($0.created) }
    }

    private var openedColumn: some TableColumnContent<Row, Sort> {
        textColumn(.opened, min: 100, ideal: 130) { RelativeDate.string($0.opened) }
    }

    private var addedColumn: some TableColumnContent<Row, Sort> {
        textColumn(.added, min: 100, ideal: 130) { RelativeDate.string($0.added) }
    }

    private var versionColumn: some TableColumnContent<Row, Sort> {
        textColumn(.version, min: 50, ideal: 80) { $0.version ?? "" }
    }

    private var commentsColumn: some TableColumnContent<Row, Sort> {
        textColumn(.comments, min: 80, ideal: 160) { $0.comments ?? "" }
    }

    private var locationColumn: some TableColumnContent<Row, Sort> {
        column(.location, min: 140, ideal: 220) { detail($0.url.deletingLastPathComponent().shortPath).truncationMode(.middle) }
    }

    private var kindColumn: some TableColumnContent<Row, Sort> {
        textColumn(.kind, title: store.t("Kind"), min: 90, ideal: 130) { L10n.ui($0.kind) }
    }

    private var sizeColumn: some TableColumnContent<Row, Sort> {
        column(.size, title: store.t("Size"), min: 70, ideal: 140) { item in
            if let drive = item.drive { DriveSpaceText(drive: drive) }
            else if item.isBrowsable { FolderItemCount(url: item.url, store: store) }
            else { detail(Formatters.size(item.size)) }
        }
    }

    private var tagsColumn: some TableColumnContent<Row, Sort> {
        column(.tags, min: 80, ideal: 140) { item in
            if !item.tags.isEmpty {
                HStack(spacing: 5) {
                    NativeTagDots(item: item, size: 8.5)
                    detail(item.tags.joined(separator: ", "))
                }
            }
        }
    }

    private func textColumn(_ key: SortKey, title: String? = nil, min: CGFloat, ideal: CGFloat,
                            text: @escaping (FileItem) -> String) -> some TableColumnContent<Row, Sort> {
        column(key, title: title, min: min, ideal: ideal) { detail(text($0)) }
    }

    private func column(_ key: SortKey, title: String? = nil, min: CGFloat, ideal: CGFloat,
                        @ViewBuilder content: @escaping (FileItem) -> some View) -> some TableColumnContent<Row, Sort> {
        TableColumn(Text(title ?? L10n.ui(key.label, store.locale)), sortUsing: Sort(key)) { row in content(row.item) }
            .width(min: min, ideal: ideal)
            .customizationID(key.rawValue)
            .defaultVisibility(columns.initial.contains(key) ? .automatic : .hidden)
    }

    private func detail(_ text: String) -> some View {
        Text(text).font(.system(size: 11.5)).foregroundStyle(Theme.secondary).lineLimit(1)
    }
}
