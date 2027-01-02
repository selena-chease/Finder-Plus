import AppKit
import ImageIO
import PDFKit
import QuickLookThumbnailing
import UniformTypeIdentifiers

// What iPhone Access shows of the files: which folders, what is in them, and
// how each file is drawn. Everything here only reads.

/// A row on the first page of the phone.
struct PhonePlace: Codable, Equatable {
    var name: String
    var path: String
    var symbol: String
}

/// The folders the phone can reach, which `PhoneSharing` names, with all that is
/// in them. Hidden files and folders, such as the Library and `.ssh`, are left
/// out, as the app itself leaves them out unless asked.
struct PhoneScope {
    private let roots: [String]
    private let denied: [String]

    /// Asks the disk for nothing yet.
    init(roots: [URL], denied: [URL]) {
        self.roots = roots.map(\.path)
        self.denied = denied.map(\.path)
    }

    /// Whether this is one of the folders itself, going by its name alone.
    func names(_ path: String) -> Bool { roots.contains(path) && !denied.contains { Self.isInside(path.lowercased(), $0.lowercased()) } }

    /// The path without links and "..", or nil if nothing is there.
    private static func real(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    /// The item at a path sent by the phone, or nil if there is none or it may
    /// not be seen. Links and aliases count by what they lead to.
    func item(at path: String) -> URL? { item(at: path, followingAlias: true) }

    private func item(at path: String, followingAlias: Bool) -> URL? {
        guard path.hasPrefix("/"), !path.contains("\0"), let real = Self.real(path),
              !denied.contains(where: { Self.isInside(real.lowercased(), (Self.real($0) ?? $0).lowercased()) }),
              isShared(real, as: path) else { return nil }
        let url = URL(fileURLWithPath: real)
        guard (try? url.resourceValues(forKeys: [.isAliasFileKey, .isRegularFileKey])).map({ $0.isAliasFile == true && $0.isRegularFile == true }) == true
        else { return url }
        guard followingAlias, let target = try? URL(resolvingAliasFileAt: url, options: [.withoutUI, .withoutMounting]) else { return nil }
        return item(at: target.path, followingAlias: false)
    }

    /// The folders that seem to lead to the item come first. The others are on
    /// other drives, maybe one that sleeps or a server that doesn't answer, and
    /// are only asked if an item is reached through a link.
    private func isShared(_ real: String, as path: String) -> Bool {
        let near = roots.filter { Self.isInside(path, $0) || Self.isInside(real, $0) }
        return (near + roots.filter { !near.contains($0) }).contains { root in
            guard let root = Self.real(root) else { return false }
            return Self.isInside(real, root) && Self.isOnDrive(real, of: root) && Self.isVisible(real, below: root)
        }
    }

    private static func isInside(_ path: String, _ folder: String) -> Bool {
        path == folder || path.hasPrefix(folder.hasSuffix("/") ? folder : folder + "/")
    }

    /// The startup disk leads to the other drives as well, and once more to all of its own files. Those are not part of it.
    private static func isOnDrive(_ path: String, of root: String) -> Bool {
        root != "/" || !["/volumes", "/system/volumes"].contains { isInside(path.lowercased(), $0) }
    }

    /// Whether nothing on the way from the folder to the item is hidden.
    private static func isVisible(_ path: String, below root: String) -> Bool {
        var current = URL(fileURLWithPath: root)
        for part in path.dropFirst(root.count).split(separator: "/") {
            current.appendPathComponent(String(part))
            guard !part.hasPrefix("."), (try? current.resourceValues(forKeys: [.isHiddenKey]))?.isHidden == false else { return false }
        }
        return true
    }
}

enum PhoneFiles {
    /// How the phone shows a file.
    enum Viewer: String, Codable { case folder, image, animation, video, audio, pdf, page, text, picture, locked, none }

    struct Entry: Codable {
        let name: String
        let path: String
        let viewer: Viewer
        let kind: String
        let size: Int64?
        /// Seconds since 1970.
        let modified: Double?
        /// Whether it may be opened on the Mac from the phone.
        let opens: Bool
    }

    struct Listing: Codable {
        let name: String
        let path: String
        let entries: [Entry]
        /// How many there are, in words; a very large folder isn't sent whole.
        let summary: String
    }

    static let maximumEntries = 5_000

    static func list(_ folder: URL) throws -> Listing {
        // An empty list would hide that the folder couldn't be read.
        _ = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        let items = DirectoryLoader.sort(DirectoryLoader.load(folder, showHidden: false).filter { !$0.isHidden }, by: .name, ascending: true)
        let shown = items.prefix(maximumEntries)
        let summary = items.count > shown.count ? L("The first \(shown.count) of \(items.count) items") : L("\(items.count) items")
        return Listing(name: folder.displayName, path: folder.path, entries: shown.map(entry), summary: summary)
    }

    static func entry(_ url: URL) -> Entry? { DirectoryLoader.read([url]).first.map(entry) }

