import SwiftUI
import AppKit
import CoreServices

// MARK: - Facts about one item

/// What the inspector lists about an item, beyond what the folder listing has.
struct InspectorDetails {
    /// The full size; an item kept only in iCloud takes no room on the disk.
    var size: Int64?
    var created: Date?
    var modified: Date?
    var opened: Date?
    var added: Date?
    var contentCreated: Date?
    var contentModified: Date?
    var dimensions: String?
    var colorProfile: String?
    var camera: String?
    var duration: String?
    var codecs: String?
    var title: String?
    var author: String?
    var version: String?
    var owner = ""
    var access: FileAccess?
    var locked = false
    /// Nil for items outside iCloud.
    var downloaded: Bool?

    static func read(_ url: URL) -> InspectorDetails {
        var details = InspectorDetails()
        var fresh = url
        fresh.removeAllCachedResourceValues()
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey, .creationDateKey, .contentModificationDateKey, .addedToDirectoryDateKey,
                                         .isUserImmutableKey, .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]
        if let rv = try? fresh.resourceValues(forKeys: keys) {
            if rv.isRegularFile == true { details.size = rv.fileSize.map(Int64.init) }
            details.created = rv.creationDate
            details.modified = rv.contentModificationDate
            details.added = rv.addedToDirectoryDate
            details.locked = rv.isUserImmutable ?? false
            if rv.isUbiquitousItem == true, let status = rv.ubiquitousItemDownloadingStatus {
                details.downloaded = status != .notDownloaded
            }
        }
        details.owner = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.ownerAccountName] as? String ?? ""
        let bits: UInt16 = (Darwin.access(url.path, R_OK) == 0 ? 4 : 0) | (Darwin.access(url.path, W_OK) == 0 ? 2 : 0)
        details.access = FileAccess(bits: bits)
        details.readMetadata(url)
        return details
    }

    /// What Spotlight knows. Missing for items it does not index.
    private mutating func readMetadata(_ url: URL) {
        guard let item = MDItemCreate(nil, url.path as CFString) else { return }
        func value<T>(_ key: CFString) -> T? { MDItemCopyAttribute(item, key) as? T }
        func text(_ key: CFString) -> String? {
            let found: String? = value(key)
            return found.flatMap { $0.isEmpty ? nil : $0 }
        }
        func list(_ key: CFString) -> String? {
            let found: [String]? = value(key)
            return found.flatMap { $0.isEmpty ? nil : $0.joined(separator: ", ") }
        }
        // The file system's access date is no use: showing the preview changes it.
        opened = value(kMDItemLastUsedDate)
        contentCreated = value(kMDItemContentCreationDate)
        contentModified = value(kMDItemContentModificationDate)
        if let width: Int = value(kMDItemPixelWidth), let height: Int = value(kMDItemPixelHeight), width > 0, height > 0 {
            dimensions = "\(width) × \(height)"
        }
        colorProfile = text(kMDItemProfileName)
        camera = text(kMDItemAcquisitionModel)
        if let seconds: Double = value(kMDItemDurationSeconds) { duration = Self.duration(seconds) }
        codecs = list(kMDItemCodecs)
        title = text(kMDItemTitle)
        author = list(kMDItemAuthors)
        version = text(kMDItemVersion)
    }

    /// What the list says about a file besides its kind. Only from Spotlight: opening
    /// the files of a list would download those kept in iCloud.
    static func summary(of url: URL) -> [String] {
        var details = InspectorDetails()
        details.readMetadata(url)
        let isApp = url.pathExtension.lowercased() == "app"
        return [details.dimensions, details.duration, isApp ? details.version : nil].compactMap { $0 }
    }

    static func duration(_ seconds: Double) -> String? {
        guard seconds.isFinite, seconds > 0 else { return nil }
        let total = max(1, Int(seconds.rounded()))
        let (hours, minutes, rest) = (total / 3600, total / 60 % 60, total % 60)
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, rest) : String(format: "%d:%02d", minutes, rest)
    }
}

// MARK: - Information

struct InspectorInfoSection: View {
    let item: FileItem
    var payload: FilePreviewPayload?
    @State private var details: InspectorDetails?
    /// What is inside a package such as an app, which has no size of its own.
    @State private var packageSize: Int64?
    @State private var opensWith: String?

    private typealias Row = InspectorRow

