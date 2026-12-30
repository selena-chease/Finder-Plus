import SwiftUI

/// How the All Tags page lists the tags.
enum AllTagsViewMode: String, CaseIterable, Identifiable {
    case cards, compact, list

    static let key = "allTagsViewMode"
    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .cards: return "square.grid.2x2"
        case .compact: return "rectangle.grid.3x2"
        case .list: return "list.bullet"
        }
    }

    var label: String {
        switch self {
        case .cards: return "Cards"
        case .compact: return "Compact"
        case .list: return "List"
        }
    }
}

/// The order of the tags on the All Tags page. The sidebar, Home and the menus keep the custom one.
enum AllTagsSort: String, CaseIterable, Identifiable {
    case custom, name, color

    static let key = "allTagsSort", descendingKey = "allTagsSortDescending"
    var id: String { rawValue }

    var label: String {
        switch self {
        case .custom: return "Custom Order"
        case .name: return "Name"
        case .color: return "Color"
        }
    }

    /// `names` come in the custom order. Tags without a colour stay last in both directions.
    func apply(_ names: [String], colors: [String: Int], descending: Bool) -> [String] {
        func byName(_ names: [String]) -> [String] { names.sorted { $0.localizedStandardCompare($1) == .orderedAscending } }
        switch self {
        case .custom: return names
        case .name: return descending ? byName(names).reversed() : byName(names)
        case .color:
            let groups = Dictionary(grouping: names.filter { colors[$0] != nil }) { Self.place(of: colors[$0]!) }
            let places = groups.keys.sorted { descending ? $0 > $1 : $0 < $1 }
            return places.flatMap { byName(groups[$0]!) } + byName(names.filter { colors[$0] == nil })
        }
    }

    /// Along the rainbow from red to pink, then the grays from dark to light. Tags of one colour share a place.
    private static func place(of hex: Int) -> Double {
        let color = NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        guard color.saturationComponent > 0.12 else { return 2 + color.brightnessComponent }
        // Reds lie on both sides of zero.
        let hue = color.hueComponent
        return hue > 0.96 ? hue - 1 : hue
    }
}

