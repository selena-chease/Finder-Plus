import SwiftUI
import AppKit

enum FinderTag {
    static let colors: [(name: String, color: Color)] = [
        ("Red", Theme.red), ("Orange", Theme.orange), ("Yellow", Theme.yellow),
        ("Green", Theme.green), ("Blue", Theme.blue), ("Purple", Theme.accent), ("Gray", Color.gray),
    ]

    static func color(for tagName: String) -> Color? {
        colors.first { $0.name.caseInsensitiveCompare(tagName) == .orderedSame }?.color
            ?? (tagName.isEmpty ? nil : .gray)
    }

    static func toggle(_ name: String, on url: URL) throws {
        var tags = (try? url.resourceValues(forKeys: [.tagNamesKey]))?.tagNames ?? []
        if let idx = tags.firstIndex(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
            tags.remove(at: idx)
        } else {
            tags.append(name)
        }
        try (url as NSURL).setResourceValue(tags, forKey: .tagNamesKey)
    }

    static func removeAll(on url: URL) throws {
        try (url as NSURL).setResourceValue([String](), forKey: .tagNamesKey)
    }
}

@MainActor
final class TagQueryModel: NSObject, ObservableObject {
    @Published var results: [URL] = []
    @Published var isSearching = false
    private var query: NSMetadataQuery?

    func start(tag: String) {
        stop()
        let q = NSMetadataQuery()
        q.predicate = NSPredicate(format: "kMDItemUserTags == %@", tag)
        q.searchScopes = [NSMetadataQueryLocalComputerScope]
        NotificationCenter.default.addObserver(
            self, selector: #selector(gather(_:)),
            name: .NSMetadataQueryDidFinishGathering, object: q
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(gather(_:)),
            name: .NSMetadataQueryGatheringProgress, object: q
        )
        isSearching = true
        _ = q.start()
        query = q
    }

    func stop() {
        if let q = query {
            q.stop()
            NotificationCenter.default.removeObserver(self, name: .NSMetadataQueryDidFinishGathering, object: q)
            NotificationCenter.default.removeObserver(self, name: .NSMetadataQueryGatheringProgress, object: q)
        }
        query = nil
        isSearching = false
        results = []
    }

    @objc private func gather(_ note: Notification) {
        guard let q = note.object as? NSMetadataQuery else { return }
        q.disableUpdates()
        var urls: [URL] = []
        for i in 0..<min(q.resultCount, 500) {
            if let item = q.result(at: i) as? NSMetadataItem,
               let path = item.value(forAttribute: NSMetadataItemPathKey) as? String {
                urls.append(URL(fileURLWithPath: path))
            }
        }
        q.enableUpdates()
        results = urls.sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
        if note.name == .NSMetadataQueryDidFinishGathering { isSearching = false }
    }
}

struct TagResultsView: View {
    let tagName: String
    @EnvironmentObject var window: WindowState
    @StateObject private var model = TagQueryModel()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Circle()
                    .fill(FinderTag.color(for: tagName) ?? .gray)
                    .frame(width: 14, height: 14)
                Text(tagName)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(Theme.text)
                Spacer()
                if model.isSearching { ProgressView().controlSize(.small) }
                Text("\(model.results.count) items")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondary)
            }
            .padding(20)
            Divider().overlay(Theme.stroke)
            if model.results.isEmpty && !model.isSearching {
                VStack(spacing: 10) {
                    Image(systemName: "tag")
                        .font(.system(size: 36))
                        .foregroundStyle(Theme.tertiary)
                    Text("No tagged items")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.text)
                    Text("Tag files from the context menu in any folder.")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 5) {
                        ForEach(model.results, id: \.path) { url in
                            HStack(spacing: 10) {
                                if url.isBrowsableDirectory {
                                    GlassFolderIcon(color: FinderTag.color(for: tagName) ?? Theme.accent, width: 28)
                                } else {
                                    FileThumbnail(url: url, size: 28, corner: 5)
                                }
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(url.displayName)
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundStyle(Theme.text)
                                        .lineLimit(1)
                                    Text(url.deletingLastPathComponent().shortPath)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(Theme.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Button("Show") {
                                    if url.isBrowsableDirectory {
                                        window.openFolder(url)
                                    } else {
                                        window.openFolder(url.deletingLastPathComponent())
                                        window.activeBrowser?.selection = [url]
                                    }
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Theme.accent)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .fileOSCard()
                            .contentShape(Rectangle())
                            .onTapGesture(count: 2) {
                                if url.isBrowsableDirectory {
                                    window.openFolder(url)
                                } else {
                                    window.open([url])
                                }
                            }
                            .contextMenu {
                                Button("Open") { window.open([url]) }
                                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                            }
                        }
                    }
                    .padding(18)
                }
            }
        }
        .background(Theme.windowBG)
        .task(id: tagName) { model.start(tag: tagName) }
        .onDisappear { model.stop() }
    }
}
