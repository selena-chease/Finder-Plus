import SwiftUI
import AppKit
import CryptoKit

// MARK: - Reading and changing file attributes

enum FileAccess: Int, CaseIterable, Identifiable {
    case none, read, write, readWrite

    var id: Int { rawValue }
    var label: String {
        switch self {
        case .none: return "No access"
        case .read: return "Read only"
        case .write: return "Write only"
        case .readWrite: return "Read & Write"
        }
    }

    /// From the three permission bits of one class of users.
    init(bits: UInt16) {
        switch (bits & 4 != 0, bits & 2 != 0) {
        case (false, false): self = .none
        case (true, false): self = .read
        case (false, true): self = .write
        case (true, true): self = .readWrite
        }
    }

    /// Folders need the execute bit to be opened. A file keeps the one it has,
    /// so changing access never turns a document into a program or back.
    func bits(replacing old: UInt16, folder: Bool) -> UInt16 {
        let rw: UInt16 = [.none: 0, .read: 4, .write: 2, .readWrite: 6][self]!
        return rw | (folder ? (self == .none ? 0 : 1) : old & 1)
    }
}

enum AccessClass: Int, CaseIterable, Identifiable {
    case owner, group, everyone
    var id: Int { rawValue }
    var shift: UInt16 { UInt16(6 - rawValue * 3) }
}

struct FileInfo {
    var size: Int64 = 0
    var itemCount = 0
    var kinds: Set<String> = []
    var created: Date?
    var modified: Date?
    var opened: Date?
    var tags: [String] = []
    /// Nil when the items differ.
    var locked: Bool?
    var access: [AccessClass: FileAccess] = [:]
    var owner = ""
    var group = ""
    /// Only an item's owner may change its lock and permissions.
    var canChange = false
    var hasFolder = false

    /// Everything except the size, which can take long for folders.
    static func read(_ urls: [URL]) -> FileInfo {
        var info = FileInfo()
        var locks = Set<Bool>(), modes: [AccessClass: Set<FileAccess>] = [:]
        var owners = Set<String>(), groups = Set<String>()
        let keys: Set<URLResourceKey> = [.creationDateKey, .contentModificationDateKey, .contentAccessDateKey,
                                         .localizedTypeDescriptionKey, .isUserImmutableKey]
        info.canChange = !urls.isEmpty
        for url in urls {
            var fresh = url
            fresh.removeAllCachedResourceValues()
            guard let rv = try? fresh.resourceValues(forKeys: keys),
                  let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else { info.canChange = false; continue }
            if let kind = rv.localizedTypeDescription { info.kinds.insert(kind) }
            locks.insert(rv.isUserImmutable ?? false)
            let mode = (attributes[.posixPermissions] as? NSNumber)?.uint16Value ?? 0
            for who in AccessClass.allCases { modes[who, default: []].insert(FileAccess(bits: mode >> who.shift)) }
            owners.insert(attributes[.ownerAccountName] as? String ?? "—")
            groups.insert(attributes[.groupOwnerAccountName] as? String ?? "—")
            if (attributes[.ownerAccountID] as? NSNumber)?.uint32Value != getuid() { info.canChange = false }
            if FileOps.isPlainFolder(url) { info.hasFolder = true }
            if urls.count == 1 {
                info.created = rv.creationDate
                info.modified = rv.contentModificationDate
                info.opened = rv.contentAccessDate
                info.tags = FinderTag.definitions(on: url).map(\.name)
            }
        }
        info.locked = locks.count == 1 ? locks.first : nil
        for (who, found) in modes where found.count == 1 { info.access[who] = found.first }
        info.owner = owners.count == 1 ? owners.first! : ""
        info.group = groups.count == 1 ? groups.first! : ""
        return info
    }

