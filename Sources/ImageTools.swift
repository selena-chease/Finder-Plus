import Foundation
import AppKit
import CoreImage
import ImageIO
import PDFKit
import Quartz
import UniformTypeIdentifiers
import Vision

enum ImageFormat: String, CaseIterable, Identifiable, Sendable {
    case jpg, png, heic
    var id: String { rawValue }
    var label: String { rawValue.uppercased() }
    var type: UTType {
        switch self {
        case .jpg: return .jpeg
        case .png: return .png
        case .heic: return .heic
        }
    }
}

enum ImageToolError: Error, Equatable {
    case unreadable, unwritable, cannotReachSize, protectedPDF, noSubject
}

struct FileToolResult: Sendable {
    /// New files, plus originals sent to Trash when that was asked for.
    var journal: [FileJournalEntry] = []
    /// Files already in the wanted format or size.
    var skipped: [URL] = []
    var failures: [(url: URL, error: Error)] = []
    var cancelled = false
    var bytesBefore: Int64 = 0
    var bytesAfter: Int64 = 0
}

/// Converts, shrinks and edits pictures with the frameworks built into macOS.
/// Results are new files beside the originals; only turning replaces a picture,
/// and its original goes to the Trash.
enum ImageTools {
    private static let readableExtensions: Set<String> = {
        let identifiers = CGImageSourceCopyTypeIdentifiers() as? [String] ?? []
        let types = identifiers.compactMap { UTType($0) }.filter { $0.conforms(to: .image) && $0 != .icns }
        return Set(types.flatMap { $0.tags[.filenameExtension] ?? [] }.map { $0.lowercased() })
    }()

    static func isImage(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return url.isFileURL && (readableExtensions.contains(ext) || isRaw(url))
    }

    static func isCompressible(_ url: URL) -> Bool {
        isImage(url) || (url.isFileURL && url.pathExtension.lowercased() == "pdf")
    }

    /// Asked for every file listed, and looking a type up by its extension is
    /// slow, so the answer is kept per extension.
    private static func isRaw(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        guard !ext.isEmpty else { return false }
        rawLock.lock()
        defer { rawLock.unlock() }
        if let known = rawExtensions[ext] { return known }
        let raw = UTType(filenameExtension: ext)?.conforms(to: .rawImage) == true
        rawExtensions[ext] = raw
        return raw
    }

    private static let rawLock = NSLock()
    nonisolated(unsafe) private static var rawExtensions: [String: Bool] = [:]

