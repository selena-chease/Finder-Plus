import SwiftUI

/// One operation of the history of a window: done, or undone and waiting for Redo.
struct HistoryStep: Identifiable, Sendable {
    /// Stays the same when the whole step is undone or redone.
    var id = UUID()
    let date: Date
    /// What the status message said. Operations that stopped early have none.
    var message: String?
    /// What Undo needs, for a step that is done.
    var journal: [FileJournalEntry] = []
    /// What Redo needs, for a step that is undone.
    var redo: [RedoEntry] = []

    var isUndone: Bool { journal.isEmpty && !redo.isEmpty }

    /// One thing that happened to one item, as the history lists it.
    struct Change: Identifiable, Sendable {
        let id: Int
        let kind: FileJournalEntry.Kind
        let from: URL
        let to: URL
        /// Where the item is now: after Undo it is back in its place, or in the Trash.
        let place: URL?

        /// Renamed where it is, rather than moved to another folder.
        var isRename: Bool {
            kind == .moved && from.deletingLastPathComponent().standardizedFileURL.path == to.deletingLastPathComponent().standardizedFileURL.path
        }

        var symbol: String {
            switch kind {
            case .moved, .staged: return isRename ? "pencil" : "folder"
            case .copied: return "doc.on.doc"
            case .created: return "plus"
            case .trashed: return "trash"
            }
        }
    }

    /// The changes in the order they were made. A batch rename moves some items out of
    /// the way first; those two moves are one change here.
    var changes: [Change] {
        let entries = isUndone ? redo : journal.map { RedoEntry(entry: $0) }
        var aside: [String: URL] = [:]
        var result: [Change] = []
        for step in entries {
            let entry = step.entry
            if entry.kind == .staged {
                aside[entry.to.path] = entry.from
                continue
            }
            let place: URL?
            if !isUndone { place = entry.to }
            else if entry.kind == .copied || entry.kind == .created { place = step.trashedAt }
            else { place = aside[entry.from.path] ?? entry.from }
            result.append(Change(id: result.count, kind: entry.kind, from: aside[entry.from.path] ?? entry.from, to: entry.to, place: place))
        }
        return result
    }

    /// What the step did, also when no status message said so.
    var title: String {
        if let message { return message }
        let changes = changes
        // What Replace moved to the Trash is not what the step was about.
        let main = changes.filter { $0.kind != .trashed }
        guard let first = main.first else { return L("Moved \(changes.count) item\(L10n.s(changes.count)) to Trash") }
        switch first.kind {
        case .copied: return L("Copied \(main.count) item\(L10n.s(main.count))")
        case .created: return main.count == 1 ? L("Created “\(first.to.labelName)”") : L("Created")
        default:
            if main.count == 1, first.isRename { return L("Renamed to “\(first.to.labelName)”") }
            return L("Moved \(main.count) item\(L10n.s(main.count)) to \(first.to.deletingLastPathComponent().labelName)")
        }
    }

    var symbol: String {
        let changes = changes
        return (changes.first { $0.kind != .trashed } ?? changes.first)?.symbol ?? "clock"
    }
}

/// The operations of this window, the newest first, with Undo and Redo up to any of them.
/// They are undone in order: a later step can depend on an earlier one.
struct HistoryView: View {
    @EnvironmentObject var window: WindowState
    @State private var expanded: Set<UUID> = []

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 6) {
                header.padding(.bottom, 10)
                if window.doneSteps.isEmpty && window.undoneSteps.isEmpty && window.replayingStep == nil {
                    ContentUnavailableView("No operations yet", systemImage: "clock.arrow.circlepath",
                                           description: Text("Move, copy, rename or delete something in this window, and it appears here."))
                        .frame(maxWidth: .infinity)
                        .padding(.top, 60)
                }
                // Both lists end with the step that is next.
                ForEach(Array(window.undoneSteps.enumerated()), id: \.element.id) { index, step in
                    row(step, count: window.undoneSteps.count - index)
                }
                if let step = window.replayingStep { row(step, count: 0) }
                ForEach(Array(window.doneSteps.reversed().enumerated()), id: \.element.id) { index, step in
                    row(step, count: index + 1)
                }
            }
            .padding(22)
        }
        .background(Theme.windowBG)
    }

    private var header: some View {
        ToolPageHeader(
            title: "History",
            subtitle: "What this window did with your files, newest first. Undoing an older step also undoes everything after it.",
            trailing: AnyView(
                HStack(spacing: 8) {
                    FileOSPillButton(title: "Undo", symbol: "arrow.uturn.backward") { window.undoLast() }
                        .disabled(!window.canUndo || window.replayingStep != nil)
                        .opacity(window.canUndo ? 1 : 0.45)
                    FileOSPillButton(title: "Redo", symbol: "arrow.uturn.forward") { window.redoLast() }
                        .disabled(!window.canRedo || window.replayingStep != nil)
                        .opacity(window.canRedo ? 1 : 0.45)
                }
            )
        )
    }

    private func row(_ step: HistoryStep, count: Int) -> some View {
        HistoryRow(step: step, count: count, expanded: expanded.contains(step.id)) {
            if expanded.remove(step.id) == nil { expanded.insert(step.id) }
        }
    }
}

