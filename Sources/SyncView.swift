import SwiftUI
import AppKit

struct SyncView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var window: WindowState
    @ObservedObject private var runner = SyncRunner.shared
    @State private var editing: SyncAutomation?
    @State private var deleting: SyncAutomation?

    private var widgetEnabled: Bool { store.enabledWidgets.contains("sync") }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ToolPageHeader(
                    title: store.t("Synchronization"),
                    subtitle: "Copy new and changed files from one folder to another with one click. Changed files replace older copies; nothing is deleted from the target.",
                    trailing: AnyView(
                        HStack(spacing: 8) {
                            if !store.syncAutomations.isEmpty && !widgetEnabled {
                                FileOSPillButton(title: "Add Widget to Home", symbol: "square.grid.2x2") {
                                    store.enabledWidgets.append("sync")
                                }
                            }
                            FileOSPillButton(title: "New Sync", symbol: "plus", prominent: true, action: create)
                        }
                    )
                )

                if store.syncAutomations.isEmpty {
                    PanelCard {
                        HStack(spacing: 12) {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 24))
                                .foregroundStyle(Theme.accentText)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("No syncs yet")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(Theme.text)
                                Text("Create one by giving it a name, a source and a target folder.")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Theme.secondary)
                            }
                        }
                    }
                } else {
                    ForEach(store.syncAutomations) { card($0) }
                }
            }
            .padding(22)
        }
        .background(Theme.windowBG)
        .sheet(item: $editing) { SyncEditorSheet(draft: $0) }
        .confirmationDialog(
            "Delete the sync “\(deleting?.name ?? "")”?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible,
            presenting: deleting
        ) { item in
            Button("Delete Sync", role: .destructive) {
                store.syncAutomations.removeAll { $0.id == item.id }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Files in both folders stay where they are.")
        }
    }

    private func create() {
        editing = SyncAutomation(name: "", source: "", target: "")
    }

    private func card(_ item: SyncAutomation) -> some View {
        let running = runner.isRunning(item.id)
        return PanelCard {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.name)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.text)
                    SyncStatusText(automation: item, running: running)
                }
                Spacer(minLength: 12)
                if running {
                    ProgressView().controlSize(.small)
                    FileOSPillButton(title: "Stop", symbol: "stop.fill") { runner.cancel(item.id) }
                } else {
                    FileOSPillButton(title: "Edit", symbol: "slider.horizontal.3") { editing = item }
                    FileOSPillButton(title: "Delete", symbol: "trash") { deleting = item }
                    FileOSPillButton(title: "Sync Now", symbol: "arrow.triangle.2.circlepath", prominent: true) {
                        runner.run(item, store: store)
                    }
                }
            }
            HStack(spacing: 10) {
                folderButton("SOURCE", url: item.sourceURL)
                Image(systemName: "arrow.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.tertiary)
                folderButton("TARGET", url: item.targetURL)
            }
            let options = optionLabels(item)
            if !options.isEmpty {
                Text(options.joined(separator: " · "))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.tertiary)
            }
        }
    }

    private func optionLabels(_ item: SyncAutomation) -> [String] {
        var labels: [String] = []
        if !item.excludes.isEmpty { labels.append(L("Skips \(item.excludes.joined(separator: ", "))")) }
        if item.contentsOnly { labels.append(L("Contents only")) }
        if item.keepNewer { labels.append(L("Keeps newer files in target")) }
        if item.copyTags { labels.append(L("Copies tags")) }
        return labels
    }

    private func folderButton(_ title: String, url: URL) -> some View {
        Button { window.openFolder(url) } label: {
            SyncFolderLabel(title: title, path: url.path)
        }
        .buttonStyle(.plain)
        .help("Open \(url.path)")
    }
}

private struct SyncFolderLabel: View {
    let title: String
    let path: String

    var body: some View {
        HStack(spacing: 9) {
            FolderGlyph(url: path.isEmpty ? nil : URL(fileURLWithPath: path), size: 15,
                        color: path.isEmpty ? Theme.tertiary : Theme.accent)
            VStack(alignment: .leading, spacing: 1) {
                Text(L10n.ui(title))
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Theme.tertiary)
                Text(path.isEmpty ? L("Choose or drop a folder") : URL(fileURLWithPath: path).displayName)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(path.isEmpty ? Theme.secondary : Theme.text)
                    .lineLimit(1)
                if !path.isEmpty {
                    Text((path as NSString).abbreviatingWithTildeInPath)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 58)
        .background(RoundedRectangle(cornerRadius: 9).fill(Theme.subtleFill))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Theme.stroke))
        .contentShape(RoundedRectangle(cornerRadius: 9))
    }
}

struct SyncStatusText: View {
    let automation: SyncAutomation
    let running: Bool
    var compact = false

    var body: some View {
        Text(text)
            .font(.system(size: compact ? 10 : 11.5))
            .foregroundStyle(!running && automation.lastResult?.error != nil ? Theme.redText : Theme.secondary)
            .lineLimit(compact ? 1 : 4)
            .help(running ? "" : automation.lastResult?.error ?? "")
    }

