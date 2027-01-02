import Foundation
import AppKit
import SwiftUI

/// What the Macs share, as it lies in iCloud Drive. Each setting and each item of
/// a list is an entry of its own with the time it was last changed, so files
/// written on two Macs can be merged in any order with the same result.
struct CloudDocument: Codable, Equatable {
    struct Entry: Codable, Equatable {
        /// JSON text, or nil once the item was deleted.
        var value: String?
        /// Seconds since 1970.
        var changed: Double

        func wins(over other: Entry) -> Bool {
            changed != other.changed ? changed > other.changed : (value ?? "") > (other.value ?? "")
        }
    }

    /// The time of a setting no Mac has changed since sync was turned on:
    /// earlier than any change, so every real one wins over it.
    static let unshared: Double = 1

    var version = 1
    /// Entries this version doesn't know are kept for the Macs that do.
    var entries: [String: Entry] = [:]

    /// Takes over the newer entries of `other`; returns their keys.
    @discardableResult
    mutating func merge(_ other: CloudDocument) -> Set<String> {
        var changed: Set<String> = []
        for (key, entry) in other.entries where entries[key].map({ entry.wins(over: $0) }) ?? true {
            entries[key] = entry
            changed.insert(key)
        }
        return changed
    }
}

/// Paths in the home folder are shared as "~/…": the user may have another name on the other Mac.
struct CloudPaths {
    let home: String

    func shared(_ path: String) -> String {
        path == home ? "~" : path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }
    func local(_ path: String) -> String {
        path == "~" || path.hasPrefix("~/") ? home + path.dropFirst() : path
    }
}

/// The parts of the store that are shared, each read and written as JSON text.
/// What belongs to one Mac is left out: tabs, recents, chosen apps, drives,
/// folder syncs, network servers and encrypted collections.
@MainActor
enum CloudFields {
    struct Setting {
        let key: String
        /// Nil when this Mac has something of its own there that can't be shared.
        let read: (AppStore, CloudPaths) -> String?
        let write: (AppStore, CloudPaths, String) -> Void
    }
    struct List {
        let key: String
        let read: (AppStore, CloudPaths) -> [String: String]
        /// Nil removes the item.
        let write: (AppStore, CloudPaths, [String: String?]) -> Void
        /// Items with the same key made on two Macs are one and the same, so like a
        /// setting the shared one is taken over when a Mac joins.
        var sharedWins = false
    }

