import SwiftUI
import CryptoKit
import PDFKit

enum VaultKind: String, Codable, CaseIterable {
    case file = "File", note = "Note", login = "Login", key = "API key", passport = "Passport", identity = "ID card", card = "Payment card"
    var fields: [String] {
        switch self {
        case .file, .note: return []
        case .login: return ["Website", "Username", "Password"]
        case .key: return ["Secret"]
        case .passport, .identity: return ["Full name", "Number", "Country"]
        case .card: return ["Cardholder", "Card number", "Security code"]
        }
    }
    /// The raw value is stored; this is the name shown. The menu's "File" is another word in some languages.
    var label: String { self == .file ? L10n.t("vault.file", language: L10n.active) : L10n.ui(rawValue) }
    var symbol: String {
        switch self {
        case .file: return "doc.fill"
        case .note: return "note.text"
        case .login: return "person.badge.key.fill"
        case .key: return "key.fill"
        case .passport, .identity: return "person.text.rectangle.fill"
        case .card: return "creditcard.fill"
        }
    }
}

struct VaultEntry: Codable, Identifiable {
    var id = UUID()
    var kind: VaultKind
    var title = ""
    var folder = ""
    var tags = ""
    var fields: [String:String] = [:]
    var notes = ""
    var expiry: Date?
    var attachment: Data?
    var filename: String?
    var starred = false
    var due: Bool { expiry.map { $0 < Date().addingTimeInterval(30 * 86400) } ?? false }
    func matches(_ text: String) -> Bool {
        text.isEmpty || [title, folder, tags, kind.rawValue].contains { $0.localizedCaseInsensitiveContains(text) }
    }
}

enum VaultDisk {
    static let url = ProtectionKeyStore.standard.recordURL.deletingLastPathComponent().appendingPathComponent("collections.fpvault")
    static let limit = 64 * 1024 * 1024
    static let header = Data("Finder Plus Collections v1".utf8)
    static func key(_ master: SymmetricKey) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: master, info: header, outputByteCount: 32)
    }
    static func seal(_ entries: [VaultEntry], key: SymmetricKey) throws -> Data {
        guard entries.reduce(0, { $0 + ($1.attachment?.count ?? 0) }) <= limit else { throw tooLarge }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let plain = try encoder.encode(entries)
        guard plain.count <= limit, let box = try AES.GCM.seal(plain, using: key, authenticating: header).combined else { throw tooLarge }
        return header + box
    }
    static var tooLarge: ProtectionError { .io(L("Each collection supports up to 64 MiB total, including metadata.")) }
    static func open(_ data: Data, key: SymmetricKey) throws -> [VaultEntry] {
        guard data.starts(with: header), data.count <= limit + header.count + 28 else { throw ProtectionError.invalidArchive }
        let box = try AES.GCM.SealedBox(combined: data.dropFirst(header.count))
        let plain = try AES.GCM.open(box, using: key, authenticating: header)
        return try PropertyListDecoder().decode([VaultEntry].self, from: plain)
    }
    static func read(_ file: URL, max: Int = limit) throws -> Data {
        let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else { throw ProtectionError.io(L("Choose regular files only.")) }
        guard let size = values.fileSize, size <= max else { throw tooLarge }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: max + 1) ?? Data()
        guard data.count == size else { throw ProtectionError.changedSource }
        return data
    }
}

@MainActor
final class VaultSession: ObservableObject {
    @Published private(set) var entries = [VaultEntry]()
    @Published private(set) var unlocked = false
    @Published var error: String?
    @Published var busy = false
    private var key: SymmetricKey?
    private var generation = UUID()
    private var clipboardChange: Int?
    private var activity = Date()
    private var monitor: Any?
    let collection: FileCollection
    private var revision: SHA256.Digest?
    private var saved = [VaultEntry]()
    private var writing: Task<SHA256.Digest, Error>?
    init(collection: FileCollection) { self.collection = collection }

