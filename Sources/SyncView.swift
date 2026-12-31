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
                    if let schedule = item.schedule {
                        let waiting = !running && runner.waiting.contains(item.id)
                        Label {
                            // Without a tick of its own the next time would stay after it has passed.
                            TimelineView(.everyMinute) { context in
                                Text(verbatim: schedule.label + " · " + (waiting ? L("Waiting for its folders to be available") : L("Next: \(schedule.nextLabel(after: context.date))")))
                            }
                        } icon: { Image(systemName: "calendar") }
                            .font(.system(size: 11.5))
                            .foregroundStyle(waiting ? Theme.orangeText : Theme.secondary)
                    }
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
            let options = item.filterLabels + item.optionLabels
            if !options.isEmpty {
                Text(options.joined(separator: " · "))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.tertiary)
            }
        }
    }

    private func folderButton(_ title: String, url: URL) -> some View {
        Button { window.openFolder(url) } label: {
            SyncFolderLabel(title: title, path: url.path)
        }
        .buttonStyle(.plain)
        .help("Open \(url.path)")
    }
}

extension SyncAutomation {
    /// What is copied, in a few words each.
    var filterLabels: [String] {
        var labels: [String] = []
        if !excludes.isEmpty { labels.append(L("Skips \(excludes.joined(separator: ", "))")) }
        if filter.hasName { labels.append(L("Name matches \(filter.name)")) }
        if !filter.tags.isEmpty { labels.append(L("Tagged \(filter.tags.joined(separator: ", "))")) }
        if let days = filter.days { labels.append(L("Modified") + ": " + SyncFilter.label(days: days)) }
        if let bytes = filter.maxBytes { labels.append(SyncFilter.label(maxBytes: bytes)) }
        return labels
    }

    /// How it is copied.
    var optionLabels: [String] {
        var labels: [String] = []
        if contentsOnly { labels.append(L("Contents only")) }
        if keepNewer { labels.append(L("Keeps newer files in target")) }
        if copyTags { labels.append(L("Copies tags")) }
        return labels
    }
}

extension SyncSchedule.Interval {
    var label: String {
        switch self {
        case .daily: return L("Daily")
        case .weekly: return L("Weekly")
        case .monthly: return L("Monthly")
        }
    }
}

extension SyncSchedule {
    static func weekdayName(_ weekday: Int) -> String {
        var calendar = Calendar.current
        calendar.locale = L10n.locale
        return calendar.standaloneWeekdaySymbols[min(max(weekday, 1), 7) - 1]
    }

    /// The days of the week in the order of the user's calendar.
    static var weekdays: [Int] { (0..<7).map { (Calendar.current.firstWeekday - 1 + $0) % 7 + 1 } }

    /// The time as a date of today, for the time field.
    var time: Date {
        get { Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: .now) ?? .now }
        set {
            hour = Calendar.current.component(.hour, from: newValue)
            minute = Calendar.current.component(.minute, from: newValue)
        }
    }

    var label: String {
        let time = time.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: L10n.locale))
        switch interval {
        case .daily: return interval.label + ", " + time
        case .weekly: return interval.label + ", " + Self.weekdayName(weekday) + ", " + time
        case .monthly: return interval.label + ", " + L("day \(day)") + ", " + time
        }
    }

    func nextLabel(after date: Date) -> String {
        times(around: date).next.formatted(Date.FormatStyle(locale: L10n.locale).weekday(.abbreviated).month(.abbreviated).day().hour().minute())
    }
}

extension SyncFilter {
    static let dayChoices = [1, 7, 30, 365]
    static let sizeChoices: [Int64] = [10_000_000, 100_000_000, 1_000_000_000, 4_000_000_000]

    static func label(days: Int?) -> String {
        switch days {
        case nil: return L("Any time")
        case 1: return L("Last 24 hours")
        case 365: return L("Last 12 months")
        case let days?: return L("Last \(days) days")
        }
    }

    static func label(maxBytes: Int64?) -> String {
        guard let maxBytes else { return L("Any size") }
        return L("Up to \(ByteCountFormatter.string(fromByteCount: maxBytes, countStyle: .file))")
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
        if result.matched == 0 { return [L("No files match the filters"), RelativeDate.string(result.date)].joined(separator: " · ") }
        let tagged = result.tagged ?? 0
        var parts = result.copied == 0 ? [] : [L("\(result.copied) file\(L10n.s(result.copied)) copied")]
        if tagged > 0 { parts.append(L("Tags updated: \(tagged)")) }
        if parts.isEmpty { parts.append(L("Up to date")) }
        return (parts + [RelativeDate.string(result.date)]).joined(separator: " · ")
    }
}

/// A part of the sync popup that opens with a click. Closed, it says what is set in it.
private struct SyncSettingsSection<Content: View>: View {
    let title: LocalizedStringKey
    let summary: [String]
    @ViewBuilder let content: () -> Content
    @State private var expanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(Theme.motion(.easeInOut(duration: 0.2), reduce: reduceMotion)) { expanded.toggle() }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                        .frame(width: 10)
                    Text(title).font(.system(size: 10, weight: .bold))
                    Spacer(minLength: 12)
                    if !expanded {
                        Text(verbatim: summary.joined(separator: " · "))
                            .font(.system(size: 11))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                .foregroundStyle(Theme.secondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(expanded ? "Collapse" : "Expand")
            .accessibilityValue(Text(expanded ? "Expanded" : "Collapsed"))
            if expanded { content() }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 9).fill(Theme.subtleFill))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Theme.stroke))
    }
}