    static func encode<T: Encodable>(_ value: T) -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(value)).map { String(decoding: $0, as: UTF8.self) }
    }
    static func decode<T: Decodable>(_ type: T.Type, _ text: String) -> T? {
        try? JSONDecoder().decode(type, from: Data(text.utf8))
    }

    private static func setting<T: Codable & Equatable>(_ key: String, _ path: ReferenceWritableKeyPath<AppStore, T>) -> Setting {
        Setting(key: key, read: { store, _ in encode(store[keyPath: path]) }, write: { store, _, text in
            if let value = decode(T.self, text), value != store[keyPath: path] { store[keyPath: path] = value }
        })
    }
    private static func choice<T: RawRepresentable & Equatable>(_ key: String, _ path: ReferenceWritableKeyPath<AppStore, T>) -> Setting where T.RawValue == String {
        Setting(key: key, read: { store, _ in encode(store[keyPath: path].rawValue) }, write: { store, _, text in
            // A choice only a newer version has changes nothing here.
            if let value = decode(String.self, text).flatMap(T.init), value != store[keyPath: path] { store[keyPath: path] = value }
        })
    }
    /// The order of a sidebar group. `id` names a row in the file, by its row in the sidebar.
    private static func order(_ key: String, group: String, rows: @escaping (AppStore, CloudPaths) -> [(row: String, id: String)]) -> Setting {
        Setting(key: key, read: { store, paths in
            let rows = rows(store, paths)
            let ids = Dictionary(rows.map { ($0.row, $0.id) }, uniquingKeysWith: { first, _ in first })
            return encode(store.sidebarOrder(group, ids: rows.map(\.row)).compactMap { ids[$0] })
        }, write: { store, paths, text in
            guard let ids = decode([String].self, text) else { return }
            let rows = rows(store, paths), current = store.sidebarOrder(group, ids: rows.map(\.row))
            let byID = Dictionary(rows.map { ($0.id, $0.row) }, uniquingKeysWith: { first, _ in first })
            let next = SidebarOrdering.apply(saved: ids.compactMap { byID[$0] }, current: current)
            if next != current { store.sidebarGroupOrders[group] = next }
        })
    }
    private static func list<T: Codable & Equatable>(_ key: String, _ path: ReferenceWritableKeyPath<AppStore, [T]>, id: @escaping (T) -> String,
                                                     _ shared: @escaping (T, CloudPaths) -> T, _ local: @escaping (T, CloudPaths) -> T,
                                                     keeping: @escaping (_ old: T, _ new: T) -> T = { $1 }) -> List {
        List(key: key, read: { store, paths in
            var found: [String: String] = [:]
            for item in store[keyPath: path] {
                let item = shared(item, paths)
                if found[id(item)] == nil { found[id(item)] = encode(item) }
            }
            return found
        }, write: { store, paths, changes in
            var items = store[keyPath: path]
            for (key, text) in changes.sorted(by: { $0.key < $1.key }) {
                let index = items.firstIndex { id(shared($0, paths)) == key }
                guard let text else {
                    items.removeAll { id(shared($0, paths)) == key }
                    continue
                }
                guard let item = decode(T.self, text).map({ local($0, paths) }) else { continue }
                if let index { items[index] = keeping(items[index], item) } else { items.append(item) }
            }
            if items != store[keyPath: path] { store[keyPath: path] = items }
        })
    }

    /// What is kept per tag, by its name. The files that carry a tag aren't touched.
    private static func tags<T: Codable>(_ key: String, read: @escaping (AppStore) -> [String: T], write: @escaping (AppStore, String, T?) -> Void) -> List {
        List(key: key, read: { store, _ in read(store).compactMapValues { encode($0) } }, write: { store, _, changes in
            for (name, text) in changes.sorted(by: { $0.key < $1.key }) {
                guard let text else { write(store, name, nil); continue }
                if let value = decode(T.self, text) { write(store, name, value) }
            }
        }, sharedWins: true)
    }

    static let note = "home.note"

    static let settings: [Setting] = [
        setting("look.appearance", \.appearance), choice("look.darkBackground", \.darkBackground), choice("look.lightBackground", \.lightBackground),
        setting("look.accent", \.themeAccent), setting("look.systemAccent", \.systemAccent), choice("look.folderIcons", \.folderIconStyle), setting("look.iconSize", \.iconDensity),
        Setting(key: "look.iconSpacing", read: { store, _ in encode(store.iconSpacing) }, write: { store, _, text in
            if let step = decode(Int.self, text), AppStore.iconSpacings.indices.contains(step), step != store.iconSpacing { store.iconSpacing = step }
        }),
        choice("look.filePreviews", \.filePreviewStyle), setting("look.itemCards", \.showItemCards),
        setting("look.infoButton", \.showFolderInfoButton), setting("look.appIcon", \.appIcon),
        setting("home.widgets", \.enabledWidgets), setting(note, \.homeNote), setting("home.countdown", \.countdown),
        setting("home.clocks", \.clockCities), setting("home.weather", \.weatherCity),
        // A picture of the user's own lies on one Mac only: it isn't shared, and nothing replaces it.
        Setting(key: "home.wallpaper", read: { store, _ in
            store.homeWallpaperPath?.hasPrefix("/") == true ? nil : encode(store.homeWallpaperPath)
        }, write: { store, _, text in
            guard store.homeWallpaperPath?.hasPrefix("/") != true, let value = decode(String?.self, text),
                  value?.hasPrefix("/") != true, value != store.homeWallpaperPath else { return }
            store.homeWallpaperPath = value
        }),
        order("order.workspaces", group: "workspaces") { store, _ in store.workspaces.map { ($0.id.uuidString, $0.id.uuidString) } },
        order("order.favorites", group: "favorites") { store, paths in
            store.folderBookmarks.map { ("bookmark:" + $0.id.uuidString, paths.shared($0.path)) }
        },
        // The order as it was saved, not as it is listed: each Mac finds tags of its
        // own, and only some time after the start.
        Setting(key: "order.tags", read: { store, _ in store.sidebarGroupOrders["tags"].flatMap { encode($0) } }, write: { store, _, text in
            guard let names = decode([String].self, text) else { return }
            let current = store.sidebarGroupOrders["tags"]
            let next = SidebarOrdering.keepingAbsent(from: (current ?? []).filter { !store.deletedTags.contains($0) }, in: names)
            if next != current { store.sidebarGroupOrders["tags"] = next }
        })
    ]

    static let lists: [List] = [
        list("workspaces", \.workspaces, id: { $0.id.uuidString },
             { item, paths in var item = item; item.paths = item.paths.map(paths.shared); return item },
             { item, paths in var item = item; item.paths = item.paths.map(paths.local); return item }),
        list("layouts", \.savedLayouts, id: { $0.id.uuidString },
             { item, paths in var item = item; item.paths = item.paths.map(paths.shared); return item },
             { item, paths in var item = item; item.paths = item.paths.map(paths.local); return item }),
        // The same folder may have been added on both Macs, so a favorite goes by its path.
        list("favorites", \.folderBookmarks, id: { $0.path },
             { item, paths in FolderBookmark(id: pathID, name: item.name, path: paths.shared(item.path)) },
             { item, paths in FolderBookmark(name: item.name, path: paths.local(item.path)) },
             keeping: { old, new in FolderBookmark(id: old.id, name: new.name, path: new.path) }),
        list("pins", \.pinnedFolders, id: { $0 }, { $1.shared($0) }, { $1.local($0) }),
        // What another Mac took back is only removed here: if the tag stays listed, it says so itself.
        tags("tagColors", read: { $0.tagColors }, write: { store, name, hex in
            if let hex { store.setTagColor(name, hex) } else if store.tagColors[name] != nil { store.tagColors[name] = nil }
        }),
        tags("tagsHidden", read: { store in
            Dictionary(store.hiddenTags.map { ($0, true) }, uniquingKeysWith: { first, _ in first })
        }, write: { store, name, hidden in
            if hidden == true { store.hideSidebarItem("tags", name) } else if store.isSidebarHidden("tags", name) { store.hiddenSidebarItems.removeAll { $0 == "tags/" + name } }
        }),
        // True for a tag made in the app, false for a deleted one.
        tags("tagsListed", read: { store in
            Dictionary(store.deletedTags.map { ($0, false) } + store.createdTags.map { ($0, true) }, uniquingKeysWith: { first, _ in first })
        }, write: { store, name, listed in
            if listed != true, store.createdTags.contains(name) { store.createdTags.removeAll { $0 == name } }
            if listed != false { store.restoreTag(name) }
            if listed == true, !store.createdTags.contains(name) { store.createdTags.append(name) }
            if listed == false, !store.deletedTags.contains(name) { store.deletedTags.append(name) }
        })
    ]
    /// Each Mac has its own ids for favorites, so the file holds none.
    private static let pathID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))

    static let settingKeys = Set(settings.map(\.key))
    static let names = (settings.map(\.key) + lists.map(\.key)).sorted()
    static func isItem(_ key: String) -> Bool { lists.contains { key.hasPrefix($0.key + "/") } }
    /// Whether a Mac that joins takes over the shared value instead of sending its own.
    static func sharedWins(_ key: String) -> Bool {
        settingKeys.contains(key) || lists.contains { $0.sharedWins && key.hasPrefix($0.key + "/") }
    }

    static func read(_ store: AppStore, _ paths: CloudPaths) -> [String: String] {
        var found: [String: String] = [:]
        for setting in settings { found[setting.key] = setting.read(store, paths) }
        for list in lists { for (id, value) in list.read(store, paths) { found[list.key + "/" + id] = value } }
        return found
    }

    static func write(_ entries: [String: CloudDocument.Entry], to store: AppStore, _ paths: CloudPaths) {
        for list in lists {
            var changes: [String: String?] = [:]
            for (key, entry) in entries where key.hasPrefix(list.key + "/") {
                changes.updateValue(entry.value, forKey: String(key.dropFirst(list.key.count + 1)))
            }
            if !changes.isEmpty { list.write(store, paths, changes) }
        }
        // The orders come last, once their rows are there.
        for setting in settings { if let text = entries[setting.key]?.value { setting.write(store, paths, text) } }
    }
}

