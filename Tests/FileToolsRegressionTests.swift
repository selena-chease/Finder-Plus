import Foundation
import AppKit
import ImageIO
import PDFKit
import UniformTypeIdentifiers

@main
struct FileToolsRegressions {
    static let fm = FileManager.default

    static func main() throws {
        let root = fm.temporaryDirectory.appendingPathComponent("finder-plus-tools-" + UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        precondition(FileToolStrings.isComplete, "Every string needs all translations")
        precondition(L10n.t("Convert", language: "hu") == "Konvertálás" && L10n.t("Convert", language: "en") == "Convert")
        try renaming(in: folder("rename", root))
        try converting(in: folder("convert", root))
        try importing(in: folder("import", root))
        try compressing(in: folder("compress", root))
        try documents(in: folder("pdf", root))
    }

    /// `precondition` for expressions that can throw.
    static func check(_ condition: @autoclosure () throws -> Bool, _ message: String = "", line: UInt = #line) throws {
        let passed = try condition()
        precondition(passed, message, line: line)
    }

    static func folder(_ name: String, _ root: URL) throws -> URL {
        let url = root.appendingPathComponent(name)
        try fm.createDirectory(at: url, withIntermediateDirectories: false)
        return url
    }

    static func names(_ dir: URL) throws -> [String] { try fm.contentsOfDirectory(atPath: dir.path).sorted() }

    static func renaming(in dir: URL) throws {
        func make(_ names: [String]) throws -> [BatchRenameItem] {
            try names.map { name in
                let url = dir.appendingPathComponent(name)
                try Data(name.utf8).write(to: url)
                return BatchRenameItem(url: url)
            }
        }
        func text(_ name: String) throws -> String { try String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8) }

        // The request: numbered names, with a Live Photo pair kept together.
        var items = try make(["IMG_2362.jpeg", "IMG_2363.HEIC", "IMG_2363.MOV", "IMG_2364.jpeg"])
        var rule = BatchRenameRule()
        rule.baseName = "2026 Karácsony"
        var plan = BatchRename.plan(items, rule: rule)
        precondition(plan.map(\.newName) == ["2026 Karácsony 001.jpeg", "2026 Karácsony 002.HEIC", "2026 Karácsony 002.MOV", "2026 Karácsony 003.jpeg"])
        let before = try names(dir)
        var journal = try BatchRename.apply(plan)
        try check(text("2026 Karácsony 003.jpeg") == "IMG_2364.jpeg" && journal.itemCount == 4)
        try FileOps.undo(journal)
        try check(names(dir) == before)

        // An existing file is never overwritten.
        try Data("keep".utf8).write(to: dir.appendingPathComponent("2026 karácsony 001.JPEG"))
        plan = BatchRename.plan(items, rule: rule)
        precondition(plan[0].problem == .exists && plan[1].problem == nil)
        precondition((try? BatchRename.apply(plan)) == nil)
        try fm.removeItem(at: dir.appendingPathComponent("2026 karácsony 001.JPEG"))

        // Names that shift within the batch, and one Undo for all of them.
        items = try make(["Trip 1.txt", "Trip 2.txt", "Trip 3.txt"])
        rule = BatchRenameRule(baseName: "Trip", start: 2, digits: 1)
        journal = try BatchRename.apply(BatchRename.plan(items, rule: rule))
        try check(text("Trip 2.txt") == "Trip 1.txt" && text("Trip 4.txt") == "Trip 3.txt" && journal.itemCount == 3)
        try FileOps.undo(journal)
        try check(["Trip 1.txt", "Trip 2.txt", "Trip 3.txt"].allSatisfy { try text($0) == $0 })

        // Case-only change, then duplicates and invalid names.
        rule = BatchRenameRule(mode: .replace, find: "Trip", replacement: "TRIP")
        journal = try BatchRename.apply(BatchRename.plan(items, rule: rule))
        try check(names(dir).contains("TRIP 1.txt"))
        try FileOps.undo(journal)
        try check(names(dir).contains("Trip 1.txt"))
        rule = BatchRenameRule(mode: .replace, find: "Trip ", replacement: "")
        precondition(BatchRename.plan(items, rule: rule).allSatisfy { $0.problem == nil })
        precondition(BatchRename.plan([items[0]], rule: BatchRenameRule(mode: .replace, find: "Trip 1", replacement: ""))[0].problem == .invalid)
        precondition(BatchRename.plan([items[0]], rule: BatchRenameRule(mode: .replace, find: "Trip", replacement: "a/b"))[0].problem == .invalid)
        let same = [BatchRenameItem(url: dir.appendingPathComponent("a1.txt")), BatchRenameItem(url: dir.appendingPathComponent("a.txt"))]
        precondition(BatchRename.plan(same, rule: BatchRenameRule(mode: .replace, find: "1", replacement: ""))[0].problem == .duplicate)

        // A failure halfway restores every name.
        let start = try names(dir)
        var moves = 0
        rule = BatchRenameRule(baseName: "Trip", start: 2, digits: 1)
        do {
            _ = try BatchRename.apply(BatchRename.plan(items, rule: rule)) { from, to in
                moves += 1
                if moves == 4 { throw CocoaError(.fileWriteNoPermission) }
                try fm.moveItem(at: from, to: to)
            }
            preconditionFailure("Expected a failure")
        } catch is CocoaError {}
        try check(names(dir) == start && text("Trip 2.txt") == "Trip 2.txt")

        // Folders keep dots, and date order uses the given dates.
        let dotted = BatchRenameItem(url: dir.appendingPathComponent("Trip v1.2"), isFolder: true, date: Date(timeIntervalSince1970: 9))
        let early = BatchRenameItem(url: dir.appendingPathComponent("z.jpg"), date: Date(timeIntervalSince1970: 1))
        rule = BatchRenameRule(baseName: "X", order: .dateTaken)
        precondition(BatchRename.plan([dotted, early], rule: rule).map(\.newName) == ["X 001.jpg", "X 002"])
        print("PASS: batch rename numbering, Live Photo pairs, shifts, conflicts, rollback and Undo")
    }

