import SwiftUI
import AppKit
import ImageIO

struct GitInfo {
    let branch: String
    let changes: Int
}

enum Shell {
    /// Runs a tool and returns its standard output. The process is terminated
    /// after `timeout` seconds so a stuck tool can't block its caller forever.
    /// With `requireSuccess` false, output is returned even on a non-zero exit.
    static func run(_ launchPath: String, _ arguments: [String],
                    timeout: TimeInterval = 120, requireSuccess: Bool = true) -> String? {
        guard FileManager.default.isExecutableFile(atPath: launchPath) else { return nil }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: launchPath)
        process.arguments = arguments
        let out = Pipe()
        process.standardOutput = out
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let watchdog = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: watchdog)
        let data = out.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        watchdog.cancel()
        guard !requireSuccess || process.terminationStatus == 0 else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

enum GitStatus {
    static func localBranch(for dir: URL) -> String? {
        let gitDir = dir.appendingPathComponent(".git")
        guard let rv = try? gitDir.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
              rv.isDirectory == true, rv.isSymbolicLink != true else { return nil }
        let fd = open(gitDir.appendingPathComponent("HEAD").path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var st = stat()
        guard fstat(fd, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG,
              st.st_size > 0, st.st_size <= 4096,
              let data = try? handle.read(upToCount: 4096),
              let head = String(data: data, encoding: .utf8),
              head.hasPrefix("ref: refs/heads/") else { return nil }
        return String(head.dropFirst("ref: refs/heads/".count)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // An approval is scoped to the exact directory the user confirmed.
    static func info(for dir: URL, approvedDirectory: URL?) async -> GitInfo? {
        guard let approvedDirectory, approvedDirectory.isFileURL, dir.isFileURL,
              approvedDirectory.standardizedFileURL == dir.standardizedFileURL else { return nil }
        return await Task.detached(priority: .utility) { () -> GitInfo? in
            let options = ["--no-optional-locks", "-c", "core.fsmonitor=false", "-c", "core.hooksPath=/dev/null", "-C", dir.path]
            guard let branchRaw = Shell.run("/usr/bin/git", options + ["rev-parse", "--abbrev-ref", "HEAD"]) else {
                return nil
            }
            let branch = branchRaw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !branch.isEmpty else { return nil }
            guard let status = Shell.run("/usr/bin/git", options + ["status", "--porcelain", "--ignore-submodules=all"]) else { return nil }
            let changes = status.split(separator: "\n").count
            return GitInfo(branch: branch, changes: changes)
        }.value
    }
}

/// Decoded pictures for views that show a file from disk. Reading and decoding
/// belong off the main thread; a changed file gets a new cache entry.
enum ImageFileCache {
    private static let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 96
        return cache
    }()
    /// The last picture shown for a path, without touching the disk.
    private static let latest: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 96
        return cache
    }()

    static func recent(atPath path: String) -> NSImage? { latest.object(forKey: path as NSString) }

    static func image(atPath path: String) -> NSImage? {
        var info = stat()
        guard stat(path, &info) == 0 else { return nil }
        let key = "\(path)|\(info.st_mtimespec.tv_sec)|\(info.st_size)" as NSString
        let image: NSImage
        if let hit = cache.object(forKey: key) { image = hit }
        else if let decoded = decode(path) { image = decoded }
        else { return nil }
        cache.setObject(image, forKey: key)
        latest.setObject(image, forKey: path as NSString)
        return image
    }

    /// Decoded now rather than when first drawn, and no larger than a screen needs.
    private static func decode(_ path: String) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
              CGImageSourceGetCount(source) == 1,
              let full = NSImageRep(contentsOfFile: path)?.size,
              let bitmap = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 3840,
                kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary) else { return NSImage(contentsOfFile: path) }
        // Keep the file's own point size: Markdown shows pictures at that size.
        let turned = (full.width > full.height) != (bitmap.width > bitmap.height) && bitmap.width != bitmap.height
        return NSImage(cgImage: bitmap, size: turned ? NSSize(width: full.height, height: full.width) : full)
    }
}

/// Capacity of the disk a folder is on. Asking macOS for the free space can take
/// a good part of a second, so it is never read on the main thread.
struct DiskSpace: Sendable {
    let name: String?
    let total: Int64
    let free: Int64

    static func read(_ url: URL = URL(fileURLWithPath: "/")) async -> DiskSpace? {
        await Task.detached(priority: .utility) { measure(url) }.value
    }

    /// Waits for the answer: not for the main thread.
    static func measure(_ url: URL) -> DiskSpace? {
        guard let rv = try? url.resourceValues(forKeys: [.volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey,
                                                         .volumeAvailableCapacityForImportantUsageKey]) else { return nil }
        return DiskSpace(name: rv.volumeName, total: Int64(rv.volumeTotalCapacity ?? 0),
                         free: free(plain: rv.volumeAvailableCapacity, withPurgeable: rv.volumeAvailableCapacityForImportantUsage))
    }

    /// The figure with what macOS can clear by itself is the one Finder shows,
    /// but it is 0 on disks other than the startup disk.
    static func free(plain: Int?, withPurgeable: Int64?) -> Int64 {
        max(Int64(plain ?? 0), withPurgeable ?? 0)
    }
}