    private static func entry(_ item: FileItem) -> Entry {
        // An alias of a folder opens like the folder.
        let leadsToFolder = item.isAlias && !item.isDirectory
            && (FileOps.aliasTarget(item.url) ?? item.url.resolvingSymlinksInPath()).isBrowsableDirectory
        let isFolder = item.isBrowsable || leadsToFolder
        // The length of the file, which is what arrives on the phone, rather than the space it takes up.
        let size = (try? item.url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize.map(Int64.init) ?? item.size
        return Entry(name: item.name, path: item.url.path, viewer: isFolder ? .folder : viewer(for: item.url, isPackage: item.isPackage),
                     kind: L10n.ui(item.kind), size: isFolder || item.isPackage ? nil : size,
                     modified: item.modified?.timeIntervalSince1970, opens: !isFolder && mayOpen(item.url, isPackage: item.isPackage))
    }

    static func type(of url: URL) -> UTType? {
        (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType ?? UTType(filenameExtension: url.pathExtension)
    }

    static func viewer(for url: URL, isPackage: Bool) -> Viewer {
        if ProtectedArchive.isProtected(url) { return .locked }
        let ext = url.pathExtension.lowercased()
        if PhoneDocument.canRead(url) { return .page }
        // Source code and settings of a kind macOS doesn't know. What turns out not to be text isn't shown.
        guard let type = type(of: url), type != .data, !type.identifier.hasPrefix("dyn.") else { return isPackage ? .none : .text }
        if isPackage { return mayOpen(url, isPackage: true) ? .picture : .none }
        if type.conforms(to: .pdf) { return .pdf }
        if type.conforms(to: .gif) { return .animation }
        if type.conforms(to: .image) { return .image }
        // Those Safari plays. Others show a picture, and open on the Mac.
        if ["mp4", "m4v", "mov", "webm", "3gp"].contains(ext) { return .video }
        if ["mp3", "m4a", "m4b", "m4r", "aac", "wav", "aif", "aiff", "caf", "flac", "ogg", "oga", "opus"].contains(ext) { return .audio }
        // macOS takes TypeScript for a kind of video, whose files start with this byte.
        if ext == "ts" { return (try? FileHandle(forReadingFrom: url).read(upToCount: 1))?.first == 0x47 ? .picture : .text }
        if type.conforms(to: .text) || type.conforms(to: .propertyList) || type.conforms(to: .json)
            || ["log", "yaml", "yml", "toml", "ini", "conf", "env", "srt", "eml"].contains(ext) { return .text }
        return [.movie, .spreadsheet, .presentation, .compositeContent, .epub, .font, .threeDContent].contains(where: type.conforms) ? .picture : .none
    }

    private static let runnable: Set<String> = [
        "command", "tool", "terminal", "term", "workflow", "action", "scpt", "scptd", "applescript", "jar", "app", "pkg", "mpkg", "dmg",
        "webloc", "url", "inetloc", "fileloc", "mobileconfig", "shortcut", "js", "jse", "py", "rb", "pl", "php", "html", "htm", "xhtml", "plist",
        // These are taken over into Contacts, Calendar and Mail.
        "vcf", "ics", "eml",
    ]

    /// Only documents. Someone with the password must still not be able to start
    /// programs on the Mac, and opening an archive would unpack it beside itself.
    static func mayOpen(_ url: URL, isPackage: Bool) -> Bool {
        let ext = url.pathExtension.lowercased()
        guard !ext.isEmpty, !runnable.contains(ext), !ScriptRunner.extensions.contains(ext), !ProtectedArchive.isProtected(url),
              let type = type(of: url) else { return false }
        let never: [UTType] = [.executable, .script, .application, .bundle, .archive, .diskImage, .internetLocation, .aliasFile, .symbolicLink, .html, .propertyList]
        guard !never.contains(where: type.conforms) else { return false }
        let documents: [UTType] = [.image, .audiovisualContent, .pdf, .text, .spreadsheet, .presentation, .compositeContent, .epub, .json]
        return documents.contains(where: type.conforms) || ["md", "markdown", "pages", "numbers", "key", "doc", "odt", "ods"].contains(ext)
    }

    // MARK: Pictures

    /// A small picture for a list, or a large one of a document. Nil if macOS can't draw it.
    static func thumbnail(_ url: URL, size: Int, asPNG: Bool = false) async -> Data? {
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: size, height: size), scale: 1, representationTypes: .thumbnail)
        guard let picture = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) else { return nil }
        return encoded(picture.cgImage, asPNG: asPNG)
    }

    /// The icon macOS has for an item, with its own color, symbol or picture.
    static func icon(_ url: URL, size: Int) -> Data? {
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        var area = CGRect(x: 0, y: 0, width: size, height: size)
        guard let picture = icon.cgImage(forProposedRect: &area, context: nil, hints: nil),
              let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(picture, in: CGRect(x: 0, y: 0, width: size, height: size))
        return context.makeImage().flatMap { encoded($0, asPNG: true) }
    }

