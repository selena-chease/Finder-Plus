import Foundation

// Used by the archive and the protection code alike, and by the protection
// tests, which compile only a few files: this one depends on no other.

/// The hidden working folders and files of operations that are still running:
/// what is being unpacked, gathered for an archive, encrypted or unlocked.
/// Each is removed by its operation when that ends. Quitting in the middle of
/// one used to leave it behind for good, invisible, and after an unlock with
/// the decrypted contents in it. They are now removed on quitting, and those of
/// a run that ended without quitting (a crash, a forced quit) at the next start.
enum Unfinished {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var stages: Set<String> = []
    nonisolated(unsafe) private static var processes: [ObjectIdentifier: Process] = [:]
    private static let key = "unfinishedStages"
    /// Only names made by this app for this purpose are ever removed.
    private static let prefixes = [".finderplus-extract-", ".finderplus-compress-", ".finderplus-encrypt-", ".finderplus-unlock-"]

    static func isStage(_ url: URL) -> Bool {
        let name = url.lastPathComponent
        return prefixes.contains { name.hasPrefix($0) && UUID(uuidString: String(name.dropFirst($0.count))) != nil }
    }

    static func began(_ stage: URL) {
        guard isStage(stage) else { return }
        lock.lock()
        stages.insert(stage.path)
        let all = Array(stages)
        lock.unlock()
        UserDefaults.standard.set(all, forKey: key)
    }

    /// Removes a stage with what is left in it, and forgets it.
    static func discard(_ stage: URL) {
        remove(stage)
        lock.lock()
        stages.remove(stage.path)
        let all = Array(stages)
        lock.unlock()
        UserDefaults.standard.set(all, forKey: key)
    }

    static func running(_ process: Process) {
        lock.lock()
        processes[ObjectIdentifier(process)] = process
        lock.unlock()
    }

    static func finished(_ process: Process) {
        lock.lock()
        processes[ObjectIdentifier(process)] = nil
        lock.unlock()
    }

    /// On quitting: stops the tools still writing, then removes their stages.
    static func finishBeforeQuit() {
        lock.lock()
        let tools = Array(processes.values), left = Array(stages)
        lock.unlock()
        for tool in tools where tool.isRunning { tool.terminate() }
        for tool in tools { tool.waitUntilExit() }
        for path in left { discard(URL(fileURLWithPath: path)) }
    }

    /// At launch: what an earlier run left behind.
    static func sweep() {
        let left = UserDefaults.standard.stringArray(forKey: key) ?? []
        guard !left.isEmpty else { return }
        lock.lock()
        let mine = stages
        lock.unlock()
        for path in left where !mine.contains(path) { remove(URL(fileURLWithPath: path)) }
        UserDefaults.standard.set(Array(mine), forKey: key)
    }

    /// Also true for a link whose target is missing.
    private static func exists(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0
    }

    /// An archive can hold folders nobody may change or delete from (read-only
    /// ones, or with an access rule like the one on Documents). Those can't be
    /// emptied as they are, so they are opened first.
    private static func remove(_ stage: URL) {
        guard isStage(stage) else { return }
        let fm = FileManager.default
        if (try? fm.removeItem(at: stage)) != nil || !exists(stage) { return }
        if let entries = fm.enumerator(at: stage, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey]) {
            for case let url as URL in entries {
                let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                guard values?.isSymbolicLink != true else { continue }
                Permissions.open(url, isFolder: values?.isDirectory == true)
            }
        }
        try? fm.removeItem(at: stage)
    }
}

/// The permission bits and access rules of an item, to take off and put back.
struct Permissions {
    private let mode: mode_t
    private let rules: acl_t?

    /// Lets the owner change, move and delete the item. Returns what it had.
    @discardableResult
    static func open(_ url: URL, isFolder: Bool) -> Permissions? {
        var info = stat()
        guard lstat(url.path, &info) == 0, info.st_mode & S_IFMT != S_IFLNK else { return nil }
        let mode = info.st_mode & 0o7777
        let rules = acl_get_link_np(url.path, ACL_TYPE_EXTENDED)
        if rules != nil, let none = acl_init(0) {
            acl_set_link_np(url.path, ACL_TYPE_EXTENDED, none)
            acl_free(UnsafeMutableRawPointer(none))
        }
        chmod(url.path, mode | (isFolder ? S_IRWXU : S_IRUSR | S_IWUSR))
        return Permissions(mode: mode, rules: rules)
    }

    /// Puts them back on the item, which may have moved meanwhile.
    func restore(on url: URL) {
        chmod(url.path, mode)
        if let rules {
            acl_set_link_np(url.path, ACL_TYPE_EXTENDED, rules)
            acl_free(UnsafeMutableRawPointer(rules))
        }
    }
}
