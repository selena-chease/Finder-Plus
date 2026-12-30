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
    var duplicateKeepers: [URL: URL] = [:]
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

        // A newer scan, or leaving the page, ends this one before its slow parts.
        if Task.isCancelled { return [] }

        // 2. Duplicates (size bucket + SHA256 hash on Downloads/Desktop/Documents, >= 1 MB)
        let matches = findDuplicates(in: [
            home.appendingPathComponent("Downloads"),
            home.appendingPathComponent("Desktop"),
            home.appendingPathComponent("Documents"),
        ])
        let dupURLs = matches.keys.sorted { $0.path < $1.path }
        if !dupURLs.isEmpty {
            let dupSize = dupURLs.reduce(Int64(0)) {
                $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
            }
            categories.append(CleanCategory(
                id: "duplicates", name: "Duplicates",
                note: L("\(dupURLs.count) matching data copies. Review before deleting."),
                color: Theme.pink, symbol: "doc.on.doc.fill",
                size: dupSize, urls: dupURLs, mode: .trash, safe: false, duplicateKeepers: matches
            ))
        }

        if Task.isCancelled { return [] }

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
            // Match the app name at the start of the file name and on a word
            // boundary: "arc-1.2.dmg" is Arc's installer, "research.dmg" is not.
            let alreadyInstalled = installedAppNames.contains { name in
                guard name.count >= 3, stem.hasPrefix(name) else { return false }
                let next = stem.dropFirst(name.count).first
                return next.map { !$0.isLetter } ?? true
            }
            // An unknown date is not evidence that the file is old.
            return alreadyInstalled || (lastTouched(added: item.added, modified: item.modified).map { $0 < monthAgo } ?? false)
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
        // Folders macOS keeps to itself (Safari's, HomeKit's and others without Full
        // Disk Access) can't be measured or moved, so they are not offered.
        let cacheItems = topLevel(of: caches).filter {
            !["Homebrew", "pip", "Yarn", "CocoaPods"].contains($0.lastPathComponent)
                && fm.isReadableFile(atPath: $0.path) && fm.isDeletableFile(atPath: $0.path)
        }
        if Task.isCancelled { return [] }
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
                id: "trash", name: L10n.t("sidebar.trash", language: L10n.active),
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

        if Task.isCancelled { return [] }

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
            // All of them are measured: all of them would be moved to the Trash.
            let size = unusedApps.reduce(Int64(0)) { $0 + FileOps.directorySize($1.url, maxFiles: 2_000) }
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
            !$0.isBrowsable && (lastTouched(added: $0.added, modified: $0.modified) ?? .now) < ninetyDaysAgo && !["dmg", "pkg", "mpkg"].contains($0.ext)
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

    /// When a download was last changed or arrived in its folder, whichever is
    /// later. A file copied from a drive, sent by AirDrop or taken out of an
    /// archive keeps its old date of change, and is still new here.
    static func lastTouched(added: Date?, modified: Date?) -> Date? {
        guard let added else { return modified }
        return modified.map { max($0, added) } ?? added
    }

    static func findDuplicates(in roots: [URL]) -> [URL: URL] {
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
                bySize[Int64(sz), default: []].append(url.standardizedFileURL)
            }
        }
        var spares: [URL: URL] = [:]
        for (_, candidates) in bySize where candidates.count >= 2 {
            var seen: [SHA256.Digest: URL] = [:]
            for url in candidates.sorted(by: { $0.path < $1.path }).prefix(20) {
                guard let hash = fullSHA256(url) else { continue }
                if let keeper = seen[hash] {
                    guard url != keeper else { continue }
                    spares[url] = keeper
                } else {
                    seen[hash] = url
                }
            }
        }
        return spares
    }

    // Stream the entire data fork, including the tail. Reject special files,
    // symlinks, short reads, and files that change while being hashed.
    static func fullSHA256(_ url: URL) -> SHA256.Digest? {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var before = stat(), after = stat(), current = stat()
        guard fstat(fd, &before) == 0, (before.st_mode & S_IFMT) == S_IFREG,
              before.st_nlink == 1, hasNoResourceFork(fd) else { return nil }
        var digest = SHA256()
        var bytes: Int64 = 0
        do {
            while let chunk = try handle.read(upToCount: 1024 * 1024), !chunk.isEmpty {
                guard !Task.isCancelled else { return nil }
                digest.update(data: chunk)
                bytes += Int64(chunk.count)
            }
        } catch { return nil }
        guard fstat(fd, &after) == 0, lstat(url.path, &current) == 0,
              bytes == before.st_size, sameFile(before, after), sameFile(after, current),
              after.st_nlink == 1, hasNoResourceFork(fd) else { return nil }
        return digest.finalize()
    }

    // A data-fork match alone is insufficient for files that carry resource
    // fork content. Hard links also do not represent separately stored copies.
    private static func hasNoResourceFork(_ fd: Int32) -> Bool {
        let size = fgetxattr(fd, "com.apple.ResourceFork", nil, 0, 0, 0)
        if size == 0 { return true }
        return size < 0 && (errno == ENOATTR || errno == ENOTSUP || errno == EOPNOTSUPP)
    }

    private static func sameFile(_ a: stat, _ b: stat) -> Bool {
        a.st_dev == b.st_dev && a.st_ino == b.st_ino && a.st_size == b.st_size &&
        a.st_mtimespec.tv_sec == b.st_mtimespec.tv_sec && a.st_mtimespec.tv_nsec == b.st_mtimespec.tv_nsec &&
        a.st_ctimespec.tv_sec == b.st_ctimespec.tv_sec && a.st_ctimespec.tv_nsec == b.st_ctimespec.tv_nsec
    }

    static func revalidatedDuplicates(_ matches: [URL: URL], excluding targets: Set<URL>) -> [URL] {
        let paths = targets.map { $0.resolvingSymlinksInPath().standardizedFileURL.path }
        return matches.keys.sorted { $0.path < $1.path }.filter { candidate in
            guard let keeper = matches[candidate], keeper != candidate else { return false }
            let keeperPath = keeper.resolvingSymlinksInPath().standardizedFileURL.path
            guard !paths.contains(where: { keeperPath == $0 || keeperPath.hasPrefix($0 + "/") }) else { return false }
            var keeperBefore = stat(), candidateBefore = stat(), keeperAfter = stat(), candidateAfter = stat()
            guard lstat(keeper.path, &keeperBefore) == 0, lstat(candidate.path, &candidateBefore) == 0,
                  (keeperBefore.st_mode & S_IFMT) == S_IFREG, (candidateBefore.st_mode & S_IFMT) == S_IFREG,
                  keeperBefore.st_dev != candidateBefore.st_dev || keeperBefore.st_ino != candidateBefore.st_ino,
                  let original = fullSHA256(keeper), let copy = fullSHA256(candidate),
                  lstat(keeper.path, &keeperAfter) == 0, lstat(candidate.path, &candidateAfter) == 0,
                  sameFile(keeperBefore, keeperAfter), sameFile(candidateBefore, candidateAfter) else { return false }
            return original == copy
        }
    }

}

