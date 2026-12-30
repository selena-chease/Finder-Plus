import SwiftUI
import AppKit
import PDFKit
import AVKit
import QuickLookUI
import ImageIO
import UniformTypeIdentifiers
import CoreServices

// One bounded, cancellable preview loader shared by the inspector and Peek.
struct FilePreviewPayload {
    enum Content {
        case image(NSImage), pdf(PDFDocument), text(String), media, folder([URL], Int), nativeIcon, protectedItem, quickLook, unavailable
    }
    let content: Content
    var dimensions: String?
    var pageCount: Int?
    var whereFrom: String?
    var created: Date?

    static let maximumTextBytes = 512 * 1024
    static let maximumImageDimension = 2400

    static func load(_ url: URL) async -> FilePreviewPayload {
        // Forward cancellation so stepping quickly through files doesn't leave a
        // queue of full decodes running for previews nobody will see.
        let task = Task.detached(priority: .userInitiated) { read(url) }
        return await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
    }

    static func read(_ url: URL) -> FilePreviewPayload {
        var payload = FilePreviewPayload(content: .unavailable)
        guard !Task.isCancelled, FileManager.default.fileExists(atPath: url.path) else { return payload }
        if ProtectedArchive.isProtected(url) { return FilePreviewPayload(content: .protectedItem) }
        let ext = url.pathExtension.lowercased()
        let type = UTType(filenameExtension: ext)
        let rv = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .creationDateKey])
        if FileThumbnailStyle.forURL(url) == .nativeIcon {
            payload = FilePreviewPayload(content: .nativeIcon)
        } else if rv?.isDirectory == true && rv?.isPackage != true {
            let children = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
            let ordered = children.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            payload = FilePreviewPayload(content: .folder(Array(ordered.prefix(80)), children.count))
        } else if ext == "pdf", let doc = PDFDocument(url: url) {
            payload = FilePreviewPayload(content: .pdf(doc), pageCount: doc.pageCount)
        } else if ["png", "jpg", "jpeg", "heic", "heif", "gif", "webp", "tif", "tiff", "bmp", "ico", "avif", "dng", "raw", "cr2", "nef", "arw"].contains(ext) || type?.conforms(to: .image) == true,
                  let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: maximumImageDimension,
                    kCGImageSourceShouldCacheImmediately: true
                  ] as CFDictionary) {
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
            let width = properties?[kCGImagePropertyPixelWidth] as? Int ?? thumbnail.width
            let height = properties?[kCGImagePropertyPixelHeight] as? Int ?? thumbnail.height
            payload = FilePreviewPayload(content: .image(NSImage(cgImage: thumbnail, size: .zero)), dimensions: "\(width) × \(height)")
        } else if ["mp4", "mov", "m4v", "mpeg", "mpg", "avi", "mkv", "webm", "mp3", "m4a", "aac", "wav", "aiff", "flac", "ogg", "caf"].contains(ext) || type?.conforms(to: .movie) == true || type?.conforms(to: .audio) == true {
            payload = FilePreviewPayload(content: .media)
        } else if type?.conforms(to: .plainText) == true || type?.conforms(to: .sourceCode) == true ||
                    ["md", "markdown", "csv", "tsv", "json", "xml", "yaml", "yml", "toml", "ini", "conf", "log", "html", "css", "sh", "sql", "txt", "text"].contains(ext),
                  let text = boundedText(url) {
            payload = FilePreviewPayload(content: .text(["md", "markdown"].contains(ext) ? text : PlainTextPreview.wrapped(text)))
        } else {
            // Office/iWork, RTF, SVG, archives, fonts, and other system-supported
            // formats use the real macOS Quick Look renderer instead of a generic icon.
            payload = FilePreviewPayload(content: .quickLook)
        }
        payload.created = rv?.creationDate
        if let item = MDItemCreate(nil, url.path as CFString),
           let from = MDItemCopyAttribute(item, kMDItemWhereFroms) as? [String], let first = from.first {
            payload.whereFrom = URL(string: first)?.host ?? first
        }
        return payload
    }

    static func boundedText(_ url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let bytes = try? handle.read(upToCount: maximumTextBytes + 1) else { return nil }
        let truncated = bytes.count > maximumTextBytes
        let data = Data(bytes.prefix(maximumTextBytes))
        let text: String
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            guard let decoded = String(data: Data(data.prefix(data.count - data.count % 2)), encoding: .utf16) else { return nil }
            text = decoded
        } else {
            guard !data.contains(0) else { return nil }
            text = decoded(data, cutShort: truncated)
        }
        return text + (truncated ? "\n\n" + L("… Preview limited to the first 512 KB.") : "")
    }

    /// Text that isn't UTF-8, such as a CSV exported in Windows-1250, in the
    /// encoding it seems to be written in instead of with "�" for every accent.
    static func decoded(_ data: Data, cutShort: Bool = false) -> String {
        // A capped read can end in the middle of a Unicode scalar.
        for dropped in 0...(cutShort ? 3 : 0) {
            if let text = String(data: data.dropLast(dropped), encoding: .utf8) { return text }
        }
        let lenient = String(decoding: data, as: UTF8.self)
        // A few damaged bytes in an otherwise UTF-8 text don't make it another encoding.
        let damaged = lenient.unicodeScalars.reduce(0) { $0 + ($1 == "\u{FFFD}" ? 1 : 0) }
        let accented = data.reduce(0) { $0 + ($1 >= 0x80 ? 1 : 0) }
        guard damaged * 20 > accented else { return lenient }
        var converted: NSString?
        let found = NSString.stringEncoding(for: data, encodingOptions: [.allowLossyKey: false],
                                            convertedString: &converted, usedLossyConversion: nil)
        return found != 0 ? (converted as String?) ?? lenient : lenient
    }
}

