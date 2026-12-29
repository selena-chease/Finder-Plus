import SwiftUI
import CryptoKit

struct FileCollection: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    let encrypted: Bool
    /// "memories" for a collection of photos, videos and personal files that
    /// stay where they are on disk. Absent for a records vault.
    var kind: String? = nil
    /// Files and folders added to a memories collection.
    var paths: [String]? = nil
    var story: String? = nil
    var place: String? = nil
    var coverPath: String? = nil
    /// Files of a memories collection put in another order within their month, by path.
    var itemOrder: [String]? = nil

    var isMemories: Bool { kind == "memories" }
    var symbol: String { isMemories ? "photo.on.rectangle.angled" : (encrypted ? "lock.fill" : "square.stack.3d.up") }

    static let original = FileCollection(id: UUID(uuidString: "00000000-0000-0000-0000-000000000000")!, name: "Private Vault", encrypted: true)
    var url: URL {
        if id == Self.original.id { return VaultDisk.url }
        return VaultDisk.url.deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Collections", isDirectory: true)
            .appendingPathComponent(id.uuidString + (encrypted ? ".fpvault" : ".fpcollection"))
    }

    func encode(_ entries: [VaultEntry], key: SymmetricKey?) throws -> Data {
        if encrypted {
            guard let key else { throw ProtectionError.noMaster }
            return try VaultDisk.seal(entries, key: key)
        }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let data = try encoder.encode(entries)
        guard data.count <= VaultDisk.limit else { throw VaultDisk.tooLarge }
        return data
    }

    func decode(_ data: Data, key: SymmetricKey?) throws -> [VaultEntry] {
        if encrypted {
            guard let key else { throw ProtectionError.noMaster }
            return try VaultDisk.open(data, key: key)
        }
        guard data.count <= VaultDisk.limit else { throw VaultDisk.tooLarge }
        return try PropertyListDecoder().decode([VaultEntry].self, from: data)
    }
}

struct CollectionForm: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var window: WindowState
    @Environment(\.dismiss) private var dismiss
    var existing: FileCollection?
    @State private var name = ""
    @State private var encrypted = true
    @State private var memories = true
    private var title: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var duplicate: Bool {
        store.collections.contains { $0.id != existing?.id && $0.name.localizedCaseInsensitiveCompare(title) == .orderedSame }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label(existing == nil ? "New Collection" : "Rename Collection", systemImage: "photo.on.rectangle.angled")
                .font(.title2.bold())
            TextField("Collection name", text: $name).textFieldStyle(.roundedBorder).controlSize(.large)
            if duplicate { Text("Choose a different name.").foregroundStyle(Theme.redText) }
            if existing == nil {
                Picker("Type", selection: $memories) {
                    Text("Memories").tag(true)
                    Text("Private Records").tag(false)
                }.pickerStyle(.segmented)
            }
            if existing == nil, memories {
                Label("Photos, videos and personal files from a trip, an event or a time in your life. They stay where they are on disk; the collection only gathers them.",
                      systemImage: "photo.on.rectangle.angled")
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if existing == nil, !memories {
                Picker("Storage", selection: $encrypted) {
                    Text("Encrypted").tag(true)
                    Text("Unencrypted").tag(false)
                }.pickerStyle(.segmented)
                Label(encrypted ? "Contents use your master password. The collection name is visible in the sidebar." : "Anyone with access to the files can read the contents and backups. Avoid sensitive records.",
                      systemImage: encrypted ? "lock.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(encrypted ? Theme.secondary : Theme.orangeText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button(existing == nil ? "Create" : "Rename") {
                    if let existing {
                        if let index = store.collections.firstIndex(where: { $0.id == existing.id }) {
                            store.collections[index].name = title
                        }
                    } else {
                        let item = memories
                            ? FileCollection(id: UUID(), name: title, encrypted: false, kind: "memories", paths: [])
                            : FileCollection(id: UUID(), name: title, encrypted: encrypted)
                        store.collections.append(item)
                        window.selection = .vault(item.id)
                    }
                    store.flushState()
                    dismiss()
                }.keyboardShortcut(.defaultAction).disabled(title.isEmpty || duplicate)
            }
        }.padding(24).frame(width: 410).onAppear { name = existing?.name ?? "" }
    }
}