    private var text: String {
        if running { return L("Syncing…") }
        guard let result = automation.lastResult else { return L("Never run") }
        if let error = result.error { return error }
        let tagged = result.tagged ?? 0
        var parts = result.copied == 0 ? [] : [L("\(result.copied) file\(L10n.s(result.copied)) copied")]
        if tagged > 0 { parts.append(L("Tags updated: \(tagged)")) }
        if parts.isEmpty { parts.append(L("Up to date")) }
        return (parts + [RelativeDate.string(result.date)]).joined(separator: " · ")
    }
}

struct SyncEditorSheet: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var draft: SyncAutomation
    @State private var excludes: String
    @State private var problem: String?

    init(draft: SyncAutomation) {
        _draft = State(initialValue: draft)
        _excludes = State(initialValue: draft.excludes.joined(separator: ", "))
    }

    private var isNew: Bool { !store.syncAutomations.contains { $0.id == draft.id } }
    private var name: String { draft.name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var complete: Bool { !name.isEmpty && !draft.source.isEmpty && !draft.target.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(isNew ? "New Sync" : "Edit Sync")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Theme.text)

            TextField("Name", text: $draft.name)
                .textFieldStyle(.roundedBorder)

            HStack(spacing: 10) {
                folderPicker("SOURCE", path: $draft.source)
                Image(systemName: "arrow.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.tertiary)
                folderPicker("TARGET", path: $draft.target)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("OPTIONS")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Theme.tertiary)
                HStack {
                    Text("Skip").font(.system(size: 12))
                    TextField(".git, node_modules, *.tmp", text: $excludes)
                        .textFieldStyle(.roundedBorder)
                }
                Toggle("Copy only the contents, not the source folder itself", isOn: $draft.contentsOnly)
                Toggle("Keep files that are newer in the target", isOn: $draft.keepNewer)
                Toggle("Also copy Finder tags", isOn: $draft.copyTags)
                if draft.copyTags {
                    Text("Each copy gets exactly the tags of its original, so tags changed only in the target are lost.")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.leading, 20)
                }
            }
            .font(.system(size: 12))
            .toggleStyle(.checkbox)

            if !draft.source.isEmpty && !draft.target.isEmpty {
                Text("Files go to \((draft.destinationURL.path as NSString).abbreviatingWithTildeInPath)")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
            }
            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.orangeText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!complete)
            }
        }
        .padding(20)
        .frame(width: 560)
        .background(Theme.windowBG)
        // A disconnected drive is only a warning here; every run checks again.
        .task(id: [draft.source, draft.target, String(draft.contentsOnly)]) {
            guard !draft.source.isEmpty, !draft.target.isEmpty else {
                problem = nil
                return
            }
            let candidate = draft
            let found = await Task.detached(priority: .userInitiated) { SyncJob.problem(with: candidate) }.value
            if !Task.isCancelled { problem = found }
        }
    }

    private func folderPicker(_ title: String, path: Binding<String>) -> some View {
        Button {
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.canCreateDirectories = true
            if !path.wrappedValue.isEmpty { panel.directoryURL = URL(fileURLWithPath: path.wrappedValue) }
            if panel.runModal() == .OK, let url = panel.url { path.wrappedValue = url.path }
        } label: {
            SyncFolderLabel(title: title, path: path.wrappedValue)
                .hoverFill(RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
        .takesFiles(RoundedRectangle(cornerRadius: 9)) { urls in
            guard let url = urls.first(where: { $0.isFileURL && $0.hasDirectoryPath }) else { return false }
            path.wrappedValue = url.path
            return true
        }
    }

    private func save() {
        draft.name = name
        draft.excludes = SyncAutomation.parseExcludes(excludes)
        if let index = store.syncAutomations.firstIndex(where: { $0.id == draft.id }) {
            // A run may have finished in another window while this was open.
            draft.lastResult = store.syncAutomations[index].lastResult
            store.syncAutomations[index] = draft
        } else {
            store.syncAutomations.append(draft)
        }
        dismiss()
    }
}

/// Home widget rows: one click on a row runs that sync.
struct SyncWidgetContent: View {
    let editing: Bool
    @EnvironmentObject var store: AppStore
    @ObservedObject private var runner = SyncRunner.shared
    private let limit = 4

    var body: some View {
        if store.syncAutomations.isEmpty {
            Text("Set up a sync to run it from here.")
                .font(.system(size: 11))
                .foregroundStyle(Theme.tertiary)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(store.syncAutomations.prefix(limit)) { row($0) }
                if store.syncAutomations.count > limit {
                    Text("\(store.syncAutomations.count - limit) more")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.tertiary)
                }
            }
        }
    }

    private func row(_ item: SyncAutomation) -> some View {
        let running = runner.isRunning(item.id)
        return Button { runner.run(item, store: store) } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.name)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    SyncStatusText(automation: item, running: running, compact: true)
                }
                Spacer(minLength: 4)
                if running {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(Theme.accentText)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.subtleFill))
            .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .disabled(running || editing)
        .accessibilityLabel("Sync \(item.name)")
    }
}
