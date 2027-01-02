import Foundation
import CryptoKit
import Security

/// Who may look at the files: whoever gave the master password, until the phone
/// was idle for a while, was locked, or the password changed.
final class PhoneGate: @unchecked Sendable {
    enum Answer: Equatable { case open(String), wrong, wait(Int), notSet }

    static let idleLimit: TimeInterval = 30 * 60
    static let longest: TimeInterval = 12 * 60 * 60
    /// Wrong passwords in a row before the wait starts.
    static let freeTries = 5

    private struct Session { let started: Date; var used: Date; let record: Data }

    private let keys: ProtectionKeyStore
    private let now: @Sendable () -> Date
    private let lock = NSLock()
    /// By the hash of the token, which itself is only on the phone.
    private var sessions: [Data: Session] = [:]
    private var failures = 0
    private var waitsUntil = Date.distantPast
    private var isChecking = false
    /// Told whenever the number of open phones may have changed.
    var changed: (@Sendable () -> Void)?

    init(keys: ProtectionKeyStore, now: @escaping @Sendable () -> Date = { Date() }) {
        self.keys = keys
        self.now = now
    }

    /// The password wraps the key of all protected files, so a changed record means a changed password.
    private var record: Data? { (try? Data(contentsOf: keys.recordURL)).map { Data(SHA256.hash(data: $0)) } }

    /// Takes a moment: the password is stretched as it is for protected files.
    /// One at a time, and with longer and longer waits after wrong ones. The
    /// wait is for everyone, as an attacker can have many addresses.
    func unlock(password: String) -> Answer {
        guard let record else { return .notSet }
        lock.lock()
        let wait = waitsUntil.timeIntervalSince(now())
        if wait > 0 || isChecking {
            lock.unlock()
            return .wait(max(1, Int(wait.rounded(.up))))
        }
        isChecking = true
        lock.unlock()

        let isRight = (try? keys.unlock(password: password)) != nil
        var token = Data(count: 32)
        let isRandom = token.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 32, $0.baseAddress!) } == errSecSuccess

        lock.lock()
        isChecking = false
        guard isRight, isRandom else {
            failures += 1
            if failures >= Self.freeTries { waitsUntil = now().addingTimeInterval(min(900, 30 * pow(2, Double(min(failures - Self.freeTries, 10))))) }
            lock.unlock()
            return .wrong
        }
        failures = 0
        let text = token.map { String(format: "%02x", $0) }.joined()
        sessions[Self.hash(text)] = Session(started: now(), used: now(), record: record)
        lock.unlock()
        changed?()
        return .open(text)
    }

    /// Whether this phone is unlocked. Each request starts its idle time anew.
    func isOpen(_ token: String?) -> Bool {
        guard let token else { return false }
        let record = record, id = Self.hash(token)
        lock.lock()
        guard var session = sessions[id] else { lock.unlock(); return false }
        let isValid = isValid(session, record: record)
        session.used = now()
        sessions[id] = isValid ? session : nil
        lock.unlock()
        if !isValid { changed?() }
        return isValid
    }

    func lock(_ token: String?) {
        guard let token else { return }
        lock.lock()
        sessions[Self.hash(token)] = nil
        lock.unlock()
        changed?()
    }

    func lockAll() {
        lock.lock()
        sessions = [:]
        lock.unlock()
        changed?()
    }

    /// How many phones are unlocked now.
    var count: Int {
        let record = record
        lock.lock()
        defer { lock.unlock() }
        sessions = sessions.filter { isValid($0.value, record: record) }
        return sessions.count
    }

    private func isValid(_ session: Session, record: Data?) -> Bool {
        let now = now()
        return session.record == record && now.timeIntervalSince(session.used) < Self.idleLimit && now.timeIntervalSince(session.started) < Self.longest
    }

    private static func hash(_ token: String) -> Data { Data(SHA256.hash(data: Data(token.utf8))) }
}

/// An app of the Mac that can open a document.
struct PhoneApp: Codable, Equatable {
    /// Where the app is.
    let id: String
    let name: String
}

