import SwiftUI
import AppKit

struct MovePlan: Identifiable {
    let id = UUID()
    let source: URL
    let dest: URL
    let category: String
    let size: Int64
    let conflict: Bool
}

enum DownloadClassifier {
    static let inProgressExtensions: Set<String> = ["download", "crdownload", "part", "tmp"]

    static func category(for item: FileItem) -> String {
        switch item.ext {
        case "mp4", "mov", "mkv", "avi", "webm", "m4v": return "Videos"
        case "png", "jpg", "jpeg", "heic", "gif", "webp", "tiff", "bmp", "svg": return "Images"
        case "pdf": return "PDFs"
        case "zip", "tar", "gz", "tgz", "7z", "rar", "bz2", "xz": return "Archives"
        case "dmg", "pkg", "mpkg": return "Installers"
        case "mp3", "m4a", "flac", "wav", "aac", "ogg": return "Audio"
        case "doc", "docx", "xls", "xlsx", "ppt", "pptx", "pages", "numbers", "key", "csv", "txt", "md", "rtf": return "Documents"
        case "swift", "py", "js", "ts", "json", "html", "css", "sh", "rs", "go": return "Code"
        default: return "Other"
        }
    }

    static func color(for category: String) -> Color {
        switch category {
        case "Videos": return Theme.teal
        case "Images": return Theme.orange
        case "PDFs": return Color(hex: 0xE5484D)
        case "Archives": return Color(hex: 0xA78BFA)
        case "Installers": return Color(hex: 0x8E8E99)
        case "Audio": return Theme.pink
        case "Documents": return Theme.blue
        case "Code": return Color(hex: 0x5E5CE6)
        default: return Theme.tertiary
        }
    }

    static func plan(for folder: URL) -> [MovePlan] {
        let items = DirectoryLoader.load(folder, showHidden: false)
        let fm = FileManager.default
        return items
            .filter { (!$0.isDirectory || $0.isPackage) && !inProgressExtensions.contains($0.ext) }
            .map { item in
                let category = category(for: item)
                let dest = folder
                    .appendingPathComponent(category, isDirectory: true)
                    .appendingPathComponent(item.name)
                return MovePlan(
                    source: item.url,
                    dest: dest,
                    category: category,
                    size: item.size,
                    conflict: fm.fileExists(atPath: dest.path)
                )
            }
            .sorted { $0.category < $1.category }
    }

    /// Moves the files of a plan. The kind folders stay on Undo: other files may be in them by then.
    static func apply(_ plans: [MovePlan]) throws -> [FileJournalEntry] {
        var journal: [FileJournalEntry] = []
        do {
            for plan in plans {
                try FileManager.default.createDirectory(at: plan.dest.deletingLastPathComponent(), withIntermediateDirectories: true)
                try FileManager.default.moveItem(at: plan.source, to: plan.dest)
                journal.append(FileJournalEntry(from: plan.source, to: plan.dest))
            }
        } catch {
            throw TransferBatchError(journal: journal, cause: error)
        }
        return journal
    }

    /// Whether a step of the Undo history sorted files of `folder`.
    static func isSort(_ journal: [FileJournalEntry], of folder: URL) -> Bool {
        let path = folder.standardizedFileURL.path
        return !journal.isEmpty && journal.allSatisfy {
            $0.kind == .moved && $0.from.deletingLastPathComponent().standardizedFileURL.path == path
                && $0.to.deletingLastPathComponent().deletingLastPathComponent().standardizedFileURL.path == path
                && $0.to.lastPathComponent == $0.from.lastPathComponent
        }
    }
}

struct SmartDownloadsView: View {
    let targetFolder: URL
    @EnvironmentObject var window: WindowState
    @State private var plans: [MovePlan] = []
    @State private var scanning = false
    @State private var showConfirm = false
    @State private var categoryFilter: String?

    private var movable: [MovePlan] { plans.filter { !$0.conflict } }
    private var conflicts: [MovePlan] { plans.filter { $0.conflict } }

    private var categoryCounts: [(name: String, count: Int, size: Int64)] {
        let grouped = Dictionary(grouping: plans, by: \.category)
        return grouped.map { ($0.key, $0.value.count, $0.value.reduce(0) { $0 + $1.size }) }
            .sorted { $0.size > $1.size }
    }