/// Reads and writes the file in iCloud Drive. Never on the main thread: the file
/// may have to be downloaded first.
struct CloudFile: @unchecked Sendable {
    enum Problem: Error { case unavailable, unreadable, unwritable }
    struct Contents {
        /// The file itself, nil when there is none yet.
        var main: CloudDocument?
        /// With everything other Macs saved beside it at the same moment.
        var merged = CloudDocument()
        /// iCloud kept a second version, because two Macs saved at the same time.
        var hasConflicts = false
    }

    /// The top folder of iCloud Drive.
    let drive: URL
    var folder: URL { drive.appendingPathComponent("Finder Plus", isDirectory: true) }
    var url: URL { folder.appendingPathComponent("Finder Plus Sync.json") }

    static var iCloudDrive: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
    }

    var isAvailable: Bool { FileManager.default.fileExists(atPath: drive.path) }
    var exists: Bool { FileManager.default.fileExists(atPath: url.path) }

    private static func document(at url: URL) -> CloudDocument? {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(CloudDocument.self, from: $0) }
    }

    /// iCloud keeps two files made at the same time side by side, as "Finder Plus Sync 2.json".
    private var copies: [URL] {
        let base = url.deletingPathExtension().lastPathComponent + " "
        return ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" && $0.lastPathComponent.hasPrefix(base) }
    }

    /// Those that can be read; one still being downloaded has its turn later.
    private static func conflicts(at url: URL) -> [NSFileVersion] {
        (NSFileVersion.unresolvedConflictVersionsOfItem(at: url) ?? []).filter { document(at: $0.url) != nil }
    }

    /// A file that is there but can't be read is an error, never an empty one:
    /// writing over it would lose what the other Macs saved.
    private func contents(at place: URL) throws -> Contents {
        var found = Contents()
        if FileManager.default.fileExists(atPath: place.path) {
            guard let main = Self.document(at: place) else { throw Problem.unreadable }
            found.main = main
            found.merged = main
        }
        let conflicts = Self.conflicts(at: place)
        found.hasConflicts = !conflicts.isEmpty
        for other in copies + conflicts.map(\.url) { if let document = Self.document(at: other) { found.merged.merge(document) } }
        return found
    }

    func read(for presenter: NSFilePresenter?) throws -> Contents {
        guard isAvailable else { throw Problem.unavailable }
        guard exists || !copies.isEmpty else { return Contents() }
        var result: Result<Contents, Error> = .failure(Problem.unreadable)
        var problem: NSError?
        NSFileCoordinator(filePresenter: presenter).coordinate(readingItemAt: url, error: &problem) { place in
            result = Result { try contents(at: place) }
        }
        return try result.get()
    }

    /// Merges `document` into the file; returns what the file holds now.
    func write(_ document: CloudDocument, for presenter: NSFilePresenter?) throws -> CloudDocument {
        guard isAvailable else { throw Problem.unavailable }
        var result: Result<CloudDocument, Error> = .failure(Problem.unwritable)
        var problem: NSError?
        do { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) } catch { throw Problem.unwritable }
        NSFileCoordinator(filePresenter: presenter).coordinate(writingItemAt: url, options: .forReplacing, error: &problem) { place in
            result = Result {
                let conflicts = Self.conflicts(at: place), old = try contents(at: place)
                var next = old.merged
                next.merge(document)
                if next != old.main {
                    let encoder = JSONEncoder()
                    encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
                    do { try encoder.encode(next).write(to: place, options: .atomic) } catch { throw Problem.unwritable }
                }
                // Only now that their contents are safe in the file.
                conflicts.forEach { $0.isResolved = true }
                return next
            }
        }
        return try result.get()
    }
}

