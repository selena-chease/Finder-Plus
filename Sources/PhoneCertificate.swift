import Foundation
import CryptoKit
import Security

// iPhone Access is served over HTTPS only, because the master password and the
// files travel through it. No public authority issues certificates for a Mac on
// a home network, so each Mac has an authority of its own, which the user
// installs on the phone once. It is limited to names and addresses of local
// networks: even a stolen key could not stand in for a website.

/// The few parts of DER (X.690) that a certificate is made of.
private enum DER {
    static func tagged(_ tag: UInt8, _ content: Data) -> Data {
        var length = Data()
        if content.count < 0x80 {
            length.append(UInt8(content.count))
        } else {
            var bytes: [UInt8] = []
            var rest = content.count
            while rest > 0 { bytes.insert(UInt8(rest & 0xFF), at: 0); rest >>= 8 }
            length.append(0x80 | UInt8(bytes.count))
            length.append(contentsOf: bytes)
        }
        return Data([tag]) + length + content
    }

    static func sequence(_ parts: Data...) -> Data { tagged(0x30, parts.reduce(Data(), +)) }
    static func sequence(_ parts: [Data]) -> Data { tagged(0x30, parts.reduce(Data(), +)) }
    static func set(_ part: Data) -> Data { tagged(0x31, part) }
    static func octets(_ content: Data) -> Data { tagged(0x04, content) }
    static func bits(_ content: Data, unused: UInt8 = 0) -> Data { tagged(0x03, Data([unused]) + content) }
    static func text(_ value: String) -> Data { tagged(0x0C, Data(value.utf8)) }
    static let yes = Data([0x01, 0x01, 0xFF])

    /// A positive number, given by its bytes.
    static func integer(_ bytes: Data) -> Data {
        var bytes = Data(bytes.drop { $0 == 0 })
        if bytes.isEmpty || bytes[bytes.startIndex] & 0x80 != 0 { bytes.insert(0, at: bytes.startIndex) }
        return tagged(0x02, bytes)
    }

    static func identifier(_ parts: [UInt64]) -> Data {
        var content = Data([UInt8(parts[0] * 40 + parts[1])])
        for part in parts.dropFirst(2) {
            var bytes = [UInt8(part & 0x7F)]
            var rest = part >> 7
            while rest > 0 { bytes.insert(UInt8(rest & 0x7F) | 0x80, at: 0); rest >>= 7 }
            content.append(contentsOf: bytes)
        }
        return tagged(0x06, content)
    }

    /// Dates up to 2049, which is all that is needed here.
    static func time(_ date: Date) -> Data {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = TimeZone(identifier: "UTC")
        format.dateFormat = "yyMMddHHmmss'Z'"
        return tagged(0x17, Data(format.string(from: date).utf8))
    }
}

/// An IPv4 address, which the phone may reach the Mac by.
enum LocalAddress {
    /// First address and mask of the networks that aren't part of the public internet.
    /// 100.64.0.0/10 is used by private networks such as Tailscale.
    static let networks: [(address: [UInt8], mask: [UInt8])] = [
        ([10, 0, 0, 0], [255, 0, 0, 0]),
        ([172, 16, 0, 0], [255, 240, 0, 0]),
        ([192, 168, 0, 0], [255, 255, 0, 0]),
        ([169, 254, 0, 0], [255, 255, 0, 0]),
        ([100, 64, 0, 0], [255, 192, 0, 0]),
        ([127, 0, 0, 0], [255, 0, 0, 0]),
    ]

    static func bytes(_ text: String) -> [UInt8]? {
        var address = in_addr()
        guard inet_pton(AF_INET, text, &address) == 1 else { return nil }
        return withUnsafeBytes(of: &address) { Array($0) }
    }

    static func isPrivate(_ text: String) -> Bool {
        guard let bytes = bytes(text) else { return false }
        return networks.contains { network in
            zip(zip(bytes, network.mask), network.address).allSatisfy { $0.0 & $0.1 == $1 }
        }
    }

    /// The private addresses this Mac has now, without that of the Mac itself.
    static func current() -> [String] {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0 else { return [] }
        defer { freeifaddrs(first) }
        var found: [String] = []
        for entry in sequence(first: first, next: { $0?.pointee.ifa_next }) {
            guard let entry = entry?.pointee, let address = entry.ifa_addr, address.pointee.sa_family == sa_family_t(AF_INET),
                  entry.ifa_flags & UInt32(IFF_UP) != 0, entry.ifa_flags & UInt32(IFF_LOOPBACK) == 0 else { continue }
            var name = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &name, socklen_t(name.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let text = String(cString: name)
            if isPrivate(text), !found.contains(text) { found.append(text) }
        }
        return found.sorted()
    }
}

/// The authority of this Mac: its key stays here, its certificate goes to the phone.
struct PhoneAuthority {
    private struct Stored: Codable { let key, subject, certificate: Data }

    let key: P256.Signing.PrivateKey
    /// Its name as written in the certificate, which those it issues repeat.
    private let subject: Data
    /// DER, as the phone installs it.
    let certificate: Data

    private static let signature = DER.sequence(DER.identifier([1, 2, 840, 10045, 4, 3, 2]))