/// Answers the requests of the phone. There are two kinds: the web app itself,
/// which anyone on the network may load and which shows nothing but the name of
/// the Mac, and `/api`, which needs the master password. Nothing here writes,
/// renames, moves or deletes: there is no such request.
final class PhoneRouter: @unchecked Sendable {
    /// What the router asks of the app.
    struct App: Sendable {
        /// The rows of the first page, by section.
        var home: @Sendable () async -> Home
        var scope: @Sendable () async -> PhoneScope
        /// The texts and the look, for the web app.
        var texts: @Sendable () async -> Data
        /// A file of the web app and its type.
        var asset: @Sendable (String) async -> (Data, String)?
        /// The apps of the Mac that may open a document from the phone, its usual one first.
        var apps: @Sendable (URL) async -> [PhoneApp]
        /// Opens a document on the Mac, in its usual app or the given one. False if it couldn't.
        var open: @Sendable (_ item: URL, _ app: PhoneApp?) async -> Bool
        /// Shows an item in Finder Plus.
        var reveal: @Sendable (URL) async -> Bool
    }

    struct Home: Codable, Equatable {
        struct Section: Codable, Equatable { let title: String; let places: [PhonePlace] }
        let sections: [Section]

        /// Without what the phone may not open. A drive or server that doesn't
        /// answer in time is only listed if it is shared itself.
        func within(_ scope: PhoneScope, waiting limit: TimeInterval = 1) -> Home {
            let paths = Set(sections.flatMap { $0.places.map(\.path) }), lock = NSLock(), all = DispatchGroup()
            var answers: [String: Bool] = [:]
            for path in paths {
                DispatchQueue.global(qos: .userInitiated).async(group: all) {
                    let isSeen = scope.item(at: path) != nil
                    lock.withLock { answers[path] = isSeen }
                }
            }
            _ = all.wait(timeout: .now() + limit)
            let known = lock.withLock { answers }
            return Home(sections: sections.map { section in
                .init(title: section.title, places: section.places.filter { known[$0.path] ?? scope.names($0.path) })
            }.filter { !$0.places.isEmpty })
        }
    }

    private struct Unlock: Codable { let password: String }
    private struct Open: Codable { let path: String; let reveal: Bool; let app: String? }
    private struct Problem: Codable { let error: String; var wait: Int? }

    static let cookie = "__Host-finderplus"

    private let gate: PhoneGate
    /// The names and addresses the phone may use, with the port.
    private let hosts: Set<String>
    private let app: App
    private let pdf = PhonePDF()
    private let pages = PhonePages()

    init(gate: PhoneGate, hosts: Set<String>, app: App) {
        self.gate = gate
        self.hosts = hosts
        self.app = app
    }

    func respond(to request: HTTPRequest) async -> HTTPResponse {
        var response = await answer(request)
        var headers = [
            "X-Content-Type-Options": "nosniff", "X-Frame-Options": "DENY", "Referrer-Policy": "no-referrer",
            "Cross-Origin-Resource-Policy": "same-origin", "Cross-Origin-Opener-Policy": "same-origin",
            // Files and lists of them never stay on the phone.
            "Cache-Control": "no-store",
        ]
        headers["Content-Security-Policy"] = request.path.hasPrefix("/api/")
            // A file opened by its address is shown without being able to do anything.
            ? "sandbox; default-src 'none'; img-src 'self'; media-src 'self'; style-src 'unsafe-inline'"
            : Self.policy(script: "'none'", style: "'none'")
        response.headers.merge(headers) { own, _ in own }
        return response
    }

    /// What a page of the web app may load and run.
    static func policy(script: String, style: String) -> String {
        "default-src 'none'; script-src \(script); style-src \(style); img-src 'self' blob:; media-src 'self'; connect-src 'self'; frame-src 'self'; "
            + "manifest-src 'self'; worker-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'"
    }

    private func answer(_ request: HTTPRequest) async -> HTTPResponse {
        // Another website could point its own name at this Mac.
        guard let host = request.headers["host"]?.lowercased(), hosts.contains(host) else { return HTTPResponse(status: 421) }
        switch request.method {
        case "GET", "HEAD":
            return request.path.hasPrefix("/api/") ? await read(request) : await asset(request)
        case "POST":
            // Sent by the web app itself, and not by a page of another website.
            guard request.headers["origin"]?.lowercased() == "https://" + host else { return HTTPResponse(status: 403) }
            guard request.headers["content-type"]?.lowercased().hasPrefix("application/json") == true else { return HTTPResponse(status: 415) }
            return await act(request)
        default:
            return HTTPResponse(status: 405, headers: ["Allow": "GET, HEAD, POST"])
        }
    }

