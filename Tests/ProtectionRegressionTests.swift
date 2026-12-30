import Foundation
import CryptoKit
@main struct Test {
    static func main() throws {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("fp-protect-test-" + UUID().uuidString)
        try fm.createDirectory(at: tmp, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: tmp) }
        let keyStore = ProtectionKeyStore(recordURL: tmp.appendingPathComponent("key/master.json"))
        let old = "a", new = "7"
        do { try keyStore.create(password: ""); fatalError("Empty password accepted") } catch ProtectionError.emptyPassword {}
        try keyStore.create(password: old)
        do { try keyStore.create(password: new); fatalError("Existing master overwritten") } catch ProtectionError.masterExists {}
        do { _ = try keyStore.unlock(password: "incorrect password"); fatalError("Wrong password accepted") } catch ProtectionError.wrongPassword {}
        let key = try keyStore.unlock(password: old)
        let source = tmp.appendingPathComponent("Private 🔒.txt")
        let bytes = Data(repeating: 0x41, count: 2_500_000) + Data("secret plaintext marker".utf8)
        try bytes.write(to: source)
        let result = try ProtectedArchive.protect(source, master: key)
        precondition(fm.fileExists(atPath: source.path) && !result.originalTrashed)
        let encryptedData = try Data(contentsOf: result.archive)
        precondition(encryptedData.range(of: Data("secret plaintext marker".utf8)) == nil)
        try ProtectedArchive.verify(result.archive, master: key)
        let recovered = try ProtectedArchive.restore(result.archive, into: tmp, master: key)
        let recoveredData = try Data(contentsOf: recovered)
        precondition(recovered.path != source.path && recoveredData == bytes)
        let folder = tmp.appendingPathComponent("folder")
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        try Data("nested".utf8).write(to: folder.appendingPathComponent(".hidden"))
        try fm.createDirectory(at: folder.appendingPathComponent("empty"), withIntermediateDirectories: false)
        let lockedFolder = try ProtectedArchive.protect(folder, master: key).archive
        let restoredFolder = try ProtectedArchive.restore(lockedFolder, into: tmp, master: key)
        let nested = try Data(contentsOf: restoredFolder.appendingPathComponent(".hidden"))
        precondition(nested == Data("nested".utf8))
        precondition(fm.fileExists(atPath: restoredFolder.appendingPathComponent("empty").path))
        for name in ["-C", "-C folder", "@example", "--help"] {
            let item = tmp.appendingPathComponent(name)
            try bytes.write(to: item)
            let locked = try ProtectedArchive.protect(item, master: key).archive
            let restored = try ProtectedArchive.restore(locked, into: tmp, master: key)
            let roundTrip = try Data(contentsOf: restored)
            precondition(roundTrip == bytes && fm.fileExists(atPath: item.path))
        }
        let specialFolder = tmp.appendingPathComponent("@folder")
        try fm.createDirectory(at: specialFolder, withIntermediateDirectories: false)
        try bytes.write(to: specialFolder.appendingPathComponent("-C"))
        let specialArchive = try ProtectedArchive.protect(specialFolder, master: key).archive
        let restoredSpecial = try ProtectedArchive.restore(specialArchive, into: tmp, master: key)
        let specialBytes = try Data(contentsOf: restoredSpecial.appendingPathComponent("-C"))
        precondition(specialBytes == bytes)
        // A folder nobody may delete, as Documents and Desktop are, and a read-only
        // one: both can be protected, and both must come back, as they were.
        func tool(_ path: String, _ arguments: [String]) throws -> String {
            let process = Process(), pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = arguments
            process.standardOutput = pipe
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return String(decoding: data, as: UTF8.self)
        }
        let unlocked = tmp.appendingPathComponent("unlocked")
        try fm.createDirectory(at: unlocked, withIntermediateDirectories: false)
        let guarded = tmp.appendingPathComponent("Guarded"), readOnly = tmp.appendingPathComponent("ReadOnly")
        for item in [guarded, readOnly] {
            try fm.createDirectory(at: item.appendingPathComponent("sub"), withIntermediateDirectories: true)
            try Data("kept".utf8).write(to: item.appendingPathComponent("sub/file"))
        }
        _ = try tool("/bin/chmod", ["+a", "group:everyone deny delete", guarded.path])
        _ = try tool("/bin/chmod", ["555", readOnly.appendingPathComponent("sub").path, readOnly.path])
        let backGuarded = try ProtectedArchive.restore(ProtectedArchive.protect(guarded, master: key).archive, into: unlocked, master: key)
        let backReadOnly = try ProtectedArchive.restore(ProtectedArchive.protect(readOnly, master: key).archive, into: unlocked, master: key)
        let rules = try tool("/bin/ls", ["-led", backGuarded.path])
        let mode = try fm.attributesOfItem(atPath: backReadOnly.path)[.posixPermissions] as? Int
        let guardedFile = try Data(contentsOf: backGuarded.appendingPathComponent("sub/file"))
        let readOnlyFile = try Data(contentsOf: backReadOnly.appendingPathComponent("sub/file"))
        precondition(guardedFile == Data("kept".utf8) && readOnlyFile == Data("kept".utf8))
        precondition(rules.contains("deny delete"), "the access rule was lost: \(rules)")
        precondition(mode == 0o555, "the permissions were lost: \(String(describing: mode))")
        let left = try fm.contentsOfDirectory(atPath: unlocked.path).sorted()
        precondition(left == ["Guarded", "ReadOnly"], "something was left behind: \(left)")
        // So that the test's folder can be removed.
        for item in [guarded, backGuarded] { _ = try tool("/bin/chmod", ["-N", item.path]) }
        for item in [readOnly, backReadOnly] { _ = try tool("/bin/chmod", ["755", item.path, item.appendingPathComponent("sub").path]) }
        print("PASS: Folders that can't be moved as they are, are unlocked with their permissions")
        try keyStore.change(current: old, new: new)
        do { _ = try keyStore.unlock(password: old); fatalError("Old password still works") } catch ProtectionError.wrongPassword {}
        let newKey = try keyStore.unlock(password: new)
        try ProtectedArchive.verify(result.archive, master: newKey)
        let backup = tmp.appendingPathComponent("backup.json")
        try keyStore.backup(to: backup)
        let restoredStore = ProtectionKeyStore(recordURL: tmp.appendingPathComponent("restore/master.json"))
        try restoredStore.restore(from: backup, password: new)
        try ProtectedArchive.verify(lockedFolder, master: restoredStore.unlock(password: new))
        var corrupt = try Data(contentsOf: result.archive)
        corrupt[70] ^= 0x80
        let damaged = tmp.appendingPathComponent("damaged.finderlock")
        try corrupt.write(to: damaged)
        do { _ = try ProtectedArchive.restore(damaged, into: tmp, master: newKey); fatalError("Corrupt archive restored") } catch ProtectionError.invalidArchive {}
        let truncated = tmp.appendingPathComponent("truncated.finderlock")
        try Data(encryptedData.dropLast(10)).write(to: truncated)
        do { try ProtectedArchive.verify(truncated, master: newKey); fatalError("Truncated archive verified") } catch ProtectionError.invalidArchive {}
        do { try ProtectedArchive.verify(result.archive, master: SymmetricKey(size: .bits256)); fatalError("Wrong key verified") } catch ProtectionError.invalidArchive {}
        // Reorder the first two ciphertext records, preserving each individual
        // ciphertext/tag. Authentication must reject their new positions.
        func recordEnd(_ offset: Int) -> Int {
            let length = encryptedData[offset..<(offset + 4)].reduce(0) { ($0 << 8) | Int($1) }
            return offset + 4 + length
        }
        let first = 40, end1 = recordEnd(first), end2 = recordEnd(end1)
        let reordered = tmp.appendingPathComponent("reordered.finderlock")
        let reorderedData = Data(encryptedData.prefix(first)) + Data(encryptedData[end1..<end2]) + Data(encryptedData[first..<end1]) + Data(encryptedData.suffix(from: end2))
        try reorderedData.write(to: reordered)
        do { try ProtectedArchive.verify(reordered, master: newKey); fatalError("Reordered records verified") } catch ProtectionError.invalidArchive {}
        precondition((try? fm.contentsOfDirectory(atPath: tmp.path).filter { $0.hasPrefix(".finderplus-unlock-") }.isEmpty) == true)
        print("PASS: password creation/change, recovery backup, encrypted multi-chunk file and folder round trips, collision safety, incorrect password and key, corruption, truncation and record-reordering rejection")
    }
}