    func unlock(_ password: String) {
        guard !busy else { return }
        busy = true
        let token = generation
        Task { [self] in
            do {
                _ = await writing?.result
                writing = nil
                let item = collection
                let (secret, items, digest) = try await Task.detached {
                    let key = item.encrypted ? try VaultDisk.key(ProtectionKeyStore.standard.unlock(password: password)) : nil
                    guard FileManager.default.fileExists(atPath: item.url.path) else {
                        return (key, [VaultEntry](), Optional<SHA256.Digest>.none)
                    }
                    let data = try VaultDisk.read(item.url, max: VaultDisk.limit + 128)
                    return (key, try item.decode(data, key: key), SHA256.hash(data: data))
                }.value
                guard token == generation else { return }
                revision = digest
                key = secret
                entries = items
                saved = items
                unlocked = true
                guard collection.encrypted else { busy = false; return }
                activity = Date()
                monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .scrollWheel]) { [weak self] event in
                    self?.activity = Date()
                    return event
                }
            } catch { if token == generation { self.error = error.localizedDescription } }
            if token == generation { busy = false }
        }
    }
    func checkIdle(_ minutes: Int) {
        if collection.encrypted && unlocked && Date().timeIntervalSince(activity) >= Double(minutes * 60) { lock() }
    }
    func lock() {
        generation = UUID()
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        revision = nil
        clearClipboard()
        key = nil
        entries = []
        saved = []
        unlocked = false
        busy = false
        error = nil
    }
    func copy(_ value: String, seconds: Int) {
        let board = NSPasteboard.general
        board.clearContents()
        board.setData(Data(), forType: .init("org.nspasteboard.ConcealedType"))
        board.setString(value, forType: .string)
        let change = board.changeCount
        clipboardChange = change
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(seconds)) { [weak self] in
            if self?.clipboardChange == change { self?.clearClipboard() }
        }
    }
    private func clearClipboard() {
        if let clipboardChange, NSPasteboard.general.changeCount == clipboardChange { NSPasteboard.general.clearContents() }
        clipboardChange = nil
    }
    /// Encrypts and writes the collection off the main thread: it can hold 64 MiB.
    /// The edit shows at once. Writes run in order, each on top of the one before,
    /// and a failed one brings back what is on disk.
    func commit(_ items: [VaultEntry]) async throws {
        guard unlocked else { throw ProtectionError.noMaster }
        let token = generation
        let collection = collection, key = key, known = revision, earlier = writing
        let write = Task.detached(priority: .userInitiated) { () throws -> SHA256.Digest in
            var revision = known
            if let earlier, let digest = try? await earlier.value { revision = digest }
            let url = collection.url
            let data = try collection.encode(items, key: key)
            let fm = FileManager.default
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
            if let revision {
                guard fm.fileExists(atPath: url.path),
                      SHA256.hash(data: try VaultDisk.read(url, max: VaultDisk.limit + 128)) == revision else {
                    throw ProtectionError.io(L("This collection changed elsewhere. Reopen it before editing."))
                }
            }
            try ProtectionKeyStore.secureWrite(data, to: url, replace: revision != nil)
            return SHA256.hash(data: data)
        }
        writing = write
        entries = items
        do {
            let digest = try await write.value
            // Locked meanwhile: the file is saved, but nothing stays in memory.
            guard token == generation else { return }
            revision = digest
            saved = items
        } catch {
            if token == generation, writing == write { entries = saved }
            throw error
        }
    }

    /// Lets a save that is under way finish before the app quits.
    func finishWriting() {
        guard let writing else { return }
        let done = DispatchSemaphore(value: 0)
        Task.detached { _ = await writing.result; done.signal() }
        _ = done.wait(timeout: .now() + 10)
    }

    func add(_ urls: [URL]) {
        guard unlocked, !busy else { return }
        busy = true
        let token = generation
        var remaining = VaultDisk.limit - entries.reduce(0) { $0 + ($1.attachment?.count ?? 0) }
        Task {
            defer { if token == generation { busy = false } }
            do {
                var added = [VaultEntry]()
                for url in urls {
                    let maximum = remaining
                    let bytes = try await Task.detached { try VaultDisk.read(url, max: maximum) }.value
                    guard token == generation else { return }
                    remaining -= bytes.count
                    added.append(VaultEntry(kind: .file, title: url.lastPathComponent, attachment: bytes, filename: url.lastPathComponent))
                }
                try await commit(entries + added)
            } catch { if token == generation { self.error = error.localizedDescription } }
        }
    }
    func backup() {
        guard unlocked else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = collection.encrypted ? "Collection.fpvault" : "Collection.fpcollection"
        guard panel.runModal() == .OK, let url = panel.url, unlocked else { return }
        let collection = collection, entries = entries, key = key
        Task {
            do {
                try await Task.detached {
                    try ProtectionKeyStore.secureWrite(collection.encode(entries, key: key), to: url,
                                                       replace: FileManager.default.fileExists(atPath: url.path))
                }.value
            } catch { self.error = error.localizedDescription }
        }
    }
    func restore() {
        guard unlocked else { return }
        let panel = NSOpenPanel()
        guard panel.runModal() == .OK, let url = panel.url, unlocked else { return }
        let collection = collection, key = key
        Task {
          do {
            let restored = try await Task.detached {
                try collection.decode(VaultDisk.read(url, max: VaultDisk.limit + 128), key: key)
            }.value
            var seen = Set(entries.map(\.id))
            try await commit(entries + restored.filter { seen.insert($0.id).inserted })
          } catch { self.error = collection.encrypted ? "Choose an encrypted backup made with this master key." : "Choose an unencrypted .fpcollection backup." }
        }
    }
}

