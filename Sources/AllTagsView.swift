import SwiftUI

/// Every Finder tag known on this Mac, including those removed from the sidebar.
struct AllTagsView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var window: WindowState
    @ObservedObject private var catalog = FinderTagCatalog.shared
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
        let tags = shown(order)
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "tag.fill").font(.system(size: 22)).foregroundStyle(Theme.accentText)
                VStack(alignment: .leading, spacing: 3) {
                    Text("All Tags").font(.system(size: 23, weight: .bold)).foregroundStyle(Theme.text)
                    Text("\(catalog.tags.count) tags on this Mac")
                        .font(.system(size: 12)).foregroundStyle(Theme.secondary)
                }
                Spacer()
                // The field takes the height of the button next to it.
                HStack(spacing: 8) {
                    HStack(spacing: 5) {
                        Image(systemName: "magnifyingglass").font(.system(size: 10.5)).foregroundStyle(Theme.tertiary)
                        TextField("Filter tags", text: $filter).textFieldStyle(.plain).font(.system(size: 11.5))
                    }
                    .padding(.horizontal, 10)
                    .frame(width: 170)
                    .frame(maxHeight: .infinity)
                    .background(Capsule().fill(Theme.subtleFill))
                    .overlay(Capsule().strokeBorder(Theme.stroke, lineWidth: 1))
                    FileOSPillButton(title: "New Tag", symbol: "plus", prominent: true) { showAddTag = true }
                }
                .fixedSize(horizontal: false, vertical: true)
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
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 12)], alignment: .leading, spacing: 12) {
                        ForEach(tags) { tag in
                            card(tag).reorderable(tag.name, in: order, spacing: 12, drag: $drag) { source, target in
                                store.reorderSidebar("tags", ids: order, source: source, target: target)
                            }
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

    private func card(_ tag: FinderTagDefinition) -> some View {
        let hidden = store.isSidebarHidden("tags", tag.name)
        return HStack(spacing: 10) {
            Button { window.selection = .tag(tag.name) } label: {
                HStack(spacing: 10) {
                    Group {
                        if let color = FinderTag.color(for: tag.name) { Circle().fill(color) }
                        else { Circle().strokeBorder(Theme.tertiary, lineWidth: 1.5) }
                    }
                    .frame(width: 16, height: 16)
                    Text(tag.name).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.text).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(DraggableButtonStyle())
            Button {
                if hidden { store.showSidebarItem("tags", tag.name) } else { store.hideSidebarItem("tags", tag.name) }
            } label: {
                Image(systemName: hidden ? "eye.slash" : "sidebar.left")
                    .font(.system(size: 12)).foregroundStyle(hidden ? Theme.tertiary : Theme.accentText)
                    .frame(width: 26, height: 26).contentShape(Rectangle())
            }
            .buttonStyle(DraggableButtonStyle())
            .help(hidden ? "Show in Sidebar" : "Hide")
            .accessibilityLabel(hidden ? "Show in Sidebar" : "Hide")
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .fileOSCard()
        .contextMenu {
            Button("Show Files") { window.selection = .tag(tag.name) }
            Divider()
            TagMenuItems(name: tag.name, request: $tagRequest)
            Button(hidden ? "Show in Sidebar" : "Hide") {
                if hidden { store.showSidebarItem("tags", tag.name) } else { store.hideSidebarItem("tags", tag.name) }
            }
            Divider()
            Button("Delete…", role: .destructive) { tagRequest = .delete(tag.name) }
        }
    }
}
