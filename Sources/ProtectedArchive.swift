import Foundation
import CryptoKit
import CommonCrypto
import Security
import Darwin

// Passwords are never stored. A random 256-bit master key is wrapped by a
// PBKDF2-derived key; changing the password only rewraps that same master key.
enum ProtectionError: LocalizedError {
    case emptyPassword, wrongPassword, masterExists, noMaster, invalidRecord, invalidArchive, unsupportedItem, archiveFailed, changedSource, unsafeOutput, busy, randomFailure, io(String)
    var errorDescription: String? {
        switch self {
        case .emptyPassword: return L("Enter a master password.")
        case .wrongPassword: return L("The master password is incorrect, or the recovery record is damaged.")
        case .masterExists: return L("A master password already exists. Change it with the current password instead.")
        case .noMaster: return L("Set a master password or restore your recovery record in Settings → Protection first.")
        case .invalidRecord: return L("This is not a valid Finder Plus recovery record.")
        case .invalidArchive: return L("This protected item is damaged, incomplete, or belongs to a different master key.")
        case .unsupportedItem: return L("Choose a regular file or folder. Symbolic links, volumes and already-protected items cannot be protected directly.")
        case .archiveFailed: return L("The file or folder could not be archived completely. The original has not been removed.")
        case .changedSource: return L("The original changed during encryption. Keep the original and protect a stable copy instead.")
        case .unsafeOutput: return L("The protected archive could not be safely restored to the chosen folder.")
        case .busy: return L("Another protection operation is already running.")
        case .randomFailure: return L("macOS could not generate secure random bytes.")
        case .io(let message): return message
        }
    }
}

private enum ProtectionCrypto {
    static func random(_ count: Int) throws -> Data {
        var result = Data(count: count)
        let status = result.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, count, $0.baseAddress!) }
        guard status == errSecSuccess else { throw ProtectionError.randomFailure }
        return result
    }

    static func derive(password: String, salt: Data, rounds: UInt32) throws -> SymmetricKey {
        let bytes = Data(password.utf8)
        var output = Data(count: 32)
        let status = output.withUnsafeMutableBytes { out in
            bytes.withUnsafeBytes { pass in
                salt.withUnsafeBytes { s in
                    CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), pass.bindMemory(to: Int8.self).baseAddress, bytes.count,
                        s.bindMemory(to: UInt8.self).baseAddress, salt.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), rounds,
                        out.bindMemory(to: UInt8.self).baseAddress, 32)
                }
            }
        }
        guard status == kCCSuccess else { throw ProtectionError.io(L("Password key derivation failed.")) }
        return SymmetricKey(data: output)
    }

    static func uint32(_ value: UInt32) -> Data { Data(withUnsafeBytes(of: value.bigEndian) { Array($0) }) }
    static func uint64(_ value: UInt64) -> Data { Data(withUnsafeBytes(of: value.bigEndian) { Array($0) }) }
    static func number(_ bytes: Data) -> UInt32 { bytes.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) } }
}

struct ProtectionMasterRecord: Codable {
    let version: Int
    let salt: Data
    let rounds: UInt32
    let wrappedKey: Data
    static let rounds: UInt32 = 600_000

    private static func authenticatedData(salt: Data, rounds: UInt32) -> Data {
        Data("FinderPlus master key v1".utf8) + salt + ProtectionCrypto.uint32(rounds)
    }

    static func wrap(key: SymmetricKey, password: String) throws -> ProtectionMasterRecord {
        guard !password.isEmpty else { throw ProtectionError.emptyPassword }
        let salt = try ProtectionCrypto.random(32)
        let wrappingKey = try ProtectionCrypto.derive(password: password, salt: salt, rounds: rounds)
        let rawKey = key.withUnsafeBytes { Data($0) }
        guard let combined = try AES.GCM.seal(rawKey, using: wrappingKey, authenticating: authenticatedData(salt: salt, rounds: rounds)).combined else {
            throw ProtectionError.invalidRecord
        }
        return ProtectionMasterRecord(version: 1, salt: salt, rounds: rounds, wrappedKey: combined)
    }

