import AppKit
import CryptoKit
import PDFKit
import Security
import UniformTypeIdentifiers

/// iPhone Access: the certificate, the password gate, what may be seen and opened, and the server itself.
@main struct PhoneUnitTests {
    static let fm = FileManager.default
    static let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")

    @discardableResult
    static func file(_ name: String, in parent: URL, _ text: String = "x") throws -> URL {
        let url = parent.appendingPathComponent(name)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    @MainActor static func main() async throws {
        L10n.setActive(language: "en")
        let root = try Unit.scratch("phone")
        try certificate(in: root.appendingPathComponent("certificate"))
        requests()
        try scope(in: root.appendingPathComponent("scope"))
        try opening(in: root.appendingPathComponent("opening"))
        try documents(in: root.appendingPathComponent("documents"))
        try gate(in: root.appendingPathComponent("gate"))
        try await router(in: root.appendingPathComponent("router"))
        try await server(in: root.appendingPathComponent("server"))
        try settings(in: root.appendingPathComponent("settings"))
        try sharing(in: root.appendingPathComponent("sharing"))
        try webApp()
        try fm.removeItem(at: root)
        Unit.finish()
    }

    // MARK: Certificate

    static func isTrusted(_ identity: SecIdentity, for host: String, by authority: PhoneAuthority) -> Bool {
        var certificate: SecCertificate?, trust: SecTrust?
        SecIdentityCopyCertificate(identity, &certificate)
        guard let certificate, let anchor = SecCertificateCreateWithData(nil, authority.certificate as CFData),
              SecTrustCreateWithCertificates(certificate, SecPolicyCreateSSL(true, host as CFString), &trust) == errSecSuccess, let trust else { return false }
        SecTrustSetAnchorCertificates(trust, [anchor] as CFArray)
        SecTrustSetAnchorCertificatesOnly(trust, true)
        SecTrustSetNetworkFetchAllowed(trust, false)
        return SecTrustEvaluateWithError(trust, nil)
    }

    static func certificate(in folder: URL) throws {
        let stored = folder.appendingPathComponent("authority.json")
        let authority = try PhoneAuthority.load(from: stored, macName: "Test “Mac” árvíztűrő")
        let again = try PhoneAuthority.load(from: stored, macName: "Another name")
        Unit.check("PH-01 authority is kept", authority.certificate == again.certificate && authority.key.rawRepresentation == again.key.rawRepresentation)
        let access = try fm.attributesOfItem(atPath: stored.path)[.posixPermissions] as? Int
        Unit.check("PH-01 its key is private", access == 0o600, access as Any)

        let hosts = ["test-mac.local", "192.168.1.20", "localhost"]
        let identity = try again.identity(for: hosts)
        Unit.check("PH-02 trusted for its hosts", hosts.allSatisfy { isTrusted(identity, for: $0, by: authority) }, hosts.map { isTrusted(identity, for: $0, by: authority) })
        Unit.check("PH-02 not for others", !["other.local", "192.168.1.21", "example.com"].contains { isTrusted(identity, for: $0, by: authority) })
        // The phone trusts the authority for the home network only.
        let website = try authority.identity(for: ["example.com"]), address = try authority.identity(for: ["8.8.8.8"])
        Unit.check("PH-03 no websites", !isTrusted(website, for: "example.com", by: authority) && !isTrusted(address, for: "8.8.8.8", by: authority))
        try "damaged".write(to: stored, atomically: true, encoding: .utf8)
        let renewed = try PhoneAuthority.load(from: stored, macName: "Mac")
        Unit.check("PH-01 a damaged one is replaced", renewed.certificate != authority.certificate)

        let inside = ["10.0.0.1", "172.16.0.1", "172.31.255.1", "192.168.0.9", "169.254.3.4", "100.100.1.1", "127.0.0.1"]
        let outside = ["8.8.8.8", "172.32.0.1", "192.169.0.1", "100.128.0.1", "11.0.0.1", "::1", "", "local"]
        Unit.check("PH-04 private addresses", inside.allSatisfy(LocalAddress.isPrivate) && !outside.contains(where: LocalAddress.isPrivate))
    }

    // MARK: Requests

    static func requests() {
        func parse(_ text: String) -> HTTPRequest? { HTTPRequest.parse(head: Data(text.utf8)) }
        let request = parse("GET /api/list?path=%2FUsers%2Fa%20b%2F%C3%A9%26x&n= HTTP/1.1\r\nHost: a.local:1\r\nCookie: x=1; \(PhoneRouter.cookie)=abc")
        Unit.check("PH-10 request", request?.path == "/api/list" && request?.query == ["path": "/Users/a b/é&x", "n": ""]
            && request?.headers["host"] == "a.local:1" && request?.cookie(PhoneRouter.cookie) == "abc" && request?.cookie("y") == nil, request as Any)
        let bad = ["", "GET", "GET /", "get / HTTP/1.1", "GET  HTTP/1.1", "GET http://x/ HTTP/1.1", "GET / HTTP/2", "GET /%00 HTTP/1.1", "GET /%zz HTTP/1.1",
                   "GET / HTTP/1.1\r\nno colon", "GET / HTTP/1.1\r\nHost : a", "GET / HTTP/1.1\r\nHost: a\r\nHost: b",
                   "GET / HTTP/1.1\r\nContent-Length: 1\r\nContent-Length: 2"]
        Unit.check("PH-10 malformed requests", bad.allSatisfy { parse($0) == nil }, bad.filter { parse($0) != nil })

        func part(_ range: String, _ size: Int64 = 100) -> HTTPRequest.Part { HTTPRequest(method: "GET", path: "/", headers: ["range": range]).part(of: size) }
        Unit.check("PH-11 ranges", part("bytes=0-1") == .bytes(0..<2) && part("bytes=90-") == .bytes(90..<100) && part("bytes=-10") == .bytes(90..<100)
            && part("bytes=50-999") == .bytes(50..<100) && part("bytes=-999") == .bytes(0..<100) && part("bytes=0-9223372036854775807") == .bytes(0..<100))
        Unit.check("PH-11 impossible ranges", part("bytes=100-") == .impossible && part("bytes=0-", 0) == .impossible && part("bytes=-0") == .impossible)
        Unit.check("PH-11 ranges to ignore", ["bytes=5-2", "bytes=a-b", "bytes=-", "bytes=0-1,4-5", "lines=0-1", "bytes=1-2-3", "bytes=99999999999999999999-"]
            .allSatisfy { part($0) == .all })
        let head = String(decoding: HTTPResponse(status: 200, headers: ["X": "a\r\nSet-Cookie: b"]).head(keepAlive: true), as: UTF8.self)
        Unit.check("PH-12 no header within a header", !head.contains("\r\nSet-Cookie"), head)
    }

    // MARK: What may be seen

    static func scope(in folder: URL) throws {
        let home = folder.appendingPathComponent("home"), outside = folder.appendingPathComponent("home2")
        let plain = try file("Documents/a.txt", in: home)
        try file("secret.txt", in: outside)
        try file(".ssh/id", in: home)
        try file("Library/Mail/m.txt", in: home)
        var library = home.appendingPathComponent("Library"), hidden = URLResourceValues()
        hidden.isHidden = true
        try library.setResourceValues(hidden)
        let own = home.appendingPathComponent("Support/Finder Plus")
        try file("master-key.json", in: own)
        try fm.createSymbolicLink(at: home.appendingPathComponent("out"), withDestinationURL: outside)
        try fm.createSymbolicLink(at: home.appendingPathComponent("in"), withDestinationURL: home.appendingPathComponent("Documents"))
        for (name, target) in [("alias in", plain), ("alias out", outside.appendingPathComponent("secret.txt"))] {
            try URL.writeBookmarkData(target.bookmarkData(options: .suitableForBookmarkFile, includingResourceValuesForKeys: nil, relativeTo: nil),
                                      to: home.appendingPathComponent(name))
        }
        let cloud = home.appendingPathComponent("Library/Cloud")
        try file("c.txt", in: cloud)
        let scope = PhoneScope(roots: [home, cloud], denied: [own])
        func seen(_ path: String) -> String? { scope.item(at: home.path + path)?.lastPathComponent }

        Unit.check("PH-20 files of the folder", seen("") == "home" && seen("/Documents/a.txt") == "a.txt" && seen("/Documents/../Documents/a.txt") == "a.txt")
        Unit.check("PH-20 links within", seen("/in/a.txt") == "a.txt" && seen("/alias in") == "a.txt")
        let refused = ["/../home2/secret.txt", "2/secret.txt", "/out", "/out/secret.txt", "/alias out", "/.ssh", "/.ssh/id", "/Library", "/Library/Mail/m.txt",
                       "/library/mail/m.txt", "/Support/Finder Plus", "/Support/Finder Plus/master-key.json", "/support/finder plus/master-key.json", "/missing"]
        Unit.check("PH-21 nothing else", refused.allSatisfy { seen($0) == nil }, refused.filter { seen($0) != nil })
        Unit.check("PH-21 no other paths", ["", "Documents/a.txt", "/", "/etc/hosts", "~", home.path + "\0"].allSatisfy { scope.item(at: $0) == nil })
        Unit.check("PH-22 a place within a hidden folder", scope.item(at: cloud.path + "/c.txt") != nil)
    }

    // MARK: What may be opened

    static func opening(in folder: URL) throws {
        func allowed(_ name: String) -> Bool { (try? file(name, in: folder)).map { PhoneFiles.mayOpen($0, isPackage: false) } ?? false }
        let documents = ["a.txt", "a.md", "a.pdf", "a.jpg", "a.heic", "a.mov", "a.mp3", "a.csv", "a.docx", "a.xlsx", "a.pptx", "a.rtf", "a.json", "a.doc", "a.odt"]
        Unit.check("PH-30 documents", documents.allSatisfy(allowed), documents.filter { !allowed($0) })
        let others = ["a.command", "a.sh", "a.zsh", "a.tool", "a.terminal", "a.py", "a.rb", "a.pl", "a.js", "a.scpt", "a.applescript", "a.workflow", "a.jar",
                      "a.zip", "a.tar", "a.tgz", "a.dmg", "a.iso", "a.pkg", "a.webloc", "a.inetloc", "a.fileloc", "a.html", "a.mobileconfig", "a.plist",
                      "a.vcf", "a.ics", "a.finderlock", "a.unknownkind", "noextension", "a.COMMAND", "a.shortcut"]
        Unit.check("PH-31 no programs, archives or links", !others.contains(where: allowed), others.filter(allowed))
        let app = folder.appendingPathComponent("A.app")
        try file("Contents/Info.plist", in: app)
        Unit.check("PH-31 no apps", !PhoneFiles.mayOpen(app, isPackage: true))

        func viewer(_ name: String) -> PhoneFiles.Viewer? { (try? file(name, in: folder)).map { PhoneFiles.viewer(for: $0, isPackage: false) } }
        let shown: [(String, PhoneFiles.Viewer)] = [("v.png", .image), ("v.gif", .animation), ("v.svg", .image), ("v.mp4", .video), ("v.mkv", .picture), ("v.webm", .video), ("v.m4a", .audio), ("v.opus", .audio),
            ("v.pdf", .pdf), ("v.swift", .text), ("v.html", .text), ("v.log", .text), ("v.docx", .page), ("v.xls", .page), ("v.pptx", .page),
            ("v.rtf", .page), ("v.odt", .page), ("v.csv", .page), ("v.md", .page), ("v.zip", .page), ("v.tar.gz", .page), ("v.pages", .picture), ("v.epub", .picture),
            ("v.rs", .text), ("v.ts", .text), ("v.vue", .text), ("Makefile", .text), ("v.eml", .text), ("v.finderlock", .locked), ("v.dmg", .none)]
        Unit.check("PH-32 how files are shown", shown.allSatisfy { viewer($0.0) == $0.1 }, shown.filter { viewer($0.0) != $0.1 }.map { "\($0.0) \(String(describing: viewer($0.0)))" })
    }

    // MARK: Documents

    static func documents(in folder: URL) throws {
        Unit.check("PH-80 CSV", PhoneDocument.rows(of: "a,b\n1,\"x, \"\"y\"\"\nz\"\n\n,2") == [["a", "b"], ["1", "x, \"y\"\nz"], ["", "2"]], PhoneDocument.rows(of: "a,b\n1,\"x, \"\"y\"\"\nz\"\n\n,2"))
        Unit.check("PH-80 other separators", PhoneDocument.rows(of: "Név;Ár\r\nTea;1,5\r\n") == [["Név", "Ár"], ["Tea", "1,5"]]
            && PhoneDocument.rows(of: "a, b\tc", tabs: true) == [["a, b", "c"]] && PhoneDocument.rows(of: "one") == [["one"]] && PhoneDocument.rows(of: "").isEmpty)

        let markdown = PhoneDocument.html(of: MarkdownParser.parse("# <T>\n\n**b** `c<d` [l](javascript:x)\n- [x] done\n| A | B |\n|---|:-:|\n| 1 | 2 |\n\n```\n<script>\n```"))
        Unit.check("PH-81 Markdown", ["<h1>&lt;T&gt;</h1>", "<strong>b</strong>", "<code>c&lt;d</code>", "☑&ensp;done", "<td>A</td><td>B</td></tr><tr><td>1</td><td>2</td>", "<pre>&lt;script&gt;</pre>"]
            .allSatisfy(markdown.contains) && !markdown.contains("<script") && !markdown.contains("javascript"), markdown)

        // A workbook as macOS converts it: a page for each sheet, with its styles and pictures beside it.
        let book = folder.appendingPathComponent("b.qlpreview")
        try file("Preview.html", in: book, #"<html><script src="Attachment1.js"></script><div class="TabHeader">A &amp; B</div><a href="Attachment2.html"></a><div class="TabHeader">C</div><a href="Attachment3.html"></a>"#)
        try file("Attachment2.html", in: book, #"<link href="Attachment4.css" rel="stylesheet"><td>one</td><img src="Attachment5.png"><SCRIPT>alert(1)</SCRIPT>"#)
        try file("Attachment3.html", in: book, "<td>two</td>")
        try file("Attachment4.css", in: book, "td{color:red}")
        try file("Attachment5.png", in: book, "png")
        let sheets = PhoneDocument(converted: book, isSlides: false, isWorkbook: true)?.parts ?? []
        Unit.check("PH-82 worksheets", sheets.map(\.name) == ["A & B", "C"] && sheets.first?.html == #"<style>td{color:red}</style><td>one</td><img src="data:image/png;base64,cG5n">"#, sheets)

        let plain = try file("letter.txt", in: folder, "Árvíztűrő <tükörfúrógép>")
        for type in ["docx", "doc", "rtf", "odt"] {
            let letter = folder.appendingPathComponent("letter." + type)
            _ = Shell.run("/usr/bin/textutil", ["-convert", type, "-inputencoding", "UTF-8", plain.path, "-output", letter.path])
            let html = PhoneDocument.read(letter)?.parts.first?.html ?? ""
            Unit.check("PH-83 a letter, \(type)", html.contains("rv") && html.contains("&lt;t") && !html.contains("<t\u{FC}"), html.suffix(300))
        }
        let zip = folder.appendingPathComponent("z.zip")
        _ = Shell.run("/usr/bin/ditto", ["-c", "-k", plain.path, zip.path])
        Unit.check("PH-84 an archive", PhoneDocument.read(zip)?.parts.first?.html.contains("<li>letter.txt</li>") == true)
        let damaged = [try file("bad.docx", in: folder, "no"), try file("bad.zip", in: folder, "no")], binary = try file("x.bin", in: folder, "a\0b")
        Unit.check("PH-84 damaged files", damaged.allSatisfy { PhoneDocument.read($0) == nil })
        Unit.check("PH-85 binary data isn't text", FilePreviewPayload.boundedText(binary) == nil)

        let apps = PhoneAccess.apps(for: plain)
        Unit.check("PH-86 apps for a text", apps.contains { $0.id.hasSuffix("/TextEdit.app") } && !apps.contains { $0.id.hasSuffix("/Terminal.app") || $0.id.hasSuffix("/Script Editor.app") }, apps.map(\.id))
        Unit.check("PH-86 no terminals", PhoneAccess.runsFiles(Bundle(path: "/System/Applications/Utilities/Terminal.app")) && PhoneAccess.runsFiles(nil)
            && !PhoneAccess.runsFiles(Bundle(path: "/System/Applications/TextEdit.app")))
    }

    // MARK: Password

    final class Clock: @unchecked Sendable { var now = Date(timeIntervalSince1970: 1_800_000_000) }

    static func token(_ answer: PhoneGate.Answer) -> String? { if case .open(let token) = answer { return token } else { return nil } }

    static func gate(in folder: URL) throws {
        let keys = ProtectionKeyStore(recordURL: folder.appendingPathComponent("master-key.json")), clock = Clock()
        let gate = PhoneGate(keys: keys) { clock.now }
        Unit.check("PH-40 no password set", gate.unlock(password: "") == .notSet)
        try keys.create(password: "right")
        Unit.check("PH-40 wrong password", gate.unlock(password: "wrong") == .wrong && gate.unlock(password: "") == .wrong && gate.count == 0)
        guard let first = token(gate.unlock(password: "right")) else { return Unit.check("PH-40 right password", false) }
        Unit.check("PH-40 right password", first.count == 64 && gate.isOpen(first) && gate.count == 1)
        Unit.check("PH-40 made-up tokens", !gate.isOpen(nil) && !gate.isOpen("") && !gate.isOpen(String(first.dropLast())))

        clock.now += PhoneGate.idleLimit - 1
        let inUse = gate.isOpen(first)
        clock.now += PhoneGate.idleLimit - 1
        Unit.check("PH-41 open while in use", inUse && gate.isOpen(first))
        clock.now += PhoneGate.idleLimit + 1
        Unit.check("PH-41 locked when idle", gate.count == 0 && !gate.isOpen(first))
        guard let second = token(gate.unlock(password: "right")) else { return Unit.check("PH-41", false) }
        var time: TimeInterval = 0
        while time < PhoneGate.longest { clock.now += 600; time += 600; _ = gate.isOpen(second) }
        Unit.check("PH-41 locked after half a day", !gate.isOpen(second))

        let third = token(gate.unlock(password: "right"))
        try keys.change(current: "right", new: "changed")
        Unit.check("PH-42 a new password locks the phones", third != nil && !gate.isOpen(third) && gate.count == 0)
        let fourth = token(gate.unlock(password: "changed"))
        gate.lockAll()
        Unit.check("PH-42 lock all", fourth != nil && !gate.isOpen(fourth))

        let tries = (1...PhoneGate.freeTries).map { _ in gate.unlock(password: "guess") }
        Unit.check("PH-43 wait after wrong passwords", tries.allSatisfy { $0 == .wrong } && gate.unlock(password: "changed") == .wait(30))
        clock.now += 31
        let sixth = gate.unlock(password: "guess")
        Unit.check("PH-43 longer waits", sixth == .wrong && gate.unlock(password: "changed") == .wait(60))
        clock.now += 61
        Unit.check("PH-43 then the right one", token(gate.unlock(password: "changed")) != nil && gate.unlock(password: "guess") == .wrong)
    }

    // MARK: Answers

    final class Opened: @unchecked Sendable { var items: [String] = [] }

    /// A home folder with files of several kinds, and a router for it.
    static func fixture(in folder: URL, hosts: Set<String>) throws -> (home: URL, router: PhoneRouter, gate: PhoneGate, opened: Opened) {
        let home = folder.appendingPathComponent("home")
        try file("notes.txt", in: home, "árvíztűrő")
        try file("page.html", in: home, "<script>alert(1)</script>")
        try file("run.command", in: home, "#!/bin/sh")
        try file("table.csv", in: home, "a;<b>\n1;2")
        try file("Folder 10/a.txt", in: home)
        try file("Folder 2/b.txt", in: home)
        try file(".hidden", in: home)
        try Data((0..<2_000_000).map { UInt8(truncatingIfNeeded: $0 &* 7) }).write(to: home.appendingPathComponent("movie.mp4"))
        let picture = NSImage(size: NSSize(width: 60, height: 40), flipped: false) { NSColor.red.setFill(); $0.fill(); return true }
        let bitmap = picture.tiffRepresentation.flatMap(NSBitmapImageRep.init)
        try bitmap?.representation(using: .png, properties: [:])?.write(to: home.appendingPathComponent("red.png"))
        let pdf = PDFDocument()
        for index in 0..<2 { if let page = PDFPage(image: picture) { pdf.insert(page, at: index) } }
        pdf.write(to: home.appendingPathComponent("two.pdf"))
        let keys = ProtectionKeyStore(recordURL: folder.appendingPathComponent("support/master-key.json"))
        try keys.create(password: "right")
        let gate = PhoneGate(keys: keys), opened = Opened(), scope = PhoneScope(roots: [home], denied: [folder.appendingPathComponent("support")])
        let web = resources.appendingPathComponent("Web")
        let router = PhoneRouter(gate: gate, hosts: hosts, app: .init(
            home: { .init(sections: [.init(title: "Locations", places: [PhonePlace(name: "Home", path: home.path, symbol: "house")])]) },
            scope: { scope }, texts: { Data("{}".utf8) }, asset: { PhoneAccess.asset($0, in: web) },
            apps: { _ in [PhoneApp(id: "/A.app", name: "A"), PhoneApp(id: "/B.app", name: "B")] },
            open: { opened.items.append("open " + $0.lastPathComponent + ($1.map { " with " + $0.name } ?? "")); return true },
            reveal: { opened.items.append("show " + $0.lastPathComponent); return true }))
        return (home, router, gate, opened)
    }

    /// Every item with its size, dates and contents, to see that nothing was changed.
    static func snapshot(_ folder: URL) -> [String] {
        (fm.enumerator(at: folder, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []).map { url in
            var info = stat()
            lstat(url.path, &info)
            return "\(url.path) \(info.st_ino) \(info.st_size) \(info.st_mode) \(info.st_mtimespec.tv_sec).\(info.st_mtimespec.tv_nsec) \(info.st_ctimespec.tv_sec).\(info.st_ctimespec.tv_nsec)"
        }.sorted()
    }

    static func data(_ response: HTTPResponse) -> Data { if case .data(let data) = response.body { return data } else { return Data() } }

    static func router(in folder: URL) async throws {
        let host = "mac.local:1", (home, router, gate, opened) = try fixture(in: folder, hosts: [host])
        let before = snapshot(home)
        func get(_ path: String, _ query: [String: String] = [:], token: String? = nil, method: String = "GET", host: String = host) async -> HTTPResponse {
            var headers = ["host": host]
            if let token { headers["cookie"] = "\(PhoneRouter.cookie)=\(token)" }
            return await router.respond(to: HTTPRequest(method: method, path: path, query: query, headers: headers))
        }
        func post(_ path: String, _ body: String, token: String? = nil, origin: String? = "https://\(host)", type: String = "application/json") async -> HTTPResponse {
            var headers = ["host": host, "content-type": type]
            headers["origin"] = origin
            if let token { headers["cookie"] = "\(PhoneRouter.cookie)=\(token)" }
            return await router.respond(to: HTTPRequest(method: "POST", path: path, headers: headers, body: Data(body.utf8)))
        }

        let paths = ["session", "home", "list", "thumb", "image", "text", "pdf", "page", "parts", "document", "apps", "appicon", "icon", "file"].map { "/api/" + $0 }
        var closed: [Int] = []
        for path in paths { closed.append(await get(path, ["path": home.appendingPathComponent("notes.txt").path]).status) }
        closed.append(await post("/api/open", #"{"path":"\#(home.path)","reveal":true}"#).status)
        Unit.check("PH-50 nothing without the password", closed.allSatisfy { $0 == 401 } && opened.items.isEmpty, closed)

        let shell = await get("/"), script = await get("/app.js"), escape = await get("/../Info.plist"), rules = shell.headers["Content-Security-Policy"] ?? ""
        Unit.check("PH-50 the web app itself", shell.status == 200 && script.status == 404 && escape.status == 404
            && rules.contains("script-src 'sha256-") && !rules.contains("unsafe"), rules)
        let worker = String(decoding: data(await get("/sw.js")), as: UTF8.self)
        Unit.check("PH-105 the version of the copy on the phone", worker.contains("finder-plus-") && !worker.contains("{{") && !worker.contains("app.js"))
        let otherHost = await get("/", host: "evil.example"), otherOrigin = await post("/api/unlock", #"{"password":"right"}"#, origin: "https://evil.example")
        let noOrigin = await post("/api/unlock", #"{"password":"right"}"#, origin: nil), form = await post("/api/unlock", #"{"password":"right"}"#, type: "text/plain")
        Unit.check("PH-51 no other websites", [otherHost.status, otherOrigin.status, noOrigin.status, form.status] == [421, 403, 403, 415] && gate.count == 0)

        let wrong = await post("/api/unlock", #"{"password":"wrong"}"#), right = await post("/api/unlock", #"{"password":"right"}"#)
        let cookie = right.headers["Set-Cookie"] ?? ""
        Unit.check("PH-52 unlocking", wrong.status == 403 && wrong.headers["Set-Cookie"] == nil && right.status == 204
            && ["Secure", "HttpOnly", "SameSite=Strict", "Path=/"].allSatisfy(cookie.contains), cookie)
        let token = String(cookie.dropFirst(PhoneRouter.cookie.count + 1).prefix(64))

        var methods: [Int] = []
        for method in ["PUT", "DELETE", "PATCH", "MOVE", "MKCOL", "COPY", "OPTIONS"] { methods.append(await get("/api/file", ["path": home.path], token: token, method: method).status) }
        Unit.check("PH-53 no changes", methods.allSatisfy { $0 == 405 }, methods)

        let listing = try JSONDecoder().decode(PhoneFiles.Listing.self, from: data(await get("/api/list", ["path": home.path], token: token)))
        Unit.check("PH-54 a folder", listing.entries.map(\.name) == ["Folder 2", "Folder 10", "movie.mp4", "notes.txt", "page.html", "red.png", "run.command", "table.csv", "two.pdf"]
            && listing.summary == "9 items" && listing.entries[3].size == 13, [listing.summary, listing.entries])
        func content(_ kind: String, _ name: String, _ more: [String: String] = [:]) async -> HTTPResponse {
            await get("/api/" + kind, more.merging(["path": home.appendingPathComponent(name).path]) { own, _ in own }, token: token)
        }
        let text = await content("text", "notes.txt"), page = await content("file", "page.html")
        Unit.check("PH-55 text", String(decoding: data(text), as: UTF8.self) == "árvíztűrő" && text.headers["Cache-Control"] == "no-store")
        Unit.check("PH-55 a web page is no page", page.headers["Content-Type"] == "text/plain" && page.headers["Content-Security-Policy"]?.hasPrefix("sandbox") == true
            && page.headers["X-Content-Type-Options"] == "nosniff", page.headers)
        let picture = NSBitmapImageRep(data: data(await content("image", "red.png", ["size": "2400"])))
        let first = NSBitmapImageRep(data: data(await content("page", "two.pdf", ["page": "1", "width": "300"]))), beyond = await content("page", "two.pdf", ["page": "2"])
        let outline = try JSONDecoder().decode(PhonePDF.Outline.self, from: data(await content("pdf", "two.pdf")))
        Unit.check("PH-56 pictures and PDFs", (picture?.pixelsWide ?? 0) >= 60 && outline.pages == 2 && abs((outline.shapes.first ?? 0) - 2.0 / 3) < 0.02
            && (first?.pixelsWide ?? 0) >= 300 && beyond.status == 404, [picture?.pixelsWide as Any, outline, first?.pixelsWide as Any])
        let missing = await content("file", "missing.txt"), hidden = await content("file", ".hidden"), directory = await content("file", "Folder 2")
        Unit.check("PH-57 what can't be seen looks missing", [missing.status, hidden.status, directory.status] == [404, 404, 404] && data(missing) == data(hidden))

        func open(_ name: String, _ reveal: Bool) async -> Int { await post("/api/open", #"{"path":"\#(home.path)/\#(name)","reveal":\#(reveal)}"#, token: token).status }
        let statuses = [await open("notes.txt", false), await open("run.command", false), await open("Folder 2", false), await open("run.command", true), await open(".hidden", true)]
        Unit.check("PH-58 opening on the Mac", statuses == [204, 403, 403, 204, 404] && opened.items == ["open notes.txt", "show run.command"], [statuses, opened.items])

        func openWith(_ name: String, _ app: String) async -> Int { await post("/api/open", #"{"path":"\#(home.path)/\#(name)","reveal":false,"app":"\#(app)"}"#, token: token).status }
        opened.items = []
        let chosen = [await openWith("notes.txt", "/B.app"), await openWith("notes.txt", "/System/Applications/Utilities/Terminal.app"), await openWith("run.command", "/A.app")]
        Unit.check("PH-58 opening with an app that was offered", chosen == [204, 404, 403] && opened.items == ["open notes.txt with B"], [chosen, opened.items])
        func apps(_ name: String) async throws -> Int { try JSONDecoder().decode([PhoneApp].self, from: data(await content("apps", name))).count }
        let offered = [try await apps("notes.txt"), try await apps("run.command")]
        let icon = await content("appicon", "notes.txt", ["app": "/A.app"]), otherIcon = await content("appicon", "notes.txt", ["app": "/C.app"])
        Unit.check("PH-58 the apps of a document", offered == [2, 0] && icon.status == 200 && otherIcon.status == 404, offered)

        let folderIcon = NSBitmapImageRep(data: data(await content("icon", "Folder 2", ["size": "96"]))), hiddenIcon = await content("icon", ".hidden")
        let forClipboard = await content("image", "red.png", ["png": "1"])
        Unit.check("PH-58 icons", folderIcon?.pixelsWide == 96 && folderIcon?.hasAlpha == true && hiddenIcon.status == 404)
        Unit.check("PH-58 a picture for the clipboard", forClipboard.headers["Content-Type"] == "image/png" && data(forClipboard).starts(with: [0x89, 0x50, 0x4E, 0x47]))

        let saved = await content("file", "notes.txt", ["save": "1"]), shown = await content("file", "notes.txt")
        Unit.check("PH-58 a copy for the iPhone", saved.headers["Content-Disposition"]?.hasPrefix("attachment; filename*=UTF-8''notes") == true
            && shown.headers["Content-Disposition"]?.hasPrefix("inline") == true && data(saved) == data(shown))
        let parts = await content("parts", "table.csv"), table = await content("document", "table.csv"), noParts = await content("parts", "red.png")
        let policy = table.headers["Content-Security-Policy"] ?? ""
        Unit.check("PH-58 a document as a page", try JSONDecoder().decode(PhonePages.Outline.self, from: data(parts)) == .init(parts: [""], fitsWidth: false)
            && String(decoding: data(table), as: UTF8.self).contains("<td>&lt;b&gt;</td>") && noParts.status == 422
            && policy.hasPrefix("sandbox; default-src 'none'") && !policy.contains("script") && table.headers["X-Frame-Options"] == "SAMEORIGIN", table.headers)
        _ = await post("/api/lock", "{}", token: token)
        let after = await get("/api/home", token: token)
        Unit.check("PH-59 locked again", after.status == 401)
        Unit.check("PH-53 nothing was changed", snapshot(home) == before)
    }

    // MARK: Server

    final class Trusting: NSObject, URLSessionDelegate {
        let anchor: SecCertificate
        init(_ anchor: SecCertificate) { self.anchor = anchor }
        func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
            guard let trust = challenge.protectionSpace.serverTrust else { return (.performDefaultHandling, nil) }
            SecTrustSetAnchorCertificates(trust, [anchor] as CFArray)
            return SecTrustEvaluateWithError(trust, nil) ? (.useCredential, URLCredential(trust: trust)) : (.cancelAuthenticationChallenge, nil)
        }
    }

    static func server(in folder: URL) async throws {
        // The port is only known once the server listens, and the router needs it.
        final class Late: @unchecked Sendable { var router: PhoneRouter? }
        let late = Late(), authority = try PhoneAuthority(macName: "Test")
        let server = try PhoneServer(port: 0, identity: authority.identity(for: ["localhost", "127.0.0.1"])) { await late.router?.respond(to: $0) ?? HTTPResponse(status: 500) }
        let port: UInt16 = try await withCheckedThrowingContinuation { done in
            let once = NSLock()
            nonisolated(unsafe) var isDone = false
            server.start { result in once.withLock { if !isDone { isDone = true; done.resume(with: result) } } }
        }
        defer { server.stop() }
        let base = "https://localhost:\(port)", (home, router, _, _) = try fixture(in: folder, hosts: ["localhost:\(port)"])
        late.router = router
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        let session = URLSession(configuration: configuration, delegate: Trusting(SecCertificateCreateWithData(nil, authority.certificate as CFData)!), delegateQueue: nil)
        func send(_ path: String, method: String = "GET", body: String? = nil, headers: [String: String] = [:]) async throws -> (Data, HTTPURLResponse) {
            var request = URLRequest(url: URL(string: base + path)!)
            request.httpMethod = method
            request.httpBody = body.map { Data($0.utf8) }
            headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }
            let (data, response) = try await session.data(for: request)
            return (data, response as! HTTPURLResponse)
        }

        let (page, first) = try await send("/")
        Unit.check("PH-60 over HTTPS", first.statusCode == 200 && String(decoding: page, as: UTF8.self).contains("Finder Plus"))
        let (_, plain) = try await send("/", headers: ["Accept-Encoding": "identity"])
        Unit.check("PH-103 compressed on the way", first.value(forHTTPHeaderField: "Content-Encoding") == "gzip" && plain.value(forHTTPHeaderField: "Content-Encoding") == nil
            && String(decoding: page, as: UTF8.self).hasSuffix("</html>\n"), first.allHeaderFields)
        let stranger = URLSession(configuration: .ephemeral)
        let refused = await { do { _ = try await stranger.data(from: URL(string: base)!); return false } catch { return true } }()
        Unit.check("PH-60 not without the certificate", refused)
        let (_, unlocked) = try await send("/api/unlock", method: "POST", body: #"{"password":"right"}"#, headers: ["Origin": base, "Content-Type": "application/json"])
        Unit.check("PH-61 unlocked", unlocked.statusCode == 204, unlocked.statusCode)

        let movie = home.appendingPathComponent("movie.mp4"), bytes = try Data(contentsOf: movie)
        let address = "/api/file?path=" + movie.path.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
        let (whole, all) = try await send(address)
        Unit.check("PH-62 a whole file", all.statusCode == 200 && whole == bytes && all.value(forHTTPHeaderField: "Accept-Ranges") == "bytes")
        let (piece, part) = try await send(address, headers: ["Range": "bytes=1000000-1700000"])
        Unit.check("PH-62 a part of it", part.statusCode == 206 && piece == bytes[1_000_000...1_700_000]
            && part.value(forHTTPHeaderField: "Content-Range") == "bytes 1000000-1700000/2000000")
        let (none, head) = try await send(address, method: "HEAD")
        Unit.check("PH-62 only the headers", none.isEmpty && head.value(forHTTPHeaderField: "Content-Length") == "2000000")
        let answers = try await withThrowingTaskGroup(of: Bool.self) { group in
            for index in 0..<40 { group.addTask { try await send(address, headers: ["Range": "bytes=\(index * 100)-\(index * 100 + 99)"]).0 == bytes[(index * 100)...(index * 100 + 99)] } }
            return try await group.reduce(true) { $0 && $1 }
        }
        Unit.check("PH-63 many at once", answers)
        let (_, long) = try await send("/api/unlock", method: "POST", body: String(repeating: "x", count: HTTPRequest.maximumBody + 1), headers: ["Origin": base])
        Unit.check("PH-64 a body too long", long.statusCode == 413, long.statusCode)
        let (_, wide) = try await send("/", headers: ["X-Long": String(repeating: "x", count: HTTPRequest.maximumHead + 1)])
        Unit.check("PH-64 headers too long", wide.statusCode == 431, wide.statusCode)
    }

    // MARK: Settings and the web app

    @MainActor static func settings(in folder: URL) throws {
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let store = AppStore(support: folder, cloudDrive: folder, home: folder.path)
        let isOffAtFirst = !store.phoneAccess
        store.phoneAccess = true
        store.flushState()
        let again = AppStore(support: folder, cloudDrive: folder, home: folder.path)
        let isKept = again.phoneAccess
        again.resetToDefaults()
        Unit.check("PH-70 the setting", isOffAtFirst && isKept && !again.phoneAccess)

        let favorite = try file("Projects/a.txt", in: folder).deletingLastPathComponent(), removed = try file("Old/a.txt", in: folder).deletingLastPathComponent()
        again.showFavorites = true
        again.folderBookmarks = [FolderBookmark(name: "Work", path: favorite.path), FolderBookmark(name: "/", path: "/")]
        again.customLocationPaths = [removed.path]
        again.hideSidebarItem("locations", "custom:" + removed.path)
        let home = PhoneAccess.home(of: again), scope = PhoneAccess.scope(of: again)
        Unit.check("PH-71 the places of the sidebar", home.sections.first?.places.first == PhonePlace(name: "Work", path: favorite.path, symbol: "folder")
            && !home.sections.flatMap(\.places).contains { $0.path == removed.path }, home)
        Unit.check("PH-71 not the whole disk, nor the app's own files", scope.item(at: "/etc/hosts") == nil && scope.item(at: "/usr/bin") == nil
            && scope.item(at: folder.appendingPathComponent("store.json").path) == nil)
    }

    // MARK: Sharing

    @MainActor static func sharing(in folder: URL) throws {
        // Another drive gets the path of one with the same name, and a shared one may get another path.
        let usb = PhoneShare(path: "/Volumes/USB", volume: "A"), photos = PhoneShare(path: "/Volumes/USB/Photos/2026", volume: "A")
        let server = PhoneShare(path: "/Volumes/Server")
        Unit.check("PH-90 its own drive", usb.located(among: ["/Volumes/USB": "A"]) == "/Volumes/USB" && photos.located(among: ["/Volumes/USB": "A"]) == photos.path
            && server.located(among: ["/Volumes/Server": nil]) == server.path && PhoneShare(path: "/Users/a").located(among: [:]) == "/Users/a")
        Unit.check("PH-91 not another drive of that name", usb.located(among: ["/Volumes/USB": "B"]) == nil && photos.located(among: ["/Volumes/USB": "B"]) == nil
            && usb.located(among: ["/Volumes/USB": nil]) == nil && server.located(among: ["/Volumes/Server": "B"]) == nil && usb.located(among: [:]) == nil
            && server.located(among: [:]) == nil && usb.located(among: ["/Volumes/USB 2": "B"]) == nil)
        Unit.check("PH-92 the same drive elsewhere", usb.located(among: ["/Volumes/USB": "B", "/Volumes/USB 1": "A"]) == "/Volumes/USB 1"
            && photos.located(among: ["/Volumes/USB": "B", "/Volumes/USB 1": "A"]) == "/Volumes/USB 1/Photos/2026")

        // The startup disk, without the drives and the second way to its own files.
        let disk = PhoneScope(roots: [URL(fileURLWithPath: "/")], denied: [])
        let refused = ["/Volumes", "/System/Volumes", "/System/Volumes/Data", "/System/Volumes/Data/Users", "/system/volumes/data/Users", "/private/etc/hosts", "/etc/hosts", "/usr/bin"]
        Unit.check("PH-93 the startup disk", disk.item(at: "/") != nil && disk.item(at: "/Applications") != nil && disk.item(at: "/Users") != nil
            && refused.allSatisfy { disk.item(at: $0) == nil }, refused.filter { disk.item(at: $0) != nil })

        let home = fm.homeDirectoryForCurrentUser
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let documents = try file("Documents/a.txt", in: home).deletingLastPathComponent(), inside = try file("Documents/Work/b.txt", in: home).deletingLastPathComponent()
        // The folder of the tests is in the test home, which is shared as a whole.
        let beside = home.deletingLastPathComponent().appendingPathComponent("sharing-" + UUID().uuidString)
        defer { try? fm.removeItem(at: beside) }
        let outside = try file("Outside/c.txt", in: beside).deletingLastPathComponent(), extra = try file("Extra/d.txt", in: beside).deletingLastPathComponent()
        let loose = try file("loose.txt", in: home)
        let support = folder.appendingPathComponent("support")
        try fm.createDirectory(at: support, withIntermediateDirectories: true)
        let store = AppStore(support: support, cloudDrive: folder, home: home.path)
        store.customLocationPaths = [outside.path]
        store.folderBookmarks = [FolderBookmark(name: "Docs", path: documents.path)]
        func sees(_ url: URL) -> Bool { PhoneAccess.scope(of: store).item(at: url.path) != nil }
        func row(_ path: String) -> PhoneSharing.Row? { PhoneSharing.sections(of: store).flatMap(\.rows).first { $0.path == path } }
        func first() -> [PhonePlace] { PhoneAccess.home(of: store).within(PhoneAccess.scope(of: store)).sections.flatMap(\.places) }

        Unit.check("PH-94 everything in the sidebar at first", store.phoneShares == nil && sees(loose) && sees(outside) && !sees(extra)
            && row(home.path)?.share != nil && row(outside.path)?.share != nil && row("/").map { $0.share == nil } ?? true)
        let within = PhoneSharing.look(at: PhoneSharing.sections(of: store).flatMap(\.rows), own: support).within
        Unit.check("PH-94 what is in a shared folder", within[documents.path] == row(home.path)?.name && within[home.path] == nil && within[outside.path] == nil, within)

        // Without waiting for the disk, as with a server that doesn't answer.
        let scope = PhoneScope(roots: [home, support], denied: [support])
        let quick = PhoneRouter.Home(sections: [.init(title: "", places: [home, support, outside].map { PhonePlace(name: "", path: $0.path, symbol: "") })])
        Unit.check("PH-106 a place that doesn't answer", scope.names(home.path) && !scope.names(loose.path) && !scope.names(support.path) && !scope.names(outside.path)
            && quick.within(scope, waiting: 5).sections.first?.places.map(\.path) == [home.path])

        PhoneSharing.set(home.path, shared: false, in: store)
        Unit.check("PH-95 off, with what is in it", !sees(home) && !sees(loose) && !sees(documents) && !sees(inside) && sees(outside)
            && !first().contains { $0.path == home.path || $0.path == documents.path }, first())
        PhoneSharing.set(documents.path, shared: true, in: store)
        Unit.check("PH-96 only a folder of it", sees(documents) && sees(inside) && !sees(home) && !sees(loose) && first().contains { $0.path == documents.path }
            && !first().contains { $0.path == home.path }, first())
        let later = try file("Later/e.txt", in: beside).deletingLastPathComponent()
        store.customLocationPaths.append(later.path)
        Unit.check("PH-97 what comes later stays private", !sees(later) && row(later.path) != nil && row(later.path)?.share == nil)

        PhoneSharing.set(extra.path, shared: true, in: store)
        Unit.check("PH-98 a folder that isn't in the sidebar", sees(extra) && first().contains { $0.path == extra.path }
            && PhoneSharing.sections(of: store).last?.kind == .other && PhoneSharing.sections(of: store).last?.rows.map(\.path) == [extra.path])
        let renamed = beside.appendingPathComponent("Renamed")
        try fm.moveItem(at: extra, to: renamed)
        store.moveNote(from: extra.path, to: renamed.path)
        Unit.check("PH-98 follows a new name", sees(renamed) && !sees(extra))
        store.phoneShares?.append(usb)
        Unit.check("PH-99 a drive that isn't connected", row(usb.path)?.isConnected == false && !first().contains { $0.path == usb.path }
            && PhoneSharing.sections(of: store).first { $0.kind == .drives }?.rows.last?.path == usb.path)
        let chosenBefore = store.phoneShares
        if let away = row(usb.path) { PhoneSharing.set(away, shared: false, in: store) }
        Unit.check("PH-99 off while it isn't connected", store.phoneShares == chosenBefore?.dropLast() && row(usb.path) == nil)
        store.phoneShares = chosenBefore

        let chosen = store.phoneShares
        store.flushState()
        let again = AppStore(support: support, cloudDrive: folder, home: home.path)
        let isKept = again.phoneShares == chosen
        again.resetToDefaults()
        Unit.check("PH-100 kept, also when the settings are reset", isKept && chosen?.count == 4 && again.phoneShares == chosen, chosen as Any)
        for share in again.phoneShares ?? [] { PhoneSharing.remove(share, in: again) }
        Unit.check("PH-101 nothing at all", again.phoneShares == [] && PhoneAccess.scope(of: again).item(at: home.path) == nil
            && PhoneAccess.home(of: again).within(PhoneAccess.scope(of: again)).sections.isEmpty)
        PhoneSharing.set(support.path, shared: true, in: again)
        Unit.check("PH-102 never the app's own files", PhoneAccess.scope(of: again).item(at: support.path) == nil)
    }

    @MainActor static func webApp() throws {
        let web = resources.appendingPathComponent("Web")
        let code = try String(contentsOf: web.appendingPathComponent("app.js"), encoding: .utf8)
        let pattern = try NSRegularExpression(pattern: #"\bT\(([^()]*)\)"#), quoted = try NSRegularExpression(pattern: "'([A-Za-z]+)'")
        var used: Set<String> = ["name", "date", "size", "kind"]
        for match in pattern.matches(in: code, range: NSRange(code.startIndex..., in: code)) {
            let inner = String(code[Range(match.range(at: 1), in: code)!])
            for name in quoted.matches(in: inner, range: NSRange(inner.startIndex..., in: inner)) { used.insert(String(inner[Range(name.range(at: 1), in: inner)!])) }
        }
        let texts = Set(PhoneTexts.all.keys)
        Unit.check("PH-72 the texts of the web app", used == texts, "missing \(used.subtracting(texts)), unused \(texts.subtracting(used))")
        Unit.check("PH-73 names are never HTML", !["innerHTML", "outerHTML", "insertAdjacentHTML", "document.write", "eval("].contains(where: code.contains))
        let files = ["index.html", "app.js", "sw.js", "style.css", "manifest.webmanifest"]
        Unit.check("PH-74 its files", files.allSatisfy { PhoneAccess.asset($0, in: web) != nil } && PhoneAccess.asset("../Info.plist", in: web) == nil)

        func file(_ name: String) -> Data { PhoneAccess.asset(name, in: web)?.0 ?? Data() }
        func made(_ mac: String) throws -> PhonePage {
            PhonePage(html: file("index.html"), style: file("style.css"), script: file("app.js"), look: try JSONSerialization.data(withJSONObject: ["mac": mac]))
        }
        /// What is between the start of an element and its end, as Safari reads it.
        func inside(_ start: String, _ end: String, of page: String) -> String {
            page.components(separatedBy: start).dropFirst().first?.components(separatedBy: end).first ?? ""
        }
        let odd = "</script><b>{{script}}", page = try made(odd), html = String(decoding: page.data, as: UTF8.self)
        let look = try JSONSerialization.jsonObject(with: Data(inside("id=\"look\">", "</script", of: html).utf8)) as? [String: String]
        Unit.check("PH-104 the page has all it needs", inside("<script>", "</script", of: html) == code && inside("<style>", "</style", of: html) == String(decoding: file("style.css"), as: UTF8.self)
            && !html.contains(" src=") && !html.contains("rel=\"stylesheet\"") && look == ["mac": odd], look as Any)
        let hash = Data(SHA256.hash(data: Data(code.utf8))).base64EncodedString()
        Unit.check("PH-104 only its own code runs", page.policy.contains("script-src 'sha256-\(hash)'") && !page.policy.contains("unsafe"), page.policy)
        Unit.check("PH-105 a change replaces the one kept on the phone", try made("A").version == made("A").version && made("A").version != made("B").version)
        Unit.check("PH-75 the code for the camera", PhoneAccessSettingsTab.code(for: URL(string: "https://mac.local:48737")!) != nil)

        // The corners and the edges continue the picture, without the margin, shadow or rim of a Mac icon.
        for variant in AppIconVariant.allCases {
            let picture = PhoneAccess.icon(variant, size: 512).flatMap(NSBitmapImageRep.init(data:))
            func isSame(_ x: Int, _ y: Int, as otherX: Int, _ otherY: Int) -> Bool {
                guard let one = picture?.colorAt(x: x, y: y), let other = picture?.colorAt(x: otherX, y: otherY) else { return false }
                return abs(one.redComponent - other.redComponent) < 0.02 && abs(one.greenComponent - other.greenComponent) < 0.02
                    && abs(one.blueComponent - other.blueComponent) < 0.02
            }
            let isEven = [0, 511].allSatisfy { y in isSame(0, y, as: 120, y) && isSame(511, y, as: 400, y) }
                && [0, 511].allSatisfy { x in isSame(x, 200, as: x == 0 ? 12 : 499, 200) }
            Unit.check("PH-76 the Home Screen icon, \(variant.rawValue)", picture?.pixelsWide == 512 && picture?.hasAlpha == false && isEven)
        }
    }
}