    private var rows: [Row] {
        var rows: [Row] = []
        func add(_ label: String, _ value: String?) {
            if let value, !value.isEmpty { rows.append(Row(label: label, value: value)) }
        }
        func add(_ label: String, _ date: Date?) { add(label, date.map(Formatters.date)) }

        if !item.isBrowsable { add("Size", (packageSize ?? details?.size).flatMap { $0 > 0 ? Formatters.exact($0) : nil }) }
        add("Created", details?.created ?? item.created)
        add("Modified", details?.modified ?? item.modified)
        add("Last opened", details?.opened)
        add("Date Added", details?.added ?? item.added)
        if !item.isBrowsable {
            add("Content created", details?.contentCreated)
            add("Content modified", details?.contentModified)
        }
        add("Dimensions", payload?.dimensions ?? details?.dimensions)
        add("Color profile", details?.colorProfile)
        add("Camera", details?.camera)
        add("Duration", details?.duration)
        add("Codecs", details?.codecs)
        add("Pages", payload?.pageCount.map(String.init))
        // Some apps only repeat the file's name as its title.
        if details?.title != item.url.lastPathComponent { add("Title", details?.title) }
        add("Author", details?.author)
        add("Version", details?.version)
        add("Where from", payload?.whereFrom)
        add("Opens with", opensWith)
        add("Owner", details?.owner)
        add("Permissions", details?.access.map { L10n.ui($0.label) + (details?.locked == true ? " · " + L("Locked") : "") })
        if let downloaded = details?.downloaded { add("iCloud", downloaded ? L("Downloaded") : L("Not downloaded")) }
        // A selected folder shows its own path at the top.
        if !item.isBrowsable { add("Where", item.url.deletingLastPathComponent().breadcrumb) }
        return rows
    }

    var body: some View {
        InspectorRows(rows: rows)
            .task(id: item) { await load() }
    }

    private func load() async {
        let url = item.url
        let read = await Task.detached(priority: .userInitiated) { InspectorDetails.read(url) }.value
        guard !Task.isCancelled else { return }
        details = read
        guard !item.isBrowsable else { return }
        if !item.isPackage {
            opensWith = NSWorkspace.shared.urlForApplication(toOpen: url)?.displayName
        } else if item.ext != "photoslibrary" {
            // Reading inside the Photos library would ask for permission.
            let work = Task.detached(priority: .utility) { FileInfo.measure([url])?.size }
            let size = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            if !Task.isCancelled { packageSize = size }
        }
    }
}

/// One fact, with its label in English.
struct InspectorRow: Identifiable {
    let label: String
    let value: String
    var id: String { label }
}

struct InspectorRows: View {
    let rows: [InspectorRow]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            InspectorSectionTitle("Information").padding(.bottom, 3)
            ForEach(rows) { row in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(L10n.ui(row.label))
                        .foregroundStyle(Theme.secondary)
                        .fixedSize()
                    Text(verbatim: row.value)
                        .foregroundStyle(Theme.text)
                        .multilineTextAlignment(.trailing)
                        .lineLimit(4)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)
                if row.id != rows.last?.id { Divider().overlay(Theme.stroke) }
            }
        }
        .font(.system(size: 11))
    }
}

/// How full a drive is.
struct InspectorDriveSection: View {
    let item: FileItem
    let drive: ComputerVolumeItem

    var body: some View {
        let used = max(0, drive.total - drive.free)
        VStack(alignment: .leading, spacing: 12) {
            if drive.total > 0 {
                SegmentedStorageBar(segments: [StorageSegment(label: "Used", value: Double(used), color: Theme.accent)],
                                    total: Double(drive.total), height: 8, showLegend: false)
                    .accessibilityHidden(true)
            }
            InspectorRows(rows: [
                InspectorRow(label: "Capacity", value: drive.total > 0 ? Formatters.amount(drive.total) : ""),
                InspectorRow(label: "Used", value: drive.total > 0 ? Formatters.amount(used) : ""),
                InspectorRow(label: "Free", value: drive.total > 0 ? Formatters.amount(drive.free) : ""),
                InspectorRow(label: "Created", value: item.created.map(Formatters.date) ?? ""),
            ].filter { !$0.value.isEmpty })
        }
    }
}

struct InspectorSectionTitle: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(L10n.ui(title))
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Theme.text)
            .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Tags

/// The item's Finder tags. They can be removed, and others added by name.
struct InspectorTagsSection: View {
    let item: FileItem
    @EnvironmentObject var window: WindowState
    @ObservedObject private var catalog = FinderTagCatalog.shared
    @State private var tags: [String]
    @State private var text = ""
    @FocusState private var focused: Bool

