import SwiftUI
import AppKit

struct WorkspaceView: View {
    let workspaceID: UUID
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var folderStats: FolderStats
    @State private var activeTab: WorkspaceTab = .overview
    @State private var density = "medium"
    @State private var filter = ""
    @State private var renameText = ""
    @State private var noteText = ""
    @State private var showRename = false
    @State private var showEditNote = false
    @State private var lastModified: Date?
    @State private var totalSize: Int64 = 0

    enum WorkspaceTab: String, CaseIterable {
        case overview = "Overview"
        case folders = "Folders"
        case images = "Images"
        case documents = "Documents"
    }

    private var workspace: Workspace? {
        store.workspaces.first { $0.id == workspaceID }
    }

    private var workspaceItems: [FileItem] {
        guard let ws = workspace else { return [] }
        let fm = FileManager.default
        return ws.paths.compactMap { path -> FileItem? in
            let url = URL(fileURLWithPath: path)
            guard fm.fileExists(atPath: path) else { return nil }
            let rv = try? url.resourceValues(forKeys: DirectoryLoader.keys)
            let isDir = rv?.isDirectory ?? false
            let isPkg = rv?.isPackage ?? false
            let kind = (isDir && !isPkg) ? "Folder" : (url.pathExtension.isEmpty ? "Document" : url.pathExtension.uppercased())
            return FileItem(
                url: url, name: url.displayName, isDirectory: isDir, isPackage: isPkg,
                isHidden: rv?.isHidden ?? false,
                size: Int64(rv?.totalFileAllocatedSize ?? rv?.fileSize ?? 0),
                modified: rv?.contentModificationDate, created: rv?.creationDate,
                kind: kind, tags: rv?.tagNames ?? [],
                tagColorIndices: (rv?.tagNames ?? []).isEmpty ? [:] : FinderTag.colorIndices(on: url)
            )
        }
        .filter { filter.isEmpty || $0.name.localizedCaseInsensitiveContains(filter) }
    }

