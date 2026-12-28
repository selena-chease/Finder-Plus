import Foundation
import Darwin

/// How a group of items gets its new names. Extensions never change.
struct BatchRenameRule: Equatable, Sendable {
    enum Mode: String, CaseIterable, Sendable { case number, replace }
    enum Order: String, CaseIterable, Sendable { case shown, name, dateTaken }

    var mode: Mode = .number
    var baseName = ""
    var start = 1
    var digits = 3
    var order: Order = .shown
    var find = ""
    var replacement = ""

    /// Enough has been typed to compute names.
    var isReady: Bool {
        switch mode {
        case .number: return !baseName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .replace: return !find.isEmpty
        }
    }
}

struct BatchRenameItem: Equatable, Sendable {
    let url: URL
    /// Folder names keep everything after a dot, as in “Trip v1.2”.
    let isFolder: Bool
    let date: Date?

    init(url: URL, isFolder: Bool = false, date: Date? = nil) {
        self.url = url
        self.isFolder = isFolder
        self.date = date
    }

    /// Reads the type and the date a photo was taken; call off the main thread.
    init(reading url: URL) {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .creationDateKey])
        self.init(url: url,
                  isFolder: values?.isDirectory == true && values?.isPackage != true,
                  date: ImageTools.dateTaken(url) ?? values?.creationDate)
    }

    var fileExtension: String { isFolder ? "" : url.pathExtension }
    var stem: String { isFolder ? url.lastPathComponent : url.deletingPathExtension().lastPathComponent }
}

struct BatchRenameEntry: Identifiable, Equatable, Sendable {
    enum Problem: Sendable { case invalid, duplicate, exists }
    let url: URL
    let newName: String
    var problem: Problem?
    var id: URL { url }
    var isChanged: Bool { newName != url.lastPathComponent }
    var destination: URL { url.deletingLastPathComponent().appendingPathComponent(newName) }
}

enum BatchRename {
    /// Computes every new name and marks the ones that can't be used.
    static func plan(_ items: [BatchRenameItem], rule: BatchRenameRule) -> [BatchRenameEntry] {
        var entries: [BatchRenameEntry]
        switch rule.mode {
        case .number:
            let base = rule.baseName.trimmingCharacters(in: .whitespacesAndNewlines)
            // A Live Photo is a picture and a video with the same name: they
            // share a number so they stay together.
            var numbers: [String: Int] = [:]
            var usedExtensions: [String: Set<String>] = [:]
            var next = rule.start
            entries = sorted(items, by: rule.order).map { item in
                let pair = key(item.url.deletingLastPathComponent().appendingPathComponent(item.stem))
                let ext = item.fileExtension.lowercased()
                let number: Int
                if !ext.isEmpty, let known = numbers[pair], usedExtensions[pair]?.contains(ext) == false {
                    number = known
                } else {
                    number = next
                    next += 1
                    numbers[pair] = number
                    usedExtensions[pair] = []
                }
                usedExtensions[pair]?.insert(ext)
                let digits = String(number)
                let padded = String(repeating: "0", count: max(0, rule.digits - digits.count)) + digits
                return entry(item, stem: base.isEmpty ? "" : "\(base) \(padded)")
            }
        case .replace:
            entries = items.map { item in
                let stem = rule.find.isEmpty ? item.stem
                    : item.stem.replacingOccurrences(of: rule.find, with: rule.replacement)
                return entry(item, stem: stem)
            }
        }
        let sources = Set(entries.map { key($0.url) })
        let targets = Dictionary(grouping: entries, by: { key($0.destination) }).mapValues(\.count)
        for index in entries.indices where entries[index].isChanged {
            let entry = entries[index], target = key(entry.destination)
            if !isValid(entry.newName, replacing: entry.url.lastPathComponent) { entries[index].problem = .invalid }
            else if targets[target, default: 0] > 1 { entries[index].problem = .duplicate }
            else if !sources.contains(target), itemExists(entry.destination) { entries[index].problem = .exists }
        }
        return entries
    }

    /// Renames everything or nothing: if one item fails, the finished ones get
    /// their old names back. Returns the journal that undoes the whole batch.
    static func apply(_ entries: [BatchRenameEntry],
                      move: (URL, URL) throws -> Void = { from, to in
                          try FileOps.explainingLock(of: from) { try FileManager.default.moveItem(at: from, to: to) }
                      }) throws -> [FileJournalEntry] {
        let changes = entries.filter(\.isChanged)
        if let bad = entries.first(where: { $0.problem != nil }) {
            throw bad.problem == .invalid ? FileOpsError.invalidName : FileOpsError.destinationExists(bad.newName)
        }
        let targets = Set(changes.map { key($0.destination) })
        var journal: [FileJournalEntry] = []
        var current: [URL: URL] = [:]
        do {
            // An item whose old name another one needs steps aside first, so
            // names can shift or swap within the batch.
            for entry in changes where targets.contains(key(entry.url)) {
                let aside = entry.url.deletingLastPathComponent().appendingPathComponent(".finderplus-rename-\(UUID().uuidString)")
                try move(entry.url, aside)
                journal.append(FileJournalEntry(from: entry.url, to: aside, kind: .staged))
                current[entry.url] = aside
            }
            for entry in changes {
                let source = current[entry.url] ?? entry.url
                guard !itemExists(entry.destination) else { throw FileOpsError.destinationExists(entry.newName) }
                try move(source, entry.destination)
                journal.append(FileJournalEntry(from: source, to: entry.destination))
            }
        } catch {
            do { try FileOps.undo(journal) }
            catch let partial as UndoBatchError { throw TransferBatchError(journal: partial.remaining, cause: error) }
            throw error
        }
        return journal
    }

    private static func entry(_ item: BatchRenameItem, stem: String) -> BatchRenameEntry {
        let ext = item.fileExtension
        return BatchRenameEntry(url: item.url, newName: stem.isEmpty || ext.isEmpty ? stem : "\(stem).\(ext)")
    }

    private static func sorted(_ items: [BatchRenameItem], by order: BatchRenameRule.Order) -> [BatchRenameItem] {
        func byName(_ a: BatchRenameItem, _ b: BatchRenameItem) -> Bool {
            a.url.lastPathComponent.localizedStandardCompare(b.url.lastPathComponent) == .orderedAscending
        }
        switch order {
        case .shown: return items
        case .name: return items.sorted(by: byName)
        case .dateTaken:
            return items.sorted { a, b in
                let x = a.date ?? .distantFuture, y = b.date ?? .distantFuture
                return x == y ? byName(a, b) : x < y
            }
        }
    }

    /// Mac volumes usually treat names that differ only in case as the same.
    private static func key(_ url: URL) -> String {
        url.standardizedFileURL.path.precomposedStringWithCanonicalMapping.lowercased()
    }

    private static func isValid(_ name: String, replacing old: String) -> Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !name.contains("/") && !name.contains(":") && name.utf8.count <= 255
            // A leading dot would make the item disappear from view.
            && (!name.hasPrefix(".") || old.hasPrefix("."))
    }

    private static func itemExists(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0
    }
}