/// Keeps the store and the file in iCloud Drive the same, while the setting is on.
@MainActor
final class CloudSync: ObservableObject {
    enum Status: Equatable { case off, working, synced(Date), unavailable, unreadable, unwritable }

    /// What this Mac last knew, kept between starts.
    private struct Memory: Codable, Equatable {
        var document = CloudDocument()
        /// The values as this Mac had them then. They can differ from the shared
        /// ones, for example a choice only a newer version knows.
        var seen: [String: String] = [:]
        /// What the version that saved this could share; nil before that was noted.
        var fields: [String]?
        /// The app icon that was put on the folder.
        var folderIcon: String?
    }

    @Published private(set) var status = Status.off
    private(set) var isOn = false
    let file: CloudFile
    private weak var store: AppStore?
    private let paths: CloudPaths
    private let memoryURL: URL
    private var memory = Memory()
    /// What is in the file at `memoryURL`.
    private var remembered: Memory?
    /// Turned on just now: the shared settings win over the ones of this Mac.
    private var joining = false
    /// The folder and icon last tried, so one that can't be set isn't tried at every sync.
    private var iconTried: String?
    /// This version shares more than the one that last synced here. What another Mac
    /// shared of it wins, so none of it is sent before the file was read.
    private var updated: Bool { memory.fields != CloudFields.names }
    private var running = false, runAgain = false
    private var session = 0
    private var noticeWork: DispatchWorkItem?, localWork: DispatchWorkItem?
    private var presenter: FolderPresenter?
    private var timer: Timer?
    private var activation: NSObjectProtocol?
    private let queue = DispatchQueue(label: "com.kristof.finderplus.cloudsync", qos: .utility)

