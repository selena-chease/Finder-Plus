import SwiftUI

// MARK: - Actions

extension WindowState {
    /// Items in the order the folder shows them; anything else goes last by name.
    private func shownOrder(_ urls: [URL]) -> [URL] {
        let positions = Dictionary(focusedBrowser.items.enumerated().map { ($1.url, $0) }, uniquingKeysWith: { first, _ in first })
        return urls.sorted { a, b in
            let x = positions[a] ?? .max, y = positions[b] ?? .max
            return x == y ? a.lastPathComponent.localizedStandardCompare(b.lastPathComponent) == .orderedAscending : x < y
        }
    }

    func batchRename(_ urls: [URL]) {
        guard urls.count > 1 else { return }
        sheet = .batchRename(shownOrder(urls))
    }

    func convertImages(_ urls: [URL]) {
        let images = shownOrder(urls.filter(ImageTools.isImage))
        if !images.isEmpty { sheet = .convertImages(images) }
    }

    func reduceFileSize(_ urls: [URL]) {
        let files = shownOrder(urls.filter(ImageTools.isCompressible))
        if !files.isEmpty { sheet = .reduceFileSize(files) }
    }

    func applyBatchRename(_ entries: [BatchRenameEntry], store: AppStore) {
        let message = String(format: store.t("Renamed items: %d"), entries.filter(\.isChanged).count)
        perform {
            let record: @MainActor ([FileJournalEntry], String?) -> Void = { journal, message in
                guard !journal.isEmpty else { return }
                self.undoJournal = journal
                self.undoableMessage = message
                for entry in journal { store.moveNote(from: entry.from.path, to: entry.to.path) }
            }
            do {
                let journal = try BatchRename.apply(entries)
                await record(journal, message)
                return message
            } catch let partial as TransferBatchError {
                await record(partial.journal, nil)
                throw partial
            }
        }
    }

    typealias FileToolProgress = (Int, Int, String) -> Void

    func runFileTool(label: String, done: String, showsSizes: Bool, total: Int, store: AppStore,
                     work: @escaping @Sendable (CancellationFlag, @escaping FileToolProgress) -> FileToolResult) {
        let flag = CancellationFlag()
        let throttle = ProgressThrottle()
        transferProgress = TransferProgress(label: store.t(label), current: 0, total: total, fileName: "", cancelFlag: flag)
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                work(flag) { current, total, name in
                    guard throttle.shouldEmit(final: current == total) else { return }
                    Task { @MainActor in
                        guard var progress = self.transferProgress, progress.cancelFlag === flag, current >= progress.current else { return }
                        progress.current = current
                        progress.fileName = name
                        self.transferProgress = progress
                    }
                }
            }.value
            if transferProgress?.cancelFlag === flag { transferProgress = nil }

            var parts: [String] = []
            if result.cancelled { parts.append(store.t("Cancelled")) }
            let created = result.journal.filter { $0.kind == .copied }.count
            if created > 0 {
                var text = String(format: store.t(done), created)
                if showsSizes {
                    let sizes = [result.bytesBefore, result.bytesAfter].map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) }
                    text += " (\(sizes[0]) → \(sizes[1]))"
                }
                parts.append(text)
            }
            if !result.skipped.isEmpty { parts.append(String(format: store.t("no change needed: %d"), result.skipped.count)) }
            let message = parts.joined(separator: " · ")
            if !result.journal.isEmpty {
                undoJournal = result.journal
                undoableMessage = message
            }
            if !message.isEmpty { statusMessage = message }
            if !result.failures.isEmpty {
                let lines = result.failures.prefix(5).map { "\($0.url.lastPathComponent): \(Self.describe($0.error, store: store))" }
                let more = result.failures.count > 5 ? ["… +\(result.failures.count - 5)"] : []
                errorMessage = ([store.t("Some files could not be processed:")] + lines + more).joined(separator: "\n")
            }
            await reloadAllPanes()
        }
    }

    private static func describe(_ error: Error, store: AppStore) -> String {
        switch error as? ImageToolError {
        case .unreadable: return store.t("The file can’t be read.")
        case .unwritable: return store.t("The file can’t be saved in this format.")
        case .cannotReachSize: return store.t("The picture can’t be made that small.")
        case .protectedPDF: return store.t("Password-protected PDFs can’t be reduced.")
        case nil: return error.localizedDescription
        }
    }
}

