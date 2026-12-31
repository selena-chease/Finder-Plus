// Images of the Drop Shelf for the webpage: the real shelf with sample files, on a drawn desktop.
// Run it with Scripts/render_shelf.sh.
import SwiftUI
import AppKit

@main @MainActor
struct ShelfScreenshots {
    static let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    static let samples = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
    static let browser = NSImage(contentsOfFile: CommandLine.arguments[3]) ?? NSImage()

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.appearance = NSAppearance(named: .darkAqua)
        let store = AppStore(), shelf = ShelfController.shared
        shelf.attach(store: store)
        Task { @MainActor in
            do { try await capture(store: store, shelf: shelf) } catch {
                fputs("\(error)\n", stderr)
                exit(1)
            }
            exit(0)
        }
        app.run()
    }

    static func capture(store: AppStore, shelf: ShelfController) async throws {
        let folders = try ["Invoices 2026", "Launch", "Design", "Backups"].map { name in
            let folder = samples.appendingPathComponent(name, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            return folder
        }
        store.pinnedFolders = folders.map(\.path)
        shelf.hold(try [
            sample("Invoice.pdf", size: CGSize(width: 420, height: 594)) { PaperSample(title: "Invoice 0923", tint: .indigo) },
            sample("Logo.png", size: CGSize(width: 500, height: 500)) { LogoSample() },
            sample("Plan.pdf", size: CGSize(width: 420, height: 594)) { PaperSample(title: "Launch plan", tint: .orange) },
            sample("Sunset.png", size: CGSize(width: 640, height: 480)) { SunsetSample() },
        ])
        await pause(500)

        shelf.toggle()
        await pause(2500)
        try stage(try window(), named: "drop-shelf")

        let moved = try ["Invoice-0924.pdf", "Invoice-0925.pdf"].map { name in
            try sample(name, size: CGSize(width: 420, height: 594)) { PaperSample(title: name, tint: .teal) }
        }
        shelf.dropOnPinned(moved, folder: folders[0], copy: false)
        await pause(1200)
        try stage(try window(), named: "drop-shelf-move")
        shelf.status = nil
        shelf.toggle()
        await pause(700)

        // Captures take a varying time, so the frame nearest to halfway is kept.
        var best: (distance: CGFloat, image: CGImage)?
        for delay in stride(from: UInt64(0), through: 70, by: 10) {
            shelf.toggle()
            await pause(delay)
            let image = try window(), distance = abs(drawnWidth(image) - 0.66)
            if distance < best?.distance ?? 1 { best = (distance, image) }
            await pause(600)
            shelf.toggle()
            await pause(500)
        }
        guard let best, best.distance < 0.25 else { throw CocoaError(.featureUnsupported) }
        try stage(best.image, named: "drop-shelf-opening")

        let cards = NSWindow(contentRect: NSRect(x: 80, y: 80, width: 960, height: 608), styleMask: .borderless, backing: .buffered, defer: false)
        cards.isReleasedWhenClosed = false
        cards.contentView = NSHostingView(rootView: PlacesStage()
            .environmentObject(store)
            .environmentObject(WindowState(initialDirectory: samples, autoLoad: false)))
        cards.orderFrontRegardless()
        await pause(2000)
        try write(try window(cards), named: "drop-shelf-places")
    }

    static func pause(_ milliseconds: UInt64) async { try? await Task.sleep(nanoseconds: milliseconds * 1_000_000) }

    /// Only the one window, never what is behind it on the screen.
    static func window(_ given: NSWindow? = nil) throws -> CGImage {
        guard let window = given ?? NSApp.windows.first(where: { $0 is NSPanel && $0.isVisible }) else { throw CocoaError(.fileNoSuchFile) }
        let file = samples.appendingPathComponent("capture.png")
        try? FileManager.default.removeItem(at: file)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-x", "-o", "-l\(window.windowNumber)", file.path]
        try process.run()
        // The run loop goes on, so that the shelf keeps moving.
        while process.isRunning { RunLoop.main.run(until: Date().addingTimeInterval(0.004)) }
        guard let image = NSBitmapImageRep(data: try Data(contentsOf: file))?.cgImage else { throw CocoaError(.fileReadCorruptFile) }
        return image
    }

    /// The part of the first row that isn't clear, from 0 to 1.
    static func drawnWidth(_ image: CGImage) -> CGFloat {
        let rep = NSBitmapImageRep(cgImage: image), row = 12
        let drawn = (0..<rep.pixelsWide).filter { (rep.colorAt(x: $0, y: row)?.alphaComponent ?? 0) > 0.5 }.count
        return CGFloat(drawn) / CGFloat(rep.pixelsWide)
    }

    static func stage(_ shelf: CGImage, named name: String) throws {
        let renderer = ImageRenderer(content: DesktopStage(shelf: shelf, browser: browser))
        renderer.scale = 2
        guard let image = renderer.cgImage else { throw CocoaError(.fileWriteUnknown) }
        try write(image, named: name)
    }

    static func write(_ image: CGImage, named name: String) throws {
        // JPEG for the webpage: the wallpaper makes a PNG ten times larger.
        for (type, ending) in [(NSBitmapImageRep.FileType.png, "png"), (.jpeg, "jpg")] {
            guard let data = NSBitmapImageRep(cgImage: image).representation(using: type, properties: [.compressionFactor: 0.88]) else { throw CocoaError(.fileWriteUnknown) }
            try data.write(to: output.appendingPathComponent("\(name).\(ending)"))
        }
        print(name, image.width, image.height)
    }

    static func sample<V: View>(_ name: String, size: CGSize, @ViewBuilder _ view: () -> V) throws -> URL {
        let url = samples.appendingPathComponent(name)
        let renderer = ImageRenderer(content: view().frame(width: size.width, height: size.height))
        if url.pathExtension == "pdf" {
            renderer.render { _, draw in
                var box = CGRect(origin: .zero, size: size)
                guard let context = CGContext(url as CFURL, mediaBox: &box, nil) else { return }
                context.beginPDFPage(nil)
                draw(context)
                context.endPDFPage()
                context.closePDF()
            }
        } else if let image = renderer.cgImage {
            try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url)
        }
        return url
    }
}