struct CollectionsVaultView: View {
    let collection: FileCollection
    @StateObject private var vault: VaultSession
    init(collection: FileCollection) {
        self.collection = collection
        _vault = StateObject(wrappedValue: VaultSession(collection: collection))
    }
    @ObservedObject private var protection = ProtectionController.shared
    @State private var password = ""
    @AppStorage("vaultIdleMinutes") private var idle = 5
    @AppStorage("vaultClipboardSeconds") private var seconds = 30
    @State private var setup = false

    var body: some View {
        Group {
            if vault.unlocked {
                VaultLibrary(vault: vault, idle: $idle, seconds: $seconds, collection: collection)
            } else if !collection.encrypted {
                if vault.busy { ProgressView() }
                else { Button("Open Collection") { vault.unlock("") } }
            } else {
                VStack(spacing: 17) {
                    Image(systemName: "lock.rectangle.stack.fill")
                        .font(.system(size: 44)).foregroundStyle(Theme.accentText)
                        .frame(width: 92, height: 92).background(Theme.accentSoft, in: Circle())
                    Text(L10n.ui(collection.name)).lineLimit(1).font(.largeTitle.bold())
                    Text("Encrypted files, notes and personal records on this Mac.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Theme.secondary)
                    if protection.configured {
                        SecureField("Master password", text: $password)
                            .textFieldStyle(.roundedBorder).controlSize(.large).onSubmit(unlock)
                        Button("Unlock Vault", action: unlock).buttonStyle(.borderedProminent)
                            .controlSize(.large).disabled(password.isEmpty || vault.busy)
                        if vault.busy { ProgressView().controlSize(.small) }
                    } else {
                        Button("Set Up Master Password") { setup = true }.buttonStyle(.borderedProminent)
                            .controlSize(.large)
                    }
                    Text("Keep a backup of your recovery record in Settings → Protection. Restoring it also requires your password.")
                        .font(.caption).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
                }
                .frame(width: 340).padding(36).fileOSCard()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.windowBG)
        .sheet(isPresented: $setup) {
            VStack { ScrollView { ProtectionSettingsTab().padding(20) }; Button("Done") { setup = false } }.padding().frame(width: 520, height: 510)
        }
        .alert(L10n.ui(collection.name), isPresented: Binding(get: { vault.error != nil }, set: { if !$0 { vault.error = nil } })) {
            Button("OK") { vault.error = nil }
        } message: { Text(L10n.ui(vault.error ?? "")) }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in vault.checkIdle(idle) }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.willSleepNotification)) { _ in lock() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.screensDidSleepNotification)) { _ in lock() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didHideNotification)) { _ in lock() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in vault.finishWriting(); lock() }
        .onReceive(DistributedNotificationCenter.default().publisher(for: Notification.Name("com.apple.screenIsLocked"))) { _ in lock() }
        .onAppear { if !collection.encrypted { vault.unlock("") } }
        .onDisappear { password = ""; vault.lock() }
    }
    private func lock() { password = ""; if collection.encrypted { vault.lock() } }
    private func unlock() {
        guard !password.isEmpty else { return }
        vault.unlock(password)
        password = ""
    }
}