    func unwrap(password: String) throws -> SymmetricKey {
        guard version == 1, salt.count == 32, rounds >= 600_000, rounds <= 2_000_000, wrappedKey.count == 60 else { throw ProtectionError.invalidRecord }
        let key = try ProtectionCrypto.derive(password: password, salt: salt, rounds: rounds)
        do {
            let raw = try AES.GCM.open(AES.GCM.SealedBox(combined: wrappedKey), using: key,
                                      authenticating: Self.authenticatedData(salt: salt, rounds: rounds))
            guard raw.count == 32 else { throw ProtectionError.invalidRecord }
            return SymmetricKey(data: raw)
        } catch { throw ProtectionError.wrongPassword }
    }
}

struct ProtectionKeyStore {
    let recordURL: URL
    var isConfigured: Bool { FileManager.default.fileExists(atPath: recordURL.path) }

    static var standard: ProtectionKeyStore {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Finder Plus/Protection", isDirectory: true)
        return ProtectionKeyStore(recordURL: directory.appendingPathComponent("master-key.json"))
    }

    private func decode(_ url: URL) throws -> ProtectionMasterRecord {
        // Bound imported record size and KDF cost before processing it.
        guard let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size > 0, size < 16_384 else { throw ProtectionError.invalidRecord }
        do { return try JSONDecoder().decode(ProtectionMasterRecord.self, from: Data(contentsOf: url)) }
        catch { throw ProtectionError.invalidRecord }
    }

    func unlock(password: String) throws -> SymmetricKey {
        guard isConfigured else { throw ProtectionError.noMaster }
        return try decode(recordURL).unwrap(password: password)
    }

    func create(password: String) throws {
        guard !isConfigured else { throw ProtectionError.masterExists }
        let record = try ProtectionMasterRecord.wrap(key: SymmetricKey(size: .bits256), password: password)
        try save(record, replace: false)
    }

    func change(current: String, new: String) throws {
        let key = try unlock(password: current)
        let record = try ProtectionMasterRecord.wrap(key: key, password: new)
        // Verify the new record before replacing the old one atomically.
        _ = try record.unwrap(password: new)
        try save(record, replace: true)
    }

    func restore(from backup: URL, password: String) throws {
        guard !isConfigured else { throw ProtectionError.masterExists }
        let record = try decode(backup)
        _ = try record.unwrap(password: password)
        try save(record, replace: false)
    }

    func backup(to destination: URL) throws {
        guard isConfigured else { throw ProtectionError.noMaster }
        guard destination.standardizedFileURL != recordURL.standardizedFileURL else { throw ProtectionError.unsafeOutput }
        let record = try decode(recordURL)
        // Save Panel handles user-confirmed replacement. No password/key plaintext.
        try Self.secureWrite(JSONEncoder().encode(record), to: destination, replace: true)
    }

    private func save(_ record: ProtectionMasterRecord, replace: Bool) throws {
        let parent = recordURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try Self.secureWrite(JSONEncoder().encode(record), to: recordURL, replace: replace)
    }

    static func secureWrite(_ data: Data, to destination: URL, replace: Bool) throws {
        let tmp = destination.deletingLastPathComponent().appendingPathComponent(".finderplus-key-\(UUID().uuidString)")
        let handle = try ProtectedArchive.exclusiveWriter(tmp)
        defer { try? handle.close(); try? FileManager.default.removeItem(at: tmp) }
        try handle.write(contentsOf: data)
        try handle.synchronize()
        try handle.close()
        if replace {
            guard Darwin.rename(tmp.path, destination.path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        } else {
            try FileManager.default.moveItem(at: tmp, to: destination)
        }
    }
}

// Format v1: fixed magic + random salt, then authenticated AES-GCM records.
// A per-container key is derived with HKDF. Each record authenticates its exact
// position, length and archive header; an authenticated empty final record
// detects truncation, duplication and reordering. No plaintext archive is
// created during encryption, and decryption publishes only verified output.
enum ProtectedArchive {
    static let fileExtension = "finderlock"
    private static let magic = Data("FPLCK001".utf8)
    private static let chunkSize = 1_048_576
    private static let overhead = 28 // 12-byte nonce, 16-byte authentication tag
    private static let headerSize = 40