    /// The one saved before, or a new one.
    static func load(from file: URL, macName: String) throws -> PhoneAuthority {
        if let data = try? Data(contentsOf: file), let stored = try? JSONDecoder().decode(Stored.self, from: data),
           let key = try? P256.Signing.PrivateKey(rawRepresentation: stored.key),
           let certificate = SecCertificateCreateWithData(nil, stored.certificate as CFData),
           publicKey(of: certificate) == key.publicKey.x963Representation {
            return PhoneAuthority(key: key, subject: stored.subject, certificate: stored.certificate)
        }
        let made = try PhoneAuthority(macName: macName)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        // Readable by this user only, like the recovery record.
        try ProtectionKeyStore.secureWrite(JSONEncoder().encode(Stored(key: made.key.rawRepresentation, subject: made.subject, certificate: made.certificate)),
                                           to: file, replace: true)
        return made
    }

    private init(key: P256.Signing.PrivateKey, subject: Data, certificate: Data) {
        self.key = key
        self.subject = subject
        self.certificate = certificate
    }

    init(macName: String, now: Date = Date()) throws {
        key = P256.Signing.PrivateKey()
        subject = Self.name("Finder Plus – \(macName)")
        // Permitted names: .local and localhost; permitted addresses: private ones.
        let names = ["local", "localhost"].map { DER.sequence(DER.tagged(0x82, Data($0.utf8))) }
        let addresses = LocalAddress.networks.map { DER.sequence(DER.tagged(0x87, Data($0.address + $0.mask))) }
        certificate = try Self.issue(
            to: subject, key: key.publicKey, by: subject, signer: key, from: now.addingTimeInterval(-86_400), days: 3650,
            extensions: [
                Self.ext([2, 5, 29, 19], critical: true, DER.sequence(DER.yes, DER.integer(Data([0])))),
                Self.ext([2, 5, 29, 15], critical: true, DER.bits(Data([0x06]), unused: 1)),
                Self.ext([2, 5, 29, 14], DER.octets(Self.identifier(of: key.publicKey))),
                Self.ext([2, 5, 29, 30], critical: true, DER.sequence(DER.tagged(0xA0, (names + addresses).reduce(Data(), +)))),
            ])
    }

    /// A certificate for these names and addresses, with a key that is never saved.
    func identity(for hosts: [String], now: Date = Date()) throws -> SecIdentity {
        let own = P256.Signing.PrivateKey()
        let alternatives = hosts.map { host in
            LocalAddress.bytes(host).map { DER.tagged(0x87, Data($0)) } ?? DER.tagged(0x82, Data(host.utf8))
        }
        let issued = try Self.issue(
            to: Self.name(hosts.first ?? "localhost"), key: own.publicKey, by: subject, signer: key,
            // iOS accepts up to 825 days.
            from: now.addingTimeInterval(-86_400), days: 397,
            extensions: [
                Self.ext([2, 5, 29, 19], critical: true, DER.sequence()),
                Self.ext([2, 5, 29, 15], critical: true, DER.bits(Data([0x80]), unused: 7)),
                Self.ext([2, 5, 29, 37], DER.sequence(DER.identifier([1, 3, 6, 1, 5, 5, 7, 3, 1]))),
                Self.ext([2, 5, 29, 14], DER.octets(Self.identifier(of: own.publicKey))),
                Self.ext([2, 5, 29, 35], DER.sequence(DER.tagged(0x80, Self.identifier(of: key.publicKey)))),
                Self.ext([2, 5, 29, 17], DER.sequence(alternatives)),
            ])
        let attributes: [CFString: Any] = [kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom, kSecAttrKeyClass: kSecAttrKeyClassPrivate]
        guard let certificate = SecCertificateCreateWithData(nil, issued as CFData),
              let secret = SecKeyCreateWithData(own.x963Representation as CFData, attributes as CFDictionary, nil),
              // In memory only: nothing is put into the Keychain.
              let identity = SecIdentityCreate(nil, certificate, secret) else { throw ProtectionError.randomFailure }
        return identity
    }

    private static func name(_ text: String) -> Data {
        DER.sequence(DER.set(DER.sequence(DER.identifier([2, 5, 4, 3]), DER.text(String(text.prefix(64))))))
    }

    private static func publicKey(of certificate: SecCertificate) -> Data? {
        SecCertificateCopyKey(certificate).flatMap { SecKeyCopyExternalRepresentation($0, nil) as Data? }
    }

    private static func identifier(of key: P256.Signing.PublicKey) -> Data {
        Data(SHA256.hash(data: key.x963Representation).prefix(20))
    }

    private static func ext(_ id: [UInt64], critical: Bool = false, _ value: Data) -> Data {
        DER.sequence([DER.identifier(id)] + (critical ? [DER.yes] : []) + [DER.octets(value)])
    }

    private static func issue(to subject: Data, key: P256.Signing.PublicKey, by issuer: Data, signer: P256.Signing.PrivateKey,
                              from: Date, days: Double, extensions: [Data]) throws -> Data {
        var serial = Data(count: 16)
        guard serial.withUnsafeMutableBytes({ SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) }) == errSecSuccess else {
            throw ProtectionError.randomFailure
        }
        let body = DER.sequence(
            DER.tagged(0xA0, DER.integer(Data([2]))), DER.integer(serial), signature, issuer,
            DER.sequence(DER.time(from), DER.time(from.addingTimeInterval(days * 86_400))),
            subject, key.derRepresentation, DER.tagged(0xA3, DER.sequence(extensions)))
        return DER.sequence(body, signature, DER.bits(try signer.signature(for: body).derRepresentation))
    }
}