private struct VaultLibrary: View {
    @ObservedObject var vault: VaultSession
    @Binding var idle: Int
    @Binding var seconds: Int
    let collection: FileCollection
    @State private var query = ""
    @State private var filter = "All"
    @State private var folder = ""
    @State private var selected: UUID?
    @State private var draft: VaultEntry?
    @State private var deleting: VaultEntry?
    @State private var targeted = false
    @State private var reveal = false
    @State private var copied = false
    @State private var copyID = UUID()
    @State private var drag = ReorderDrag()

    private var visible: [VaultEntry] {
        vault.entries.filter { item in
            item.matches(query) && (folder.isEmpty || item.folder == folder) &&
            (filter == "All" || (filter == "Favorites" && item.starred) ||
             (filter == "Expiring" && item.due) || item.kind.rawValue == filter)
        }
    }

    var body: some View {
        VStack(spacing: 15) {
            HStack(spacing: 12) {
                Image(systemName: collection.encrypted ? "lock.open.fill" : "square.stack.3d.up").foregroundStyle(Theme.accentText).font(.title2)
                VStack(alignment: .leading) {
                    Text(L10n.ui(collection.name)).lineLimit(1).font(.title2.bold())
                    Text(collection.encrypted ? "\(vault.entries.count) items · Encrypted · Locks after \(idle) min idle" : "\(vault.entries.count) items · Unencrypted").font(.caption).foregroundStyle(Theme.secondary)
                }
                Spacer()
                Button("Import…", action: choose)
                Menu("New") {
                    ForEach(VaultKind.allCases.filter { $0 != .file }, id: \.self) { kind in
                        Button(kind.label) { draft = VaultEntry(kind: kind, folder: folder) }
                    }
                }.fixedSize()
                Menu {
                    Button(collection.encrypted ? "Back Up Encrypted Collection…" : "Back Up Unencrypted Collection…") { vault.backup() }
                    Button("Restore Missing Items…") { vault.restore() }
                    if collection.encrypted {
                    Picker("Idle lock", selection: $idle) {
                        ForEach([1, 5, 15, 30], id: \.self) { Text("\($0) minutes").tag($0) }
                    }
                    }
                    Picker("Clear clipboard", selection: $seconds) {
                        ForEach([15, 30, 60, 120], id: \.self) { Text("\($0) seconds").tag($0) }
                    }
                } label: { Image(systemName: "gearshape") }.fixedSize().help("Backup and security")
                if collection.encrypted {
                Button { vault.lock() } label: { Label("Lock", systemImage: "lock.fill") }
                    .buttonStyle(.borderedProminent).keyboardShortcut("l", modifiers: [.control, .command, .shift])
                }
            }
            HStack {
                TextField("Search names, folders and tags", text: $query).textFieldStyle(.roundedBorder)
                Picker("", selection: $filter) {
                    ForEach(["All", "Favorites", "Expiring"] + VaultKind.allCases.map(\.rawValue), id: \.self) { Text(VaultKind(rawValue: $0)?.label ?? L10n.ui($0)).tag($0) }
                }.labelsHidden().frame(width: 132)
                Picker("", selection: $folder) {
                    Text("All folders").tag("")
                    ForEach(Set(vault.entries.map(\.folder)).sorted().filter { !$0.isEmpty }, id: \.self) { Text($0).tag($0) }
                }.labelsHidden().frame(width: 140)
            }
            if vault.busy { ProgressView().controlSize(.small) }
            if visible.isEmpty {
                ContentUnavailableView {
                    Label(vault.entries.isEmpty ? "This collection is empty" : "No matches", systemImage: "tray.and.arrow.down")
                } description: {
                    Text(vault.entries.isEmpty ? "Drop files here or create a record." : "Try another search or filter.")
                } actions: {
                    if vault.entries.isEmpty { Button("Import Files…", action: choose) }
                    else { Button("Clear Filters") { query = ""; folder = ""; filter = "All" } }
                }.frame(maxWidth: .infinity, maxHeight: .infinity).fileOSCard()
            } else {
                HSplitView {
                    ScrollView {
                        LazyVStack(spacing: 5) {
                            let shown = visible.map(\.id.uuidString)
                            ForEach(visible) { item in
                                Button { selected = item.id } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: item.kind.symbol).foregroundStyle(Theme.accentText)
                                            .frame(width: 34, height: 34).background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 9))
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(item.title).fontWeight(.medium).lineLimit(1)
                                            Text(item.folder.isEmpty ? item.kind.label : item.folder).font(.caption).foregroundStyle(Theme.secondary)
                                        }
                                        Spacer()
                                        if item.due { Image(systemName: "clock.badge.exclamationmark").foregroundStyle(Theme.orangeText) }
                                        if item.starred { Image(systemName: "star.fill").foregroundStyle(Theme.yellow) }
                                    }.padding(9).background((selected ?? visible.first?.id) == item.id ? Theme.accentSoft : Color.clear, in: RoundedRectangle(cornerRadius: 10)).contentShape(Rectangle())
                                }.buttonStyle(.plain)
                                .reorderable(item.id.uuidString, in: shown, axis: .vertical, spacing: 5, drag: $drag, onMove: move)
                            }
                        }.padding(6)
                    }.frame(minWidth: 200, idealWidth: 265, maxWidth: 350).fileOSCard()
                    if let item = visible.first(where: { $0.id == selected }) ?? visible.first {
                        detail(item).id(item.id).frame(minWidth: 300, maxWidth: .infinity, maxHeight: .infinity).fileOSCard()
                    }
                }
                .focusable().focusEffectDisabled()
                .onKeyPress(.leftArrow) { step(-1); return .handled }
                .onKeyPress(.rightArrow) { step(1); return .handled }
            }
            HStack {
                Text("Imports keep originals. Exports are unencrypted.").foregroundStyle(Theme.secondary)
                Spacer()
                let used = Int64(vault.entries.reduce(0) { $0 + ($1.attachment?.count ?? 0) })
                Text(used > 0 ? "\(Formatters.amount(used)) in files · 64 MiB collection limit" : "64 MiB collection limit")
            }.font(.caption)
        }
        .padding(22)
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(targeted ? Theme.accent : .clear, lineWidth: 2).padding(8).allowsHitTesting(false))
        .dropDestination(for: URL.self) { urls, _ in
            guard !vault.busy, urls.allSatisfy(\.isFileURL) else { return false }
            vault.add(urls); return true
        } isTargeted: { targeted = $0 }
        .onChange(of: selected) { _,_ in reveal = false; copied = false }
        .onChange(of: visible.map(\.id)) { _, ids in
            if !ids.contains(where: { $0 == selected }) { selected = ids.first }
            reveal = false
        }
        .sheet(item: $draft) { item in
            VaultEditor(item: item, encrypted: collection.encrypted) { updated in
                var entries = vault.entries
                if let i = entries.firstIndex(where: { $0.id == updated.id }) { entries[i] = updated }
                else { entries.append(updated) }
                try await vault.commit(entries)
                query = ""; filter = "All"; folder = ""; selected = updated.id; reveal = false
            }
        }
        .alert("Delete this item from this collection?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { item in
            Button("Delete", role: .destructive) { save(vault.entries.filter { $0.id != item.id }) }
            Button("Cancel", role: .cancel) {}
        } message: { item in Text("“\(item.title)” can only be recovered from a backup.") }
    }

    private func detail(_ item: VaultEntry) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text(item.title).font(.title2.bold()).textSelection(.disabled)
                    Spacer()
                    Button { save(vault.entries.map { var v = $0; if v.id == item.id { v.starred.toggle() }; return v }) } label: {
                        Image(systemName: item.starred ? "star.fill" : "star")
                    }
                    .help("Favorite")
                    .accessibilityLabel("Favorite")
                    .accessibilityAddTraits(item.starred ? .isSelected : [])
                    Button("Edit") { draft = item }
                    Button { deleting = item } label: { Image(systemName: "trash") }
                        .help("Delete")
                        .accessibilityLabel("Delete")
                }
                if !item.tags.isEmpty { Text(item.tags).foregroundStyle(Theme.accentText) }
                if let expiry = item.expiry {
                    Text(L10n.ui("Expires") + ": " + expiry.formatted(date: .abbreviated, time: .omitted)).foregroundStyle(item.due ? Theme.orangeText : Theme.secondary)
                }
                if item.kind != .file || !item.notes.isEmpty {
                    HStack {
                        Button(reveal ? "Hide values" : "Reveal values") { reveal.toggle() }
                        if copied { Text("Copied · clears in \(seconds)s").font(.caption).foregroundStyle(Theme.secondary) }
                    }
                    ForEach(item.kind.fields + (item.notes.isEmpty ? [] : ["Notes"]), id: \.self) { field in
                        let value = field == "Notes" ? item.notes : item.fields[field] ?? ""
                        if !value.isEmpty {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(L10n.ui(field)).font(.caption).foregroundStyle(Theme.secondary)
                                    Text(reveal ? value : "••••••••").fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer()
                                Button { vault.copy(value, seconds: seconds)
                                    copied = true
                                    let token = UUID()
                                    copyID = token
                                    DispatchQueue.main.asyncAfter(deadline: .now() + Double(seconds)) {
                                        if copyID == token { copied = false }
                                    } } label: { Image(systemName: "doc.on.doc") }.help(L10n.ui("Copy") + ": " + L10n.ui(field))
                            }.padding(12).background(Theme.subtleFill, in: RoundedRectangle(cornerRadius: 9))
                        }
                    }
                }
                if let data = item.attachment {
                    VaultAttachment(data: data, name: item.filename ?? item.title)
                    Button("Export Unencrypted Copy…") {
                        let panel = NSSavePanel()
                        panel.nameFieldStringValue = ((item.filename ?? item.title) as NSString).lastPathComponent
                        if panel.runModal() == .OK, let url = panel.url, vault.unlocked {
                            do { try ProtectionKeyStore.secureWrite(data, to: url, replace: FileManager.default.fileExists(atPath: url.path)) }
                            catch { vault.error = error.localizedDescription }
                        }
                    }
                }
            }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
    /// Items hidden by the search or a filter keep their places.
    private func move(_ source: String, to target: SidebarInsertion) {
        guard !vault.busy else { return }
        let ids = vault.entries.map(\.id.uuidString)
        let next = SidebarOrdering.insert(ids, source: source, at: target)
        guard next != ids else { return }
        let known = Dictionary(vault.entries.map { ($0.id.uuidString, $0) }, uniquingKeysWith: { first, _ in first })
        save(next.compactMap { known[$0] })
    }
    private func save(_ items: [VaultEntry]) {
        Task { do { try await vault.commit(items) } catch { vault.error = error.localizedDescription } }
    }
    private func choose() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK { vault.add(panel.urls) }
    }
    private func step(_ delta: Int) {
        let items = visible
        guard !items.isEmpty else { return }
        let i = items.firstIndex { $0.id == selected } ?? 0
        selected = items[(i + delta + items.count) % items.count].id
    }
}