struct CommonFilePreview: View {
    let url: URL
    let payload: FilePreviewPayload?
    var compact = false

    var body: some View {
        Group {
            if let payload {
                switch payload.content {
                case .image(let image):
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
                        .padding(compact ? 4 : 12)
                case .pdf(let document):
                    PDFKitView(document: document)
                case .media:
                    MediaFilePreview(url: url, compact: compact).id(url)
                case .text(let text):
                    if ["md", "markdown"].contains(url.pathExtension.lowercased()) {
                        MarkdownRenderedView(text: text, baseURL: url.deletingLastPathComponent())
                    } else {
                        PlainTextPreview(text: text, fontSize: compact ? 10.5 : 12)
                    }
                case .folder(let children, let count):
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("\(count) items", systemImage: "folder.fill")
                                .font(.headline).foregroundStyle(Theme.secondary)
                            ForEach(children, id: \.path) { child in
                                HStack(spacing: 8) {
                                    AsyncFileIcon(url: child)
                                        .aspectRatio(contentMode: .fit).frame(width: 26, height: 26)
                                    Text(child.labelName).lineLimit(1)
                                    Spacer()
                                }
                            }
                            if count > children.count { Text("And \(count - children.count) more…").foregroundStyle(Theme.secondary) }
                        }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
                    }
                case .nativeIcon:
                    FileThumbnail(url: url, size: compact ? 172 : 256)
                case .protectedItem:
                    ContentUnavailableView("Password Protected", systemImage: "lock.shield.fill", description: Text("Unlock with the master password to access its contents."))
                case .quickLook:
                    NativeQuickLookPreview(url: url, compact: compact).id(url)
                case .unavailable:
                    ContentUnavailableView("Preview unavailable", systemImage: "doc.questionmark", description: Text("The item could not be opened."))
                }
            } else {
                ProgressView().controlSize(.regular).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct MediaFilePreview: View {
    let url: URL
    let compact: Bool
    @State private var player: AVPlayer?
    var body: some View {
        Group {
            if let player { VideoPlayer(player: player) }
            else { ProgressView() }
        }
        .task(id: url) { player = AVPlayer(url: url) }
        .onDisappear { player?.pause(); player = nil }
    }
}

struct NativeQuickLookPreview: NSViewRepresentable {
    let url: URL
    let compact: Bool
    func makeNSView(context: Context) -> NSView {
        guard let preview = QLPreviewView(frame: .zero, style: compact ? .compact : .normal) else { return NSView() }
        preview.shouldCloseWithWindow = false
        preview.autostarts = false
        preview.previewItem = url as NSURL
        return preview
    }
    func updateNSView(_ nsView: NSView, context: Context) {
        guard let preview = nsView as? QLPreviewView else { return }
        if preview.previewItem?.previewItemURL != url { preview.previewItem = url as NSURL }
    }
    static func dismantleNSView(_ nsView: NSView, coordinator: ()) {
        (nsView as? QLPreviewView)?.close()
    }
}