    /// Combined size and number of items, counting what folders contain.
    static func measure(_ urls: [URL]) -> (size: Int64, count: Int)? {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey]
        var size: Int64 = 0, count = 0
        func add(_ url: URL) {
            count += 1
            guard let rv = try? url.resourceValues(forKeys: keys), rv.isRegularFile == true else { return }
            size += Int64(rv.fileSize ?? 0)
        }
        for url in urls {
            add(url)
            for case let child as URL in contents(of: url, keys: Array(keys)) {
                guard !Task.isCancelled else { return nil }
                add(child)
            }
        }
        return (size, count)
    }

    static func contents(of url: URL, keys: [URLResourceKey] = []) -> AnyIterator<Any> {
        let rv = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard rv?.isDirectory == true, rv?.isSymbolicLink != true,
              let walk = FileManager.default.enumerator(at: url, includingPropertiesForKeys: keys, options: [], errorHandler: { _, _ in true })
        else { return AnyIterator { nil } }
        return AnyIterator { walk.nextObject() }
    }

    static func setLocked(_ locked: Bool, on urls: [URL]) throws {
        for url in urls {
            var url = url
            var values = URLResourceValues()
            values.isUserImmutable = locked
            try url.setResourceValues(values)
        }
    }

    /// Everything inside the folders that a recursive change would touch.
    static func enclosedItems(_ urls: [URL]) -> [URL] {
        urls.flatMap { url in contents(of: url).compactMap { $0 as? URL } }
    }

    /// Changes access for one class of users. Links are left alone: a change
    /// would reach the item they point to.
    static func setAccess(_ access: FileAccess, for who: AccessClass, on urls: [URL]) throws {
        // Deepest first, so a folder is still open while its contents change.
        for url in urls.reversed() {
            var info = stat()
            guard lstat(url.path, &info) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            let type = info.st_mode & S_IFMT
            if type == S_IFLNK { continue }
            let old = info.st_mode & 0o7777
            let bits = access.bits(replacing: (old >> who.shift) & 7, folder: type == S_IFDIR)
            let mode = (old & ~(7 << who.shift)) | (bits << who.shift)
            if mode != old, chmod(url.path, mode) != 0 { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        }
    }

    static func sha256(_ url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var digest = SHA256()
        while let chunk = try handle.read(upToCount: 1024 * 1024), !chunk.isEmpty {
            try Task.checkCancellation()
            digest.update(data: chunk)
        }
        return digest.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - Get Info

/// Finder's own Get Info window, opened through the service Finder offers to
/// other apps. Unlike AppleScript, it needs no permission to control Finder.
@MainActor
enum FinderInfo {
    /// Finder opens a window for each item, however many there are.
    static let limit = 10

    /// Whether Finder took the request. Replaced in tests.
    static var show: ([URL]) -> Bool = { urls in
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.clearContents()
        // The service reports success even for a pasteboard without files, and relative URLs aren't written.
        guard !urls.isEmpty, board.writeObjects(urls.map { $0.absoluteURL as NSURL }) else { return false }
        return NSPerformService("Finder/Show Info", board)
    }
}

struct FileInfoSheet: View {
    let urls: [URL]
    @EnvironmentObject var window: WindowState
    @Environment(\.dismiss) private var dismiss
    @State private var info: FileInfo?
    @State private var measured: (size: Int64, count: Int)?
    @State private var space: DiskSpace?
    @State private var apps: [URL] = []
    @State private var defaultApp: URL?
    @State private var checksum: String?
    @State private var hashing: Task<Void, Never>?
    @State private var problem: String?
    @State private var enclosed: PendingChange?

    private struct PendingChange {
        let items: [URL]
        let access: [AccessClass: FileAccess]
    }

    private var single: URL? { urls.count == 1 ? urls.first : nil }
    /// A drive reports its own space; adding up every file on it takes minutes.
    private var isDrive: Bool { single.flatMap { window.store?.isDriveRoot($0) } == true }
    private var isSingleFile: Bool { single != nil && info?.hasFolder == false && single?.hasDirectoryPath == false }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                if let single {
                    AsyncFileIcon(url: single, size: 44)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 44, height: 44)
                } else {
                    Image(nsImage: NSWorkspace.shared.icon(for: .item))
                        .resizable().frame(width: 44, height: 44)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(single?.displayName ?? L("\(urls.count) items"))
                        .font(.system(size: 15, weight: .bold)).lineLimit(2).textSelection(.enabled)
                    Text(info.map { $0.kinds.sorted().prefix(3).joined(separator: ", ") } ?? " ")
                        .font(.system(size: 11.5)).foregroundStyle(Theme.secondary).lineLimit(1)
                }
            }
            Divider()
            Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 7) {
                if isDrive {
                    if let space, space.total > 0 {
                        row("Capacity") { Text(Formatters.amount(space.total)) }
                        row("Free") { Text(Formatters.amount(space.free)) }
                    }
                } else {
                    row("Size") {
                        Text(measured.map(sizeText) ?? L("Calculating…"))
                    }
                }
                if !isDrive, let first = urls.first { row("Where") { Text(first.deletingLastPathComponent().path).textSelection(.enabled).lineLimit(2).truncationMode(.middle) } }
                if let created = info?.created { row("Created") { Text(date(created)) } }
                if let modified = info?.modified { row("Modified") { Text(date(modified)) } }
                if let opened = info?.opened { row("Last opened") { Text(date(opened)) } }
                if let tags = info?.tags, !tags.isEmpty { row("Tags") { Text(tags.joined(separator: ", ")) } }
                if isSingleFile { row("SHA-256") { checksumView } }
                if isSingleFile, !apps.isEmpty { row("Opens with") { appPicker } }
            }
            if let info {
                Divider()
                Toggle(isOn: Binding(get: { info.locked ?? false }, set: setLocked)) {
                    Text(info.locked == nil ? "Locked (some items)" : "Locked")
                }
                .disabled(!info.canChange)
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 7) {
                    accessRow(.owner, info.owner, info)
                    accessRow(.group, info.group, info)
                    accessRow(.everyone, L("everyone"), info)
                }
                if !info.canChange {
                    note("Only the owner of an item can change its lock and permissions.")
                } else if info.locked != false {
                    note("Unlock to change the permissions.")
                } else if info.hasFolder {
                    Button("Apply Permissions to Enclosed Items…") { reviewEnclosed(info) }
                        .disabled(info.access.count < 3)
                }
            }
            if let problem { Text(problem).font(.system(size: 11)).foregroundStyle(Theme.redText).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .font(.system(size: 12))
        .padding(20)
        .frame(width: 440)
        .task { await load() }
        .onDisappear { hashing?.cancel() }
        .confirmationDialog("Change permissions of \(enclosed?.items.count ?? 0) enclosed items?", isPresented: Binding(
            get: { enclosed != nil }, set: { if !$0 { enclosed = nil } }
        ), presenting: enclosed) { change in
            Button("Change Permissions") { applyEnclosed(change) }
            Button("Cancel", role: .cancel) {}
        } message: { change in
            Text(AccessClass.allCases.compactMap { who in
                change.access[who].map { "\(name(of: who)): \(L10n.ui($0.label))" }
            }.joined(separator: "\n") + "\n" + L("This can’t be undone."))
        }
    }

    private func sizeText(_ measured: (size: Int64, count: Int)) -> String {
        let parts = [
            measured.size > 0 ? Formatters.exact(measured.size) : nil,
            measured.count > 1 ? L("\(measured.count) items") : nil,
        ].compactMap { $0 }
        return parts.isEmpty ? "—" : parts.joined(separator: " · ")
    }

    private func row<Content: View>(_ label: String, @ViewBuilder _ value: () -> Content) -> some View {
        GridRow {
            Text(L10n.ui(label)).foregroundStyle(Theme.secondary).gridColumnAlignment(.trailing)
            value().frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.system(size: 11)).foregroundStyle(Theme.secondary)
    }

    private func date(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .long, time: .shortened, locale: L10n.locale))
    }

    private func name(of who: AccessClass) -> String {
        switch who {
        case .owner: return info?.owner ?? ""
        case .group: return info?.group ?? ""
        case .everyone: return L("everyone")
        }
    }

    private func accessRow(_ who: AccessClass, _ name: String, _ info: FileInfo) -> some View {
        GridRow {
            Text(name.isEmpty ? L("Various") : name).lineLimit(1).frame(width: 130, alignment: .leading)
            Picker("", selection: Binding(get: { info.access[who] }, set: { if let value = $0 { setAccess(value, for: who) } })) {
                if info.access[who] == nil { Text("Various").tag(FileAccess?.none) }
                ForEach(FileAccess.allCases) { Text(L10n.ui($0.label)).tag(FileAccess?.some($0)) }
            }
            .labelsHidden().frame(width: 170)
            .accessibilityLabel(name)
            .disabled(!info.canChange || info.locked != false)
        }
    }

    @ViewBuilder private var checksumView: some View {
        if let checksum {
            Text(checksum).font(.system(size: 10.5, design: .monospaced)).textSelection(.enabled)
        } else if hashing != nil {
            ProgressView().controlSize(.small)
        } else {
            Button("Calculate", action: calculateChecksum).controlSize(.small)
        }
    }

    private var appPicker: some View {
        VStack(alignment: .leading, spacing: 5) {
            Picker("", selection: Binding(get: { defaultApp }, set: { if let app = $0 { setApp(app, forAll: false) } })) {
                ForEach(apps, id: \.self) { Text($0.deletingPathExtension().lastPathComponent).tag(URL?.some($0)) }
            }
            .labelsHidden().frame(maxWidth: 220)
            Button("Use for All Files of This Kind") { if let defaultApp { setApp(defaultApp, forAll: true) } }
                .controlSize(.small)
        }
    }

    // MARK: Actions

    private func load() async {
        await refresh()
        if let single {
            let current = NSWorkspace.shared.urlForApplication(toOpen: single)
            var found = NSWorkspace.shared.urlsForApplications(toOpen: single)
            if let current, !found.contains(current) { found.insert(current, at: 0) }
            apps = found
            defaultApp = current
        }
        if isDrive, let single {
            space = await Task.detached(priority: .userInitiated) { DiskSpace.measure(single) }.value
            return
        }
        let urls = urls
        let work = Task.detached(priority: .utility) { FileInfo.measure(urls) }
        measured = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
    }

    private func refresh() async {
        let urls = urls
        info = await Task.detached(priority: .userInitiated) { FileInfo.read(urls) }.value
    }

    /// Runs a change off the main thread, then shows what the disk really holds.
    private func change(_ work: @escaping @Sendable () throws -> Void) {
        problem = nil
        Task {
            do { try await Task.detached(priority: .userInitiated, operation: work).value }
            catch { problem = error.localizedDescription }
            await refresh()
        }
    }

    private func setLocked(_ locked: Bool) {
        let urls = urls
        change { try FileInfo.setLocked(locked, on: urls) }
    }

    private func setAccess(_ access: FileAccess, for who: AccessClass) {
        let urls = urls
        change { try FileInfo.setAccess(access, for: who, on: urls) }
    }

    private func reviewEnclosed(_ info: FileInfo) {
        let urls = urls
        Task {
            let items = await Task.detached(priority: .userInitiated) { FileInfo.enclosedItems(urls) }.value
            if items.isEmpty { problem = L("The folder is empty.") } else { enclosed = PendingChange(items: items, access: info.access) }
        }
    }

    private func applyEnclosed(_ pending: PendingChange) {
        change { for (who, access) in pending.access { try FileInfo.setAccess(access, for: who, on: pending.items) } }
    }

    private func calculateChecksum() {
        guard let single else { return }
        hashing = Task {
            let work = Task.detached(priority: .userInitiated) { try FileInfo.sha256(single) }
            do { checksum = try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() } }
            catch { if !(error is CancellationError) { problem = error.localizedDescription } }
            hashing = nil
        }
    }

    private func setApp(_ app: URL, forAll: Bool) {
        guard let single else { return }
        problem = nil
        Task {
            do {
                if forAll { try await NSWorkspace.shared.setDefaultApplication(at: app, toOpenContentTypeOfFileAt: single) }
                else { try await NSWorkspace.shared.setDefaultApplication(at: app, toOpenFileAt: single) }
            } catch { problem = error.localizedDescription }
            defaultApp = NSWorkspace.shared.urlForApplication(toOpen: single)
        }
    }
}

