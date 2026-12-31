import SwiftUI
import Combine
import Darwin

/// Compares two folders item by item. Items belong together when their names are
/// the same, ignoring case as macOS drives do. Files are the same when size and
/// date match or, if asked, when their contents do.
enum FolderComparison {
    enum Status: Equatable, Sendable {
        case same
        /// The other folder has nothing of this name.
        case onlyHere
        case newer, older
        /// Different without one being newer, or a folder with differences inside.
        case different
        /// Couldn't be read, so nothing is known.
        case unknown

        var isDifference: Bool { self != .same && self != .unknown }
    }

    struct Options: Equatable, Sendable {
        var contents = false
        var subfolders = true
        /// Whether each pane lists hidden items. Inside folders they always count:
        /// nothing may pass for identical that isn't.
        var hiddenLeft = false, hiddenRight = false
    }

    /// How many items there are of each sort, not counting those inside subfolders.
    struct Summary: Equatable, Sendable {
        var onlyLeft = 0, onlyRight = 0, newerLeft = 0, newerRight = 0
        var different = 0, same = 0, unknown = 0

        var hasDifferences: Bool { onlyLeft + onlyRight + newerLeft + newerRight + different > 0 }

        mutating func count(_ left: Status) {
            switch left {
            case .same: same += 1
            case .onlyHere: onlyLeft += 1
            case .newer: newerLeft += 1
            case .older: newerRight += 1
            case .different: different += 1
            case .unknown: unknown += 1
            }
        }
    }

    /// The marks of each side. Inside subfolders only differences are marked.
    struct Result: Equatable, Sendable {
        var left: [URL: Status] = [:]
        var right: [URL: Status] = [:]
        var summary = Summary()
    }

    /// FAT drives and some servers store times in steps of two seconds.
    static let dateTolerance: TimeInterval = 2

    /// Reports what is known so far through `partial`, files before folders.
    static func compare(_ left: URL, _ right: URL, options: Options = Options(), known: KnownContents = KnownContents(),
                        cancelFlag: CancellationFlag = CancellationFlag(), partial: (Result) -> Void = { _ in }) throws -> Result {
        var run = Run(options: options, known: known, cancelFlag: cancelFlag)
        let pairs = try run.listed(left, right)
        var reported = CFAbsoluteTimeGetCurrent()
        for (mine, theirs) in pairs.filter({ !$0.isFolders }).map(\.sides) + pairs.filter(\.isFolders).map(\.sides) {
            if let status = try run.compare(mine, theirs, top: true) { run.result.summary.count(status) }
            let now = CFAbsoluteTimeGetCurrent()
            if now - reported >= 0.4 { reported = now; partial(run.result) }
        }
        return run.result
    }

    /// Files whose contents were compared already, so that comparing again after
    /// a change reads only what changed.
    final class KnownContents: @unchecked Sendable {
        private struct Version: Hashable {
            let device: Int32, file: UInt64, size: Int64, seconds: Int, nanoseconds: Int
            init(_ info: stat) {
                device = info.st_dev; file = info.st_ino; size = info.st_size
                // Goes up with every change, also when the modification date is set back.
                seconds = info.st_ctimespec.tv_sec; nanoseconds = info.st_ctimespec.tv_nsec
            }
        }
        private let lock = NSLock()
        private var results: [[Version]: Bool] = [:]

        func same(_ a: stat, _ b: stat, read: () throws -> Bool) rethrows -> Bool {
            let key = [Version(a), Version(b)]
            if let known = lock.withLock({ results[key] }) { return known }
            let same = try read()
            lock.withLock { results[key] = same }
            return same
        }
    }

    private struct Entry {
        let url: URL
        let info: stat
        let isFolder: Bool

        var type: mode_t { info.st_mode & S_IFMT }
        var isHidden: Bool { url.lastPathComponent.hasPrefix(".") || info.st_flags & UInt32(UF_HIDDEN) != 0 }
        var modified: TimeInterval { TimeInterval(info.st_mtimespec.tv_sec) + TimeInterval(info.st_mtimespec.tv_nsec) / 1e9 }
    }

    private struct Pair {
        var sides: (Entry?, Entry?)
        var isFolders: Bool { sides.0?.isFolder == true && sides.1?.isFolder == true }
    }

    private struct Run {
        let options: Options
        let known: KnownContents
        let progress: FolderSets.Progress
        var result = Result()

        init(options: Options, known: KnownContents, cancelFlag: CancellationFlag) {
            self.options = options
            self.known = known
            progress = FolderSets.Progress(cancelFlag: cancelFlag)
        }