private struct HistoryRow: View {
    let step: HistoryStep
    /// How many steps Undo or Redo has to take to get past this one; 0 while it is being undone or redone.
    let count: Int
    let expanded: Bool
    let toggle: () -> Void
    @EnvironmentObject var window: WindowState

    private static let shownChanges = 100

    var body: some View {
        let changes = step.changes
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Button(action: toggle) { summary(changes) }
                    .buttonStyle(.plain)
                    .accessibilityValue(expanded ? L("Expanded") : L("Collapsed"))
                if count == 0 { ProgressView().controlSize(.small) } else { replayButton }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            if expanded {
                Divider().padding(.horizontal, 12)
                HistoryChanges(changes: Array(changes.prefix(Self.shownChanges)), more: max(0, changes.count - Self.shownChanges))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
            }
        }
        .fileOSCard()
        .contextMenu {
            if count > 0 {
                Button(replayTitle, action: replay).disabled(window.replayingStep != nil)
            }
            if changes.count == 1, let place = changes[0].place {
                Button("Show in Folder") { window.showInFolder(place, isFolder: false) }
            }
        }
    }

    private func summary(_ changes: [HistoryStep.Change]) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "chevron.right")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(Theme.tertiary)
                .rotationEffect(.degrees(expanded ? 90 : 0))
            Image(systemName: step.symbol)
                .font(.system(size: 13))
                .foregroundStyle(step.isUndone ? Theme.tertiary : Theme.accentText)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: step.title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(step.isUndone ? Theme.secondary : Theme.text)
                Text(verbatim: changes.prefix(3).map { ($0.kind == .trashed ? $0.from : $0.to).labelName }.joined(separator: ", ")
                    + (changes.count > 3 ? "…" : ""))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.secondary)
            }
            .lineLimit(1)
            .truncationMode(.middle)
            Spacer(minLength: 8)
            if step.isUndone { StatusPill(text: "Undone", color: Theme.orange) }
            Text(verbatim: step.date.formatted(Date.FormatStyle(date: Calendar.current.isDateInToday(step.date) ? .omitted : .abbreviated,
                                                                time: .shortened, locale: L10n.locale)))
                .font(.system(size: 11))
                .foregroundStyle(Theme.secondary)
                .fixedSize()
        }
        .contentShape(Rectangle())
    }

    private var replayTitle: String {
        if step.isUndone { return count == 1 ? L("Redo") : L("Redo \(count) Steps") }
        return count == 1 ? L("Undo") : L("Undo \(count) Steps")
    }

    private var replayButton: some View {
        FileOSPillButton(title: replayTitle, symbol: step.isUndone ? "arrow.uturn.forward" : "arrow.uturn.backward", action: replay)
            .disabled(window.replayingStep != nil)
    }

    private func replay() {
        if step.isUndone { window.redo(steps: count) } else { window.undo(steps: count) }
    }
}

/// The items of one step: where each was, where it went, and whether it is still there.
private struct HistoryChanges: View {
    let changes: [HistoryStep.Change]
    let more: Int
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore
    @State private var missing: Set<Int> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(changes) { change in
                HStack(spacing: 10) {
                    Image(systemName: change.symbol)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.tertiary)
                        .frame(width: 18)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: (change.kind == .trashed ? change.from : change.to).labelName)
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.text)
                        // On lines of their own: shortened in one line, they would hide where it came from.
                        ForEach(Array(route(change).enumerated()), id: \.offset) { _, line in
                            Text(verbatim: line)
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.secondary)
                                .textSelection(.enabled)
                                .help(Text(verbatim: line))
                        }
                    }
                    .lineLimit(1)
                    .truncationMode(.middle)
                    Spacer(minLength: 8)
                    if missing.contains(change.id) {
                        StatusPill(text: "No longer there", color: Theme.orange)
                    } else if let place = change.place {
                        FileOSPillButton(title: "Show in Folder", symbol: "folder", iconOnly: true) {
                            window.showInFolder(place, isFolder: false)
                        }
                    }
                }
            }
            if more > 0 {
                Text("and \(more) more")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.secondary)
                    .padding(.leading, 28)
            }
        }
        // Looked up in the background: a network drive can take a while to answer.
        .task(id: changes.map(\.place)) {
            let places = changes
            missing = await Task.detached(priority: .userInitiated) {
                Set(places.filter { change in change.place.map { !FileOps.itemExists($0) } ?? true }.map(\.id))
            }.value
        }
    }

    private func route(_ change: HistoryStep.Change) -> [String] {
        func short(_ url: URL) -> String { (url.path as NSString).abbreviatingWithTildeInPath }
        switch change.kind {
        case .created: return [short(change.to)]
        case .trashed: return [short(change.from), "→ " + store.t("sidebar.trash")]
        default:
            if change.isRename { return [change.from.lastPathComponent + " → " + change.to.lastPathComponent, short(change.to.deletingLastPathComponent())] }
            return [short(change.from), "→ " + short(change.to)]
        }
    }
}
