import SwiftUI
import AppKit

/// What the user asked to do with a tag from its menu.
enum TagRequest: Identifiable, Equatable {
    case rename(String)
    case color(String)
    case delete(String)

    var name: String {
        switch self {
        case .rename(let name), .color(let name), .delete(let name): return name
        }
    }
    var id: String {
        switch self {
        case .rename(let name): return "rename/" + name
        case .color(let name): return "color/" + name
        case .delete(let name): return "delete/" + name
        }
    }
}

/// Renaming and deleting a tag rewrite every item that carries it.
@MainActor
enum TagActions {
    struct Outcome: Equatable {
        var changed = 0
        var failed = 0
    }

    /// Renames the tag on every item that has it, or removes it when `newName` is nil.
    @discardableResult
    static func replace(_ name: String, with newName: String?, store: AppStore, window: WindowState?) async -> Outcome {
        let catalog = FinderTagCatalog.shared
        let known = catalog.registeredURLs(for: name) + store.tagSeedPaths.map { URL(fileURLWithPath: $0) }
        let (outcome, renamed) = await Task.detached(priority: .userInitiated) { () -> (Outcome, [URL]) in
            var outcome = Outcome()
            var renamed: [URL] = []
            for url in FinderTag.items(tagged: name, known: known) {
                do {
                    if try FinderTag.replace(name, with: newName, on: url) {
                        outcome.changed += 1
                        renamed.append(url)
                    }
                } catch {
                    outcome.failed += 1
                }
            }
            return (outcome, renamed)
        }.value
        // Items that could not be changed still carry the tag, so it stays.
        guard outcome.failed == 0 else {
            await catalog.registerURLs(renamed)
            await window?.reloadAllPanes()
            return outcome
        }
        catalog.forget(name)
        store.tagRenamed(name, to: newName)
        if newName != nil { await catalog.registerURLs(renamed) }
        await window?.reloadAllPanes()
        if let window, window.selection == .tag(name) {
            window.selection = newName.map { .tag($0) } ?? .allTags
        }
        return outcome
    }
}

extension AppStore {
    /// The tags in the order set on the All Tags page, in the sidebar or on Home.
    func tagsInOrder(_ tags: [FinderTagDefinition]) -> [FinderTagDefinition] {
        let known = Dictionary(tags.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        return sidebarOrder("tags", ids: tags.map(\.name)).compactMap { known[$0] }
    }
}

/// The colours a tag can take: none, the palette, or any other colour.
struct TagColorChoices: View {
    @Binding var selection: Int?
    var size: CGFloat = 22

    private var custom: Binding<Color> {
        Binding(get: { selection.map { Color(hex: UInt32($0 & 0xFFFFFF)) } ?? .gray },
                set: { selection = FinderTag.hex(of: $0) })
    }

    var body: some View {
        HStack(spacing: 7) {
            Button { selection = nil } label: {
                Circle().strokeBorder(Theme.tertiary, lineWidth: 1.5)
                    .frame(width: size, height: size)
                    .overlay(Circle().strokeBorder(selection == nil ? Theme.text : .clear, lineWidth: 2).padding(-3))
            }
            .buttonStyle(.plain).help("No Color")
            ForEach(FinderTag.palette, id: \.hex) { entry in
                Button { selection = entry.hex } label: {
                    Circle().fill(Color(hex: UInt32(entry.hex)))
                        .frame(width: size, height: size)
                        .overlay(Circle().strokeBorder(selection == entry.hex ? Theme.text : .clear, lineWidth: 2).padding(-3))
                }
                .buttonStyle(.plain).help(L10n.ui(entry.name))
            }
            ColorPicker("Custom Color", selection: custom, supportsOpacity: false)
                .labelsHidden().help("Custom Color")
        }
    }
}

/// Rename, colour and delete entries for a tag's context menu.
struct TagMenuItems: View {
    let name: String
    @Binding var request: TagRequest?
    @EnvironmentObject var store: AppStore