        /// The same items, under the same URLs, as the panes list. Items are matched by
        /// their names on disk, so the folders of apps in iCloud Drive are left unmarked.
        private func entries(_ folder: URL) throws -> [Entry] {
            let found = try SystemApplications.contents(listedIn: folder, keys: Array(DirectoryLoader.keys), options: [], appFolders: false)
            let names = Set(found.map(\.lastPathComponent))
            return try found
                .compactMap { url in
                    let name = url.lastPathComponent
                    guard ![".DS_Store", ".localized"].contains(name) else { return nil }
                    // On drives that can't hold them (exFAT, FAT, most servers) macOS
                    // keeps a file's tags and other attributes in a hidden "._name"
                    // beside it. That is not an item of its own: counting it made
                    // every folder copied to such a drive look different.
                    if name.hasPrefix("._"), names.contains(String(name.dropFirst(2))) { return nil }
                    try progress.check()
                    var info = stat()
                    // Gone since the folder was read.
                    guard lstat(url.path, &info) == 0 else { return nil }
                    return Entry(url: url, info: info, isFolder: FileOps.isPlainFolder(url))
                }
        }

        /// The pairs of which at least one pane lists an item. An item hidden on
        /// one side only still has its counterpart.
        func listed(_ left: URL, _ right: URL) throws -> [Pair] {
            try pairs(left, right).filter { pair in
                pair.sides.0.map { options.hiddenLeft || !$0.isHidden } == true || pair.sides.1.map { options.hiddenRight || !$0.isHidden } == true
            }
        }

        private func pairs(_ left: URL, _ right: URL) throws -> [Pair] {
            let mine = try entries(left), theirs = try entries(right)
            // A case-sensitive drive can hold both “a” and “A”: the exact name goes first.
            var waiting = Dictionary(grouping: theirs.indices) { FolderSets.key(theirs[$0].url.lastPathComponent) }
            var matches: [Int: Int] = [:]
            for exact in [true, false] {
                for (index, entry) in mine.enumerated() where matches[index] == nil {
                    let name = entry.url.lastPathComponent, key = FolderSets.key(name)
                    guard let position = waiting[key]?.firstIndex(where: { !exact || theirs[$0].url.lastPathComponent == name }) else { continue }
                    matches[index] = waiting[key]?.remove(at: position)
                }
            }
            let matched = Set(matches.values)
            return mine.enumerated().map { index, entry in Pair(sides: (entry, matches[index].map { theirs[$0] })) }
                + theirs.indices.filter { !matched.contains($0) }.map { Pair(sides: (nil, theirs[$0])) }
        }

        /// Marks both items and returns the status of the left one; that of an
        /// item the left side lacks is told by the count of the right.
        mutating func compare(_ mine: Entry?, _ theirs: Entry?, top: Bool) throws -> Status? {
            try progress.check()
            guard let mine else {
                if let theirs {
                    result.right[theirs.url] = .onlyHere
                    if top { result.summary.onlyRight += 1 }
                }
                return nil
            }
            guard let theirs else { result.left[mine.url] = .onlyHere; return .onlyHere }
            if mine.isFolder, theirs.isFolder, !options.subfolders { return nil }
            let status: Status
            do {
                status = mine.isFolder && theirs.isFolder ? try folders(mine, theirs) : try files(mine, theirs)
            } catch FileOpsError.cancelled {
                throw FileOpsError.cancelled
            } catch {
                status = .unknown
            }
            if top || status != .same {
                result.left[mine.url] = status
                result.right[theirs.url] = status == .newer ? .older : status == .older ? .newer : status
            }
            return status
        }

        private mutating func folders(_ mine: Entry, _ theirs: Entry) throws -> Status {
            // Both sides can lead to one folder.
            if mine.info.st_dev == theirs.info.st_dev, mine.info.st_ino == theirs.info.st_ino { return .same }
            var status = Status.same
            for pair in try pairs(mine.url, theirs.url) {
                switch try compare(pair.sides.0, pair.sides.1, top: false) {
                case .same: break
                case nil:
                    // Only on the right, or folders that are not looked into.
                    if pair.sides.0 == nil { status = .different }
                case .unknown: if status == .same { status = .unknown }
                default: status = .different
                }
            }
            return status
        }