private struct VaultAttachment: View {
    let data: Data
    let name: String
    private enum Content { case pdf(PDFDocument), image(NSImage), text(String), other }
    // Decoded once, off the main thread.
    @State private var content: Content?

    var body: some View {
        VStack(alignment: .leading) {
            Label(name, systemImage: "paperclip").lineLimit(1)
            switch content {
            case .pdf(let doc): PDFKitView(document: doc).frame(height: 350)
            case .image(let image): Image(nsImage: image).resizable().scaledToFit().frame(maxHeight: 420)
            case .text(let text): PlainTextPreview(text: text, fontSize: 13).frame(height: 350)
            case .other: Text("Export a copy to open this format.").foregroundStyle(Theme.secondary)
            case nil: ProgressView().controlSize(.small)
            }
        }
        .task(id: data) {
            content = nil
            let data = data, name = name
            let decoded = await Task.detached(priority: .userInitiated) { () -> Content in
                if name.lowercased().hasSuffix(".pdf"), let doc = PDFDocument(data: data) { return .pdf(doc) }
                if let image = NSImage(data: data) { return .image(image) }
                if data.count < 512 * 1024, let text = String(data: data, encoding: .utf8) { return .text(PlainTextPreview.wrapped(text)) }
                return .other
            }.value
            if !Task.isCancelled { content = decoded }
        }
    }
}