    /// Noise compresses badly, like a detailed photo.
    static func picture(width: Int, height: Int, transparent: Bool = false) -> CGImage {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        var seed: UInt32 = 1
        for y in 0..<height {
            for x in 0..<width {
                seed = seed &* 1_664_525 &+ 1_013_904_223
                let noise = Int(seed >> 26), i = (y * width + x) * 4
                // Left half red, right half blue.
                bytes[i] = UInt8((x < width / 2 ? 190 : 0) + noise)
                bytes[i + 1] = UInt8(noise)
                bytes[i + 2] = UInt8((x < width / 2 ? 0 : 190) + noise)
                bytes[i + 3] = 255
                if transparent && y < height / 2 { for c in 0..<4 { bytes[i + c] = 0 } }
            }
        }
        return CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                         space: CGColorSpace(name: CGColorSpace.displayP3)!,
                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
    }

    static func save(_ image: CGImage, _ type: UTType, to url: URL, orientation: Int = 1) {
        let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, image, [
            kCGImagePropertyOrientation: orientation, kCGImageDestinationLossyCompressionQuality: 0.98,
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2026:12:24 18:30:00"]
        ] as CFDictionary)
        precondition(CGImageDestinationFinalize(destination))
    }

    static func info(_ url: URL) -> (type: String, width: Int, height: Int, orientation: Int) {
        let source = CGImageSourceCreateWithURL(url as CFURL, nil)!
        let p = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as! [CFString: Any]
        return (CGImageSourceGetType(source)! as String, p[kCGImagePropertyPixelWidth] as! Int,
                p[kCGImagePropertyPixelHeight] as! Int, p[kCGImagePropertyOrientation] as? Int ?? 1)
    }

    static func color(_ url: URL, _ x: Double, _ y: Double) -> NSColor {
        let rep = NSBitmapImageRep(data: try! Data(contentsOf: url))!
        return rep.colorAt(x: Int(Double(rep.pixelsWide) * x), y: Int(Double(rep.pixelsHigh) * y))!
    }

    static func converting(in dir: URL) throws {
        // iPhone photos are often stored sideways with an orientation tag.
        let heic = dir.appendingPathComponent("IMG_1.HEIC")
        save(picture(width: 640, height: 480), .heic, to: heic, orientation: 6)
        var result = ImageTools.convert([heic], to: .jpg)
        precondition(result.failures.isEmpty, "\(result.failures)")
        let jpg = dir.appendingPathComponent("IMG_1.jpg")
        let details = info(jpg)
        precondition(details == ("public.jpeg", 480, 640, 1), "\(details)")
        // Turned clockwise, the left (red) half ends up on top.
        precondition(color(jpg, 0.5, 0.2).redComponent > 0.6 && color(jpg, 0.5, 0.8).blueComponent > 0.6)
        precondition(ImageTools.dateTaken(jpg) != nil && ImageTools.dateTaken(jpg) == ImageTools.dateTaken(heic))
        precondition(fm.fileExists(atPath: heic.path))

        // .jpeg to .jpg keeps the exact bytes and never overwrites IMG_1.jpg.
        let jpeg = dir.appendingPathComponent("IMG_1.jpeg")
        save(picture(width: 64, height: 64), .jpeg, to: jpeg)
        result = ImageTools.convert([jpeg, jpg], to: .jpg)
        precondition(result.skipped == [jpg] && result.journal.count == 1)
        try check(Data(contentsOf: dir.appendingPathComponent("IMG_1 2.jpg")) == Data(contentsOf: jpeg))

        // Transparency becomes white in JPG and survives in PNG.
        let logo = dir.appendingPathComponent("logo.png")
        save(picture(width: 200, height: 200, transparent: true), .png, to: logo)
        precondition(ImageTools.convert([logo], to: .jpg).failures.isEmpty)
        precondition(color(dir.appendingPathComponent("logo.jpg"), 0.5, 0.2).greenComponent > 0.95)
        for format in [ImageFormat.png, .heic] {
            result = ImageTools.convert([jpg], to: format)
            precondition(result.failures.isEmpty && info(result.journal[0].to).width == 480)
        }

        // One damaged file doesn't stop the rest; Undo works on the result.
        let broken = dir.appendingPathComponent("broken.heic")
        try Data("not a picture".utf8).write(to: broken)
        let before = try names(dir)
        result = ImageTools.convert([broken, heic], to: .png)
        precondition(result.failures.map(\.url) == [broken] && result.journal.count == 1)
        try FileOps.undo(result.journal) { url in try fm.removeItem(at: url); return url }
        try check(names(dir) == before, "No partial files may remain")
        let flag = CancellationFlag()
        flag.cancel()
        precondition(ImageTools.convert([heic], to: .png, cancelFlag: flag).cancelled)
        precondition(ImageTools.isImage(URL(fileURLWithPath: "/a/IMG.DNG")) && ImageTools.isImage(URL(fileURLWithPath: "/a/b.JPEG")))
        precondition(!ImageTools.isImage(URL(fileURLWithPath: "/a/b.pdf")) && !ImageTools.isImage(URL(fileURLWithPath: "/a/b.mov")))
        print("PASS: image conversion orientation, color, date, transparency, unique names and failures")
    }

    /// Photos from a phone wait in a folder of their own each, then arrive as JPG.
    static func importing(in dir: URL) throws {
        let staging = try folder(".staging", dir)
        func stage(_ index: Int, _ name: String) throws -> URL { try folder(String(index), staging).appendingPathComponent(name) }
        // Two camera folders can both hold an IMG_1; the user's own files stay as they are.
        let first = try stage(0, "IMG_1.HEIC"), second = try stage(1, "IMG_1.HEIC"), broken = try stage(2, "IMG_2.HEIC")
        for url in [first, second] { save(picture(width: 640, height: 480), .heic, to: url, orientation: 6) }
        try Data("not a picture".utf8).write(to: broken)
        let taken = Date(timeIntervalSince1970: 1_700_000_000)
        try fm.setAttributes([.creationDate: taken, .modificationDate: taken], ofItemAtPath: first.path)
        for name in ["IMG_1.jpg", "IMG_2.HEIC"] { try Data("mine".utf8).write(to: dir.appendingPathComponent(name)) }
        // The phone may hand over a JPEG under the old name.
        let already = try stage(3, "IMG_3.HEIC")
        save(picture(width: 64, height: 64), .jpeg, to: already)
        let bytes = try Data(contentsOf: already)

        let missing = staging.appendingPathComponent("4/IMG_4.HEIC")
        let result = ImageTools.importAsJPG([first, second, broken, already, missing], into: dir)
        precondition(result.map { $0?.lastPathComponent } == ["IMG_1 2.jpg", "IMG_1 3.jpg", "IMG_2 2.HEIC", "IMG_3.jpg", nil], "\(result)")
        precondition(info(result[0]!) == ("public.jpeg", 480, 640, 1) && ImageTools.dateTaken(result[0]!) != nil)
        let attributes = try fm.attributesOfItem(atPath: result[0]!.path)
        precondition(attributes[.creationDate] as? Date == taken && attributes[.modificationDate] as? Date == taken)
        try check(Data(contentsOf: result[2]!) == Data("not a picture".utf8) && Data(contentsOf: result[3]!) == bytes)
        for name in ["IMG_1.jpg", "IMG_2.HEIC"] { try check(Data(contentsOf: dir.appendingPathComponent(name)) == Data("mine".utf8)) }
        precondition(ImageTools.isHEIC("IMG_1.HEIC") && ImageTools.isHEIC("a.heif") && !ImageTools.isHEIC("IMG_1.MOV") && !ImageTools.isHEIC("heic"))
        print("PASS: phone photos arrive as JPG with their dates, unique names and unconverted leftovers")
    }

    static func compressing(in dir: URL) throws {
        let photo = dir.appendingPathComponent("portrait.jpg")
        save(picture(width: 3000, height: 2250), .jpeg, to: photo)
        let size = try Data(contentsOf: photo).count
        precondition(size > 4_000_000)
        for limit in [100_000, 500_000, 2_000_000] {
            let result = ImageTools.compress([photo], maxBytes: limit, suffix: "small")
            precondition(result.failures.isEmpty && result.journal.count == 1)
            let bytes = try Data(contentsOf: result.journal[0].to).count
            precondition(bytes <= limit && bytes > limit / 2, "\(bytes) for \(limit)")
            precondition(result.bytesBefore == size && result.bytesAfter == bytes)
            let shape = info(result.journal[0].to)
            precondition(abs(Double(shape.width) / Double(shape.height) - 4.0 / 3.0) < 0.01)
        }
        try check(names(dir).contains("portrait small.jpg"))
        precondition(ImageTools.compress([photo], maxBytes: size, suffix: "small").skipped == [photo])
        let logo = dir.appendingPathComponent("logo.png")
        save(picture(width: 900, height: 900, transparent: true), .png, to: logo)
        let result = ImageTools.compress([logo], maxBytes: 100_000, suffix: "small")
        precondition(result.journal.first?.to.lastPathComponent == "logo small.png", "\(result.failures)")
        precondition(color(result.journal[0].to, 0.5, 0.2).alphaComponent < 0.05)
        try check(Data(contentsOf: result.journal[0].to).count <= 100_000)
        print("PASS: size limits, proportions, transparency and already-small files")
    }

    static func documents(in dir: URL) throws {
        let url = dir.appendingPathComponent("cv.pdf")
        var box = CGRect(x: 0, y: 0, width: 595, height: 842)
        let context = CGContext(url as CFURL, mediaBox: &box, nil)!
        context.beginPDFPage(nil)
        context.draw(picture(width: 2400, height: 1800), in: CGRect(x: 40, y: 500, width: 240, height: 180))
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: "Curriculum vitae", attributes: [.font: NSFont.systemFont(ofSize: 24)]))
        context.textPosition = CGPoint(x: 40, y: 400)
        CTLineDraw(line, context)
        context.setDestination("second" as CFString, for: CGRect(x: 10, y: 10, width: 90, height: 20))
        context.endPDFPage()
        context.beginPDFPage([kCGPDFContextMediaBox: Data(bytes: &box, count: MemoryLayout<CGRect>.size)] as CFDictionary)
        context.addDestination("second" as CFString, at: .zero)
        context.endPDFPage()
        context.closePDF()
        let result = ImageTools.compress([url], maxBytes: 500_000, suffix: "small")
        precondition(result.failures.isEmpty && result.journal.count == 1)
        precondition(result.bytesAfter < result.bytesBefore / 2, "\(result.bytesBefore) -> \(result.bytesAfter)")
        // PDFKit holds a link's page weakly, so load the target first.
        func linkedPage(_ document: PDFDocument) -> Int? {
            let pages = (0..<document.pageCount).compactMap(document.page(at:))
            let link = pages.first?.annotations.first
            let target = (link?.action as? PDFActionGoTo)?.destination ?? link?.destination
            return withExtendedLifetime(pages) { target?.page.map(document.index(for:)) }
        }
        precondition(linkedPage(PDFDocument(url: url)!) == 1)
        let reduced = PDFDocument(url: result.journal[0].to)!
        precondition(reduced.string?.contains("Curriculum vitae") == true && reduced.pageCount == 2)
        precondition(linkedPage(reduced) == 1, "Internal links must survive")
        let locked = dir.appendingPathComponent("locked.pdf")
        precondition(PDFDocument(url: url)!.write(to: locked, withOptions: [.userPasswordOption: "a", .ownerPasswordOption: "b"]))
        precondition(ImageTools.compress([locked], maxBytes: 1, suffix: "small").failures.first?.error as? ImageToolError == .protectedPDF)
        print("PASS: PDF size reduction keeps text and refuses protected documents")
    }
}