        private func files(_ mine: Entry, _ theirs: Entry) throws -> Status {
            guard mine.type == theirs.type, mine.isFolder == theirs.isFolder else { return .different }
            if mine.info.st_dev == theirs.info.st_dev, mine.info.st_ino == theirs.info.st_ino { return .same }
            // The date of a package says little: changes inside it leave it as it was.
            if mine.type == S_IFDIR { return try packages(mine, theirs) ? .same : .different }
            let apart = mine.modified - theirs.modified
            let sameDate = abs(apart) <= dateTolerance
            let same: Bool
            if mine.type == S_IFREG {
                same = try mine.info.st_size == theirs.info.st_size
                    && (options.contents ? known.same(mine.info, theirs.info) { try FolderSets.same(mine.url, theirs.url, progress) } : sameDate)
            } else {
                same = try FolderSets.same(mine.url, theirs.url, progress)
            }
            return same ? .same : sameDate ? .different : apart > 0 ? .newer : .older
        }

        /// An app or another package counts as one file, with everything in it.
        private func packages(_ mine: Entry, _ theirs: Entry) throws -> Bool {
            if options.contents { return try FolderSets.same(mine.url, theirs.url, progress) }
            return try pairs(mine.url, theirs.url).allSatisfy { pair in
                guard let one = pair.sides.0, let two = pair.sides.1 else { return false }
                return try one.isFolder && two.isFolder ? packages(one, two) : files(one, two) == .same
            }
        }
    }
}

// MARK: - Comparing two panes

/// The comparison of two panes of a tab. It follows them: opening another folder
/// or changing a file compares again.
@MainActor
final class PaneComparison: ObservableObject {
    enum Problem: Equatable {
        /// A pane is at the computer page, or both show the same folder.
        case needsTwoFolders
        case unreadable(URL)
    }

    /// What Select picks in both panes.
    enum Pick: CaseIterable {
        case missing, missingAndNewer, differences

        func includes(_ status: FolderComparison.Status) -> Bool {
            switch self {
            case .missing: return status == .onlyHere
            case .missingAndNewer: return status == .onlyHere || status == .newer
            case .differences: return status.isDifference
            }
        }
    }

    let left: BrowserModel
    let right: BrowserModel
    @Published var contents = false { didSet { if contents != oldValue { compare() } } }
    @Published var subfolders = true { didSet { if subfolders != oldValue { compare() } } }
    @Published var onlyDifferences = false { didSet { if onlyDifferences != oldValue { show(result) } } }
    @Published private(set) var isRunning = false
    @Published private(set) var problem: Problem?
    @Published private(set) var result = FolderComparison.Result()

    private let known = FolderComparison.KnownContents()
    private var cancelFlag = CancellationFlag()
    /// The folders last compared to the end; `result` is about them.
    private var compared: [URL] = []
    private var changes: AnyCancellable?

    init(left: BrowserModel, right: BrowserModel) {
        self.left = left
        self.right = right
        changes = Publishers.MergeMany([left, right].flatMap { pane in
            [pane.listingChanges.eraseToAnyPublisher(),
             pane.$showsComputer.dropFirst().map { _ in }.eraseToAnyPublisher(),
             pane.$showHidden.dropFirst().map { _ in }.eraseToAnyPublisher()]
        })
        // Swapping panes or finishing a copy changes both at about the same time.
        .debounce(for: .milliseconds(100), scheduler: DispatchQueue.main)
        .sink { [weak self] in self?.compare() }
        compare()
    }

    deinit { cancelFlag.cancel() }

    var folders: [URL] { [left.directory, right.directory] }
    /// The folders' names; those of the folders around them too if they are the same.
    var names: [String] { FolderSetMenuItems.names(folders) }