    init(store: AppStore, support: URL, drive: URL, home: String) {
        self.store = store
        file = CloudFile(drive: drive)
        paths = CloudPaths(home: home)
        memoryURL = support.appendingPathComponent("cloud-sync.json")
    }

    /// Follows the setting. `atLaunch`: it was already on when the app last ran.
    func set(on: Bool, atLaunch: Bool = false) {
        guard on != isOn else { return }
        isOn = on
        session += 1
        running = false
        runAgain = false
        noticeWork?.cancel()
        localWork?.cancel()
        localWork = nil
        guard on else { return stop() }
        let saved = (try? Data(contentsOf: memoryURL)).flatMap { try? JSONDecoder().decode(Memory.self, from: $0) }
        memory = saved ?? Memory()
        remembered = saved
        joining = !atLaunch || saved == nil
        status = .working
        watch()
        sync()
    }

    private func stop() {
        status = .off
        if let presenter { NSFileCoordinator.removeFilePresenter(presenter) }
        presenter = nil
        timer?.invalidate()
        timer = nil
        if let activation { NotificationCenter.default.removeObserver(activation) }
        activation = nil
    }

    /// The folder is there once the file was read or written.
    private func watchFolder() {
        guard presenter == nil else { return }
        let presenter = FolderPresenter(file.folder) { [weak self] in
            Task { @MainActor in self?.notice(after: 0.3) }
        }
        NSFileCoordinator.addFilePresenter(presenter)
        self.presenter = presenter
    }