    static func dateTaken(_ url: URL) -> Date? {
        guard isImage(url), let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any],
              let text = exif[kCGImagePropertyExifDateTimeOriginal] as? String else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        if let offset = exif[kCGImagePropertyExifOffsetTimeOriginal] as? String {
            let zoned = DateFormatter()
            zoned.locale = formatter.locale
            zoned.dateFormat = "yyyy:MM:dd HH:mm:ssxxx"
            if let date = zoned.date(from: text + offset) { return date }
        }
        return formatter.date(from: text)
    }

    // MARK: Batches

    static func convert(_ urls: [URL], to format: ImageFormat, trashOriginals: Bool = false,
                        cancelFlag: CancellationFlag? = nil,
                        onProgress: ((Int, Int, String) -> Void)? = nil) -> FileToolResult {
        run(urls, trashOriginals: trashOriginals, cancelFlag: cancelFlag, onProgress: onProgress) { url in
            let name = url.deletingPathExtension().lastPathComponent + "." + format.rawValue
            // Trust the contents over the extension, which can be wrong.
            if let source = CGImageSourceCreateWithURL(url as CFURL, nil),
               CGImageSourceGetType(source) as String? == format.type.identifier {
                if url.pathExtension.lowercased() == format.rawValue { return nil }
                // “.jpeg” and “.jpg” are the same format: keep the exact picture.
                return (try Data(contentsOf: url), name)
            }
            let picture = try Picture(url)
            return (try picture.encode(as: format.type, quality: 0.92), name)
        }
    }

    static func isHEIC(_ name: String) -> Bool {
        ["heic", "heif", "hif"].contains((name as NSString).pathExtension.lowercased())
    }

    /// Moves photos out of the temporary folders they were downloaded to, as JPG.
    /// A picture that can't be converted arrives as it was. The results are in
    /// the order of `staged`; nil marks a file that could not be moved.
    static func importAsJPG(_ staged: [URL], into folder: URL) -> [URL?] {
        staged.map { url in
            let made = convert([url], to: .jpg).journal.first?.to ?? url
            if made != url, let dates = try? FileManager.default.attributesOfItem(atPath: url.path) {
                // Sorting by date should still follow the day of the photo.
                let kept = dates.filter { $0.key == .creationDate || $0.key == .modificationDate }
                try? FileManager.default.setAttributes(kept, ofItemAtPath: made.path)
            }
            let output = FileOps.uniqueDestination(for: made, in: folder, isFolder: false)
            return (try? FileManager.default.moveItem(at: made, to: output)) == nil ? nil : output
        }
    }

    /// Makes pictures at most `maxBytes` large. PDFs have no size target: their
    /// pictures are reduced to screen resolution and the text stays text.
    static func compress(_ urls: [URL], maxBytes: Int, suffix: String, trashOriginals: Bool = false,
                         cancelFlag: CancellationFlag? = nil,
                         onProgress: ((Int, Int, String) -> Void)? = nil) -> FileToolResult {
        run(urls, trashOriginals: trashOriginals, cancelFlag: cancelFlag, onProgress: onProgress) { url in
            let stem = url.deletingPathExtension().lastPathComponent + " " + suffix
            let size = fileSize(url)
            if url.pathExtension.lowercased() == "pdf" {
                let data = try compressPDF(url)
                // Rewriting for a few percent is not worth a second file.
                return Double(data.count) < Double(size) * 0.95 ? (data, stem + ".pdf") : nil
            }
            if size <= maxBytes { return nil }
            let picture = try Picture(url)
            // JPEG has no transparency, so logos and cut-outs stay PNG.
            let type: UTType = picture.isTransparent ? .png : .jpeg
            let data = try picture.encode(as: type, maxBytes: maxBytes)
            return (data, stem + (type == .png ? ".png" : ".jpg"))
        }
    }

    private static func run(_ urls: [URL], trashOriginals: Bool, cancelFlag: CancellationFlag?,
                            onProgress: ((Int, Int, String) -> Void)?,
                            process: (URL) throws -> (Data, String)?) -> FileToolResult {
        each(urls, cancelFlag: cancelFlag, onProgress: onProgress) { url, result in
            guard let (data, name) = try process(url) else { result.skipped.append(url); return }
            let output = try write(data, named: name, beside: url)
            result.journal.append(FileJournalEntry(from: url, to: output, kind: .copied))
            result.bytesBefore += Int64(fileSize(url))
            result.bytesAfter += Int64(data.count)
            if trashOriginals { result.journal += try FileOps.trash([url]) }
        }
    }

    private static func each(_ urls: [URL], cancelFlag: CancellationFlag?, onProgress: ((Int, Int, String) -> Void)?,
                             body: (URL, inout FileToolResult) throws -> Void) -> FileToolResult {
        var result = FileToolResult()
        for (index, url) in urls.enumerated() {
            if cancelFlag?.isCancelled == true { result.cancelled = true; break }
            onProgress?(index + 1, urls.count, url.lastPathComponent)
            autoreleasepool {
                do {
                    try body(url, &result)
                } catch let error as TrashBatchError {
                    result.failures.append((url, error.cause))
                } catch {
                    result.failures.append((url, error))
                }
            }
        }
        return result
    }

    private static func write(_ data: Data, named name: String, beside url: URL) throws -> URL {
        let folder = url.deletingLastPathComponent()
        let stage = folder.appendingPathComponent(".finderplus-image-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: stage) }
        try data.write(to: stage, options: .withoutOverwriting)
        let output = FileOps.uniqueDestination(for: folder.appendingPathComponent(name), in: folder, isFolder: false)
        try FileManager.default.moveItem(at: stage, to: output)
        return output
    }

    private static func fileSize(_ url: URL) -> Int {
        // Follow links: the picture's own size matters, not the link's.
        (try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    }

    private static func compressPDF(_ url: URL) throws -> Data {
        guard let document = PDFDocument(url: url) else { throw ImageToolError.unreadable }
        // Rewriting would drop the password and restrictions.
        guard !document.isEncrypted else { throw ImageToolError.protectedPDF }
        // The filter Preview uses. PDFKit's own image options do nothing for an
        // unmodified document, and copying its pages breaks internal links.
        guard let filter = QuartzFilter(url: URL(fileURLWithPath: "/System/Library/Filters/Reduce File Size.qfilter")),
              let data = document.dataRepresentation(options: [PDFDocumentWriteOption(rawValue: "QuartzFilter"): filter]),
              PDFDocument(data: data)?.pageCount == document.pageCount else { throw ImageToolError.unwritable }
        return data
    }

    // MARK: Finder's Quick Actions

    /// Formats whose orientation can be changed without compressing the picture again.
    static func canRotate(_ url: URL) -> Bool {
        url.isFileURL && ["jpg", "jpeg", "heic", "png", "tif", "tiff"].contains(url.pathExtension.lowercased())
    }

    /// Turns pictures a quarter to the left or right under their own name. The originals
    /// go to the Trash, from where Undo brings them back.
    static func rotate(_ urls: [URL], right: Bool, cancelFlag: CancellationFlag? = nil,
                       onProgress: ((Int, Int, String) -> Void)? = nil,
                       trash: ([URL]) throws -> [FileJournalEntry] = { try FileOps.trash($0) }) -> FileToolResult {
        each(urls, cancelFlag: cancelFlag, onProgress: onProgress) { link, result in
            // Turn the picture itself, not a link to it.
            let url = link.resolvingSymlinksInPath()
            // The copy below would be locked too, and stay behind.
            if try url.resourceValues(forKeys: [.isUserImmutableKey]).isUserImmutable == true { throw FileOpsError.locked(url.lastPathComponent) }
            let data = try rotated(url, right: right)
            let stage = url.deletingLastPathComponent().appendingPathComponent(".finderplus-image-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: stage) }
            // A copy keeps the tags, permissions and creation date.
            try FileManager.default.copyItem(at: url, to: stage)
            let mode = try FileManager.default.attributesOfItem(atPath: stage.path)[.posixPermissions] as? Int ?? 0o644
            if mode & 0o200 == 0 { try FileManager.default.setAttributes([.posixPermissions: mode | 0o200], ofItemAtPath: stage.path) }
            try data.write(to: stage)
            if mode & 0o200 == 0 { try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: stage.path) }
            let trashed = try trash([url])
            do { try FileManager.default.moveItem(at: stage, to: url) } catch {
                for entry in trashed { try? FileManager.default.moveItem(at: entry.to, to: entry.from) }
                throw error
            }
            result.journal += trashed + [FileJournalEntry(from: url, to: url, kind: .copied)]
        }
    }

    private static func rotated(_ url: URL, right: Bool) throws -> Data {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let type = CGImageSourceGetType(source) else { throw ImageToolError.unreadable }
        func turned(_ index: Int) -> Int {
            let found = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] ?? [:]
            let now = found[kCGImagePropertyOrientation] as? Int ?? 1
            return right ? [1: 6, 6: 3, 3: 8, 8: 1, 2: 7, 7: 4, 4: 5, 5: 2][now] ?? 6
                : [1: 8, 8: 3, 3: 6, 6: 1, 2: 5, 5: 4, 4: 7, 7: 2][now] ?? 8
        }
        let data = NSMutableData(), count = CGImageSourceGetCount(source)
        guard let destination = CGImageDestinationCreateWithData(data, type, count, nil) else { throw ImageToolError.unwritable }
        if count > 1, UTType(type as String) == .tiff {
            // Every page of a scan has its own orientation, and the call below turns only the first.
            for index in 0..<count {
                CGImageDestinationAddImageFromSource(destination, source, index, [kCGImagePropertyOrientation: turned(index)] as CFDictionary)
            }
            guard CGImageDestinationFinalize(destination) else { throw ImageToolError.unwritable }
            return data as Data
        }
        guard CGImageDestinationCopyImageSource(destination, source, [kCGImageDestinationOrientation: turned(CGImageSourceGetPrimaryImageIndex(source))] as CFDictionary, nil) else {
            throw ImageToolError.unwritable
        }
        return data as Data
    }

    /// Joins pictures and PDFs, in the given order, into one PDF beside the first.
    static func createPDF(_ urls: [URL], cancelFlag: CancellationFlag? = nil,
                          onProgress: ((Int, Int, String) -> Void)? = nil) -> FileToolResult {
        let joined = PDFDocument()
        // The pages belong to their documents, which must stay until the end.
        var sources: [PDFDocument] = []
        var result = each(urls, cancelFlag: cancelFlag, onProgress: onProgress) { url, _ in
            if url.pathExtension.lowercased() == "pdf" {
                guard let document = PDFDocument(url: url) else { throw ImageToolError.unreadable }
                // The new PDF would have neither the password nor the restrictions.
                guard !document.isEncrypted else { throw ImageToolError.protectedPDF }
                sources.append(document)
                for index in 0..<document.pageCount {
                    guard let page = document.page(at: index)?.copy() as? PDFPage else { throw ImageToolError.unreadable }
                    joined.insert(page, at: joined.pageCount)
                }
            } else {
                guard let image = NSImage(contentsOf: url) else { throw ImageToolError.unreadable }
                // A scan can have several pages in one TIFF.
                let isScan = ["tif", "tiff"].contains(url.pathExtension.lowercased()) && image.representations.count > 1
                let pictures = !isScan ? [image] : image.representations.map { page in
                    let picture = NSImage(size: page.size)
                    picture.addRepresentation(page)
                    return picture
                }
                for picture in pictures {
                    guard let page = PDFPage(image: picture) else { throw ImageToolError.unreadable }
                    joined.insert(page, at: joined.pageCount)
                }
            }
        }
        // A PDF with pages missing would look complete.
        guard let first = urls.first, !result.cancelled, result.failures.isEmpty else { return result }
        do {
            guard joined.pageCount > 0, let data = joined.dataRepresentation() else { throw ImageToolError.unwritable }
            let output = try write(data, named: first.deletingPathExtension().lastPathComponent + ".pdf", beside: first)
            result.journal.append(FileJournalEntry(from: first, to: output, kind: .copied))
        } catch {
            result.failures.append((first, error))
        }
        return result
    }

    /// Saves what stands out in each picture as a PNG with a clear background.
    static func removeBackground(_ urls: [URL], suffix: String, cancelFlag: CancellationFlag? = nil,
                                 onProgress: ((Int, Int, String) -> Void)? = nil) -> FileToolResult {
        run(urls, trashOriginals: false, cancelFlag: cancelFlag, onProgress: onProgress) { url in
            let handler = VNImageRequestHandler(cgImage: try Picture(url).image)
            let request = VNGenerateForegroundInstanceMaskRequest()
            try handler.perform([request])
            guard let found = request.results?.first, !found.allInstances.isEmpty else { throw ImageToolError.noSubject }
            let cut = CIImage(cvPixelBuffer: try found.generateMaskedImage(ofInstances: found.allInstances, from: handler, croppedToInstancesExtent: false))
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let data = CIContext().pngRepresentation(of: cut, format: .RGBA8, colorSpace: space) else { throw ImageToolError.unwritable }
            return (data, "\(url.deletingPathExtension().lastPathComponent) \(suffix).png")
        }
    }

    // MARK: One picture

    /// A decoded picture, already turned upright, with its camera details.
    private struct Picture {
        let image: CGImage
        let properties: [CFString: Any]
        let isTransparent: Bool

        init(_ url: URL) throws {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { throw ImageToolError.unreadable }
            var decoded: CGImage?
            if ImageTools.isRaw(url), let raw = CIRAWFilter(imageURL: url)?.outputImage {
                decoded = CIContext().createCGImage(raw, from: raw.extent, format: .RGBA8,
                                                    colorSpace: CGColorSpace(name: CGColorSpace.displayP3))
            }
            let index = CGImageSourceGetPrimaryImageIndex(source)
            let found = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] ?? [:]
            if decoded == nil {
                let width = found[kCGImagePropertyPixelWidth] as? Int ?? 0
                let height = found[kCGImagePropertyPixelHeight] as? Int ?? 0
                guard width > 0, height > 0 else { throw ImageToolError.unreadable }
                decoded = CGImageSourceCreateThumbnailAtIndex(source, index, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: max(width, height)
                ] as CFDictionary)
            }
            guard let decoded else { throw ImageToolError.unreadable }
            image = decoded
            isTransparent = Self.hasClearPixels(decoded)

            // Keep the date, camera and location, but not the old orientation
            // or dimensions, which no longer describe the upright picture.
            var kept: [CFString: Any] = [:]
            for key in [kCGImagePropertyExifDictionary, kCGImagePropertyGPSDictionary, kCGImagePropertyIPTCDictionary] {
                kept[key] = found[key]
            }
            if var exif = kept[kCGImagePropertyExifDictionary] as? [CFString: Any] {
                exif[kCGImagePropertyExifPixelXDimension] = nil
                exif[kCGImagePropertyExifPixelYDimension] = nil
                kept[kCGImagePropertyExifDictionary] = exif
            }
            if var tiff = found[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
                tiff[kCGImagePropertyTIFFOrientation] = nil
                kept[kCGImagePropertyTIFFDictionary] = tiff
            }
            kept[kCGImagePropertyOrientation] = 1
            properties = kept
        }

        func encode(as type: UTType, quality: Double) throws -> Data {
            try Self.encode(try prepared(for: type, scale: 1), as: type, quality: quality, properties: properties)
        }

        /// Lowers quality first, then dimensions, until the file fits.
        func encode(as type: UTType, maxBytes: Int) throws -> Data {
            var scale = 1.0
            for _ in 0..<12 {
                let candidate = try prepared(for: type, scale: scale)
                func attempt(_ quality: Double) throws -> Data {
                    try Self.encode(candidate, as: type, quality: quality, properties: properties)
                }
                let smallest = try attempt(0.6)
                if smallest.count <= maxBytes {
                    guard type != .png else { return smallest }
                    var best = smallest, low = 0.6, high = 0.92
                    for _ in 0..<5 {
                        let middle = (low + high) / 2
                        let data = try attempt(middle)
                        if data.count <= maxBytes { best = data; low = middle } else { high = middle }
                    }
                    return best
                }
                if max(candidate.width, candidate.height) <= 200 { break }
                scale *= min(0.9, (Double(maxBytes) / Double(smallest.count)).squareRoot())
            }
            throw ImageToolError.cannotReachSize
        }

        /// Resizes if needed and puts a white background behind transparent
        /// pictures when the format can't store transparency.
        private func prepared(for type: UTType, scale: Double) throws -> CGImage {
            let flatten = type == .jpeg && image.alphaInfo.hasAlpha
            let isRGB = image.colorSpace?.model == .rgb
            if scale == 1, !flatten, isRGB || image.colorSpace?.model == .monochrome { return image }
            let width = max(1, Int((Double(image.width) * scale).rounded()))
            let height = max(1, Int((Double(image.height) * scale).rounded()))
            let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
            let space = isRGB && image.colorSpace?.supportsOutput == true ? image.colorSpace! : sRGB
            let alpha: CGImageAlphaInfo = type == .jpeg ? .noneSkipLast : .premultipliedLast
            guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: space, bitmapInfo: alpha.rawValue)
                    ?? CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                 space: sRGB, bitmapInfo: alpha.rawValue) else { throw ImageToolError.unwritable }
            let bounds = CGRect(x: 0, y: 0, width: width, height: height)
            if type == .jpeg {
                context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
                context.fill(bounds)
            }
            context.interpolationQuality = .high
            context.draw(image, in: bounds)
            guard let output = context.makeImage() else { throw ImageToolError.unwritable }
            return output
        }

        private static func encode(_ image: CGImage, as type: UTType, quality: Double, properties: [CFString: Any]) throws -> Data {
            let data = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else {
                throw ImageToolError.unwritable
            }
            var options = properties
            options[kCGImageDestinationLossyCompressionQuality] = quality
            CGImageDestinationAddImage(destination, image, options as CFDictionary)
            guard CGImageDestinationFinalize(destination) else { throw ImageToolError.unwritable }
            return data as Data
        }

        /// Many opaque pictures, such as screenshots, still have an alpha
        /// channel, so look at the pixels rather than the format.
        private static func hasClearPixels(_ image: CGImage) -> Bool {
            guard image.alphaInfo.hasAlpha else { return false }
            let width = min(image.width, 1024), height = min(image.height, 1024)
            var alpha = [UInt8](repeating: 0, count: width * height)
            return alpha.withUnsafeMutableBytes { buffer in
                guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                              bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                              bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) else { return true }
                context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
                return buffer.contains { $0 < 250 }
            }
        }
    }
}

private extension CGImageAlphaInfo {
    var hasAlpha: Bool {
        switch self {
        case .none, .noneSkipFirst, .noneSkipLast: return false
        default: return true
        }
    }
}
