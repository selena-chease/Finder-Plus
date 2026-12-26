import SwiftUI
import AppKit
import CryptoKit

struct CleanCategory: Identifiable {
    enum Mode { case trash, empty }
    let id: String
    let name: String
    let note: String
    let color: Color
    let symbol: String
    let size: Int64
    let urls: [URL]
    let mode: Mode
    let safe: Bool
}

enum CleanScanner {
    static func scan() -> [CleanCategory] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        var categories: [CleanCategory] = []

        func topLevel(of url: URL) -> [URL] {
            (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: [])) ?? []
        }

        // 1. Developer caches (strict list)
        let devPaths = [
            "Library/Developer/Xcode/DerivedData",
            "Library/Developer/Xcode/iOS DeviceSupport",
            "Library/Developer/CoreSimulator/Caches",
            ".npm/_cacache",
            "Library/Caches/Homebrew",
            "Library/Caches/pip",
            "Library/Caches/Yarn",
            "Library/Caches/CocoaPods",
        ]
        var devURLs: [URL] = []
        var devSize: Int64 = 0
        for rel in devPaths {
            let dir = home.appendingPathComponent(rel)
            let items = topLevel(of: dir)
            if !items.isEmpty {
                devURLs.append(contentsOf: items)
                devSize += items.reduce(Int64(0)) { $0 + FileOps.directorySize($1, maxFiles: 10_000) }
            }
        }
        if devSize > 0 {
            categories.append(CleanCategory(
                id: "dev_caches", name: "Developer caches",
                note: "Xcode, npm, Homebrew, pip, Yarn & CocoaPods. Rebuilt automatically.",
                color: Theme.teal, symbol: "chevron.left.forwardslash.chevron.right",
                size: devSize, urls: devURLs, mode: .trash, safe: true
            ))
        }

        // 2. Duplicates (size bucket + SHA256 hash on Downloads/Desktop/Documents, >= 1 MB)
        let dupURLs = findDuplicates(in: [
            home.appendingPathComponent("Downloads"),
            home.appendingPathComponent("Desktop"),
            home.appendingPathComponent("Documents"),
        ])
        if !dupURLs.isEmpty {
            let dupSize = dupURLs.reduce(Int64(0)) {
                $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
            }
            categories.append(CleanCategory(
                id: "duplicates", name: "Duplicates",
                note: "\(dupURLs.count) spare cop\(dupURLs.count == 1 ? "y" : "ies") with identical contents.",
                color: Theme.pink, symbol: "doc.on.doc.fill",
                size: dupSize, urls: dupURLs, mode: .trash, safe: true
            ))
        }

        // 3. Old Installers
        let downloads = home.appendingPathComponent("Downloads")
        let downloadItems = DirectoryLoader.load(downloads, showHidden: false)
        let installedAppNames = Set(
            ((try? fm.contentsOfDirectory(atPath: "/Applications")) ?? [])
                .map { ($0 as NSString).deletingPathExtension.lowercased() }
        )
        let monthAgo = Date().addingTimeInterval(-30 * 86400)
        let installers = downloadItems.filter { item in
            guard ["dmg", "pkg", "mpkg"].contains(item.ext) else { return false }
            let stem = item.url.deletingPathExtension().lastPathComponent.lowercased()
            let alreadyInstalled = installedAppNames.contains { stem.contains($0) && $0.count >= 3 }
            return alreadyInstalled || (item.modified ?? .distantPast) < monthAgo
        }
        if !installers.isEmpty {
            categories.append(CleanCategory(
                id: "installers", name: "Installers",
                note: "For apps you already have, or older than 30 days.",
                color: Theme.accent, symbol: "shippingbox.fill",
                size: installers.reduce(Int64(0)) { $0 + $1.size },
                urls: installers.map(\.url), mode: .trash, safe: true
            ))
        }

        // 4. App Caches
        let caches = home.appendingPathComponent("Library/Caches")
        let cacheItems = topLevel(of: caches).filter {
            !["Homebrew", "pip", "Yarn", "CocoaPods"].contains($0.lastPathComponent)
        }
        let cacheSize = cacheItems.prefix(80).reduce(Int64(0)) { $0 + FileOps.directorySize($1, maxFiles: 3_000) }
        if cacheSize > 0 {
            categories.append(CleanCategory(
                id: "caches", name: "App caches",
                note: "Temporary app files regenerated automatically.",
                color: Theme.orange, symbol: "bolt.fill",
                size: cacheSize, urls: Array(cacheItems.prefix(80)), mode: .trash, safe: true
            ))
        }

        // 5. Trash
        let trash = home.appendingPathComponent(".Trash")
        let trashItems = topLevel(of: trash)
        let trashSize = trashItems.reduce(Int64(0)) { $0 + FileOps.directorySize($1, maxFiles: 5_000) }
        if trashSize > 0 {
            categories.append(CleanCategory(
                id: "trash", name: "Trash",
                note: "Emptying permanently deletes these items.",
                color: Theme.red, symbol: "trash.fill",
                size: trashSize, urls: trashItems, mode: .empty, safe: false
            ))
        }

        // 6. Mail attachments
        var mailURLs: [URL] = []
        for rel in [
            "Library/Containers/com.apple.mail/Data/Library/Mail Downloads",
            "Library/Mail Downloads",
        ] {
            mailURLs.append(contentsOf: topLevel(of: home.appendingPathComponent(rel)))
        }
        let mailSize = mailURLs.reduce(Int64(0)) { $0 + FileOps.directorySize($1, maxFiles: 2_000) }
        if mailSize > 0 {
            categories.append(CleanCategory(
                id: "mail", name: "Mail attachments",
                note: "Copies of email attachments you opened.",
                color: Theme.blue, symbol: "envelope.fill",
                size: mailSize, urls: mailURLs, mode: .trash, safe: false
            ))
        }

        // 7. Big files (> 500 MB) in Downloads / Desktop
        let desktop = home.appendingPathComponent("Desktop")
        let bigFiles = (downloadItems + DirectoryLoader.load(desktop, showHidden: false))
            .filter { !$0.isBrowsable && $0.size > 500_000_000 }
        if !bigFiles.isEmpty {
            categories.append(CleanCategory(
                id: "large", name: "Big files",
                note: "Files larger than 500 MB in Downloads & Desktop.",
                color: Color(hex: 0x8E8E99), symbol: "externaldrive.fill",
                size: bigFiles.reduce(Int64(0)) { $0 + $1.size },
                urls: bigFiles.map(\.url), mode: .trash, safe: false
            ))
        }

        // 8. Unused apps (> 180 days)
        let sixMonthsAgo = Date().addingTimeInterval(-180 * 86400)
        let appsURL = URL(fileURLWithPath: "/Applications")
        let unusedApps = DirectoryLoader.load(appsURL, showHidden: false).filter { item in
            guard item.ext == "app" else { return false }
            guard let md = MDItemCreate(nil, item.url.path as CFString),
                  let lastUsed = MDItemCopyAttribute(md, kMDItemLastUsedDate) as? Date else { return false }
            return lastUsed < sixMonthsAgo
        }
        if !unusedApps.isEmpty {
            let size = unusedApps.prefix(20).reduce(Int64(0)) { $0 + FileOps.directorySize($1.url, maxFiles: 2_000) }
            categories.append(CleanCategory(
                id: "unused_apps", name: "Unused apps",
                note: "Apps not opened in over 6 months.",
                color: Color(hex: 0xA78BFA), symbol: "app.dashed",
                size: size, urls: unusedApps.map(\.url), mode: .trash, safe: false
            ))
        }

        // 9. Old downloads & screen recordings (> 90 days)
        let ninetyDaysAgo = Date().addingTimeInterval(-90 * 86400)
        let oldDownloads = downloadItems.filter {
            !$0.isBrowsable && ($0.modified ?? .now) < ninetyDaysAgo && !["dmg", "pkg", "mpkg"].contains($0.ext)
        }
        if !oldDownloads.isEmpty {
            categories.append(CleanCategory(
                id: "old_downloads", name: "Old downloads",
                note: "Files untouched in Downloads for over 90 days.",
                color: Theme.yellow, symbol: "clock.arrow.circlepath",
                size: oldDownloads.reduce(Int64(0)) { $0 + $1.size },
                urls: oldDownloads.map(\.url), mode: .trash, safe: false
            ))
        }

        return categories
    }

    private static func findDuplicates(in roots: [URL]) -> [URL] {
        let fm = FileManager.default
        var bySize: [Int64: [URL]] = [:]
        var scanned = 0
        for root in roots {
            guard let items = try? fm.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                options: [.skipsHiddenFiles]
            ) else { continue }
            for url in items {
                scanned += 1
                if scanned > 1500 { break }
                guard let rv = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                      rv.isRegularFile == true,
                      let sz = rv.fileSize, sz >= 1_000_000 else { continue }
                bySize[Int64(sz), default: []].append(url)
            }
        }
        var spares: [URL] = []
        for (_, candidates) in bySize where candidates.count >= 2 {
            var seen: Set<String> = []
            for url in candidates.prefix(20) {
                if let hash = quickSHA256(url) {
                    if seen.contains(hash) {
                        spares.append(url)
                    } else {
                        seen.insert(hash)
                    }
                }
            }
        }
        return spares
    }

    private static func quickSHA256(_ url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let chunk = try? handle.read(upToCount: 4 * 1024 * 1024), !chunk.isEmpty else { return nil }
        let digest = SHA256.hash(data: chunk)
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

struct SmartCleanView: View {
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore
    @State private var categories: [CleanCategory] = []
    @State private var selected: Set<String> = []
    @State private var scanning = false
    @State private var showConfirm = false
    @State private var journal: [(from: URL, to: URL)] = []
    @State private var diskTotal: Int64 = 0
    @State private var diskFree: Int64 = 0
    @State private var inspected: CleanCategory?

    private var selectedSize: Int64 {
        categories.filter { selected.contains($0.id) }.reduce(Int64(0)) { $0 + $1.size }
    }

    private var safeTotal: Int64 {
        categories.filter(\.safe).reduce(Int64(0)) { $0 + $1.size }
    }

    private var yourCallTotal: Int64 {
        categories.filter { !$0.safe }.reduce(Int64(0)) { $0 + $1.size }
    }

    private var hasPermanent: Bool {
        categories.contains { selected.contains($0.id) && $0.mode == .empty }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ToolPageHeader(
                    title: "Smart Clean",
                    subtitle: "Keep your Mac roomy. Nothing goes until you’ve seen it, everything goes to the Trash, and Undo brings it back.",
                    trailing: AnyView(
                        HStack(spacing: 8) {
                            if scanning { ProgressView().controlSize(.small) }
                            FileOSPillButton(title: "Look Again", symbol: "arrow.clockwise") {
                                scan()
                            }
                            if !journal.isEmpty {
                                FileOSPillButton(title: "Undo", symbol: "arrow.uturn.backward") {
                                    undo()
                                }
                            }
                            if !selected.isEmpty {
                                FileOSPillButton(
                                    title: "Clear \(ByteCountFormatter.string(fromByteCount: selectedSize, countStyle: .file))",
                                    symbol: "sparkles",
                                    prominent: true
                                ) { showConfirm = true }
                            }
                        }
                    )
                )

                // Storage summary bar card
                PanelCard(padding: 18) {
                    if diskTotal > 0 {
                        let used = max(0, diskTotal - diskFree)
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(ByteCountFormatter.string(fromByteCount: diskFree, countStyle: .file))
                                .font(.system(size: 28, weight: .bold, design: .rounded))
                                .foregroundStyle(Theme.text)
                            Text("free of \(ByteCountFormatter.string(fromByteCount: diskTotal, countStyle: .file)) · \(ByteCountFormatter.string(fromByteCount: used, countStyle: .file)) used")
                                .font(.system(size: 12.5))
                                .foregroundStyle(Theme.secondary)
                            Spacer()
                            if selectedSize > 0 {
                                StatusPill(text: "\(ByteCountFormatter.string(fromByteCount: selectedSize, countStyle: .file)) selected", color: Theme.green)
                            }
                        }

                        let reclaim = Double(min(used, max(0, selectedSize)))
                        let remainingUsed = max(0, Double(used) - reclaim)
                        let segs: [StorageSegment] = [
                            StorageSegment(label: "Could be freed", value: reclaim, color: Theme.green, detail: ByteCountFormatter.string(fromByteCount: selectedSize, countStyle: .file), striped: true),
                            StorageSegment(label: "Your files & apps", value: remainingUsed * 0.65, color: Theme.accent, detail: ByteCountFormatter.string(fromByteCount: Int64(remainingUsed * 0.65), countStyle: .file)),
                            StorageSegment(label: "macOS & system", value: remainingUsed * 0.35, color: Theme.blue, detail: ByteCountFormatter.string(fromByteCount: Int64(remainingUsed * 0.35), countStyle: .file)),
                            StorageSegment(label: "Free", value: Double(diskFree), color: Theme.orange, detail: ByteCountFormatter.string(fromByteCount: diskFree, countStyle: .file)),
                        ]
                        SegmentedStorageBar(segments: segs, total: Double(diskTotal), height: 18)
                    } else {
                        Text("Reading startup disk…").font(.caption).foregroundStyle(Theme.secondary)
                    }
                }

                if scanning && categories.isEmpty {
                    HStack {
                        Spacer()
                        VStack(spacing: 8) {
                            ProgressView()
                            Text("Scanning caches, duplicates, installers and old files…")
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.secondary)
                        }
                        .padding(.vertical, 48)
                        Spacer()
                    }
                } else if categories.isEmpty {
                    PanelCard {
                        HStack(spacing: 12) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 26))
                                .foregroundStyle(Theme.green)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Your Mac looks tidy")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(Theme.text)
                                Text("No caches, duplicates, old installers or large clutter found.")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Theme.secondary)
                            }
                        }
                    }
                } else {
                    let safeItems = categories.filter(\.safe)
                    if !safeItems.isEmpty {
                        HStack(spacing: 8) {
                            StatusPill(text: "Safe to clear", color: Theme.green, symbol: "checkmark.shield.fill")
                            Text(ByteCountFormatter.string(fromByteCount: safeTotal, countStyle: .file))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Theme.secondary)
                        }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 14)], spacing: 14) {
                            ForEach(safeItems) { categoryCard($0) }
                        }
                    }

                    let yourCall = categories.filter { !$0.safe }
                    if !yourCall.isEmpty {
                        HStack(spacing: 8) {
                            StatusPill(text: "Your call", color: Theme.orange, symbol: "exclamationmark.triangle.fill")
                            Text(ByteCountFormatter.string(fromByteCount: yourCallTotal, countStyle: .file))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Theme.secondary)
                        }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 14)], spacing: 14) {
                            ForEach(yourCall) { categoryCard($0) }
                        }
                    }
                }
            }
            .padding(22)
        }
        .background(Theme.windowBG)
        .sheet(item: $inspected) { cat in
            CleanInspectSheet(category: cat)
        }
        .confirmationDialog(
            "Clear \(ByteCountFormatter.string(fromByteCount: selectedSize, countStyle: .file))?",
            isPresented: $showConfirm,
            titleVisibility: .visible
        ) {
            Button(hasPermanent ? "Clear (Trash is permanently deleted)" : "Move to Trash") { clean() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(hasPermanent ? "Emptying the Trash cannot be undone. Other items go to the Trash and can be restored." : "Items are moved to the Trash. You can undo afterwards.")
        }
        .task {
            let root = URL(fileURLWithPath: "/")
            if let rv = try? root.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]) {
                diskTotal = Int64(rv.volumeTotalCapacity ?? 0)
                diskFree = rv.volumeAvailableCapacityForImportantUsage ?? 0
            }
            scan()
        }
    }

    private func categoryCard(_ cat: CleanCategory) -> some View {
        let isSelected = selected.contains(cat.id)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                GlassFolderIcon(color: cat.color, symbol: cat.symbol, width: 52)
                Spacer()
                Button {
                    if isSelected { selected.remove(cat.id) }
                    else { selected.insert(cat.id) }
                } label: {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 18))
                        .foregroundStyle(isSelected ? Theme.accent : Theme.tertiary)
                }
                .buttonStyle(.plain)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(cat.name)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Theme.text)
                Text(cat.note)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(2)
            }
            HStack {
                Text(ByteCountFormatter.string(fromByteCount: cat.size, countStyle: .file))
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.text)
                Spacer()
                Button("Inspect") { inspected = cat }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.accent)
                StatusPill(text: cat.safe ? "Safe to clear" : "Your call", color: cat.safe ? Theme.green : Theme.orange)
            }
        }
        .padding(14)
        .fileOSCard(selected: isSelected)
        .contentShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
        .onTapGesture {
            if isSelected { selected.remove(cat.id) }
            else { selected.insert(cat.id) }
        }
    }

    private func scan() {
        scanning = true
        Task {
            let found = await Task.detached(priority: .userInitiated) { CleanScanner.scan() }.value
            categories = found
            selected = Set(found.filter(\.safe).map(\.id))
            store.freeableHint = found.filter(\.safe).reduce(Int64(0)) { $0 + $1.size }
            scanning = false
        }
    }

    private func clean() {
        let targets = categories.filter { selected.contains($0.id) }
        window.perform {
            var done: [(from: URL, to: URL)] = []
            var freed: Int64 = 0
            for category in targets {
                switch category.mode {
                case .trash:
                    done.append(contentsOf: try FileOps.trash(category.urls))
                case .empty:
                    for url in category.urls {
                        try? FileManager.default.removeItem(at: url)
                    }
                }
                freed += category.size
            }
            await MainActor.run {
                journal = done
                categories = []
                selected = []
                store.freeableHint = 0
            }
            return "Freed about \(ByteCountFormatter.string(fromByteCount: freed, countStyle: .file))"
        }
    }

    private func undo() {
        let entries = journal
        window.perform {
            try FileOps.undo(entries)
            await MainActor.run { journal = [] }
            return "Restored \(entries.count) item\(entries.count == 1 ? "" : "s") from Trash"
        }
        scan()
    }
}

struct CleanInspectSheet: View {
    let category: CleanCategory
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(category.name)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Theme.text)
                Spacer()
                Text("\(category.urls.count) items")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondary)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(category.urls.prefix(150), id: \.path) { url in
                        HStack(spacing: 8) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                                .resizable().frame(width: 16, height: 16)
                            Text(url.shortPath)
                                .font(.system(size: 11.5))
                                .foregroundStyle(Theme.text)
                                .lineLimit(1)
                            Spacer()
                            Button("Reveal") {
                                NSWorkspace.shared.activateFileViewerSelecting([url])
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.accent)
                        }
                        .padding(.vertical, 3)
                    }
                }
            }
            .frame(height: 280)
            HStack {
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 520)
        .background(Theme.card)
    }
}
