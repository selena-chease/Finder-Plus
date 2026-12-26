import Foundation
import SQLite3

// Finder's synchronized tag definitions can be nested binary property lists.
// Read only the tag record. Access and schema vary across macOS versions.
enum FinderTagPreferences {
    static func definitions(_ value: Any?, depth: Int = 0) -> [FinderTagDefinition] {
        guard depth < 8 else { return [] }
        if let data = value as? Data, data.count <= 4_194_304 {
            return definitions(try? PropertyListSerialization.propertyList(from: data, format: nil), depth: depth + 1)
        }
        if let records = value as? [[String: Any]] {
            return records.compactMap { record in
                guard let name = record["n"] as? String, !name.isEmpty else { return nil }
                let index = record["l"] as? Int ?? (record["l"] as? String).flatMap(Int.init)
                guard let index, (0...7).contains(index) else { return nil }
                return FinderTagDefinition(name: name, colorIndex: index)
            }
        }
        guard let dict = value as? [String: Any] else { return [] }
        for key in ["FinderTags", "FinderTagDict", "value", "values"] where dict[key] != nil {
            let result = definitions(dict[key], depth: depth + 1)
            if !result.isEmpty { return result }
        }
        return []
    }

    static func readDatabase(_ url: URL) -> [FinderTagDefinition] {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return [] }
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        let query = "SELECT ZPLISTDATAVALUE FROM ZSYDMANAGEDKEYVALUE WHERE ZKEY = 'FinderTagDict' ORDER BY Z_PK DESC"
        guard sqlite3_prepare_v2(db, query, -1, &statement, nil) == SQLITE_OK else { return [] }
        while sqlite3_step(statement) == SQLITE_ROW {
            let count = Int(sqlite3_column_bytes(statement, 0))
            guard count > 0, count <= 4_194_304, let bytes = sqlite3_column_blob(statement, 0) else { continue }
            let tags = definitions(Data(bytes: bytes, count: count))
            if !tags.isEmpty { return tags }
        }
        return []
    }

    static func synchronizedTags() -> [FinderTagDefinition] {
        let fm = FileManager.default
        let library = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library", isDirectory: true)
        let containers = library.appendingPathComponent("Daemon Containers", isDirectory: true)
        let ids = (try? fm.contentsOfDirectory(atPath: containers.path)) ?? []
        var roots = ids.filter { UUID(uuidString: $0) != nil }.map {
            containers.appendingPathComponent($0 + "/Data", isDirectory: true)
        }
        roots.append(library.appendingPathComponent("SyncedPreferences", isDirectory: true))
        for root in roots {
            let db = root.appendingPathComponent("com.apple.kvs/com.apple.KeyValueService-Production.sqlite", isDirectory: false)
            guard fm.isReadableFile(atPath: db.path) else { continue }
            let result = readDatabase(db)
            if !result.isEmpty { return result }
        }
        return []
    }
}