private struct Wallpaper: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x2B1A6B), Color(hex: 0x6D4BD8), Color(hex: 0xE08BB4)], startPoint: .topLeading, endPoint: .bottomTrailing)
            Ellipse().fill(Color(hex: 0x3C7BE8).opacity(0.55)).frame(width: 760, height: 420).blur(radius: 110).offset(x: -300, y: 210)
        }
    }
}

/// The top of a screen with a notch; the shelf is at its real size.
private struct DesktopStage: View {
    let shelf: CGImage
    let browser: NSImage

    var body: some View {
        ZStack(alignment: .top) {
            Wallpaper()
            Image(nsImage: browser).resizable().aspectRatio(contentMode: .fit)
                .frame(width: 860)
                .shadow(color: .black.opacity(0.5), radius: 24, y: 12)
                .padding(.top, 74)
            HStack(spacing: 18) {
                Text("Finder Plus").fontWeight(.bold)
                Text("File"); Text("Edit"); Text("View")
                Spacer()
                Image(systemName: "wifi"); Image(systemName: "battery.75percent")
                Text("Thu 31 Dec  9:41")
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .frame(height: 32)
            .background(Color.black.opacity(0.22))
            Image(decorative: shelf, scale: 2)
                .shadow(color: .black.opacity(0.6), radius: 22, y: 12)
            UnevenRoundedRectangle(bottomLeadingRadius: 10, bottomTrailingRadius: 10).fill(.black).frame(width: 185, height: 32)
        }
        .frame(width: 960, height: 608, alignment: .top)
        .clipped()
    }
}

/// The same held files in the sidebar and in the widget on Home.
private struct PlacesStage: View {
    var body: some View {
        ZStack {
            Wallpaper()
            HStack(alignment: .top, spacing: 56) {
                place("Sidebar") {
                    SidebarShelf().padding(.bottom, 10).background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0x141417)))
                }
                place("Home") { ShelfWidget(translucent: false, editingWidgets: false) }
            }
        }
        .frame(width: 960, height: 608)
        .environment(\.colorScheme, .dark)
    }

    private func place(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(title).font(.system(size: 22, weight: .semibold)).foregroundStyle(.white)
            content()
                .frame(width: 236)
                .fixedSize(horizontal: false, vertical: true)
                .scaleEffect(1.6, anchor: .topLeading)
                .frame(width: 378, height: 240, alignment: .topLeading)
        }
    }
}

private struct PaperSample: View {
    let title: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            RoundedRectangle(cornerRadius: 6).fill(tint).frame(width: 110, height: 44)
            Text(title).font(.system(size: 40, weight: .bold)).foregroundStyle(.black)
            ForEach(0..<9, id: \.self) { row in
                Rectangle().fill(Color.gray.opacity(0.45)).frame(width: row % 3 == 2 ? 200 : 340, height: 12)
            }
            Spacer()
        }
        .padding(38)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white)
    }
}

private struct LogoSample: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [.orange, .pink], startPoint: .top, endPoint: .bottom)
            Circle().stroke(.white, lineWidth: 46).padding(110)
            Circle().fill(.white).padding(205)
        }
    }
}

private struct SunsetSample: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x2C3E8F), Color(hex: 0xF27A54), Color(hex: 0xFFD27A)], startPoint: .top, endPoint: .bottom)
            Circle().fill(Color(hex: 0xFFF1C4)).frame(width: 150).offset(y: 50)
            Rectangle().fill(Color(hex: 0x1C2A55)).frame(height: 170).frame(maxHeight: .infinity, alignment: .bottom)
        }
    }
}