/// Every Finder tag known on this Mac, including those removed from the sidebar.
struct AllTagsView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var window: WindowState
    @ObservedObject private var catalog = FinderTagCatalog.shared
    @AppStorage(AllTagsViewMode.key) private var mode = AllTagsViewMode.cards
    @AppStorage(AllTagsSort.key) private var sort = AllTagsSort.custom
    @AppStorage(AllTagsSort.descendingKey) private var descending = false
    @State private var filter = ""
    @State private var showAddTag = false
    @State private var tagRequest: TagRequest?
    @State private var drag = ReorderDrag()

    /// Every tag, in the order of the sidebar.
    private var order: [String] { store.sidebarOrder("tags", ids: catalog.tags.map(\.name)) }

    private func shown(_ order: [String]) -> [FinderTagDefinition] {
        let query = filter.trimmingCharacters(in: .whitespaces)
        let known = Dictionary(catalog.tags.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        return order.compactMap { known[$0] }.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        let order = order
        let tags = shown(sort.apply(order, colors: store.tagColors, descending: descending))
        VStack(spacing: 0) {
            // In one row while it fits, with the field at its narrowest if need be.
            // In less, the filter and New Tag go below the title.
            WideWhileItFits {
                HStack(spacing: 12) {
                    titles
                    Spacer(minLength: 0)
                    modePicker
                    sortMenu
                    filterAndNewTag
                }
            } otherwise: {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        titles
                        Spacer(minLength: 0)
                        modePicker
                        sortMenu
                    }
                    filterAndNewTag
                }
            }
            .padding(20)
            Divider().overlay(Theme.hairline)
            if tags.isEmpty {
                ContentUnavailableView(
                    catalog.tags.isEmpty ? "No tags yet" : "No matching tags",
                    systemImage: "tag",
                    description: Text(catalog.tags.isEmpty ? "Tags you add to files in Finder or here appear on this page." : "Try another filter.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    Group {
                        switch mode {
                        case .cards:
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 12)], alignment: .leading, spacing: 12) {
                                ForEach(tags) { tag in movable(card(tag), tag, order, spacing: 12) }
                            }
                        case .compact:
                            FlowLayout(spacing: 8) {
                                ForEach(tags) { tag in movable(chip(tag), tag, order, spacing: 8) }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        case .list:
                            LazyVStack(spacing: 0) {
                                ForEach(tags) { tag in
                                    movable(row(tag, last: tag == tags.last), tag, order, axis: .vertical, spacing: 0)
                                }
                            }
                            .fileOSCard()
                        }
                    }
                    .padding(20)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.windowBG)
        .modifier(TagRequestHandler(request: $tagRequest))
        .sheet(isPresented: $showAddTag) {
            NewTagSheet().environmentObject(store)
        }
    }

    @ViewBuilder private var titles: some View {
        Image(systemName: "tag.fill").font(.system(size: 22)).foregroundStyle(Theme.accentText)
        VStack(alignment: .leading, spacing: 3) {
            Text("All Tags").font(.system(size: 23, weight: .bold)).foregroundStyle(Theme.text)
            Text("\(catalog.tags.count) tags on this Mac")
                .font(.system(size: 12)).foregroundStyle(Theme.secondary)
        }
        .lineLimit(1)
        .fixedSize()
    }

    private var modePicker: some View {
        HStack(spacing: 2) {
            ForEach(AllTagsViewMode.allCases) { choice in
                HeaderButton(symbol: choice.symbol, title: choice.label, active: mode == choice) { mode = choice }
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.subtleFill))
    }

    private var sortMenu: some View {
        HeaderMenu(symbol: "arrow.up.arrow.down", title: "Sort by", active: sort != .custom) {
            ForEach(AllTagsSort.allCases) { choice in
                Toggle(L10n.ui(choice.label), isOn: Binding(get: { sort == choice }, set: { _ in sort = choice }))
            }
            Divider()
            Group {
                Toggle("Sort Ascending", isOn: Binding(get: { !descending }, set: { _ in descending = false }))
                Toggle("Sort Descending", isOn: Binding(get: { descending }, set: { _ in descending = true }))
            }
            .disabled(sort == .custom)
        }
    }

    /// The field takes the height of the button next to it.
    private var filterAndNewTag: some View {
        HStack(spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: "magnifyingglass").font(.system(size: 10.5)).foregroundStyle(Theme.tertiary)
                TextField("Filter tags", text: $filter).textFieldStyle(.plain).font(.system(size: 11.5))
            }
            .padding(.horizontal, 10)
            // In a narrow window the field gives way, not the title.
            .frame(minWidth: 60, maxWidth: 170)
            .frame(maxHeight: .infinity)
            .background(Capsule().fill(Theme.subtleFill))
            .overlay(Capsule().strokeBorder(Theme.stroke, lineWidth: 1))
            FileOSPillButton(title: "New Tag", symbol: "plus", prominent: true) { showAddTag = true }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Tags can be dragged only while their own order shows.
    @ViewBuilder private func movable(_ item: some View, _ tag: FinderTagDefinition, _ order: [String], axis: Axis = .horizontal, spacing: CGFloat) -> some View {
        if sort == .custom {
            item.reorderable(tag.name, in: order, axis: axis, spacing: spacing, drag: $drag) { source, target in
                store.reorderSidebar("tags", ids: order, source: source, target: target)
            }
        } else {
            item
        }
    }

    private func isHidden(_ tag: FinderTagDefinition) -> Bool { store.isSidebarHidden("tags", tag.name) }

    private func toggleHidden(_ tag: FinderTagDefinition) {
        if isHidden(tag) { store.showSidebarItem("tags", tag.name) } else { store.hideSidebarItem("tags", tag.name) }
    }

    private func dot(_ tag: FinderTagDefinition, size: CGFloat) -> some View {
        Group {
            if let color = FinderTag.color(for: tag.name) { Circle().fill(color) }
            else { Circle().strokeBorder(Theme.tertiary, lineWidth: 1.5) }
        }
        .frame(width: size, height: size)
    }

    private func card(_ tag: FinderTagDefinition) -> some View {
        line(tag, dot: 16, font: 13)
            .padding(.horizontal, 14).padding(.vertical, 11)
            .fileOSCard()
            .contextMenu { menu(tag) }
    }

    private func row(_ tag: FinderTagDefinition, last: Bool) -> some View {
        line(tag, dot: 13, font: 12.5)
            .padding(.horizontal, 14).padding(.vertical, 3)
            .overlay(alignment: .bottom) { if !last { Divider().overlay(Theme.hairline).padding(.leading, 37) } }
            .contextMenu { menu(tag) }
    }

    /// The name, which opens the tag, and the button for its row in the sidebar.
    private func line(_ tag: FinderTagDefinition, dot size: CGFloat, font: CGFloat) -> some View {
        let hidden = isHidden(tag)
        return HStack(spacing: 10) {
            Button { window.selection = .tag(tag.name) } label: {
                HStack(spacing: 10) {
                    dot(tag, size: size)
                    Text(tag.name).font(.system(size: font, weight: .medium)).foregroundStyle(Theme.text).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(DraggableButtonStyle())
            Button { toggleHidden(tag) } label: {
                Image(systemName: hidden ? "eye.slash" : "sidebar.left")
                    .font(.system(size: 12)).foregroundStyle(hidden ? Theme.tertiary : Theme.accentText)
                    .frame(width: 26, height: 26).contentShape(Rectangle())
            }
            .buttonStyle(DraggableButtonStyle())
            .help(hidden ? "Show in Sidebar" : "Hide")
            .accessibilityLabel(hidden ? "Show in Sidebar" : "Hide")
        }
    }

    /// Only the name; the rest is in its menu.
    private func chip(_ tag: FinderTagDefinition) -> some View {
        let hidden = isHidden(tag)
        return Button { window.selection = .tag(tag.name) } label: {
            HStack(spacing: 6) {
                dot(tag, size: 10)
                Text(tag.name).font(.system(size: 12, weight: .medium)).foregroundStyle(hidden ? Theme.secondary : Theme.text).lineLimit(1)
                if hidden {
                    Image(systemName: "eye.slash").font(.system(size: 9.5)).foregroundStyle(Theme.tertiary)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Capsule().fill(Theme.card))
            .overlay(Capsule().strokeBorder(Theme.stroke, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(DraggableButtonStyle())
        .contextMenu { menu(tag) }
    }

    @ViewBuilder private func menu(_ tag: FinderTagDefinition) -> some View {
        Button("Show Files") { window.selection = .tag(tag.name) }
        Divider()
        TagMenuItems(name: tag.name, request: $tagRequest)
        Button(isHidden(tag) ? "Show in Sidebar" : "Hide") { toggleHidden(tag) }
        Divider()
        Button("Delete…", role: .destructive) { tagRequest = .delete(tag.name) }
    }
}