    private func watch() {
        // In case macOS doesn't report a change that came from iCloud.
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.sync() }
        }
        timer.tolerance = 20
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        activation = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.sync() }
        }
    }

    /// The store was changed on this Mac.
    func storeChanged() {
        guard isOn else { return }
        // Later than the store's own save, so what was noted as shared is also saved here.
        localWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.localWork = nil
                guard self.isOn, !self.joining else { return }
                // Most changes, such as the recent folders, aren't shared.
                let before = self.memory.document
                self.noteChanges()
                if self.memory.document != before { self.sync() }
            }
        }
        localWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    private func notice(after delay: TimeInterval) {
        guard isOn else { return }
        noticeWork?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.sync() } }
        noticeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    func sync() {
        guard isOn, store != nil else { return }
        // Noted before the file is read, which can take long, so a change has its own time.
        if !joining { noteChanges(); remember() }
        guard !running else { runAgain = true; return }
        running = true
        let file = file, presenter = presenter, session = session
        queue.async { [weak self] in
            let read = Result { try file.read(for: presenter) }
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.take(read, session) } }
        }
    }

    private func take(_ read: Result<CloudFile.Contents, Error>, _ session: Int) {
        guard session == self.session, isOn, let store else { return }
        switch read {
        case .failure(let error):
            finish(error as? CloudFile.Problem ?? .unreadable)
        case .success(let contents):
            if joining { join(contents.merged, store) } else { noteChanges(); accept(memory.document.merge(contents.merged), store) }
            if updated { memory.fields = CloudFields.names; noteChanges() }
            remember()
            guard memory.document != contents.main || contents.hasConflicts else { return finish(nil) }
            let file = file, presenter = presenter, document = memory.document
            queue.async { [weak self] in
                let written = Result { try file.write(document, for: presenter) }
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let self, session == self.session else { return }
                        switch written {
                        case .success(let now):
                            // Another Mac's change arrived in the meantime.
                            if now != document { self.runAgain = true }
                            self.finish(nil)
                        case .failure(let error): self.finish(error as? CloudFile.Problem ?? .unwritable)
                        }
                    }
                }
            }
        }
    }

    private func finish(_ problem: CloudFile.Problem?) {
        running = false
        switch problem {
        case nil:
            status = .synced(Date())
            watchFolder()
            dressFolder()
        case .unavailable: status = .unavailable
        case .unreadable: status = .unreadable
        case .unwritable: status = .unwritable
        }
        if runAgain { runAgain = false; notice(after: 0.3) }
    }

    /// Puts the app's icon on the folder, and changes it along with the app's. An icon
    /// that is there already, from another Mac or the user, stays until then.
    private func dressFolder() {
        guard let store else { return }
        let variant = AppIconVariant.from(store.appIcon), shown = memory.folderIcon
        let folder = file.folder, presenter = presenter, session = session, tried = iconTried
        queue.async { [weak self] in
            guard let id = (try? FileManager.default.attributesOfItem(atPath: folder.path))?[.systemFileNumber] as? Int else { return }
            let attempt = "\(id) \(variant.rawValue)", has = CloudFolderIcon.isSet(on: folder)
            var done = has
            if !has || (shown != nil && shown != variant.rawValue) {
                guard attempt != tried else { return }
                done = CloudFolderIcon.set(variant, on: folder, for: presenter)
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, session == self.session else { return }
                    self.iconTried = attempt
                    if done, self.memory.folderIcon != variant.rawValue { self.memory.folderIcon = variant.rawValue; self.remember() }
                }
            }
        }
    }

    /// The first time after turning it on: the items of both sides are kept, and
    /// the shared settings are taken over.
    private func join(_ shared: CloudDocument, _ store: AppStore) {
        joining = false
        memory.fields = CloudFields.names
        backUpStore(store)
        let before = CloudFields.read(store, paths)
        // An item missing here comes back rather than being deleted on every Mac.
        for key in memory.seen.keys where before[key] == nil && CloudFields.isItem(key) { memory.seen[key] = nil }
        // An item deleted on the other Macs but still here is kept.
        let theirs = shared.entries.filter { CloudFields.sharedWins($0.key) && $0.value.value != nil }
        noteChanges(where: { !CloudFields.settingKeys.contains($0) && theirs[$0] == nil })
        var taken = memory.document.merge(shared)
        for (key, entry) in theirs {
            if memory.seen[key] != before[key] || memory.document.entries[key] != entry { taken.insert(key) }
            memory.document.entries[key] = entry
        }
        // Two notes written separately are put together instead of losing one.
        let mine = store.homeNote, wasShared = memory.seen[CloudFields.note] == CloudFields.encode(mine)
        accept(taken, store)
        let sharedNote = store.homeNote
        if !wasShared, !mine.isEmpty, !sharedNote.contains(mine) {
            store.homeNote = sharedNote.isEmpty || mine.contains(sharedNote) ? mine : sharedNote + "\n\n" + mine
        }
        noteChanges(joining: true)
    }

    /// Writes down what changed on this Mac since the last time.
    private func noteChanges(joining: Bool = false, where included: (String) -> Bool = { _ in true }) {
        guard let store else { return }
        let now = CloudFields.read(store, paths)
        func note(_ key: String, _ value: String?) {
            let shared = memory.document.entries[key]?.changed
            // A setting this Mac has when it joins, and nobody is seen to have
            // shared yet, is given the earliest time there is. The shared file may
            // only not have arrived: iCloud Drive brings it minutes after it is
            // turned on on a new Mac. Dated now, this Mac's settings would then
            // replace those of all the others, where a Mac that joins is meant to
            // take theirs over. A copy of this Mac's own was saved before joining.
            // Otherwise later than anything seen here, even if the other Mac's clock is ahead.
            let changed = joining && shared == nil && CloudFields.settingKeys.contains(key)
                ? CloudDocument.unshared : max(Date().timeIntervalSince1970, (shared ?? 0) + 0.001)
            memory.document.entries[key] = .init(value: value, changed: changed)
            memory.seen[key] = value
        }
        for (key, value) in now where memory.seen[key] != value && included(key) {
            // Shared before this version knew it: that value is taken over, not replaced.
            if memory.seen[key] == nil, CloudFields.sharedWins(key), updated || memory.document.entries[key]?.value != nil { continue }
            note(key, value)
        }
        for key in memory.seen.keys where now[key] == nil && CloudFields.isItem(key) && included(key) { note(key, nil) }
    }

    /// Puts the entries named by `keys` into the store.
    private func accept(_ keys: Set<String>, _ store: AppStore) {
        // Also those that couldn't be used before, by an older version of the app.
        let known = memory.document.entries.filter { key, entry in
            keys.contains(key) || (entry.value != nil && memory.seen[key] == nil && (CloudFields.settingKeys.contains(key) || CloudFields.isItem(key)))
        }
        guard !known.isEmpty else { return }
        store.takeOver { CloudFields.write(known, to: store, paths) }
        let now = CloudFields.read(store, paths)
        for (key, entry) in known {
            memory.seen[key] = now[key] ?? (CloudFields.settingKeys.contains(key) ? entry.value : nil)
        }
        // Items that came or went change the order without anyone moving a row.
        for key in now.keys where key.hasPrefix("order.") && memory.document.entries[key] != nil { memory.seen[key] = now[key] }
    }

    private func remember() {
        guard memory != remembered, let data = try? JSONEncoder().encode(memory) else { return }
        do { try data.write(to: memoryURL, options: .atomic); remembered = memory } catch { remembered = nil }
    }

    /// The settings of this Mac from before the shared ones were taken over.
    private func backUpStore(_ store: AppStore) {
        store.flushState()
        let copy = store.supportDir.appendingPathComponent("store.before-sync.json")
        if let data = try? Data(contentsOf: store.supportDir.appendingPathComponent("store.json")) { try? data.write(to: copy, options: .atomic) }
    }

    /// Sends the last changes when the app quits, without holding it up for long.
    func finishBeforeQuit() {
        guard isOn, !joining else { return }
        noteChanges()
        remember()
        let file = file, presenter = presenter, document = memory.document, done = DispatchSemaphore(value: 0)
        queue.async {
            _ = try? file.write(document, for: presenter)
            done.signal()
        }
        _ = done.wait(timeout: .now() + 2)
    }
}