    private var shown: [MovePlan] {
        guard let categoryFilter else { return plans }
        return plans.filter { $0.category == categoryFilter }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ToolPageHeader(
                    title: L("Tidy \(targetFolder.displayName)"),
                    subtitle: L("Preview how loose files in “\(targetFolder.displayName)” will be grouped into kind folders. Active downloads are left alone and nothing is deleted."),
                    trailing: AnyView(
                        HStack(spacing: 8) {
                            if scanning { ProgressView().controlSize(.small) }
                            FileOSPillButton(title: "Rescan", symbol: "arrow.clockwise") { scan() }
                            if let last = window.undoSteps.last, DownloadClassifier.isSort(last, of: targetFolder) {
                                FileOSPillButton(title: "Undo Last Sort", symbol: "arrow.uturn.backward") { window.undoLast() }
                            }
                            if !movable.isEmpty {
                                FileOSPillButton(title: L("Sort \(movable.count) Files"), symbol: "wand.and.stars", prominent: true) {
                                    showConfirm = true
                                }
                            }
                        }
                    )
                )

                if !categoryCounts.isEmpty {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                        ForEach(categoryCounts, id: \.name) { entry in
                            let col = DownloadClassifier.color(for: entry.name)
                            let active = categoryFilter == entry.name
                            VStack(spacing: 6) {
                                FolderIcon(
                                    color: col,
                                    countText: L("\(entry.count) file\(L10n.s(entry.count))"),
                                    sizeText: ByteCountFormatter.string(fromByteCount: entry.size, countStyle: .file),
                                    width: 112
                                )
                                Text(L10n.ui(entry.name))
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Theme.text)
                                // The glass folder shows these on its front.
                                if FolderIconSettings.shared.style == .finder {
                                    Text("\(entry.count) file\(L10n.s(entry.count)) · \(ByteCountFormatter.string(fromByteCount: entry.size, countStyle: .file))")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(Theme.secondary)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .fileOSCard(selected: active)
                            .contentShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
                            .onTapGesture {
                                categoryFilter = active ? nil : entry.name
                            }
                        }
                    }
                }

                if plans.isEmpty && !scanning {
                    PanelCard {
                        HStack(spacing: 12) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 26))
                                .foregroundStyle(Theme.green)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(targetFolder.displayName) is tidy")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(Theme.text)
                                Text("No loose files to sort right now.")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Theme.secondary)
                            }
                        }
                    }
                } else {
                    // Lazy rows with cached icons: Downloads can hold thousands of files.
                    LazyVStack(spacing: 5) {
                        ForEach(shown) { plan in
                            HStack(spacing: 10) {
                                AsyncFileIcon(url: plan.source)
                                    .frame(width: 22, height: 22)
                                Text(plan.source.displayName)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(Theme.text)
                                    .lineLimit(1)
                                Spacer()
                                Text(Formatters.size(plan.size))
                                    .font(.system(size: 11).monospacedDigit())
                                    .foregroundStyle(Theme.tertiary)
                                Image(systemName: "arrow.right")
                                    .font(.system(size: 9))
                                    .foregroundStyle(Theme.tertiary)
                                StatusPill(text: "\(plan.category)/", color: DownloadClassifier.color(for: plan.category))
                                if plan.conflict {
                                    StatusPill(text: "Exists · skipped", color: Theme.orange)
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .fileOSCard()
                        }
                    }
                }
            }
            .padding(22)
        }
        .background(Theme.windowBG)
        .confirmationDialog(
            "Move \(movable.count) files into kind folders inside \(targetFolder.displayName)?",
            isPresented: $showConfirm,
            titleVisibility: .visible
        ) {
            Button("Sort Files") { apply() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(conflicts.isEmpty ? "You can undo afterwards." : "\(conflicts.count) conflicting files will be left in place. You can undo afterwards.")
        }
        .task(id: targetFolder) { scan() }
        // Sorting, Undo and Redo, also from the menu, change what is left to sort.
        // A step leaves the list when its undo starts, too early to look again.
        .onChange(of: window.undoSteps.count) { before, after in if after > before { scan() } }
        .onChange(of: window.replays) { scan() }
    }

    private func scan() {
        scanning = true
        let url = targetFolder
        Task {
            plans = await Task.detached(priority: .userInitiated) {
                DownloadClassifier.plan(for: url)
            }.value
            scanning = false
        }
    }

    private func apply() {
        let ops = movable
        window.performRecorded {
            let journal = try DownloadClassifier.apply(ops)
            return (journal, L("Sorted \(journal.count) file\(L10n.s(journal.count)) into kind folders"))
        }
    }
}
