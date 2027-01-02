import Foundation

/// A drive or folder that the phone may see, with all that is in it.
struct PhoneShare: Codable, Equatable {
    var path: String
    /// The drive it is on, for what is in /Volumes: another drive with the same name gets the same path.
    var volume: String?

    private static let mounts = "/Volumes/"

    /// The top folder of the drive a path is on, if that is in /Volumes.
    static func drive(of path: String) -> String? {
        guard path.hasPrefix(mounts), let name = path.dropFirst(mounts.count).split(separator: "/").first else { return nil }
        return mounts + name
    }

    /// Where it is now, or nil while its drive isn't connected. `drives` are the connected ones, with their identifiers.
    func located(among drives: [String: String?]) -> String? {
        guard let drive = Self.drive(of: path) else { return path }
        if let found = drives[drive], found == volume { return path }
        // macOS gives a drive another path when its own is taken, or after it was renamed.
        guard let volume, let other = drives.first(where: { $0.value == volume })?.key else { return nil }
        return other + path.dropFirst(drive.count)
    }
}

/// Which drives and folders iPhone Access shows. Until something is chosen,
/// that is what the sidebar leads to, other than the startup disk as a whole.
@MainActor
enum PhoneSharing {
    /// A row of the Sharing page.
    struct Row: Identifiable, Equatable {
        let name: String
        let path: String
        /// What was chosen, if this is on by its own switch.
        var share: PhoneShare?
        var isConnected = true
        var id: String { path + (isConnected ? "" : "/" + (share?.volume ?? "")) }
    }

    struct Section: Identifiable, Equatable {
        enum Kind { case drives, folders, favorites, other }
        let kind: Kind
        let rows: [Row]
        var id: Kind { kind }
    }

    private static func drives(of store: AppStore) -> [String: String?] {
        Dictionary(store.volumes.map { ($0.path, store.volumeIDs[$0.path]) }, uniquingKeysWith: { first, _ in first })
    }

    private static func share(_ path: String, in store: AppStore) -> PhoneShare {
        guard let drive = PhoneShare.drive(of: path) else { return PhoneShare(path: path) }
        return PhoneShare(path: path, volume: store.volumeIDs[drive]
            ?? (try? URL(fileURLWithPath: drive).resourceValues(forKeys: [.volumeUUIDStringKey]))?.volumeUUIDString)
    }

    private static func isInside(_ path: String, _ folder: String) -> Bool { path.hasPrefix(folder.hasSuffix("/") ? folder : folder + "/") }

    // MARK: What is shared

    /// What is shared while nothing was chosen.
    private static func usual(of store: AppStore) -> [String] {
        var paths = [FileManager.default.homeDirectoryForCurrentUser.path] + store.userFolders.map(\.path)
        if let cloud = store.iCloudDrive { paths.append(cloud.path) }
        paths += store.volumes.map(\.path) + store.customLocationPaths + store.folderBookmarks.map(\.path)
        var seen: Set<String> = ["/"]
        return paths.filter { seen.insert($0).inserted }
    }

    /// The places the phone can reach now.
    static func paths(of store: AppStore) -> [String] {
        guard let chosen = store.phoneShares else { return usual(of: store) }
        let drives = drives(of: store)
        return chosen.compactMap { $0.located(among: drives) }
    }

    /// The same as folders for `PhoneScope`.
    static func roots(of store: AppStore) -> [URL] {
        let cloud = store.iCloudDrive
        return paths(of: store).flatMap { path in
            let url = URL(fileURLWithPath: path)
            // The folders of apps in iCloud Drive are beside its own.
            return path == cloud?.path ? [url, url.deletingLastPathComponent()] : [url]
        }
    }

    // MARK: Choosing

    /// The choice to start from: what is shared now, without what is in another
    /// shared folder. Turning off Home also turns off Documents that way.
    private static func startingChoice(of store: AppStore) -> [PhoneShare] {
        if let chosen = store.phoneShares { return chosen }
        let paths = usual(of: store), library = FileManager.default.homeDirectoryForCurrentUser.path + "/Library/"
        return paths.filter { path in
            // What is hidden in Home is only reached by a place of its own.
            path.hasPrefix(library) || path.contains("/.") || !paths.contains { isInside(path, $0) }
        }.map { share($0, in: store) }
    }

    static func set(_ row: Row, shared: Bool, in store: AppStore) {
        if !row.isConnected, !shared, let share = row.share { return remove(share, in: store) }
        set(row.path, shared: shared, in: store)
    }

    static func set(_ path: String, shared: Bool, in store: AppStore) {
        let drives = drives(of: store)
        var chosen = startingChoice(of: store).filter { $0.located(among: drives) != path }
        if shared { chosen.append(share(path, in: store)) }
        store.phoneShares = chosen
    }

    /// Also for what isn't connected.
    static func remove(_ share: PhoneShare, in store: AppStore) {
        store.phoneShares = startingChoice(of: store).filter { $0 != share }
    }

    // MARK: The page

    static func sections(of store: AppStore) -> [Section] {
        let drives = drives(of: store), places = PhoneAccess.places(of: store)
        var left = startingChoice(of: store), seen: Set<String> = []
        func rows(_ places: [PhoneAccess.Place]) -> [Row] {
            places.filter { seen.insert($0.path).inserted }.map { place in
                let own = left.first { $0.located(among: drives) == place.path }
                left.removeAll { $0.located(among: drives) == place.path }
                return Row(name: place.name, path: place.path, share: own)
            }
        }
        let connected = rows(places.drives), folders = rows(places.locations), favorites = rows(places.favorites.filter { $0.path != "/" })
        let others = left.map { share in
            let path = share.located(among: drives)
            return Row(name: URL(fileURLWithPath: path ?? share.path).labelName, path: path ?? share.path, share: share, isConnected: path != nil)
        }
        // A drive keeps its place on the page while it isn't connected.
        let away = others.filter { !$0.isConnected && PhoneShare.drive(of: $0.path) == $0.path }
        return [Section(kind: .drives, rows: connected + away), Section(kind: .folders, rows: folders),
                Section(kind: .favorites, rows: favorites), Section(kind: .other, rows: others.filter { !away.contains($0) })].filter { !$0.rows.isEmpty }
    }

    /// What only the disk knows about the rows.
    struct Findings: Equatable {
        /// The shared folder a row is in, by the path of the row.
        var within: [String: String] = [:]
        var missing: Set<String> = []
    }

    nonisolated static func look(at rows: [Row], own: URL) -> Findings {
        var findings = Findings()
        let shared = rows.filter { $0.share != nil && $0.isConnected }.map { (row: $0, scope: PhoneScope(roots: [URL(fileURLWithPath: $0.path)], denied: [own])) }
        for row in rows where row.isConnected {
            if access(row.path, F_OK) != 0 { findings.missing.insert(row.path) }
            findings.within[row.path] = shared.first { $0.row.path != row.path && $0.scope.item(at: row.path) != nil }?.row.name
        }
        return findings
    }
}