/// Reports changes in the shared folder, also the ones iCloud makes.
private final class FolderPresenter: NSObject, NSFilePresenter, @unchecked Sendable {
    let presentedItemURL: URL?
    let presentedItemOperationQueue = OperationQueue()
    private let changed: @Sendable () -> Void

    init(_ url: URL, _ changed: @escaping @Sendable () -> Void) {
        presentedItemURL = url
        self.changed = changed
    }
    func presentedItemDidChange() { changed() }
    func presentedSubitemDidChange(at url: URL) { changed() }
    func presentedSubitemDidAppear(at url: URL) { changed() }
}

/// The switch in Settings, with what the sync is doing below it.
struct CloudSyncRow<Row: View>: View {
    @ObservedObject var sync: CloudSync
    @Binding var isOn: Bool
    /// Draws the switch like the other ones in Settings.
    @ViewBuilder let row: (Binding<Bool>) -> Row
    @State private var confirm = false

    var body: some View {
        row(Binding(get: { isOn }, set: { on in
            // Another Mac's settings replace the ones here, so that is asked first.
            if on, sync.file.exists { confirm = true } else { isOn = on }
        }))
        .alert(L("Use the settings already in iCloud Drive?"), isPresented: $confirm) {
            Button(L("Turn On")) { isOn = true }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text(L("The appearance and the Home page of this Mac change to the ones saved there. The favorites, tags, workspaces and saved layouts of both are kept."))
        }
        if let message {
            Text(message)
                .font(.system(size: 11))
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var message: String? {
        switch sync.status {
        case .off: nil
        case .working: L("Syncing…")
        case .synced(let date): L("Up to date. Last checked at \(date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: L10n.locale))).")
        case .unavailable: L("iCloud Drive isn’t available on this Mac. Turn it on in System Settings.")
        case .unreadable: L("The sync file in iCloud Drive couldn’t be read. Finder Plus keeps trying, and nothing is overwritten.")
        case .unwritable: L("The sync file couldn’t be saved to iCloud Drive. Finder Plus keeps trying.")
        }
    }
}