    init(item: FileItem) {
        self.item = item
        _tags = State(initialValue: item.tags)
    }

    private var typed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var suggestions: [FinderTagDefinition] { Self.suggestions(catalog.tags, for: typed, assigned: tags) }

    /// Tags the item doesn't have yet that match what was typed; those that
    /// start with it come first.
    static func suggestions(_ all: [FinderTagDefinition], for typed: String, assigned: [String]) -> [FinderTagDefinition] {
        let free = all.filter { !assigned.contains($0.name) }
        guard !typed.isEmpty else { return Array(free.prefix(8)) }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        let matches = free.filter { $0.name.range(of: typed, options: options) != nil }
        let first = matches.filter { $0.name.range(of: typed, options: options.union(.anchored)) != nil }
        return Array((first + matches.filter { !first.contains($0) }).prefix(8))
    }

    /// The known tag of that name, however its letters are cased, or a new one.
    static func tag(named name: String, in all: [FinderTagDefinition]) -> FinderTagDefinition {
        all.first { $0.name == name }
            ?? all.first { $0.name.compare(name, options: .caseInsensitive) == .orderedSame }
            ?? FinderTagDefinition(name: name, colorIndex: nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            InspectorSectionTitle("Tags")
            if !tags.isEmpty {
                FlowLayout(spacing: 5) {
                    ForEach(tags, id: \.self) { name in assigned(name) }
                }
            }
            TextField("Add Tag…", text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 11.5))
                .focused($focused)
                .onSubmit(submit)
                .onExitCommand { text = ""; focused = false }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 7).fill(Theme.subtleFill))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(focused ? Theme.accent : Theme.stroke))
            if focused, !suggestions.isEmpty {
                FlowLayout(spacing: 5) {
                    ForEach(suggestions) { tag in
                        Button { add(tag) } label: { pill(tag.name) { EmptyView() } }
                            .buttonStyle(.plain)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: item) {
            let url = item.url
            // The listing may be older than the last change made here.
            let read = await Task.detached(priority: .userInitiated) { try? FinderTag.rawTags(on: url) }.value
            if !Task.isCancelled { tags = read.map(Self.names) ?? item.tags }
        }
    }

    private func assigned(_ name: String) -> some View {
        pill(name) {
            Button { change(FinderTagDefinition(name: name, colorIndex: nil), enabled: false) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 7.5, weight: .bold))
                    .foregroundStyle(Theme.secondary)
                    .frame(width: 14, height: 14)
                    .contentShape(Rectangle().inset(by: -3))
            }
            .buttonStyle(.plain)
            .help(L("Remove “\(name)” Tag"))
            .accessibilityLabel(L("Remove “\(name)” Tag"))
        }
    }

    private func pill<Trailing: View>(_ name: String, @ViewBuilder trailing: () -> Trailing) -> some View {
        let color = FinderTag.color(for: name)
        return HStack(spacing: 5) {
            Group {
                if let color { Circle().fill(color) } else { Circle().strokeBorder(Theme.tertiary, lineWidth: 1) }
            }
            .frame(width: 8, height: 8)
            Text(verbatim: name).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.text).lineLimit(1)
            trailing()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Capsule().fill(color?.opacity(0.16) ?? Theme.subtleFill))
        .overlay(Capsule().strokeBorder(color?.opacity(0.4) ?? Theme.stroke, lineWidth: 0.8))
        .contentShape(Capsule())
    }

    private func submit() {
        guard FinderTag.isValidName(typed) else { return }
        add(Self.tag(named: typed, in: catalog.tags))
    }

    private func add(_ tag: FinderTagDefinition) {
        text = ""
        focused = true
        if !tags.contains(tag.name) { change(tag, enabled: true) }
    }

    private func change(_ tag: FinderTagDefinition, enabled: Bool) {
        let url = item.url
        window.perform {
            try FinderTag.set(tag, enabled: enabled, on: url)
            await FinderTagCatalog.shared.registerURLs([url])
            let now = Self.names(try FinderTag.rawTags(on: url))
            await MainActor.run { tags = now }
            return L("Updated tags on \(1) item\(L10n.s(1))")
        }
    }

    /// Each name once: a damaged list can hold the same tag twice.
    nonisolated private static func names(_ raw: [String]) -> [String] {
        var seen = Set<String>()
        return raw.map { FinderTag.decode($0).name }.filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}