private extension AppStore {
    /// Menu items end with “…”; sheet titles don't.
    func title(_ key: String) -> String { t(key).replacingOccurrences(of: "…", with: "") }
}

// MARK: - Menu items

/// The three file tools, for the item menu and the File menu.
struct FileToolMenuItems: View {
    let urls: [URL]
    let window: WindowState
    let store: AppStore

    var body: some View {
        if urls.count > 1 {
            Button(String(format: store.t("Rename %d Items…"), urls.count)) { window.batchRename(urls) }
        }
        if urls.contains(where: ImageTools.isImage) {
            Button(store.t("Convert Images…")) { window.convertImages(urls) }
        }
        if urls.contains(where: ImageTools.isCompressible) {
            Button(store.t("Reduce File Size…")) { window.reduceFileSize(urls) }
        }
    }
}

// MARK: - Sheets

private struct FileToolSheet<Content: View>: View {
    let title: String
    let action: String
    let enabled: Bool
    let run: () -> Void
    @ViewBuilder let content: Content
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Theme.text)
            content
            HStack {
                Spacer()
                Button(store.t("Cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(action) { run(); dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!enabled)
            }
        }
        .font(.system(size: 12))
        .padding(20)
        .frame(width: 560)
        .background(Theme.windowBG)
    }
}

struct BatchRenameSheet: View {
    let urls: [URL]
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore
    @State private var rule = BatchRenameRule()
    @State private var items: [BatchRenameItem]?
    @State private var entries: [BatchRenameEntry] = []
    /// The rule `entries` was computed for; the button waits until it's current.
    @State private var plannedRule: BatchRenameRule?

    private var canRename: Bool {
        rule.isReady && plannedRule == rule && entries.contains(where: \.isChanged) && entries.allSatisfy { $0.problem == nil }
    }

    private var hasPairs: Bool {
        Set(urls.map { $0.deletingPathExtension() }).count < urls.count
    }

    var body: some View {
        FileToolSheet(title: String(format: store.title("Rename %d Items…"), urls.count), action: store.t("Rename"),
                      enabled: canRename, run: { window.applyBatchRename(entries, store: store) }) {
            Picker("", selection: $rule.mode) {
                Text(store.t("Name and number")).tag(BatchRenameRule.Mode.number)
                Text(store.t("Find and replace")).tag(BatchRenameRule.Mode.replace)
            }
            .labelsHidden()
            .pickerStyle(.segmented)

            if rule.mode == .number {
                TextField(store.t("browser.name"), text: $rule.baseName)
                    .textFieldStyle(.roundedBorder)
                HStack(spacing: 16) {
                    HStack(spacing: 6) {
                        Text(store.t("Start at"))
                        TextField("", value: Binding(get: { rule.start }, set: { rule.start = min(max($0, 0), 999_999) }),
                                  format: .number.grouping(.never))
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 60)
                    }
                    Stepper("\(store.t("Digits")): \(rule.digits)", value: $rule.digits, in: 1...6)
                    Picker(store.t("Order"), selection: $rule.order) {
                        Text(store.t("As shown")).tag(BatchRenameRule.Order.shown)
                        Text(store.t("browser.name")).tag(BatchRenameRule.Order.name)
                        Text(store.t("Date taken")).tag(BatchRenameRule.Order.dateTaken)
                    }
                }
                if hasPairs {
                    Text(store.t("Files with the same name, such as the photo and video of a Live Photo, share a number."))
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                HStack(spacing: 10) {
                    TextField(store.t("Find"), text: $rule.find).textFieldStyle(.roundedBorder)
                    Image(systemName: "arrow.right").foregroundStyle(Theme.tertiary)
                    TextField(store.t("Replace with"), text: $rule.replacement).textFieldStyle(.roundedBorder)
                }
            }
            preview
        }
        .task {
            let urls = urls
            items = await Task.detached(priority: .userInitiated) { urls.map { url in autoreleasepool { BatchRenameItem(reading: url) } } }.value
            await plan()
        }
        .task(id: rule) { await plan() }
    }