extension NSWorkspace {
    /// `open(_:)` waits for the other app's launch request; this returns at once.
    /// Shell scripts are run in a terminal or shown in the editor, as set in Settings.
    func openInBackground(_ url: URL) {
        if ScriptRunner.isScript(url) {
            Task { @MainActor in ScriptRunner.open(url) }
            return
        }
        open(url, configuration: OpenConfiguration()) { _, error in
            if error != nil { Task { @MainActor in NSSound.beep() } }
        }
    }
}

/// A picture file, read and scaled off the main thread. `placeholder` shows
/// until it is ready and when it can't be read.
struct DiskImage<Content: View, Placeholder: View>: View {
    let path: String
    @ViewBuilder let content: (NSImage) -> Content
    @ViewBuilder let placeholder: () -> Placeholder
    @State private var loaded: (path: String, image: NSImage)?

    var body: some View {
        Group {
            if let image = loaded?.path == path ? loaded?.image : ImageFileCache.recent(atPath: path) {
                content(image)
            } else {
                placeholder()
            }
        }
        .task(id: path) {
            let path = path
            let image = await Task.detached(priority: .userInitiated) { ImageFileCache.image(atPath: path) }.value
            guard !Task.isCancelled else { return }
            loaded = image.map { (path, $0) }
        }
    }
}

/// Selectable monospaced text that only lays out what is on screen. A SwiftUI
/// `Text` of a few hundred kilobytes blocks the app while it is measured.
struct PlainTextPreview: NSViewRepresentable {
    let text: String
    let fontSize: CGFloat

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        guard let view = scroll.documentView as? NSTextView else { return scroll }
        view.isEditable = false
        view.isRichText = false
        view.drawsBackground = false
        view.textContainerInset = NSSize(width: 6, height: 10)
        update(view)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSTextView else { return }
        update(view)
    }

    private func update(_ view: NSTextView) {
        if view.font?.pointSize != fontSize { view.font = .monospacedSystemFont(ofSize: fontSize, weight: .regular) }
        view.textColor = NSColor(Theme.text)
        if view.string != text { view.string = text }
    }

    /// Breaks extremely long lines (minified code): a line is laid out as a whole.
    nonisolated static func wrapped(_ text: String, limit: Int = 2000) -> String {
        guard text.utf8.count > limit else { return text }
        var result = ""
        result.reserveCapacity(text.utf8.count + text.utf8.count / limit)
        var column = 0
        for character in text {
            if character.isNewline { column = 0 }
            else if column == limit { result.append("\n"); column = 1 }
            else { column += 1 }
            result.append(character)
        }
        return result
    }
}

/// A plain text editor that stays responsive with large files, where SwiftUI's
/// `TextEditor` lays out the whole text first.
struct PlainTextEditor: NSViewRepresentable {
    @Binding var text: String
    let fontSize: CGFloat

    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>
        /// What the view and the binding last agreed on.
        var current = ""
        init(text: Binding<String>) { self.text = text }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            current = view.string
            if text.wrappedValue != current { text.wrappedValue = current }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        guard let view = scroll.documentView as? NSTextView else { return scroll }
        view.isRichText = false
        view.allowsUndo = true
        view.usesFindBar = true
        view.drawsBackground = false
        view.font = .monospacedSystemFont(ofSize: fontSize, weight: .regular)
        view.textColor = NSColor(Theme.text)
        view.insertionPointColor = NSColor(Theme.accent)
        view.textContainerInset = NSSize(width: 12, height: 12)
        // Typographic substitutions would change what is saved to the file.
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.string = text
        context.coordinator.current = text
        view.delegate = context.coordinator
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.text = $text
        guard let view = scroll.documentView as? NSTextView, context.coordinator.current != text else { return }
        let new = text
        context.coordinator.current = new
        guard !view.string.isEmpty else { view.string = new; return }
        // Changed from outside (Revert, a ticked checkbox): keep it undoable
        // and the cursor where it was.
        let selection = view.selectedRange()
        let all = NSRange(location: 0, length: (view.string as NSString).length)
        guard view.shouldChangeText(in: all, replacementString: new) else { return }
        view.delegate = nil
        view.textStorage?.replaceCharacters(in: all, with: new)
        view.didChangeText()
        view.delegate = context.coordinator
        let length = (new as NSString).length
        view.setSelectedRange(NSRange(location: min(selection.location, length), length: 0))
    }
}

/// Handles `⌥⌘S` before the menus see it. SwiftUI keeps a hidden "Toggle Sidebar"
/// for its own kind of sidebar in the Help menu, and that item takes the key from
/// Hide Sidebar in the View menu and does nothing.
struct SidebarShortcut: NSViewRepresentable {
    let toggle: () -> Void

    func makeNSView(context: Context) -> KeyView { KeyView() }
    func updateNSView(_ view: KeyView, context: Context) { view.toggle = toggle }

    final class KeyView: NSView {
        var toggle: () -> Void = {}
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = window == nil ? nil : NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                self?.handles(event) == true ? nil : event
            }
        }

        /// Whether the key was meant for this window's sidebar. Keys typed in a dialog belong to its own window.
        func handles(_ event: NSEvent) -> Bool {
            guard let window, event.window === window,
                  event.modifierFlags.intersection([.command, .option, .control, .shift]) == [.command, .option],
                  event.charactersIgnoringModifiers?.lowercased() == "s" else { return false }
            if !event.isARepeat { toggle() }
            return true
        }
    }
}