    private func asset(_ request: HTTPRequest) async -> HTTPResponse {
        var headers = ["Cache-Control": "no-cache"], body: Data
        switch request.path {
        case "/":
            guard let (page, type) = await page() else { return HTTPResponse(status: 404) }
            headers["Content-Type"] = type
            headers["Content-Security-Policy"] = page.policy
            body = page.data
        case "/sw.js":
            guard let (data, type) = await app.asset("sw.js"), let page = await page()?.page else { return HTTPResponse(status: 404) }
            headers["Content-Type"] = type
            // A new version of the web app replaces the one kept on the phone.
            body = Data(String(decoding: data, as: UTF8.self).replacingOccurrences(of: "{{version}}", with: page.version).utf8)
        case "/manifest.webmanifest", "/app-icon-192.png", "/app-icon-512.png":
            guard let (data, type) = await app.asset(String(request.path.dropFirst())) else { return HTTPResponse(status: 404) }
            return HTTPResponse(status: 200, headers: headers.merging(["Content-Type": type]) { own, _ in own }, body: .data(data))
        default: return HTTPResponse(status: 404)
        }
        if request.accepts("gzip"), let small = Gzip.compressed(body) {
            headers["Content-Encoding"] = "gzip"
            body = small
        }
        return HTTPResponse(status: 200, headers: headers, body: .data(body))
    }

    private func page() async -> (page: PhonePage, type: String)? {
        guard let (html, type) = await app.asset("index.html"), let (style, _) = await app.asset("style.css"), let (script, _) = await app.asset("app.js")
        else { return nil }
        return (PhonePage(html: html, style: style, script: script, look: await app.texts()), type)
    }

    private func act(_ request: HTTPRequest) async -> HTTPResponse {
        let token = request.cookie(Self.cookie)
        switch request.path {
        case "/api/unlock":
            guard let sent = try? JSONDecoder().decode(Unlock.self, from: request.body) else { return HTTPResponse(status: 400) }
            switch await Self.offThread({ self.gate.unlock(password: sent.password) }) {
            case .open(let new):
                gate.lock(token)
                return HTTPResponse(status: 204, headers: ["Set-Cookie": "\(Self.cookie)=\(new); Path=/; Secure; HttpOnly; SameSite=Strict; Max-Age=\(Int(PhoneGate.longest))"])
            case .wrong: return Self.json(Problem(error: L("The master password is incorrect.")), status: 403)
            case .wait(let seconds): return Self.json(Problem(error: L("Too many attempts. Try again in \(seconds) s."), wait: seconds), status: 429)
            case .notSet: return Self.json(Problem(error: L("No master password is set on the Mac.")), status: 403)
            }
        case "/api/lock":
            gate.lock(token)
            pdf.forget()
            pages.forget()
            return HTTPResponse(status: 204, headers: ["Set-Cookie": "\(Self.cookie)=; Path=/; Secure; HttpOnly; SameSite=Strict; Max-Age=0"])
        case "/api/open":
            guard gate.isOpen(token) else { return locked }
            guard let sent = try? JSONDecoder().decode(Open.self, from: request.body) else { return HTTPResponse(status: 400) }
            guard let item = await item(sent.path) else { return missing }
            let isDone: Bool
            if sent.reveal {
                isDone = await app.reveal(item)
            } else {
                guard await mayOpen(item) else { return Self.json(Problem(error: L("Only documents can be opened from the iPhone.")), status: 403) }
                // Only an app that was offered for this document.
                let chosen = sent.app == nil ? nil : await app.apps(item).first { $0.id == sent.app }
                guard sent.app == nil || chosen != nil else { return missing }
                isDone = await app.open(item, chosen)
            }
            return isDone ? HTTPResponse(status: 204) : Self.json(Problem(error: L("The Mac couldn’t open this item.")), status: 422)
        default:
            return HTTPResponse(status: 404)
        }
    }

