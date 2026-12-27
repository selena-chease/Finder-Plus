import SwiftUI

/// Every Finder tag known on this Mac, including those removed from the sidebar.
struct AllTagsView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var window: WindowState
    @ObservedObject private var catalog = FinderTagCatalog.shared
    @State private var filter = ""
    @State private var showAddTag = false
    @State private var tagRequest: TagRequest?

    private var tags: [FinderTagDefinition] {
        let query = filter.trimmingCharacters(in: .whitespaces)
        return query.isEmpty ? catalog.tags : catalog.tags.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "tag.fill").font(.system(size: 22)).foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 3) {
                    Text("All Tags").font(.system(size: 23, weight: .bold)).foregroundStyle(Theme.text)
                    Text("\(catalog.tags.count) tags on this Mac")
                        .font(.system(size: 12)).foregroundStyle(Theme.secondary)
                }
                Spacer()
                TextField("Filter tags", text: $filter)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 170)
                Button { showAddTag = true } label: { Label("New Tag", systemImage: "plus") }
                    .controlSize(.large)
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
                        ForEach(tags) { tag in card(tag) }
                    }
                    .padding(20)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.windowBG)
        .modifier(TagRequestHandler(request: $tagRequest))
        .sheet(isPresented: $showAddTag) {
            AddFinderTagSheet(initialURLs: []).environmentObject(store).environmentObject(window)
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
            .buttonStyle(.plain)
            Button {
                if hidden { store.showSidebarItem("tags", tag.name) } else { store.hideSidebarItem("tags", tag.name) }
            } label: {
                Image(systemName: hidden ? "eye.slash" : "sidebar.left")
                    .font(.system(size: 12)).foregroundStyle(hidden ? Theme.tertiary : Theme.accent)
                    .frame(width: 26, height: 26).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(hidden ? "Show in Sidebar" : "Hide")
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