    var body: some View {
        if let ws = workspace {
            let accent = WorkspaceCover.color(ws.cover)
            let items = workspaceItems
            let folders = items.filter(\.isBrowsable)
            let images = items.filter { !$0.isBrowsable && $0.group == .images }
            let docs = items.filter { !$0.isBrowsable && $0.group != .images }

            VStack(spacing: 0) {
                // Top toolbar
                HStack(spacing: 10) {
                    Text(ws.name)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Theme.text)
                    Spacer()
                    HStack(spacing: 2) {
                        ForEach([("small", "S"), ("medium", "M"), ("large", "L")], id: \.0) { key, label in
                            Button(label) { density = key }
                                .buttonStyle(.plain)
                                .font(.system(size: 10.5, weight: density == key ? .bold : .medium))
                                .foregroundStyle(density == key ? Theme.text : Theme.secondary)
                                .frame(width: 24, height: 22)
                                .background(Circle().fill(density == key ? Theme.strongFill : Color.clear))
                        }
                    }
                    .padding(2)
                    .background(Capsule().fill(Theme.subtleFill))

                    HStack(spacing: 5) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.tertiary)
                        TextField("Search", text: $filter)
                            .textFieldStyle(.plain)
                            .font(.system(size: 11.5))
                            .frame(width: 120)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Theme.subtleFill))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Theme.sidebarBG.opacity(0.6))

                Divider().overlay(Theme.hairline)

                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        // Cover banner
                        LinearGradient(
                            colors: [accent.opacity(0.55), accent.opacity(0.22), Theme.windowBG],
                            startPoint: .top, endPoint: .bottom
                        )
                        .frame(height: 110)

                        VStack(alignment: .leading, spacing: 18) {
                            HStack(alignment: .bottom) {
                                GlassFolderIcon(color: accent, symbol: "square.stack.3d.up.fill", width: 64)
                                    .offset(y: -26)
                                Spacer()
                            }
                            .frame(height: 24)

                            HStack(alignment: .top) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(ws.name)
                                        .font(.system(size: 26, weight: .bold))
                                        .foregroundStyle(Theme.text)
                                    let summaryParts = [
                                        ws.note.isEmpty ? nil : ws.note,
                                        "\(folders.count) folder\(folders.count == 1 ? "" : "s")",
                                        "\(images.count + docs.count) file\(images.count + docs.count == 1 ? "" : "s")",
                                        totalSize > 0 ? ByteCountFormatter.string(fromByteCount: totalSize, countStyle: .file) : nil,
                                        lastModified.map { "changed \(RelativeDate.string($0))" }
                                    ].compactMap { $0 }
                                    Text(summaryParts.joined(separator: " · "))
                                        .font(.system(size: 12))
                                        .foregroundStyle(Theme.secondary)
                                }
                                Spacer()
                                HStack(spacing: 8) {
                                    Menu {
                                        Button("Add Folders…") { addItems(to: ws.id, folders: true) }
                                        Button("Add Files…") { addItems(to: ws.id, folders: false) }
                                    } label: {
                                        HStack(spacing: 5) {
                                            Image(systemName: "plus").font(.system(size: 11, weight: .bold))
                                            Text("Add").font(.system(size: 12, weight: .semibold))
                                        }
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 13)
                                        .padding(.vertical, 6)
                                        .background(Capsule().fill(accent))
                                    }
                                    .menuStyle(.borderlessButton)
                                    .fixedSize()

                                    Menu {
                                        Button("Rename…") { renameText = ws.name; showRename = true }
                                        Button("Edit Description…") { noteText = ws.note; showEditNote = true }
                                        Menu("Cover Color") {
                                            ForEach(WorkspaceCover.names, id: \.self) { name in
                                                Button(name) {
                                                    if let idx = store.workspaces.firstIndex(where: { $0.id == ws.id }) {
                                                        store.workspaces[idx].cover = name
                                                    }
                                                }
                                            }
                                        }
                                        Divider()
                                        Button("Delete Workspace", role: .destructive) {
                                            store.workspaces.removeAll { $0.id == ws.id }
                                            window.selection = .home
                                        }
                                    } label: {
                                        Image(systemName: "ellipsis")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(Theme.secondary)
                                            .frame(width: 28, height: 28)
                                            .background(Circle().fill(Theme.subtleFill))
                                    }
                                    .menuStyle(.borderlessButton)
                                    .frame(width: 30)
                                }
                            }

                            // Underlined section tabs
                            HStack(spacing: 20) {
                                SectionPillTab(title: "Overview", count: items.count, active: activeTab == .overview, color: accent) { activeTab = .overview }
                                SectionPillTab(title: "Folders", count: folders.count, active: activeTab == .folders, color: accent) { activeTab = .folders }
                                SectionPillTab(title: "Images", count: images.count, active: activeTab == .images, color: accent) { activeTab = .images }
                                SectionPillTab(title: "Documents", count: docs.count, active: activeTab == .documents, color: accent) { activeTab = .documents }
                                Spacer()
                            }
                            .overlay(alignment: .bottom) {
                                Divider().overlay(Theme.hairline)
                            }

                            if ws.paths.isEmpty {
                                VStack(spacing: 10) {
                                    GlassFolderIcon(color: accent, symbol: "plus", width: 72)
                                    Text("Nothing in this workspace yet")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(Theme.text)
                                    Text("Drop folders or files anywhere on this page, or click + Add. Nothing moves on disk.")
                                        .font(.system(size: 12))
                                        .foregroundStyle(Theme.secondary)
                                        .multilineTextAlignment(.center)
                                        .frame(maxWidth: 380)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 54)
                            } else {
                                if (activeTab == .overview || activeTab == .folders) && !folders.isEmpty {
                                    SectionHeader(title: "Folders", count: folders.count)
                                    LazyVGrid(columns: [GridItem(.adaptive(minimum: density == "small" ? 210 : density == "large" ? 310 : 250), spacing: 12)], spacing: 12) {
                                        ForEach(folders) { item in
                                            workspaceFolderCard(item, accent: accent, wsID: ws.id)
                                        }
                                    }
                                }

                                if (activeTab == .overview || activeTab == .images) && !images.isEmpty {
                                    SectionHeader(title: "Images", count: images.count)
                                    LazyVGrid(columns: [GridItem(.adaptive(minimum: density == "small" ? 170 : density == "large" ? 280 : 220), spacing: 12)], spacing: 12) {
                                        ForEach(images) { item in
                                            workspaceImageCard(item, wsID: ws.id)
                                        }
                                    }
                                }

                                if (activeTab == .overview || activeTab == .documents) && !docs.isEmpty {
                                    SectionHeader(title: "Documents", count: docs.count)
                                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 12)], spacing: 12) {
                                        ForEach(docs) { item in
                                            workspaceDocCard(item, wsID: ws.id)
                                        }
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 24)
                        .padding(.bottom, 28)
                    }
                }
            }
            .background(Theme.windowBG)
            .dropDestination(for: URL.self) { urls, _ in
                if let idx = store.workspaces.firstIndex(where: { $0.id == ws.id }) {
                    for url in urls where !store.workspaces[idx].paths.contains(url.path) {
                        store.workspaces[idx].paths.append(url.path)
                    }
                    window.statusMessage = "Added \(urls.count) item\(urls.count == 1 ? "" : "s") to \(ws.name)"
                }
                return true
            }
            .task(id: ws.paths) {
                let paths = ws.paths
                let summary = await Task.detached(priority: .utility) { () -> (Int64, Date?) in
                    var total: Int64 = 0
                    var latest: Date?
                    for path in paths {
                        let url = URL(fileURLWithPath: path)
                        let rv = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey])
                        if let m = rv?.contentModificationDate, latest == nil || m > latest! { latest = m }
                        if rv?.isDirectory == true {
                            total += FileOps.directorySize(url, maxFiles: 3000)
                        } else {
                            total += Int64(rv?.fileSize ?? 0)
                        }
                    }
                    return (total, latest)
                }.value
                totalSize = summary.0
                lastModified = summary.1
            }
            .alert("Rename Workspace", isPresented: $showRename) {
                TextField("Name", text: $renameText)
                Button("Rename") {
                    let name = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !name.isEmpty, let idx = store.workspaces.firstIndex(where: { $0.id == ws.id }) else { return }
                    store.workspaces[idx].name = name
                }
                Button("Cancel", role: .cancel) {}
            }
            .alert("Edit Description", isPresented: $showEditNote) {
                TextField("Short note about this project", text: $noteText)
                Button("Save") {
                    guard let idx = store.workspaces.firstIndex(where: { $0.id == ws.id }) else { return }
                    store.workspaces[idx].note = noteText.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                Button("Cancel", role: .cancel) {}
            }
        } else {
            ContentUnavailableView("Workspace not found", systemImage: "questionmark.folder")
        }
    }

    private func workspaceFolderCard(_ item: FileItem, accent: Color, wsID: UUID) -> some View {
        let stat = folderStats.stats[item.url]
        return HStack(spacing: 12) {
            GlassFolderIcon(color: accent, symbol: stat?.symbol ?? "folder.fill", width: 46)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                Text(stat.map { "\($0.count) items · \(ByteCountFormatter.string(fromByteCount: $0.size, countStyle: .file))" } ?? "Loading…")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    Text(item.url.deletingLastPathComponent().shortPath)
                        .lineLimit(1)
                    Spacer()
                    Text(RelativeDate.string(item.modified))
                }
                .font(.system(size: 10))
                .foregroundStyle(Theme.tertiary)
            }
        }
        .padding(12)
        .fileOSCard()
        .contentShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
        .task(id: item.url) { folderStats.request(item.url) }
        .onTapGesture(count: 2) { window.openFolder(item.url) }
        .contextMenu {
            Button("Open Folder") { window.openFolder(item.url) }
            Button("Remove from Workspace") { removePath(item.url.path, from: wsID) }
        }
    }

    private func workspaceImageCard(_ item: FileItem, wsID: UUID) -> some View {
        ZStack(alignment: .bottomLeading) {
            FileThumbnail(url: item.url, size: 260, corner: Theme.cardRadius)
                .frame(height: 150)
                .frame(maxWidth: .infinity)
                .clipped()
            LinearGradient(colors: [.clear, Color.black.opacity(0.75)], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.name)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text("\(item.url.deletingLastPathComponent().displayName) · \(Formatters.size(item.size))")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.8))
                    .lineLimit(1)
            }
            .padding(10)
        }
        .frame(height: 150)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(Theme.stroke))
        .contentShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
        .onTapGesture(count: 2) { window.open([item.url]) }
        .contextMenu {
            Button("Open") { window.open([item.url]) }
            Button("Peek") { window.peekState = PeekState(urls: [item.url], index: 0) }
            Button("Show in Folder") {
                window.openFolder(item.url.deletingLastPathComponent())
                window.activeBrowser?.selection = [item.url]
            }
            Button("Remove from Workspace") { removePath(item.url.path, from: wsID) }
        }
    }

    private func workspaceDocCard(_ item: FileItem, wsID: UUID) -> some View {
        HStack(spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(item.group.color.opacity(0.18))
                    .frame(width: 40, height: 44)
                Text(item.ext.isEmpty ? item.group.badge : item.ext.uppercased())
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(item.group.color)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    Text(Formatters.size(item.size))
                    Spacer()
                    Text(RelativeDate.string(item.modified))
                }
                .font(.system(size: 10.5))
                .foregroundStyle(Theme.secondary)
                Text(item.url.deletingLastPathComponent().displayName)
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.tertiary)
                    .lineLimit(1)
            }
        }
        .padding(11)
        .fileOSCard()
        .contentShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
        .onTapGesture(count: 2) { window.open([item.url]) }
        .contextMenu {
            Button("Open") { window.open([item.url]) }
            Button("Peek") { window.peekState = PeekState(urls: [item.url], index: 0) }
            Button("Remove from Workspace") { removePath(item.url.path, from: wsID) }
        }
    }

    private func removePath(_ path: String, from wsID: UUID) {
        if let idx = store.workspaces.firstIndex(where: { $0.id == wsID }) {
            store.workspaces[idx].paths.removeAll { $0 == path }
        }
    }

    private func addItems(to id: UUID, folders: Bool) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = folders
        panel.canChooseFiles = !folders
        panel.allowsMultipleSelection = true
        panel.prompt = "Add"
        guard panel.runModal() == .OK,
              let idx = store.workspaces.firstIndex(where: { $0.id == id }) else { return }
        for url in panel.urls where !store.workspaces[idx].paths.contains(url.path) {
            store.workspaces[idx].paths.append(url.path)
        }
    }
}
