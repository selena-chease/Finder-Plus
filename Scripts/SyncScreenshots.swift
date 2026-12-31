// Images of the sync popup for the webpage: the real popup with sample syncs, over the Synchronization page.
// Run it with Scripts/render_sync.sh.
import SwiftUI
import AppKit

/// Draws its buttons as in the window in front, which it can't be while it is off the screen.
private final class FrontWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
}

@main @MainActor
struct SyncScreenshots {
    static let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    static let page = NSImage(contentsOfFile: CommandLine.arguments[2]) ?? NSImage()

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.appearance = NSAppearance(named: .darkAqua)
        Task { @MainActor in
            do { try await capture() } catch {
                fputs("\(error)\n", stderr)
                exit(1)
            }
            exit(0)
        }
        app.run()
    }

    static func capture() async throws {
        let store = AppStore()
        await pause(1500)
        // Only the sample tags, not those of the Mac this runs on.
        store.deletedTags = FinderTagCatalog.shared.tags.map(\.name)
        store.tagColors = ["Family": 0xFF6FB5, "Travel": 0x0A84FF, "Approved": 0x30D158, "Clients": 0xFF9F0A, "Invoices": 0xBF5AF2, "Archive": 0x8E8E93]
        store.createdTags = ["Family", "Travel", "Approved", "Clients", "Invoices", "Archive"]

        let home = FileManager.default.homeDirectoryForCurrentUser
        func folder(_ path: String) throws -> String {
            let url = home.appendingPathComponent(path, isDirectory: true)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            return url.path
        }
        var sync = SyncAutomation(name: "Photos Archive", source: try folder("Pictures/Camera Imports"), target: try folder("Backups/Photos"),
                                  excludes: [".git", "*.tmp"], contentsOnly: true, keepNewer: true)
        sync.filter = SyncFilter(name: "\\.(jpg|heic)$", tags: ["Family", "Travel"], days: 30)
        sync.schedule = SyncSchedule(interval: .weekly, hour: 20, weekday: 1)
        store.syncAutomations = [sync]
        // How far the title of the section to open is from the top.
        try await popup(sync, store: store, opening: 183, named: "sync-filters")
        try await popup(sync, store: store, opening: 267, named: "sync-schedule")
    }

    static func popup(_ sync: SyncAutomation, store: AppStore, opening y: CGFloat, named name: String) async throws {
        let view = NSHostingView(rootView: SyncEditorSheet(draft: sync).environmentObject(store)
            .environment(\.locale, store.locale).environment(\.colorScheme, .dark).tint(Theme.accent))
        let window = FrontWindow(contentRect: NSRect(x: -4000, y: 0, width: 560, height: 300), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.setContentSize(view.fittingSize)
        window.orderFrontRegardless()
        await pause(800)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            guard let event = NSEvent.mouseEvent(with: type, location: NSPoint(x: 60, y: view.bounds.height - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                 windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { continue }
            window.sendEvent(event)
        }
        await pause(900)
        window.makeFirstResponder(nil)
        window.setContentSize(view.fittingSize)
        await pause(500)
        let size = view.bounds.size
        guard let shot = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2, bitsPerSample: 8, samplesPerPixel: 4,
                                          hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { throw CocoaError(.fileWriteUnknown) }
        shot.size = size
        view.cacheDisplay(in: view.bounds, to: shot)
        window.orderOut(nil)

        guard let popup = shot.cgImage else { throw CocoaError(.fileWriteUnknown) }
        let renderer = ImageRenderer(content: PopupStage(page: page, popup: popup))
        renderer.scale = 2
        guard let image = renderer.cgImage else { throw CocoaError(.fileWriteUnknown) }
        guard let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: output.appendingPathComponent("\(name).png"))
        print(name, size, image.width, image.height)
    }

    static func pause(_ milliseconds: UInt64) async { try? await Task.sleep(nanoseconds: milliseconds * 1_000_000) }
}

private struct PopupStage: View {
    let page: NSImage
    let popup: CGImage

    var body: some View {
        ZStack {
            Image(nsImage: page).resizable()
            RoundedRectangle(cornerRadius: 11).fill(Color.black.opacity(0.5))
            Image(decorative: popup, scale: 2)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.14)))
                .shadow(color: .black.opacity(0.6), radius: 28, y: 14)
        }
        .frame(width: 960, height: 608)
    }
}
