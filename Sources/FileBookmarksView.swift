import SwiftUI
import AppKit

/// Bookmarks are references to local files/folders. Removing one never deletes the file.
struct FileBookmarksView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var window: WindowState
    @State private var filter = ""
    @State private var renameTarget: FolderBookmark?
    @State private var renameText = ""

    private var items: [FolderBookmark] {
        store.folderBookmarks.filter {
            filter.isEmpty || $0.name.localizedCaseInsensitiveContains(filter) ||
            $0.path.localizedCaseInsensitiveContains(filter)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "bookmark.fill").font(.system(size: 22)).foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Bookmarks").font(.system(size: 23, weight: .bold)).foregroundStyle(Theme.text)
                    Text("\(store.folderBookmarks.count) favourite files and folders")
                        .font(.system(size: 12)).foregroundStyle(Theme.secondary)
                }
                Spacer()
                TextField("Filter bookmarks", text: $filter)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 170)
                Button { chooseFiles() } label: { Label("Add", systemImage: "plus") }
                    .controlSize(.large)
            }
            .padding(20)
            Divider().overlay(Theme.hairline)
            if items.isEmpty {
                ContentUnavailableView(
                    store.folderBookmarks.isEmpty ? "No bookmarks yet" : "No matching bookmarks",
                    systemImage: "bookmark",
                    description: Text(store.folderBookmarks.isEmpty ? "Add or drop files and folders here, or bookmark items from the browser." : "Try another filter.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 7) {
                        ForEach(items) { bookmark in
                            let url = URL(fileURLWithPath: bookmark.path)
                            HStack(spacing: 12) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: bookmark.path))
                                    .resizable().aspectRatio(contentMode: .fit)
                                    .frame(width: 42, height: 42)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(bookmark.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
                                    Text(url.deletingLastPathComponent().shortPath)
                                        .font(.system(size: 11)).foregroundStyle(Theme.secondary).lineLimit(1)
                                }
                                Spacer()
                                HeaderButton(symbol: "arrow.turn.down.right", title: "Show in Folder") { reveal(url) }
                                HeaderButton(symbol: "arrow.up.right.square", title: "Open") { open(url) }
                                HeaderButton(symbol: "bookmark.slash", title: "Remove Bookmark") {
                                    store.folderBookmarks.removeAll { $0.id == bookmark.id }
                                }
                            }
                            .padding(12)
                            .fileOSCard()
                            .contentShape(Rectangle())
                            .onTapGesture(count: 2) { open(url) }
                            .contextMenu {
                                Button("Open") { open(url) }
                                FileShareMenuItem(urls: [url], title: store.t("browser.share"))
                                Button("Show in Folder") { reveal(url) }
                                Button("Rename Bookmark…") { renameText = bookmark.name; renameTarget = bookmark }
                                Button("Remove Bookmark") { store.folderBookmarks.removeAll { $0.id == bookmark.id } }
                            }
                        }
                    }
                    .padding(18)
                }
            }
        }
        .background(Theme.windowBG)
        .dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter(\.isFileURL)
            for url in files { store.bookmarkFolder(url) }
            return !files.isEmpty
        }
        .sheet(item: $renameTarget) { bookmark in
            VStack(alignment: .leading, spacing: 12) {
                Text("Rename bookmark").font(.headline)
                TextField("Name", text: $renameText)
                HStack {
                    Spacer()
                    Button("Cancel") { renameTarget = nil }.keyboardShortcut(.cancelAction)
                    Button("Save") {
                        if let i = store.folderBookmarks.firstIndex(where: { $0.id == bookmark.id }) {
                            store.folderBookmarks[i].name = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
                        }
                        renameTarget = nil
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(renameText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }.padding(20).frame(width: 340)
        }
    }

    private func chooseFiles() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = "Bookmark"
        if panel.runModal() == .OK {
            for url in panel.urls { store.bookmarkFolder(url) }
        }
    }

    private func open(_ url: URL) {
        guard FileManager.default.fileExists(atPath: url.path) else {
            window.errorMessage = "The bookmarked item is no longer available."
            return
        }
        window.open([url])
    }

    private func reveal(_ url: URL) {
        let parent = url.deletingLastPathComponent()
        guard parent.isBrowsableDirectory else {
            window.errorMessage = "The bookmarked folder is no longer available."
            return
        }
        window.openFolder(parent)
        window.focusedBrowser.selection = [url]
    }
}