    var body: some View {
        Button("Rename…") { request = .rename(name) }
        Menu("Change Color") {
            let current = store.tagColors[name]
            ForEach(FinderTag.palette, id: \.hex) { entry in
                Button { store.setTagColor(name, entry.hex) } label: {
                    Label {
                        Text(L10n.ui(entry.name))
                    } icon: {
                        Image(nsImage: Self.swatch(NSColor(Color(hex: UInt32(entry.hex))), selected: current == entry.hex))
                    }
                }
            }
            Divider()
            Button("Custom Color…") { request = .color(name) }
            Button("No Color") { store.setTagColor(name, nil) }.disabled(current == nil)
        }
    }

    /// Menus draw template symbols in the text colour, so the dot is a picture.
    static func swatch(_ color: NSColor, selected: Bool = false) -> NSImage {
        let image = NSImage(size: NSSize(width: 14, height: 14), flipped: false) { rect in
            color.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 2, dy: 2)).fill()
            if selected {
                NSColor.labelColor.setStroke()
                let ring = NSBezierPath(ovalIn: rect.insetBy(dx: 0.75, dy: 0.75))
                ring.lineWidth = 1.5
                ring.stroke()
            }
            return true
        }
        image.isTemplate = false
        return image
    }
}

/// The dialogs behind `TagMenuItems`: rename, custom colour and delete.
struct TagRequestHandler: ViewModifier {
    @Binding var request: TagRequest?
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var window: WindowState
    @ObservedObject private var catalog = FinderTagCatalog.shared
    @State private var renameText = ""
    @State private var problem: String?
    @State private var working = false

    private func binding(_ matches: @escaping (TagRequest) -> Bool) -> Binding<Bool> {
        Binding(get: { request.map(matches) ?? false }, set: { if !$0 { request = nil } })
    }
    private var renaming: Binding<Bool> { binding { if case .rename = $0 { return true }; return false } }
    private var deleting: Binding<Bool> { binding { if case .delete = $0 { return true }; return false } }
    private var coloring: Binding<Bool> { binding { if case .color = $0 { return true }; return false } }

    func body(content: Content) -> some View {
        content
            .onChange(of: request) { _, new in
                if case .rename(let name) = new { renameText = name }
            }
            .alert("Rename Tag", isPresented: renaming, presenting: request) { item in
                TextField("Tag name", text: $renameText)
                Button("Rename") { rename(item.name) }
                Button("Cancel", role: .cancel) { request = nil }
            } message: { _ in
                Text("The tag is renamed on every file and folder that has it.")
            }
            .alert("Delete Tag?", isPresented: deleting, presenting: request) { item in
                Button("Delete", role: .destructive) { run(item.name, newName: nil) }
                Button("Cancel", role: .cancel) { request = nil }
            } message: { item in
                Text("“\(item.name)” is removed from every file and folder that has it. The files themselves are not deleted.")
            }
            .alert("Tag", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK") { problem = nil }.keyboardShortcut(.defaultAction)
            } message: { Text(problem ?? "") }
            .sheet(isPresented: coloring) {
                if let name = request?.name { TagColorSheet(name: name).environmentObject(store) }
            }
    }

    private func rename(_ old: String) {
        let new = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        request = nil
        guard new != old else { return }
        guard FinderTag.isValidName(new) else { problem = L("Enter a valid tag name."); return }
        guard !catalog.tags.contains(where: { $0.name == new }) else {
            problem = L("A tag with this name already exists.")
            return
        }
        run(old, newName: new)
    }

    private func run(_ name: String, newName: String?) {
        request = nil
        guard !working else { return }
        working = true
        Task {
            let outcome = await TagActions.replace(name, with: newName, store: store, window: window)
            working = false
            if outcome.failed > 0 {
                problem = L("\(outcome.failed) items could not be changed. Check file permissions and retry.")
            }
        }
    }
}

struct TagColorSheet: View {
    let name: String
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var hex: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 9) {
                Group {
                    if let hex { Circle().fill(Color(hex: UInt32(hex))) }
                    else { Circle().strokeBorder(Theme.tertiary, lineWidth: 1.5) }
                }
                .frame(width: 16, height: 16)
                Text(name).font(.title3.bold()).lineLimit(1)
            }
            TagColorChoices(selection: $hex)
            Text("Tag colors are kept in Finder Plus and do not change the tag in Finder.")
                .font(.caption).foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Done") {
                    store.setTagColor(name, hex)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22).frame(width: 440)
        .onAppear { hex = store.tagColors[name] }
    }
}
