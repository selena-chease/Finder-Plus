import Foundation
import CryptoKit

/// The web app in a single answer: its styles, its code and its texts are part
/// of the page. On their own, each of them would keep an iPhone waiting for
/// one more trip to the Mac before anything can be shown.
struct PhonePage {
    let data: Data
    /// Changes with anything in the page, also with its language.
    let version: String
    /// Only the code and the styles that are in the page may be used.
    let policy: String

    /// `look` is JSON: the texts, the language and the color.
    init(html: Data, style: Data, script: Data, look: Data) {
        let style = Self.text(style), script = Self.text(script)
        // The name of the Mac is in it, which must not end the element it is in.
        let look = Self.text(look).replacingOccurrences(of: "<", with: "\\u003c")
        let page = Self.text(html).replacingOccurrences(of: "{{style}}", with: style)
            .replacingOccurrences(of: "{{script}}", with: script).replacingOccurrences(of: "{{look}}", with: look)
        data = Data(page.utf8)
        version = SHA256.hash(data: data).prefix(8).map { String(format: "%02x", $0) }.joined()
        policy = PhoneRouter.policy(script: "'\(Self.hash(script))'", style: "'\(Self.hash(style))'")
    }

    private static func text(_ data: Data) -> String { String(decoding: data, as: UTF8.self) }
    private static func hash(_ text: String) -> String { "sha256-" + Data(SHA256.hash(data: Data(text.utf8))).base64EncodedString() }
}

/// Makes text smaller on its way to the phone.
enum Gzip {
    private static let table: [UInt32] = (0..<256).map { value in
        (0..<8).reduce(UInt32(value)) { sum, _ in sum & 1 == 1 ? 0xEDB8_8320 ^ (sum >> 1) : sum >> 1 }
    }

    static func compressed(_ data: Data) -> Data? {
        // What Foundation calls zlib is the bare compressed data, without a header.
        guard let body = try? (data as NSData).compressed(using: .zlib) else { return nil }
        let check = ~data.reduce(~UInt32(0)) { table[Int(($0 ^ UInt32($1)) & 0xFF)] ^ ($0 >> 8) }
        var file = Data([0x1F, 0x8B, 8, 0, 0, 0, 0, 0, 0, 0xFF])
        file.append(body as Data)
        for number in [check, UInt32(truncatingIfNeeded: data.count)] { withUnsafeBytes(of: number.littleEndian) { file.append(contentsOf: $0) } }
        return file
    }
}