struct SmartCleanView: View {
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore
    @State private var categories: [CleanCategory] = []
    @State private var selected: Set<String> = []
    @State private var scanning = false
    // Only the newest scan may publish; cleaning invalidates scans in flight.
    @State private var scanGeneration = 0
    @State private var scanTask: Task<[CleanCategory], Never>?
    /// Safe categories the user unticked, and others they ticked: a new scan
    /// (Look Again, Undo) keeps these choices instead of ticking everything safe again.
    @State private var declined: Set<String> = []
    @State private var chosen: Set<String> = []
    @State private var showConfirm = false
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
                    title: store.t("sidebar.freeUpSpace"),
                    subtitle: "Keep your Mac roomy. Nothing goes until you’ve seen it, everything goes to the Trash, and Undo brings it back.",
                    trailing: AnyView(
                        HStack(spacing: 8) {
                            if scanning { ProgressView().controlSize(.small) }
                            FileOSPillButton(title: "Look Again", symbol: "arrow.clockwise") {
                                scan()
                            }
                            if window.canUndo {
                                FileOSPillButton(title: "Undo", symbol: "arrow.uturn.backward") {
                                    undo()
                                }
                            }
                            if !selected.isEmpty {
                                FileOSPillButton(
                                    title: selectedSize > 0 ? L("Clear \(Formatters.amount(selectedSize))") : "Clear",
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
                            Text(Formatters.amount(diskFree))
                                .font(.system(size: 28, weight: .bold, design: .rounded))
                                .foregroundStyle(Theme.text)
                            Text("free of \(Formatters.amount(diskTotal)) · \(Formatters.amount(used)) used")
                                .font(.system(size: 12.5))
                                .foregroundStyle(Theme.secondary)
                            Spacer()
                            if selectedSize > 0 {
                                StatusPill(text: L("\(Formatters.amount(selectedSize)) selected"), color: Theme.green)
                            }
                        }

                        let reclaim = Double(min(used, max(0, selectedSize)))
                        let remainingUsed = max(0, Double(used) - reclaim)
                        let segs: [StorageSegment] = [
                            StorageSegment(label: "Could be freed", value: reclaim, color: Theme.green, detail: Formatters.size(selectedSize), striped: true),
                            StorageSegment(label: "Used", value: remainingUsed, color: Theme.accent, detail: Formatters.amount(Int64(remainingUsed))),
                            StorageSegment(label: "Free", value: Double(diskFree), color: Theme.orange, detail: Formatters.amount(diskFree)),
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
                                .foregroundStyle(Theme.greenText)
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
                            Text(Formatters.size(safeTotal))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Theme.secondary)
                        }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: Self.cardMinWidth), spacing: 14)], spacing: 14) {
                            ForEach(safeItems) { categoryCard($0) }
                        }
                    }

                    let yourCall = categories.filter { !$0.safe }
                    if !yourCall.isEmpty {
                        HStack(spacing: 8) {
                            StatusPill(text: "Your call", color: Theme.orange, symbol: "exclamationmark.triangle.fill")
                            Text(Formatters.size(yourCallTotal))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Theme.secondary)
                        }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: Self.cardMinWidth), spacing: 14)], spacing: 14) {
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
            selectedSize > 0 ? Text("Clear \(Formatters.amount(selectedSize))?") : Text("Clear"),
            isPresented: $showConfirm,
            titleVisibility: .visible
        ) {
            // A destructive button is red and is not what Return presses.
            Button(hasPermanent ? "Clear (Trash is permanently deleted)" : "Move to Trash", role: hasPermanent ? .destructive : nil) { clean() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(hasPermanent ? "Emptying the Trash cannot be undone. Other items go to the Trash and can be restored." : "Items are moved to the Trash. You can undo afterwards.")
        }
        .onChange(of: window.replays) { scan() }
        .onDisappear {
            scanTask?.cancel()
            // Its result is not shown any more.
            scanGeneration += 1
            scanning = false
        }
        .task {
            scan()
            if let disk = await DiskSpace.read() { diskTotal = disk.total; diskFree = disk.free }
        }
    }

    /// Room for the size, Inspect and the pill on one line in every language; German needs the most, 331.
    private static let cardMinWidth: CGFloat = 332

    private func categoryCard(_ cat: CleanCategory) -> some View {
        let isSelected = selected.contains(cat.id)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                FolderIcon(color: cat.color, symbol: cat.symbol, width: 52)
                Spacer()
                Button {
                    if isSelected { selected.remove(cat.id) }
                    else { selected.insert(cat.id) }
                } label: {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 18))
                        .foregroundStyle(isSelected ? Theme.accentText : Theme.tertiary)
                        // Easier to hit in the corner of the card, which looks as before.
                        .padding(6)
                        .contentShape(Rectangle())
                        .padding(-6)
                }
                .buttonStyle(.plain)
                .help(isSelected ? "Deselect" : "Select")
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(L10n.ui(cat.name))
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Theme.text)
                Text(L10n.ui(cat.note))
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(2)
            }
            HStack {
                Text(Formatters.size(cat.size))
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.text)
                Spacer()
                Button("Inspect") { inspected = cat }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.accentText)
                StatusPill(text: cat.safe ? "Safe to clear" : "Your call", color: cat.safe ? Theme.green : Theme.orange)
                    .lineLimit(1)
            }
        }
        .padding(14)
        .fileOSCard(selected: isSelected)
        .contentShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
        .onTapGesture {
            if isSelected {
                selected.remove(cat.id); chosen.remove(cat.id)
                if cat.safe { declined.insert(cat.id) }
            } else {
                selected.insert(cat.id); declined.remove(cat.id)
                if !cat.safe { chosen.insert(cat.id) }
            }
        }
    }

    private func scan() {
        scanning = true
        scanGeneration += 1
        let generation = scanGeneration
        // The scan before this one reads whole files to find duplicates; it stops
        // rather than running on beside the new one.
        scanTask?.cancel()
        let work = Task.detached(priority: .userInitiated) { CleanScanner.scan() }
        scanTask = work
        Task {
            let found = await work.value
            guard generation == scanGeneration else { return }
            categories = found
            selected = Set(found.filter { $0.safe ? !declined.contains($0.id) : chosen.contains($0.id) }.map(\.id))
            store.freeableHint = found.filter(\.safe).reduce(Int64(0)) { $0 + $1.size }
            scanning = false
        }
    }

    private func clean() {
        let targets = categories.filter { selected.contains($0.id) }
        // A scan still running would list the items about to be removed.
        scanGeneration += 1
        scanning = false
        window.perform {
            var done: [FileJournalEntry] = []
            // An item can sit in two categories (an old installer that is also a
            // big file): handle it once, or the second attempt fails the batch.
            var handled = Set<URL>()
            var trashed: Int64 = 0, emptied: Int64 = 0
            var skippedDuplicates = 0
            // One item that can't be moved (in use, or owned by the system) is
            // counted and left; the rest still goes.
            var failed = 0
            let deleting = Set(targets.flatMap(\.urls))
            for category in targets {
                let failedBefore = failed
                switch category.mode {
                case .trash:
                    for url in category.urls where handled.insert(url).inserted {
                        if category.id == "duplicates" {
                            // Check each pair immediately before its move, so a
                            // long batch does not use earlier hash results.
                            guard let keeper = category.duplicateKeepers[url],
                                  CleanScanner.revalidatedDuplicates([url: keeper], excluding: deleting) == [url] else {
                                skippedDuplicates += 1
                                continue
                            }
                        }
                        do { done.append(contentsOf: try FileOps.trash([url])) } catch { failed += 1 }
                    }
                    // The size is of the whole category: it is only named when all of it went.
                    if failed == failedBefore, category.id != "duplicates" || skippedDuplicates == 0 { trashed += category.size }
                case .empty:
                    for url in category.urls where handled.insert(url).inserted {
                        do { try FileManager.default.removeItem(at: url) } catch { failed += 1 }
                    }
                    if failed == failedBefore { emptied += category.size }
                }
            }
            let completedJournal = done
            if targets.contains(where: { $0.mode == .empty }) { await window.forgetMissingUndoSteps() }
            // What was chosen by hand is done; a new scan starts from the usual picks.
            await MainActor.run {
                chosen = []
                window.recordUndo(completedJournal)
                showWhatIsLeft()
            }
            // Space comes back only once the Trash is emptied, so only that is called freed.
            let results = [
                emptied > 0 ? L("Freed about \(Formatters.amount(emptied))") : nil,
                trashed > 0 ? L("Moved about \(Formatters.amount(trashed)) to the Trash") : nil,
                skippedDuplicates > 0 ? L("\(skippedDuplicates) changed or unsafe duplicates skipped") : nil,
                failed > 0 ? L("\(failed) items could not be removed") : nil,
            ].compactMap { $0 }
            return results.isEmpty ? L("Done") : results.joined(separator: " · ")
        }
    }

    /// Empties the list before the new scan, so nothing removed can be cleared again meanwhile.
    private func showWhatIsLeft() {
        categories = []
        selected = []
        scan()
    }

    private func undo() {
        window.undoLast()
    }
}

struct CleanInspectSheet: View {
    let category: CleanCategory
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L10n.ui(category.name))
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
                            AsyncFileIcon(url: url)
                                .frame(width: 16, height: 16)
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
                            .foregroundStyle(Theme.accentText)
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
