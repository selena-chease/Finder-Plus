import AppKit
import CryptoKit
import QuickLookThumbnailing

/// Folders as Finder draws them: with a sheet of paper once they hold something,
/// and with the app's icon on the folder an app has in iCloud Drive. `NSWorkspace`
/// draws every folder empty; Quick Look knows the paper, but not the app.
actor FolderLook {
    private static let shared = FolderLook()

    /// Most folders look the same, so they share one picture: by what it looks like small.
    private var looks: [SHA256.Digest: Task<NSImage?, Never>] = [:]

    /// The icon of a folder; nil for anything else, and for a folder with an icon
    /// of its own, which has no paper in Finder either.
    static func icon(for item: URL) async -> NSImage? {
        // A new URL each time: the given one may remember what the folder held before.
        let url = URL(fileURLWithPath: item.path, isDirectory: true)
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .isVolumeKey]
        guard let kind = try? url.resourceValues(forKeys: keys), kind.isDirectory == true, kind.isPackage != true,
              kind.isSymbolicLink != true, kind.isVolume != true, !CloudFolderIcon.isSet(on: url),
              let folder = await shared.look(of: url) else { return nil }
        guard let app = app(of: url) else { return folder }
        let icon = NSWorkspace.shared.icon(forFile: app.path)
        return NSImage(size: NSSize(width: 128, height: 128), flipped: false) { rect in
            CloudFolderIcon.draw(icon, on: folder, size: rect.width)
            return true
        }
    }

    /// The installed app whose iCloud Drive folder this is. Its container is named
    /// after the app, at times with “iCloud” or the maker's team in front.
    static func app(of url: URL) -> URL? {
        guard CloudDrive.isAppFolder(url) else { return nil }
        let container = url.standardizedFileURL.deletingLastPathComponent().lastPathComponent
        return bundleIDs(ofContainer: container).lazy.compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }.first
    }

    static func bundleIDs(ofContainer name: String) -> [String] {
        let parts = name.split(separator: "~").map(String.init)
        return [parts, Array(parts.dropFirst())].filter { $0.count > 1 }.map { $0.joined(separator: ".") }
    }

    private func look(of url: URL) async -> NSImage? {
        guard let small = await Self.picture(of: url, pixels: Self.sample), let key = Self.digest(small) else { return nil }
        if let known = looks[key] { return await known.value }
        // Far more than there are kinds of folders.
        if looks.count >= 64 { looks.removeAll() }
        let task = Task { await Self.allSizes(of: url, looking: key) }
        looks[key] = task
        let image = await task.value
        if image == nil { looks[key] = nil }
        return image
    }

    private static let sample = 128

    /// The picture in several sizes, as small folders are drawn with less detail. Nil
    /// if the folder changed meanwhile, so that its look isn't kept as another's.
    private static func allSizes(of url: URL, looking key: SHA256.Digest) async -> NSImage? {
        let image = NSImage(size: NSSize(width: 128, height: 128))
        for pixels in [16, 32, 256, 1024, sample] {
            guard let picture = await picture(of: url, pixels: pixels) else { return nil }
            if pixels == sample, digest(picture) != key { return nil }
            image.addRepresentation(NSBitmapImageRep(cgImage: picture))
        }
        return image
    }

    private static func picture(of url: URL, pixels: Int) async -> CGImage? {
        let request = QLThumbnailGenerator.Request(
            fileAt: url, size: CGSize(width: pixels, height: pixels), scale: 1, representationTypes: .icon
        )
        request.iconMode = true
        return await withCheckedContinuation { done in
            QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { picture, _ in
                done.resume(returning: picture?.cgImage)
            }
        }
    }

    private static func digest(_ picture: CGImage) -> SHA256.Digest? {
        picture.dataProvider?.data.map { SHA256.hash(data: $0 as Data) }
    }
}
