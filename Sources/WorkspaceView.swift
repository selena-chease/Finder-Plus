import SwiftUI
import AppKit

struct WorkspaceView: View {
    let workspaceID: UUID
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var folderStats: FolderStats
    @State private var activeTab: WorkspaceTab = .overview
    private var sizeStep: Int { store.iconSizeStep }
    @State private var draftResource: WorkspaceResource?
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
        case notes = "Notes"
        case webpages = "Webpages"
    }

    private var workspace: Workspace? {
        store.workspaces.first { $0.id == workspaceID }
    }

    // Read off the main thread when the workspace's paths change, not on
    // every render: a path may sit on a slow or disconnected volume.
    @State private var loadedItems: [FileItem] = []

    private var workspaceItems: [FileItem] {
        loadedItems.filter { filter.isEmpty || $0.name.localizedCaseInsensitiveContains(filter) }
    }

    nonisolated private static func loadItems(_ paths: [String]) -> [FileItem] {
        let fm = FileManager.default
        return paths.compactMap { path -> FileItem? in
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
                kind: kind, tags: FinderTag.names(on: url),
                tagColorIndices: FinderTag.colorIndices(on: url)
            )
        }
    }

    var body: some View {
        if let ws = workspace {
            let accent = WorkspaceCover.color(ws.cover)
            let items = workspaceItems
            let folders = items.filter(\.isBrowsable)
            let images = items.filter { !$0.isBrowsable && $0.group == .images }
            let docs = items.filter { !$0.isBrowsable && $0.group != .images }
            let resources = ws.content.filter {
                filter.isEmpty || $0.title.localizedCaseInsensitiveContains(filter) ||
                $0.value.localizedCaseInsensitiveContains(filter)
            }
            let notes = resources.filter { $0.kind == .note }
            let webpages = resources.filter { $0.kind == .webpage }

            VStack(spacing: 0) {
                // Top toolbar
                HStack(spacing: 10) {
                    Text(ws.name)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Theme.text)
                    Spacer()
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
                                FolderIcon(color: accent, symbol: "square.stack.3d.up.fill", width: 64)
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
                                        L("\(folders.count) folder\(L10n.s(folders.count))"),
                                        L("\(images.count + docs.count) file\(L10n.s(images.count + docs.count))"),
                                        L("\(notes.count) notes"),
                                        L("\(webpages.count) webpages"),
                                        totalSize > 0 ? ByteCountFormatter.string(fromByteCount: totalSize, countStyle: .file) : nil,
                                        lastModified.map { L("changed \(RelativeDate.string($0))") }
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
                                        Divider()
                                        Button("Add Note…") { draftResource = WorkspaceResource(kind: .note, title: "", value: "") }
                                        Button("Add Webpage…") { draftResource = WorkspaceResource(kind: .webpage, title: "", value: "") }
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
                                                Button(L10n.ui(name)) {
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
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 20) {
                                    SectionPillTab(title: "Overview", count: items.count + resources.count, active: activeTab == .overview, color: accent) { activeTab = .overview }
                                    SectionPillTab(title: "Folders", count: folders.count, active: activeTab == .folders, color: accent) { activeTab = .folders }
                                    SectionPillTab(title: "Images", count: images.count, active: activeTab == .images, color: accent) { activeTab = .images }
                                    SectionPillTab(title: "Documents", count: docs.count, active: activeTab == .documents, color: accent) { activeTab = .documents }
                                    SectionPillTab(title: "Notes", count: notes.count, active: activeTab == .notes, color: accent) { activeTab = .notes }
                                    SectionPillTab(title: "Webpages", count: webpages.count, active: activeTab == .webpages, color: accent) { activeTab = .webpages }
                                    Spacer(minLength: 0)
                                }
                            }
                            .overlay(alignment: .bottom) {
                                Divider().overlay(Theme.hairline)
                            }

                            if ws.paths.isEmpty && ws.content.isEmpty {
                                VStack(spacing: 10) {
                                    FolderIcon(color: accent, symbol: "plus", width: 72)
                                    Text("Nothing in this workspace yet")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(Theme.text)
                                    Text("Drop files, folders or webpage links here, or use Add to create a note. Nothing moves on disk.")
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
                                    LazyVGrid(columns: [GridItem(.adaptive(minimum: [160, 180, 210, 250, 310, 370, 440][sizeStep]), spacing: 12)], spacing: 12) {
                                        ForEach(folders) { item in
                                            workspaceFolderCard(item, accent: accent, wsID: ws.id)
                                        }
                                    }
                                }

                                if (activeTab == .overview || activeTab == .images) && !images.isEmpty {
                                    SectionHeader(title: "Images", count: images.count)
                                    LazyVGrid(columns: [GridItem(.adaptive(minimum: [115, 140, 170, 220, 280, 340, 410][sizeStep]), spacing: 12)], spacing: 12) {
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
                                if (activeTab == .overview || activeTab == .notes) && !notes.isEmpty {
                                    SectionHeader(title: "Notes", count: notes.count)
                                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: 12)], spacing: 12) {
                                        ForEach(notes) { resource in resourceCard(resource, workspaceID: ws.id, accent: accent) }
                                    }
                                }
                                if (activeTab == .overview || activeTab == .webpages) && !webpages.isEmpty {
                                    SectionHeader(title: "Webpages", count: webpages.count)
                                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 255), spacing: 12)], spacing: 12) {
                                        ForEach(webpages) { resource in resourceCard(resource, workspaceID: ws.id, accent: accent) }
                                    }
                                }
                                if activeTab == .notes && notes.isEmpty {
                                    Button { draftResource = WorkspaceResource(kind: .note, title: "", value: "") } label: {
                                        Label("Add Note", systemImage: "plus")
                                    }.padding(.vertical, 12)
                                }
                                if activeTab == .webpages && webpages.isEmpty {
                                    Button { draftResource = WorkspaceResource(kind: .webpage, title: "", value: "") } label: {
                                        Label("Add Webpage", systemImage: "plus")
                                    }.padding(.vertical, 12)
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
                let added = urls.filter { store.addWorkspaceURL($0, to: ws.id) }.count
                if added > 0 { window.statusMessage = L("Added \(added) item\(L10n.s(added)) to \(ws.name)") }
                return added > 0
            }
            .sheet(item: $draftResource) { resource in
                WorkspaceResourceEditor(resource: resource) { updated in
                    guard let index = store.workspaces.firstIndex(where: { $0.id == ws.id }) else { return }
                    if let existing = store.workspaces[index].content.firstIndex(where: { $0.id == updated.id }) {
                        store.workspaces[index].content[existing] = updated
                    } else {
                        store.workspaces[index].content.append(updated)
                    }
                    activeTab = updated.kind == .note ? .notes : .webpages
                }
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
            .task(id: ws.paths) {
                let paths = ws.paths
                let items = await Task.detached(priority: .userInitiated) { Self.loadItems(paths) }.value
                if !Task.isCancelled { loadedItems = items }
            }
        } else {
            ContentUnavailableView("Workspace not found", systemImage: "questionmark.folder")
        }
    }

    private func resourceCard(_ resource: WorkspaceResource, workspaceID: UUID, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                Image(systemName: resource.kind == .note ? "note.text" : "globe")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(accent)
                    .frame(width: 36, height: 36)
                    .background(RoundedRectangle(cornerRadius: 8).fill(accent.opacity(0.13)))
                VStack(alignment: .leading, spacing: 3) {
                    Text(resource.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    if resource.kind == .webpage {
                        Text(URL(string: resource.value)?.host ?? resource.value)
                            .font(.system(size: 11)).foregroundStyle(Theme.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                HeaderButton(symbol: "pencil", title: "Edit") { draftResource = resource }
            }
            Text(resource.value)
                .font(.system(size: 12))
                .foregroundStyle(Theme.secondary)
                .lineLimit(resource.kind == .note ? 5 : 2)
                .textSelection(.enabled)
            if let details = resource.details, !details.isEmpty {
                Text(details).font(.system(size: 10)).foregroundStyle(Theme.tertiary).lineLimit(2)
            }
            Spacer(minLength: 0)
            HStack {
                Button(resource.kind == .note ? "Edit Note" : "Open Webpage") {
                    openResource(resource)
                }
                .buttonStyle(.plain)
                .foregroundStyle(accent)
                .font(.system(size: 11, weight: .semibold))
                Spacer()
                Button {
                    if let index = store.workspaces.firstIndex(where: { $0.id == workspaceID }) {
                        store.workspaces[index].content.removeAll { $0.id == resource.id }
                    }
                } label: {
                    Image(systemName: "xmark.circle")
                        .foregroundStyle(Theme.tertiary)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Remove from Workspace")
            }
        }
        .padding(12)
        .frame(minHeight: 125, alignment: .topLeading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fileOSCard()
        .contextMenu {
            Button(resource.kind == .note ? "Edit Note" : "Open Webpage") { openResource(resource) }
            Button("Edit…") { draftResource = resource }
            Button("Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(resource.value, forType: .string)
            }
            Button("Remove from Workspace") {
                if let index = store.workspaces.firstIndex(where: { $0.id == workspaceID }) {
                    store.workspaces[index].content.removeAll { $0.id == resource.id }
                }
            }
        }
    }

    private func openResource(_ resource: WorkspaceResource) {
        if resource.kind == .note { draftResource = resource }
        else if let url = URL(string: resource.value), ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
            NSWorkspace.shared.openInBackground(url)
        } else {
            window.errorMessage = L("This webpage has an invalid URL.")
        }
    }

    private func workspaceFolderCard(_ item: FileItem, accent: Color, wsID: UUID) -> some View {
        let stat = folderStats.stats[item.url]
        return HStack(spacing: 12) {
            FolderIcon(url: item.url, color: accent, symbol: stat?.symbol ?? "folder.fill", width: 46)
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
        .fileOSCard(chrome: store.showItemCards)
        .contentShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
        .task(id: item.url) { folderStats.request(item.url, automatic: true) }
        .onTapGesture(count: 2) { window.openFolder(item.url) }
        .contextMenu {
            Button("Open Folder") { window.openFolder(item.url) }
            FileShareMenuItem(urls: [item.url], title: store.t("browser.share"))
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
            Button("Peek") { window.peek(url: item.url, in: window.focusedBrowser) }
            FileShareMenuItem(urls: [item.url], title: store.t("browser.share"))
            Button("Show in Folder") {
                window.openFolder(item.url.deletingLastPathComponent())
                window.focusedBrowser.selection = [item.url]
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
        .fileOSCard(chrome: store.showItemCards)
        .contentShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
        .onTapGesture(count: 2) { window.open([item.url]) }
        .contextMenu {
            Button("Open") { window.open([item.url]) }
            Button("Peek") { window.peek(url: item.url, in: window.focusedBrowser) }
            FileShareMenuItem(urls: [item.url], title: store.t("browser.share"))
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
        panel.prompt = L("Add")
        guard panel.runModal() == .OK,
              let idx = store.workspaces.firstIndex(where: { $0.id == id }) else { return }
        for url in panel.urls where !store.workspaces[idx].paths.contains(url.path) {
            store.workspaces[idx].paths.append(url.path)
        }
    }
}

private struct WorkspaceResourceEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var resource: WorkspaceResource
    let save: (WorkspaceResource) -> Void

    private var validatedURL: URL? {
        let trimmed = resource.value.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidate = trimmed.contains("://") ? trimmed : "https://" + trimmed
        guard let url = URL(string: candidate), ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              let host = url.host, !host.isEmpty else { return nil }
        return url
    }

    private var canSave: Bool {
        if resource.kind == .note {
            return !resource.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                   !resource.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return validatedURL != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(resource.kind == .note ? "Workspace Note" : "Workspace Webpage")
                .font(.system(size: 18, weight: .semibold))
            TextField("Title", text: $resource.title)
                .textFieldStyle(.roundedBorder)
            if resource.kind == .note {
                TextEditor(text: $resource.value)
                    .font(.system(size: 13))
                    .frame(minHeight: 180)
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.stroke))
            } else {
                TextField("https://example.com", text: $resource.value)
                    .textFieldStyle(.roundedBorder)
                if !resource.value.isEmpty && validatedURL == nil {
                    Text("Enter a valid webpage URL.").font(.caption).foregroundStyle(Theme.red)
                }
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    var updated = resource
                    updated.title = updated.title.trimmingCharacters(in: .whitespacesAndNewlines)
                    if let url = validatedURL, updated.kind == .webpage {
                        updated.value = url.absoluteString
                        if updated.title.isEmpty { updated.title = url.host ?? L("Webpage") }
                    } else if updated.title.isEmpty {
                        updated.title = updated.value.split(separator: "\n").first.map { String($0.prefix(65)) } ?? L("Note")
                    }
                    save(updated)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!canSave)
            }
        }
        .padding(20)
        .frame(width: 440)
    }
}