    func compare() {
        cancelFlag.cancel()
        let flag = CancellationFlag(), folders = folders.map(\.standardizedFileURL)
        cancelFlag = flag
        // Marks of the same folders stay on screen until the new ones are known.
        let again = folders == compared
        if !again {
            show(FolderComparison.Result())
            compared = []
        }
        guard !left.showsComputer, !right.showsComputer, folders[0].path != folders[1].path else {
            show(FolderComparison.Result())
            compared = []
            problem = .needsTwoFolders
            isRunning = false
            return
        }
        problem = nil
        isRunning = true
        let sides = (left.directory, right.directory), known = known
        let options = FolderComparison.Options(contents: contents, subfolders: subfolders, hiddenLeft: left.showHidden, hiddenRight: right.showHidden)
        Task { [weak self] in
            // A long comparison gets its own thread instead of a concurrency pool one.
            let outcome: Swift.Result<FolderComparison.Result, Error> = await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    continuation.resume(returning: Swift.Result {
                        try FolderComparison.compare(sides.0, sides.1, options: options, known: known, cancelFlag: flag) { partial in
                            guard !again else { return }
                            Task { @MainActor [weak self] in
                                guard let self, self.cancelFlag === flag, self.isRunning else { return }
                                self.show(partial)
                            }
                        }
                    })
                }
            }
            guard let self, self.cancelFlag === flag else { return }
            switch outcome {
            case .success(let result):
                self.isRunning = false
                self.compared = folders
                self.show(result)
            case .failure:
                self.compared = []
                self.show(FolderComparison.Result())
                let unreadable = await Task.detached { DirectoryLoader.obstacle(sides.0) == nil ? sides.1 : sides.0 }.value
                // Until the reason is known, the bar would say that nothing differs.
                guard self.cancelFlag === flag else { return }
                self.isRunning = false
                self.problem = .unreadable(unreadable)
            }
        }
    }

    /// Takes the marks off again.
    func end() {
        changes = nil
        cancelFlag.cancel()
        cancelFlag = CancellationFlag()
        isRunning = false
        for pane in [left, right] { pane.showComparison([:], hidingSame: false) }
    }

    /// Selects in both panes, ready for Copy to Other Pane from either.
    func select(_ pick: Pick) {
        for pane in [left, right] {
            pane.selection = Set(pane.items.map(\.url).filter { pane.marks[$0].map(pick.includes) == true })
        }
    }

    func canSelect(_ pick: Pick) -> Bool {
        let summary = result.summary, missing = summary.onlyLeft + summary.onlyRight
        switch pick {
        case .missing: return missing > 0
        case .missingAndNewer: return missing + summary.newerLeft + summary.newerRight > 0
        case .differences: return summary.hasDifferences
        }
    }

    private func show(_ result: FolderComparison.Result) {
        if self.result != result { self.result = result }
        left.showComparison(result.left, hidingSame: onlyDifferences)
        right.showComparison(result.right, hidingSame: onlyDifferences)
    }
}

extension WindowState {
    /// The comparison of two panes of the active tab, if it is on.
    var comparison: PaneComparison? { showsPanes ? activeTab?.comparison : nil }

    var canCompareFolders: Bool { showsPanes && paneLayout != .single && !showsTag && !otherShowsTag }

    /// Compares the active pane with the next one, the one files are copied to.
    func toggleComparison() {
        guard canCompareFolders, let tab = activeTab else { return }
        if tab.comparison != nil { endComparison(in: tab); return }
        let count = paneLayout.paneCount, focused = min(focusedPaneIndex, count - 1)
        let panes = [focused, (focused + 1) % count].sorted().map(browser(at:))
        objectWillChange.send()
        tab.comparison = PaneComparison(left: panes[0], right: panes[1])
    }

    func endComparison(in tab: TabModel) {
        guard let comparison = tab.comparison else { return }
        objectWillChange.send()
        comparison.end()
        tab.comparison = nil
    }
}

// MARK: - Views

extension FolderComparison.Status {
    var symbol: String {
        switch self {
        case .same: return "equal.circle.fill"
        case .onlyHere: return "plus.circle.fill"
        case .newer: return "arrow.up.circle.fill"
        case .older: return "arrow.down.circle.fill"
        case .different: return "notequal.circle.fill"
        case .unknown: return "questionmark.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .same, .unknown, .older: return Color(nsColor: .systemGray)
        case .onlyHere: return Color(nsColor: .systemGreen)
        case .newer: return Color(nsColor: .systemBlue)
        case .different: return Color(nsColor: .systemOrange)
        }
    }

    var label: String {
        switch self {
        case .same: return L("The same in both folders")
        case .onlyHere: return L("Only in this folder")
        case .newer: return L("Newer than in the other folder")
        case .older: return L("Older than in the other folder")
        case .different: return L("Different from the other folder")
        case .unknown: return L("Couldn’t be compared")
        }
    }
}

struct ComparisonSymbol: View {
    let status: FolderComparison.Status
    var size: CGFloat = 12

    var body: some View {
        Image(systemName: status.symbol)
            .symbolRenderingMode(.palette)
            .foregroundStyle(.white, status.color)
            .font(.system(size: size, weight: .semibold))
    }
}

/// The mark next to a name while two panes are compared. What is the same has
/// none. It watches the pane itself: a table keeps the cells of unchanged rows.
struct ComparisonBadge: View {
    @ObservedObject var browser: BrowserModel
    let url: URL
    var size: CGFloat = 12

    var body: some View {
        if let status = browser.mark(for: url), status != .same {
            ComparisonSymbol(status: status, size: size)
                .help(status.label)
                .accessibilityLabel(status.label)
        }
    }
}