private struct VaultEditor: View {
    @State var item: VaultEntry
    let encrypted: Bool
    let save: (VaultEntry) async throws -> Void
    @State private var saving = false
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(item.kind.label).font(.title2.bold())
            Form {
                TextField("Title", text: $item.title)
                TextField("Folder", text: $item.folder)
                TextField("Tags", text: $item.tags)
                ForEach(item.kind.fields, id: \.self) { field in
                    SecureField(L10n.ui(field), text: Binding(get: { item.fields[field] ?? "" }, set: { item.fields[field] = $0 }))
                }
                Toggle("Track expiration", isOn: Binding(get: { item.expiry != nil }, set: { item.expiry = $0 ? Date() : nil }))
                if item.expiry != nil { DatePicker("Expires", selection: Binding(get: { item.expiry ?? Date() }, set: { item.expiry = $0 }), displayedComponents: .date) }
            }
            Text("Notes").font(.headline)
            TextEditor(text: $item.notes).frame(height: 100).disableAutocorrection(true)
            if item.kind != .file {
                Button(item.attachment == nil ? "Attach File…" : "Replace Attachment…") {
                    let panel = NSOpenPanel()
                    if panel.runModal() == .OK, let url = panel.url {
                        saving = true
                        Task {
                            do {
                                item.attachment = try await Task.detached { try VaultDisk.read(url) }.value
                                item.filename = url.lastPathComponent
                            } catch { self.error = error.localizedDescription }
                            saving = false
                        }
                    }
                }
                if let name = item.filename { Text(name).font(.caption) }
            }
            if let error { Text(L10n.ui(error)).foregroundStyle(Theme.redText) }
            Text(encrypted ? "Save before leaving. Locking discards unsaved edits." : "Unencrypted collection. Hidden fields are stored in readable form.").font(.caption).foregroundStyle(Theme.secondary)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Save") {
                    saving = true
                    Task {
                        do { try await save(item); dismiss() } catch { self.error = error.localizedDescription }
                        saving = false
                    }
                }.disabled(saving || item.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty).keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width: 460)
    }
}