    /// The picture itself, turned the right way up and no larger than needed: an
    /// iPhone can't show HEIC from every camera, RAW or Photoshop files by itself.
    static func image(_ url: URL, size: Int, asPNG: Bool = false) -> Data? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: size,
              ] as CFDictionary) else { return nil }
        return encoded(image, asPNG: asPNG)
    }

    /// As a JPEG, which is small. A PNG keeps what is transparent, and is what the clipboard of the iPhone takes.
    static func encoded(_ image: CGImage, asPNG: Bool = false) -> Data? {
        if asPNG { return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) }
        var image = image
        if ![.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo) {
            // JPEG has no transparency, and would turn it black.
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
            let area = CGRect(x: 0, y: 0, width: image.width, height: image.height)
            context.setFillColor(.white)
            context.fill(area)
            context.draw(image, in: area)
            guard let flat = context.makeImage() else { return nil }
            image = flat
        }
        let data = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(target, image, [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary)
        return CGImageDestinationFinalize(target) ? data as Data : nil
    }

    // MARK: Files as they are

    /// The file, or the part of it that was asked for.
    static func content(_ url: URL, for request: HTTPRequest) -> HTTPResponse? {
        // Not blocking, and no link in the last place: the path was checked without links.
        let descriptor = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
        let size = Int64(info.st_size)
        var headers = ["Content-Type": contentType(of: url), "Accept-Ranges": "bytes",
                       "Content-Disposition": (request.query["save"] == "1" ? "attachment" : "inline") + "; filename*=UTF-8''" + (url.lastPathComponent.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "file")]
        switch request.part(of: size) {
        case .all: return HTTPResponse(status: 200, headers: headers, body: .file(handle, 0..<size))
        case .impossible: return HTTPResponse(status: 416, headers: ["Content-Range": "bytes */\(size)"])
        case .bytes(let range):
            headers["Content-Range"] = "bytes \(range.lowerBound)-\(range.upperBound - 1)/\(size)"
            return HTTPResponse(status: 206, headers: headers, body: .file(handle, range))
        }
    }

    /// Never a type that Safari would run as a page of this server.
    private static func contentType(of url: URL) -> String {
        guard let type = type(of: url) else { return "application/octet-stream" }
        if [.image, .audiovisualContent, .pdf].contains(where: type.conforms) { return type.preferredMIMEType ?? "application/octet-stream" }
        return type.conforms(to: .text) ? "text/plain" : "application/octet-stream"
    }
}

/// The pages of PDFs as pictures: an iPhone shows only the first page of a PDF inside a web app.
final class PhonePDF: @unchecked Sendable {
    struct Outline: Codable {
        let pages: Int
        /// Height divided by width, for each page.
        let shapes: [Double]
        let locked: Bool
    }

    private let queue = DispatchQueue(label: "com.kristof.finderplus.phone.pdf", qos: .userInitiated)
    /// The document read last, as its pages are asked for one after the other.
    private var last: (key: String, document: PDFDocument)?

    private func document(_ url: URL) -> PDFDocument? {
        let changed = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
        let key = "\(url.path)|\(changed?.timeIntervalSince1970 ?? 0)"
        if let last, last.key == key { return last.document }
        guard let document = PDFDocument(url: url) else { return nil }
        last = (key, document)
        return document
    }

    func outline(_ url: URL) async -> Outline? {
        await withCheckedContinuation { done in
            queue.async {
                guard let document = self.document(url) else { return done.resume(returning: nil) }
                if document.isLocked { return done.resume(returning: Outline(pages: 0, shapes: [], locked: true)) }
                let shapes = (0..<document.pageCount).map { index -> Double in
                    guard let page = document.page(at: index) else { return 1.414 }
                    let box = page.bounds(for: .cropBox).size
                    guard box.width > 0, box.height > 0 else { return 1.414 }
                    return page.rotation % 180 == 0 ? box.height / box.width : box.width / box.height
                }
                done.resume(returning: Outline(pages: document.pageCount, shapes: shapes, locked: false))
            }
        }
    }

    func page(_ index: Int, of url: URL, width: Int) async -> Data? {
        await withCheckedContinuation { done in
            queue.async {
                done.resume(returning: autoreleasepool {
                    guard let document = self.document(url), !document.isLocked, index >= 0, index < document.pageCount,
                          let page = document.page(at: index) else { return nil }
                    let box = page.bounds(for: .cropBox).size
                    guard box.width > 0, box.height > 0 else { return nil }
                    let shape = page.rotation % 180 == 0 ? box.height / box.width : box.width / box.height
                    // A very long page, such as a saved web page, gets narrower rather than huge.
                    let width = min(Double(width), 6_000 / max(shape, 0.01))
                    guard let image = page.thumbnail(of: CGSize(width: width, height: width * shape), for: .cropBox)
                        .cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
                    return PhoneFiles.encoded(image)
                })
            }
        }
    }

    /// Forgets the document, when the phone is locked.
    func forget() { queue.async { self.last = nil } }
}
