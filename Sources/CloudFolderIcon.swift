import AppKit

/// The look of the "Finder Plus" folder in iCloud Drive: the macOS folder with the
/// app's icon on its front. Finder draws the folders of Apple's apps so by itself,
/// but only for apps with an iCloud container, so here it is a custom icon.
enum CloudFolderIcon {
    static func image(_ variant: AppIconVariant) -> NSImage {
        let folder = NSWorkspace.shared.icon(for: .folder), app = variant.image(size: 512)
        let icon = NSImage(size: NSSize(width: 512, height: 512))
        for px in [16, 32, 64, 128, 256, 512] {
            guard let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
            ) else { continue }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            NSGraphicsContext.current?.imageInterpolation = .high
            draw(app, on: folder, size: CGFloat(px))
            NSGraphicsContext.restoreGraphicsState()
            icon.addRepresentation(rep)
        }
        return icon
    }

    /// Draws an app's icon on the front of a folder.
    static func draw(_ app: NSImage, on folder: NSImage, size: CGFloat) {
        let side = size * 0.52
        folder.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
        // The middle of the front panel, which is below the middle of the picture.
        app.draw(in: NSRect(x: (size - side) / 2, y: size * 0.434 - side / 2, width: side, height: side))
    }

    /// Whether the folder has an icon of its own: the file that holds it, and the mark that it counts.
    static func isSet(on folder: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: folder.appendingPathComponent("Icon\r").path) else { return false }
        var info = [UInt8](repeating: 0, count: 32)
        return getxattr(folder.path, "com.apple.FinderInfo", &info, info.count, 0, 0) == info.count && info[8] & 0x04 != 0
    }

    @discardableResult
    static func set(_ variant: AppIconVariant, on folder: URL, for presenter: NSFilePresenter?) -> Bool {
        var done = false
        var problem: NSError?
        NSFileCoordinator(filePresenter: presenter).coordinate(writingItemAt: folder, options: .contentIndependentMetadataOnly, error: &problem) { place in
            done = NSWorkspace.shared.setIcon(image(variant), forFile: place.path, options: [])
        }
        return done
    }
}