struct SyncEditorSheet: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var tagCatalog = FinderTagCatalog.shared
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
    private var validName: Bool { !draft.filter.hasName || (try? draft.filter.expression()) != nil }
    private var complete: Bool { !name.isEmpty && !draft.source.isEmpty && !draft.target.isEmpty && validName }
    /// The draft with the skipped names as they are typed now.
    private var current: SyncAutomation {
        var sync = draft
        sync.excludes = SyncAutomation.parseExcludes(excludes)
        return sync
    }
    /// All known tags, and those chosen before that are gone since.
    private var tagChoices: [String] {
        let known = store.tagsInOrder(tagCatalog.tags).map(\.name)
        return known + draft.filter.tags.filter { !known.contains($0) }
    }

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
                SyncSettingsSection(title: "FILTERS", summary: current.filterLabels) { filters }
                // Said here too, for when the filters are closed.
                if !validName {
                    Label("The name filter is not a valid regular expression.", systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.orangeText)
                }
                SyncSettingsSection(title: "OPTIONS", summary: draft.optionLabels) { options }
                SyncSettingsSection(title: "SCHEDULE", summary: [draft.schedule?.label ?? L("Off")]) { schedule }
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
            // An expression that is not valid is told next to the filters.
            var candidate = draft
            candidate.filter = SyncFilter()
            let found = await Task.detached(priority: .userInitiated) { [candidate] in SyncJob.problem(with: candidate) }.value
            if !Task.isCancelled { problem = found }
        }
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 10) {
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 8) {
                GridRow {
                    Text("Skip")
                    TextField(".git, node_modules, *.tmp", text: $excludes)
                        .textFieldStyle(.roundedBorder)
                }
                GridRow {
                    Text("Name")
                    TextField("Regular expression, such as \\.(jpg|png)$", text: $draft.filter.name)
                        .textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled()
                }
                GridRow {
                    Text("Modified")
                    HStack(spacing: 10) {
                        Picker("Modified", selection: $draft.filter.days) {
                            ForEach([nil] + SyncFilter.dayChoices, id: \.self) { Text(verbatim: SyncFilter.label(days: $0)).tag($0) }
                        }
                        Text("Size").padding(.leading, 10)
                        Picker("Size", selection: $draft.filter.maxBytes) {
                            ForEach([nil] + SyncFilter.sizeChoices, id: \.self) { Text(verbatim: SyncFilter.label(maxBytes: $0)).tag($0) }
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                GridRow {
                    Text("Tags")
                    ScrollView {
                        FlowLayout(spacing: 6) { ForEach(tagChoices, id: \.self, content: tagToggle) }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(1)
                    }
                    .frame(maxHeight: 84)
                    .fixedSize(horizontal: false, vertical: true)
                    // A scroll view has no baseline: the title goes beside the first row.
                    .alignmentGuide(.firstTextBaseline) { _ in 15 }
                }
            }
            Text("Only files that meet every filter are copied. With several tags, one is enough, and a tagged folder counts with everything in it.")
                .font(.system(size: 11))
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func tagToggle(_ tag: String) -> some View {
        let chosen = draft.filter.tags.contains(tag)
        return Button {
            if chosen { draft.filter.tags.removeAll { $0 == tag } } else { draft.filter.tags.append(tag) }
        } label: {
            HStack(spacing: 5) {
                Circle().fill(FinderTagDefinition(name: tag, colorIndex: nil).color).frame(width: 8, height: 8)
                Text(verbatim: tag).font(.system(size: 11.5, weight: .medium)).lineLimit(1)
            }
            .foregroundStyle(chosen ? Theme.text : Theme.secondary)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Capsule().fill(chosen ? Theme.accent.opacity(0.22) : Theme.subtleFill))
            .overlay(Capsule().strokeBorder(chosen ? Theme.accent.opacity(0.6) : Theme.stroke))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: 8) {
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
    }

    private var schedule: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Picker("Repeat", selection: Binding(get: { draft.schedule?.interval }, set: { interval in
                    guard let interval else { draft.schedule = nil; return }
                    var schedule = draft.schedule ?? SyncSchedule()
                    schedule.interval = interval
                    draft.schedule = schedule
                })) {
                    Text("Off").tag(SyncSchedule.Interval?.none)
                    ForEach(SyncSchedule.Interval.allCases, id: \.self) { Text(verbatim: $0.label).tag(Optional($0)) }
                }
                if let chosen = Binding($draft.schedule) {
                    switch chosen.wrappedValue.interval {
                    case .daily: EmptyView()
                    case .weekly:
                        Picker("Day", selection: chosen.weekday) {
                            ForEach(SyncSchedule.weekdays, id: \.self) { Text(verbatim: SyncSchedule.weekdayName($0)).tag($0) }
                        }
                    case .monthly:
                        Picker("Day", selection: chosen.day) {
                            ForEach(1...31, id: \.self) { Text(verbatim: L("day \($0)")).tag($0) }
                        }
                    }
                    DatePicker("Time", selection: chosen.time, displayedComponents: .hourAndMinute)
                }
            }
            .labelsHidden()
            .fixedSize()
            if draft.schedule != nil {
                Text("Runs while Finder Plus is open. A missed sync runs at the next start, or as soon as its drive is connected.")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if (draft.schedule?.interval == .monthly) && (draft.schedule?.day ?? 1) > 28 {
                    Text("In shorter months it runs on the last day.")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.secondary)
                }
            }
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
        if !draft.filter.hasName { draft.filter.name = "" }
        if let index = store.syncAutomations.firstIndex(where: { $0.id == draft.id }) {
            // A run may have finished in another window while this was open.
            draft.lastResult = store.syncAutomations[index].lastResult
            // A new time starts to count now; one that was only looked at goes on as it was.
            if let schedule = draft.schedule, store.syncAutomations[index].schedule?.matches(schedule) != true { draft.schedule?.since = .now }
            store.syncAutomations[index] = draft
        } else {
            draft.schedule?.since = .now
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