/// What the comparison found, below the pane actions.
struct ComparisonBar: View {
    @ObservedObject var comparison: PaneComparison

    var body: some View {
        HStack(spacing: 12) {
            if comparison.isRunning { ProgressView().controlSize(.small) }
            summary
            Spacer(minLength: 8)
            Menu("Select") {
                pickButton("Missing from the Other Folder", .missing)
                pickButton("Missing or Newer", .missingAndNewer)
                pickButton("All Differences", .differences)
            }
            .fixedSize()
            .help("Selects in both panes")
            Menu {
                Toggle("Show Only Differences", isOn: $comparison.onlyDifferences)
                Divider()
                Toggle("Include Subfolders", isOn: $comparison.subfolders)
                Toggle("Compare File Contents", isOn: $comparison.contents)
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Comparison Options")
            .accessibilityLabel(L("Comparison Options"))
        }
        .menuStyle(.borderlessButton)
        .font(.system(size: 11.5))
        .foregroundStyle(Theme.secondary)
        .padding(.horizontal, 12)
        .frame(height: 28)
        .background(Theme.sidebarBG.opacity(0.7))
        .overlay(alignment: .top) { Divider().overlay(Theme.hairline) }
    }

    private func pickButton(_ title: LocalizedStringKey, _ pick: PaneComparison.Pick) -> some View {
        Button(title) { comparison.select(pick) }.disabled(!comparison.canSelect(pick))
    }

    @ViewBuilder private var summary: some View {
        let found = comparison.result.summary
        switch comparison.problem {
        case .needsTwoFolders: Text("Open two different folders to compare them").lineLimit(1)
        case .unreadable(let folder): Text("“\(folder.displayName)” can’t be read").lineLimit(1)
        case nil:
            if found == FolderComparison.Summary(), comparison.isRunning {
                Text("Comparing folders…").lineLimit(1)
            } else if !comparison.isRunning, !found.hasDifferences, found.unknown == 0 {
                Text("No differences").lineLimit(1)
            } else {
                // Without room for the words, the numbers keep them as help.
                ViewThatFits(in: .horizontal) {
                    counts(found)
                    shortCounts(found, nameWidth: 160)
                    shortCounts(found, nameWidth: 70)
                }
            }
        }
    }

    private struct Part {
        let status: FolderComparison.Status
        let count: Int
        let text: String
    }

    /// What is only or newer in each folder, then what concerns both.
    private func parts(_ found: FolderComparison.Summary) -> (left: [Part], right: [Part], both: [Part]) {
        let names = comparison.names
        func side(_ name: String, only: Int, newer: Int) -> [Part] {
            [Part(status: .onlyHere, count: only, text: L("\(only) only in “\(name)”")),
             Part(status: .newer, count: newer, text: L("\(newer) newer in “\(name)”"))].filter { $0.count > 0 }
        }
        return (side(names[0], only: found.onlyLeft, newer: found.newerLeft),
                side(names[1], only: found.onlyRight, newer: found.newerRight),
                [Part(status: .different, count: found.different, text: L("\(found.different) different")),
                 Part(status: .unknown, count: found.unknown, text: L("\(found.unknown) not compared")),
                 Part(status: .same, count: found.same, text: L("\(found.same) identical"))].filter { $0.count > 0 })
    }

    private func counts(_ found: FolderComparison.Summary) -> some View {
        let parts = parts(found)
        return HStack(spacing: 14) { list(parts.left + parts.right + parts.both, words: true) }
            .lineLimit(1)
            .fixedSize()
    }

    /// Each folder's name once, followed by its numbers.
    private func shortCounts(_ found: FolderComparison.Summary, nameWidth: CGFloat) -> some View {
        let parts = parts(found), names = comparison.names
        return HStack(spacing: 16) {
            ForEach([(0, names[0], parts.left), (1, names[1], parts.right)], id: \.0) { _, name, own in
                if !own.isEmpty {
                    HStack(spacing: 8) {
                        Text(name).truncationMode(.middle).frame(maxWidth: nameWidth).fixedSize(horizontal: true, vertical: false)
                            .accessibilityHidden(true)
                        list(own, words: false)
                    }
                }
            }
            HStack(spacing: 8) { list(parts.both, words: false) }
        }
        .lineLimit(1)
        .fixedSize()
    }

    private func list(_ parts: [Part], words: Bool) -> some View {
        ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
            HStack(spacing: 4) {
                ComparisonSymbol(status: part.status, size: 11)
                Text(words ? part.text : part.count.formatted(.number.locale(L10n.locale))).monospacedDigit()
            }
            .help(part.text)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(part.text)
        }
    }
}
