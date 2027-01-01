import SwiftUI

/// The emoji or symbol on the front of a folder, set in Finder with Customize Folder.
/// Finder keeps it in an extended attribute, and macOS draws it on the folder's icon.
enum FolderBadge: Equatable {
    case emoji(String)
    /// The name of an SF Symbol.
    case symbol(String)

    /// The ending tells macOS to keep the attribute when the folder is copied or synced.
    static let attribute = "com.apple.icon.folder#S"

    /// Earlier versions of macOS don't draw it.
    static var isSupported: Bool {
        if #available(macOS 26, *) { return true }
        return false
    }

    static func read(on folder: URL) -> FolderBadge? {
        let size = getxattr(folder.path, attribute, nil, 0, 0, 0)
        guard size > 0 else { return nil }
        var data = Data(count: size)
        let count = data.withUnsafeMutableBytes { getxattr(folder.path, attribute, $0.baseAddress, $0.count, 0, 0) }
        guard count == size, let stored = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if let emoji = stored["emoji"] as? String { return .emoji(emoji) }
        return (stored["sym"] as? String).map(FolderBadge.symbol)
    }

    /// Nil takes it off.
    static func set(_ badge: FolderBadge?, on folder: URL) throws {
        let failed: Bool
        switch badge {
        case nil: failed = removexattr(folder.path, attribute, 0) != 0 && errno != ENOATTR
        case .emoji(let emoji): failed = try !write(["emoji": emoji], on: folder)
        case .symbol(let name): failed = try !write(["sym": name], on: folder)
        }
        if failed { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }

    private static func write(_ value: [String: String], on folder: URL) throws -> Bool {
        let data = try JSONSerialization.data(withJSONObject: value)
        return data.withUnsafeBytes { setxattr(folder.path, attribute, $0.baseAddress, $0.count, 0, 0) } == 0
    }

    /// The last emoji in a text; nil without one. Digits count as emoji only in their keycap form.
    static func lastEmoji(in text: String) -> String? {
        text.last { character in
            guard let first = character.unicodeScalars.first, first.properties.isEmoji else { return false }
            return first.properties.isEmojiPresentation || character.unicodeScalars.count > 1
        }.map(String.init)
    }
}

/// Puts an emoji or a symbol on folders.
struct CustomizeFolderSheet: View {
    let urls: [URL]
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var emoji: String
    @State private var symbol: String?
    private let original: FolderBadge?

    init(urls: [URL]) {
        self.urls = urls
        let badge = urls.first.flatMap(FolderBadge.read)
        original = badge
        if case .emoji(let value) = badge { _emoji = State(initialValue: value) } else { _emoji = State(initialValue: "") }
        if case .symbol(let name) = badge { _symbol = State(initialValue: name) } else { _symbol = State(initialValue: nil) }
    }

    private var chosen: FolderBadge? { emoji.isEmpty ? symbol.map(FolderBadge.symbol) : .emoji(emoji) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                Text(store.t("Customize Folder")).font(.headline)
                HStack {
                    Text(verbatim: "Emoji")
                    TextField("", text: $emoji)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 60)
                        .accessibilityLabel(Text(verbatim: "Emoji"))
                        .onChange(of: emoji) { _, text in
                            let one = FolderBadge.lastEmoji(in: text) ?? ""
                            if one != text { emoji = one }
                            if !one.isEmpty { symbol = nil }
                        }
                    Button { NSApp.orderFrontCharacterPalette(nil) } label: { Image(systemName: "face.smiling") }
                        .accessibilityLabel(Text(verbatim: "Emoji"))
                }
            }
            .padding([.horizontal, .top], 18)
            SidebarIconPicker(standard: "folder", symbol: Binding(get: { symbol }, set: { symbol = $0; emoji = "" }))
            Divider().overlay(Theme.hairline)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Done", action: apply).keyboardShortcut(.defaultAction)
            }
            .padding(14)
        }
    }

    private func apply() {
        dismiss()
        let badge = chosen, urls = urls
        // With several folders, the others may have another one.
        guard badge != original || urls.count > 1 else { return }
        window.customize(urls, with: badge)
    }
}

extension WindowState {
    func customize(_ folders: [URL], with badge: FolderBadge?) {
        let done = store?.t("Folder customized") ?? "Folder customized"
        perform {
            // Also after an error: some of the folders may have changed.
            defer { Task { @MainActor in IconRefresh.shared.refresh() } }
            for folder in folders { try FolderBadge.set(badge, on: folder) }
            return done
        }
    }
}