    private var preview: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(entries) { entry in
                    HStack(spacing: 8) {
                        Text(entry.url.lastPathComponent)
                            .foregroundStyle(Theme.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "arrow.right").font(.system(size: 9)).foregroundStyle(Theme.tertiary)
                        HStack(spacing: 6) {
                            Text(rule.isReady ? entry.newName : "—")
                                .foregroundStyle(entry.problem == nil || !rule.isReady ? Theme.text : Theme.red)
                            if rule.isReady, let problem = entry.problem {
                                Text(store.t(label(problem)))
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(Theme.red)
                                    .layoutPriority(1)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                }
            }
        }
        .frame(height: 220)
        .background(RoundedRectangle(cornerRadius: 9).fill(Theme.subtleFill))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Theme.stroke))
        .overlay { if items == nil { ProgressView().controlSize(.small) } }
    }

    private func label(_ problem: BatchRenameEntry.Problem) -> String {
        switch problem {
        case .invalid: return "Invalid name"
        case .duplicate: return "Duplicate name"
        case .exists: return "Already exists"
        }
    }

    private func plan() async {
        guard let items else { return }
        let rule = rule
        let planned = await Task.detached(priority: .userInitiated) { BatchRename.plan(items, rule: rule) }.value
        guard !Task.isCancelled, rule == self.rule else { return }
        entries = planned
        plannedRule = rule
    }
}

struct ConvertImagesSheet: View {
    let urls: [URL]
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore
    @State private var format = ImageFormat.jpg
    @State private var trashOriginals = false

    private var hint: String {
        switch format {
        case .jpg: return "JPG opens on practically every phone and computer."
        case .png: return "PNG keeps every detail and transparency, but photos become much larger."
        case .heic: return "HEIC files are small, but many non-Apple devices can’t open them."
        }
    }

    var body: some View {
        FileToolSheet(title: store.title("Convert Images…"), action: store.t("Convert"), enabled: true, run: run) {
            Text(String(format: store.t("Selected files: %d"), urls.count)).foregroundStyle(Theme.secondary)
            Picker(store.t("Format"), selection: $format) {
                ForEach(ImageFormat.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            Text(store.t(hint)).foregroundStyle(Theme.secondary)
            OriginalsOption(trashOriginals: $trashOriginals)
        }
    }

    private func run() {
        let urls = urls, format = format, trash = trashOriginals
        window.runFileTool(label: "Converting", done: "Converted files: %d", showsSizes: false, total: urls.count, store: store) { flag, progress in
            ImageTools.convert(urls, to: format, trashOriginals: trash, cancelFlag: flag, onProgress: progress)
        }
    }
}

struct ReduceFileSizeSheet: View {
    let urls: [URL]
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore
    @State private var maxBytes = 500_000
    @State private var trashOriginals = false

    private var hasPDF: Bool { urls.contains { $0.pathExtension.lowercased() == "pdf" } }
    private var hasImages: Bool { urls.contains(where: ImageTools.isImage) }

    var body: some View {
        FileToolSheet(title: store.title("Reduce File Size…"), action: store.t("Reduce"), enabled: true, run: run) {
            Text(String(format: store.t("Selected files: %d"), urls.count)).foregroundStyle(Theme.secondary)
            if hasImages {
                Picker(store.t("Largest size per picture"), selection: $maxBytes) {
                    ForEach([100_000, 250_000, 500_000, 1_000_000, 2_000_000], id: \.self) { size in
                        Text(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)).tag(size)
                    }
                }
                .pickerStyle(.segmented)
            }
            if hasPDF {
                Text(store.t("PDFs have no size limit here: only the pictures inside them are reduced."))
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            OriginalsOption(trashOriginals: $trashOriginals)
        }
    }

    private func run() {
        let urls = urls, maxBytes = maxBytes, trash = trashOriginals, suffix = store.t("compressed")
        window.runFileTool(label: "Reducing file size", done: "Reduced files: %d", showsSizes: true, total: urls.count, store: store) { flag, progress in
            ImageTools.compress(urls, maxBytes: maxBytes, suffix: suffix, trashOriginals: trash, cancelFlag: flag, onProgress: progress)
        }
    }
}

private struct OriginalsOption: View {
    @Binding var trashOriginals: Bool
    @EnvironmentObject var store: AppStore

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(store.t("New files are saved next to the originals.")).foregroundStyle(Theme.secondary)
            Toggle(store.t("Move originals to Trash"), isOn: $trashOriginals).toggleStyle(.checkbox)
        }
    }
}