    private func read(_ request: HTTPRequest) async -> HTTPResponse {
        guard gate.isOpen(request.cookie(Self.cookie)) else { return locked }
        switch request.path {
        case "/api/session": return HTTPResponse(status: 204)
        case "/api/home": return Self.json(await app.home())
        default: break
        }
        guard let path = request.query["path"], let item = await item(path) else { return missing }
        func number(_ name: String, _ range: ClosedRange<Int>, _ usual: Int) -> Int {
            min(max(request.query[name].flatMap(Int.init) ?? usual, range.lowerBound), range.upperBound)
        }
        switch request.path {
        case "/api/list":
            guard let listing = await Self.offThread({ try? PhoneFiles.list(item) }) else {
                return Self.json(Problem(error: L("Finder Plus can’t read this folder.")), status: 422)
            }
            return Self.json(listing)
        case "/api/thumb":
            return Self.picture(await PhoneFiles.thumbnail(item, size: number("size", 32...2400, 120)))
        case "/api/image":
            let size = number("size", 200...4000, 2400), asPNG = request.query["png"] == "1", type = asPNG ? "image/png" : "image/jpeg"
            if let picture = await Self.offThread({ PhoneFiles.image(item, size: size, asPNG: asPNG) }) { return Self.picture(picture, type) }
            // SVG, and what else only Quick Look can draw.
            return Self.picture(await PhoneFiles.thumbnail(item, size: min(size, 2400), asPNG: asPNG), type)
        case "/api/text":
            guard let text = await Self.offThread({ FilePreviewPayload.boundedText(item) }) else { return cannotShow }
            return HTTPResponse(status: 200, headers: ["Content-Type": "text/plain; charset=utf-8"], body: .data(Data(text.utf8)))
        case "/api/pdf":
            guard let outline = await pdf.outline(item) else { return cannotShow }
            return Self.json(outline)
        case "/api/page":
            return Self.picture(await pdf.page(number("page", 0...100_000, 0), of: item, width: number("width", 200...2400, 1200)))
        case "/api/parts":
            guard let outline = await pages.outline(item) else { return cannotShow }
            return Self.json(outline)
        case "/api/document":
            guard let page = await pages.page(number("part", 0...10_000, 0), of: item, width: number("width", 200...4000, 390)) else { return cannotShow }
            // For a frame of the web app: no scripts, nothing from elsewhere, and no access to the web app around it.
            return HTTPResponse(status: 200, headers: [
                "Content-Type": "text/html; charset=utf-8", "X-Frame-Options": "SAMEORIGIN",
                "Content-Security-Policy": "sandbox; default-src 'none'; img-src data:; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'; frame-ancestors 'self'",
            ], body: .data(page))
        case "/api/apps":
            guard await mayOpen(item) else { return Self.json([PhoneApp]()) }
            return Self.json(await app.apps(item))
        case "/api/appicon":
            guard await mayOpen(item), let chosen = await app.apps(item).first(where: { $0.id == request.query["app"] }) else { return missing }
            return Self.picture(await Self.offThread { PhoneFiles.icon(URL(fileURLWithPath: chosen.id), size: 96) }, "image/png")
        case "/api/icon":
            let size = number("size", 32...512, 128)
            return Self.picture(await Self.offThread { PhoneFiles.icon(item, size: size) }, "image/png")
        case "/api/file":
            return await Self.offThread { PhoneFiles.content(item, for: request) } ?? missing
        default:
            return HTTPResponse(status: 404)
        }
    }

    private func mayOpen(_ item: URL) async -> Bool {
        await Self.offThread { PhoneFiles.mayOpen(item, isPackage: (try? item.resourceValues(forKeys: [.isPackageKey]))?.isPackage == true) }
    }

    private func item(_ path: String) async -> URL? {
        let scope = await app.scope()
        return await Self.offThread { scope.item(at: path) }
    }

    private var locked: HTTPResponse { Self.json(Problem(error: L("Enter the master password.")), status: 401) }
    /// The same for what is gone and what may not be seen, so that neither can be told from the other.
    private var missing: HTTPResponse { Self.json(Problem(error: L("This item is no longer available.")), status: 404) }
    private var cannotShow: HTTPResponse { Self.json(Problem(error: L("This file can’t be shown on the iPhone.")), status: 422) }

    private static func json(_ value: some Encodable, status: Int = 200) -> HTTPResponse {
        guard let data = try? JSONEncoder().encode(value) else { return HTTPResponse(status: 500) }
        return HTTPResponse(status: status, headers: ["Content-Type": "application/json"], body: .data(data))
    }

    private static func picture(_ data: Data?, _ type: String = "image/jpeg") -> HTTPResponse {
        guard let data else { return HTTPResponse(status: 404) }
        return HTTPResponse(status: 200, headers: ["Content-Type": type], body: .data(data))
    }

    /// Waiting for a slow drive must not hold up the app's other background work.
    private static func offThread<T>(_ work: @escaping () -> T) async -> T {
        await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async { done.resume(returning: work()) }
        }
    }
}