// MARK: - Archive contents

struct ArchiveContentsSheet: View {
    let url: URL
    @EnvironmentObject var window: WindowState
    @Environment(\.dismiss) private var dismiss
    @State private var entries: [String]?
    @State private var problem: String?
    @State private var filter = ""
    nonisolated private static let limit = 20_000

    private var shown: [String] {
        let term = filter.trimmingCharacters(in: .whitespaces)
        return (entries ?? []).filter { term.isEmpty || $0.localizedCaseInsensitiveContains(term) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(url.lastPathComponent).font(.headline).lineLimit(1).truncationMode(.middle)
            TextField("Filter", text: $filter).textFieldStyle(.roundedBorder)
            Group {
                if let problem { Text(problem).foregroundStyle(Theme.secondary) }
                else if entries == nil { ProgressView().controlSize(.small) }
                else {
                    List(Array(shown.enumerated()), id: \.offset) { _, path in
                        Label(path, systemImage: path.hasSuffix("/") ? "folder" : "doc")
                            .font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack {
                if let entries {
                    Text(entries.count >= Self.limit ? L("First \(entries.count) items") : L("\(entries.count) items"))
                        .font(.system(size: 11)).foregroundStyle(Theme.secondary)
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Extract") { dismiss(); window.extract([url]) }
                    .keyboardShortcut(.defaultAction).disabled(entries == nil)
            }
        }
        .padding(20)
        .frame(width: 520, height: 440)
        .task {
            let url = url
            do { entries = try await Task.detached(priority: .userInitiated) { try FileOps.archiveContents(url, limit: Self.limit) }.value }
            catch { problem = error.localizedDescription }
        }
    }
}