    static func isProtected(_ url: URL) -> Bool { url.pathExtension.lowercased() == fileExtension }

    struct ProtectedResult {
        let archive: URL
        let originalTrashed: Bool
        let warning: String?
    }

    static func exclusiveWriter(_ url: URL) throws -> FileHandle {
        let fd = Darwin.open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }

    private static func key(for header: Data, master: SymmetricKey) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: master, salt: header.suffix(32), info: Data("FinderPlus archive v1".utf8), outputByteCount: 32)
    }

    private static func aad(header: Data, index: UInt64, length: UInt32) -> Data {
        header + ProtectionCrypto.uint64(index) + ProtectionCrypto.uint32(length)
    }

    private static func writeRecord(_ data: Data, index: UInt64, key: SymmetricKey, header: Data, output: FileHandle) throws {
        let length = UInt32(data.count + overhead)
        guard let protected = try AES.GCM.seal(data, using: key, authenticating: aad(header: header, index: index, length: length)).combined else { throw ProtectionError.invalidArchive }
        try output.write(contentsOf: ProtectionCrypto.uint32(length))
        try output.write(contentsOf: protected)
    }

    private static func exactly(_ count: Int, from handle: FileHandle) throws -> Data {
        var data = Data(); data.reserveCapacity(count)
        while data.count < count {
            guard let next = try handle.read(upToCount: count - data.count), !next.isEmpty else { throw ProtectionError.invalidArchive }
            data.append(next)
        }
        return data
    }

    @discardableResult
    private static func decrypt(_ archive: URL, master: SymmetricKey, consume: (Data) throws -> Void) throws -> SHA256.Digest {
        let handle = try FileHandle(forReadingFrom: archive)
        defer { try? handle.close() }
        let header = try exactly(headerSize, from: handle)
        guard header.prefix(magic.count) == magic else { throw ProtectionError.invalidArchive }
        let key = key(for: header, master: master)
        var index: UInt64 = 0
        var digest = SHA256()
        while true {
            let length = ProtectionCrypto.number(try exactly(4, from: handle))
            guard length >= overhead, length <= chunkSize + overhead else { throw ProtectionError.invalidArchive }
            let combined = try exactly(Int(length), from: handle)
            let data: Data
            do { data = try AES.GCM.open(AES.GCM.SealedBox(combined: combined), using: key, authenticating: aad(header: header, index: index, length: length)) }
            catch { throw ProtectionError.invalidArchive }
            if data.isEmpty {
                guard length == overhead, (try handle.read(upToCount: 1))?.isEmpty != false else { throw ProtectionError.invalidArchive }
                return digest.finalize()
            }
            guard data.count == Int(length) - overhead, index < UInt64.max else { throw ProtectionError.invalidArchive }
            digest.update(data: data)
            try consume(data)
            index += 1
        }
    }

    static func verify(_ archive: URL, master: SymmetricKey) throws {
        _ = try decrypt(archive, master: master) { _ in }
    }

    private static func tar(_ arguments: [String], input: Any? = nil, output: Any? = nil) throws -> Process {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        process.arguments = arguments
        process.standardInput = input ?? FileHandle.nullDevice
        process.standardOutput = output ?? FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        return process
    }

    // Record relevant source metadata before and after archive creation when the
    // user opts to trash the original. Never trash if it changed mid-operation.
    private struct Stamp: Equatable {
        let path: String, size: UInt64, date: Date?, inode: UInt64, type: String
    }
    private static func snapshot(_ source: URL, directory: Bool) throws -> [Stamp] {
        let fm = FileManager.default
        var paths = [source]
        if directory {
            var failed = false
            guard let entries = fm.enumerator(at: source, includingPropertiesForKeys: nil, errorHandler: { _, _ in failed = true; return false }) else { throw ProtectionError.archiveFailed }
            for case let url as URL in entries { paths.append(url) }
            guard !failed else { throw ProtectionError.archiveFailed }
        }
        return try paths.map { url in
            let a = try fm.attributesOfItem(atPath: url.path)
            return Stamp(path: url.path, size: (a[.size] as? NSNumber)?.uint64Value ?? 0, date: a[.modificationDate] as? Date,
                         inode: (a[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0, type: (a[.type] as? FileAttributeType)?.rawValue ?? "")
        }.sorted { $0.path < $1.path }
    }

    static func protect(_ source: URL, master: SymmetricKey, trashOriginal: Bool = false) throws -> ProtectedResult {
        let fm = FileManager.default
        let source = source.standardizedFileURL
        let rv = try source.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .isVolumeKey])
        guard source.isFileURL, rv.isSymbolicLink != true, rv.isVolume != true, !isProtected(source),
              rv.isDirectory == true || rv.isRegularFile == true, !source.lastPathComponent.isEmpty else { throw ProtectionError.unsupportedItem }
        let before = trashOriginal ? try snapshot(source, directory: rv.isDirectory == true) : []
        let parent = source.deletingLastPathComponent()
        let temp = parent.appendingPathComponent(".finderplus-encrypt-\(UUID().uuidString)")
        let output = try exclusiveWriter(temp)
        Unfinished.began(temp)
        defer { try? output.close(); Unfinished.discard(temp) }
        let header = magic + (try ProtectionCrypto.random(32))
        let archiveKey = key(for: header, master: master)
        try output.write(contentsOf: header)
        let pipe = Pipe()
        let process = try tar(["-c", "--acls", "--xattrs", "--mac-metadata", "-f", "-", "-C", parent.path, "--", "./" + source.lastPathComponent], output: pipe)
        try? pipe.fileHandleForWriting.close()
        Unfinished.running(process)
        defer {
            try? pipe.fileHandleForReading.close()
            if process.isRunning { process.terminate(); process.waitUntilExit() }
            Unfinished.finished(process)
        }
        var index: UInt64 = 0
        var digest = SHA256()
        var containsEntry = false
        while let chunk = try pipe.fileHandleForReading.read(upToCount: chunkSize), !chunk.isEmpty {
            containsEntry = containsEntry || chunk.contains { $0 != 0 }
            digest.update(data: chunk)
            try writeRecord(chunk, index: index, key: archiveKey, header: header, output: output)
            index += 1
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0, containsEntry else { throw ProtectionError.archiveFailed }
        try writeRecord(Data(), index: index, key: archiveKey, header: header, output: output)
        try output.synchronize()
        try output.close()
        let checked = try decrypt(temp, master: master) { _ in }
        guard checked == digest.finalize() else { throw ProtectionError.invalidArchive }
        let destination = availableURL(parent: parent, name: source.lastPathComponent + "." + fileExtension)
        try fm.moveItem(at: temp, to: destination)
        // The encrypted file is complete, authenticated and committed before
        // any optional movement of the original. Always preserve recoverability.
        if trashOriginal {
            do {
                guard try snapshot(source, directory: rv.isDirectory == true) == before else { throw ProtectionError.changedSource }
                try fm.trashItem(at: source, resultingItemURL: nil)
                return ProtectedResult(archive: destination, originalTrashed: true, warning: nil)
            } catch {
                return ProtectedResult(archive: destination, originalTrashed: false, warning: L("Encrypted copy saved; original not moved to Trash: \(error.localizedDescription)"))
            }
        }
        return ProtectedResult(archive: destination, originalTrashed: false, warning: nil)
    }

    static func restore(_ archive: URL, into destination: URL, master: SymmetricKey) throws -> URL {
        let fm = FileManager.default
        guard (try destination.resourceValues(forKeys: [.isDirectoryKey])).isDirectory == true else { throw ProtectionError.unsafeOutput }
        // Validate the entire encrypted stream before creating any plaintext.
        let expected = try decrypt(archive, master: master) { _ in }
        let temp = destination.appendingPathComponent(".finderplus-unlock-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: temp, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        Unfinished.began(temp)
        defer { Unfinished.discard(temp) }
        let pipe = Pipe()
        // Prevent a broken extraction pipe from generating a process-killing SIGPIPE.
        _ = fcntl(pipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        let process = try tar(["-x", "--no-same-owner", "--acls", "--xattrs", "--mac-metadata", "-f", "-", "-C", temp.path], input: pipe)
        try? pipe.fileHandleForReading.close()
        Unfinished.running(process)
        defer {
            try? pipe.fileHandleForWriting.close()
            if process.isRunning { process.terminate(); process.waitUntilExit() }
            Unfinished.finished(process)
        }
        let actual = try decrypt(archive, master: master) { try pipe.fileHandleForWriting.write(contentsOf: $0) }
        try pipe.fileHandleForWriting.close()
        process.waitUntilExit()
        guard process.terminationStatus == 0, expected == actual else { throw ProtectionError.invalidArchive }
        // Volumes without native extended attributes get a "._name" companion
        // file beside the item; it is not a second root.
        let extracted = try fm.contentsOfDirectory(at: temp, includingPropertiesForKeys: [.isSymbolicLinkKey], options: [])
        let names = Set(extracted.map(\.lastPathComponent))
        let roots = extracted.filter { entry in
            let name = entry.lastPathComponent
            return !(name.hasPrefix("._") && names.contains(String(name.dropFirst(2))))
        }
        guard roots.count == 1, let root = roots.first,
              (try root.resourceValues(forKeys: [.isSymbolicLinkKey])).isSymbolicLink != true else { throw ProtectionError.unsafeOutput }
        let output = availableURL(parent: destination, name: root.lastPathComponent)
        // Never overwrite an existing original or another decrypted copy.
        try place(root, at: output)
        return output
    }

    /// Moves the unlocked item out of its working folder. A folder comes back
    /// with the permissions it was protected with, and two kinds can't be moved
    /// as they are: a read-only folder, and one with an access rule against
    /// deleting it, which Desktop, Documents, Downloads and the other folders
    /// macOS makes in a home folder all have. Those could be protected and then
    /// never unlocked again. Their permissions are taken off for the move and
    /// put back in the new place.
    private static func place(_ root: URL, at output: URL) throws {
        let fm = FileManager.default
        do {
            try fm.moveItem(at: root, to: output)
        } catch {
            guard fm.fileExists(atPath: root.path), !fm.fileExists(atPath: output.path),
                  let kept = Permissions.open(root, isFolder: (try? root.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true) else { throw error }
            do {
                try fm.moveItem(at: root, to: output)
            } catch {
                kept.restore(on: root)
                throw error
            }
            kept.restore(on: output)
        }
    }

    private static func availableURL(parent: URL, name: String) -> URL {
        let fm = FileManager.default
        let base = parent.appendingPathComponent(name)
        if !fm.fileExists(atPath: base.path) { return base }
        let ext = base.pathExtension
        let stem = ext.isEmpty ? name : base.deletingPathExtension().lastPathComponent
        var n = 2
        while true {
            let newName = "\(stem) (\(n))" + (ext.isEmpty ? "" : ".\(ext)")
            let candidate = parent.appendingPathComponent(newName)
            if !fm.fileExists(atPath: candidate.path) { return candidate }
            n += 1
        }
    }
}
