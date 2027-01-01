import AppKit
import SwiftUI

/// Sends files with AirDrop, and opens the AirDrop screen chosen in Settings.
/// macOS lets no other app see the devices nearby, so its own sheet asks for the device.
@MainActor
enum AirDrop {
    /// Sends the files; without any, or if they can't be sent, opens the AirDrop screen.
    static func start(_ urls: [URL], in window: WindowState?) {
        if !deliver(urls, nil) { open(in: window) }
    }

    /// The page of Finder Plus, or the window of Finder if Settings says so or there is no window for the page.
    static func open(in window: WindowState?) {
        guard let window, window.store?.finderAirDrop == false else { return openFinderWindow() }
        window.closeSearch()
        window.selection = .airDrop
    }

    /// Files dropped on AirDrop in the sidebar: they wait on the page, or are sent at once without it.
    static func take(_ urls: [URL], in window: WindowState) {
        guard window.store?.finderAirDrop == false else { return start(urls, in: window) }
        if window.airDrop.add(urls) { open(in: window) }
    }

    // Finder owns this window; this app can only open it. Replaced in tests.
    static var openFinderWindow: () -> Void = {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app/Contents/Applications/AirDrop.app"))
    }

    /// Shows macOS's sheet for the files. False if there are none or AirDrop can't take them. Replaced in tests.
    static var deliver: ([URL], NSSharingServiceDelegate?) -> Bool = { urls, delegate in
        let files = urls.filter(\.isFileURL)
        guard !files.isEmpty, let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: files) else { return false }
        service.delegate = delegate
        service.perform(withItems: files)
        return true
    }

    /// Who can send to this Mac is chosen there.
    static func openSystemSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.AirDrop-Handoff-Settings.extension") { NSWorkspace.shared.open(url) }
    }
}

/// The files waiting on the AirDrop page of a window. They stay where they are on the disk.
@MainActor
final class AirDropTray: NSObject, ObservableObject, NSSharingServiceDelegate {
    enum Note: Equatable {
        case sent, missing, unavailable
        case failed(String)

        var isError: Bool { self != .sent }
        var text: String {
            switch self {
            case .sent: return L("Sent with AirDrop.")
            case .missing: return L("Files that are no longer there were taken off the list.")
            case .unavailable: return L("AirDrop can’t send these files. Check that Wi-Fi and Bluetooth are on.")
            case .failed(let reason): return reason
            }
        }
    }

    @Published private(set) var files: [URL] = []
    @Published private(set) var note: Note?

    @discardableResult
    func add(_ urls: [URL]) -> Bool {
        let listed = Set(files.map(\.standardizedFileURL.path))
        let new = FileShareTargets.files(urls).filter { !listed.contains($0.standardizedFileURL.path) }
        note = nil
        files += new
        return urls.contains(where: \.isFileURL)
    }

    func remove(_ url: URL) {
        files.removeAll { $0 == url }
        note = nil
    }

    func clear() {
        files = []
        note = nil
    }

    func send() {
        let there = files.filter(FileOps.itemExists)
        guard there.count == files.count else {
            // Shown before anything is sent, so that nobody thinks the missing files went too.
            files = there
            note = .missing
            return
        }
        note = AirDrop.deliver(files, self) ? nil : .unavailable
    }

    /// Files added while the others were being sent stay.
    func finished(_ items: [Any]) {
        let sent = Set(items.compactMap { ($0 as? URL)?.standardizedFileURL.path })
        files.removeAll { sent.contains($0.standardizedFileURL.path) }
        note = .sent
    }

    func failed(_ error: Error) {
        // Cancel in the sheet is no failure; the files stay for another try.
        let cancelled = (error as NSError).domain == NSCocoaErrorDomain && (error as NSError).code == NSUserCancelledError
        note = cancelled ? nil : .failed(error.localizedDescription)
    }

    nonisolated func sharingService(_ sharingService: NSSharingService, didShareItems items: [Any]) {
        MainActor.assumeIsolated { finished(items) }
    }

    nonisolated func sharingService(_ sharingService: NSSharingService, didFailToShareItems items: [Any], error: Error) {
        MainActor.assumeIsolated { failed(error) }
    }

    nonisolated func sharingService(_ sharingService: NSSharingService, sourceWindowForShareItems items: [Any],
                                    sharingContentScope: UnsafeMutablePointer<NSSharingService.SharingContentScope>) -> NSWindow? {
        MainActor.assumeIsolated { NSApp.keyWindow ?? NSApp.mainWindow }
    }
}

/// A file that came with AirDrop.
struct AirDropArrival: Identifiable, Equatable, Sendable {
    let url: URL
    let date: Date
    let isFolder: Bool
    var id: URL { url }

    /// What macOS writes on files that AirDrop saved, in place of the name of an app.
    static let agent = "sharingd"

    /// Where macOS saves them, also when another folder is chosen for Downloads in Settings.
    static var folder: URL {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
    }

    /// The latest first. Only the folder itself: AirDrop saves nothing deeper.
    static func recent(in folder: URL, limit: Int = 20) -> [AirDropArrival] {
        let keys: Set<URLResourceKey> = [.quarantinePropertiesKey, .addedToDirectoryDateKey, .creationDateKey, .isDirectoryKey, .isPackageKey]
        let items = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)) ?? []
        let arrivals = items.compactMap { url -> AirDropArrival? in
            guard let values = try? url.resourceValues(forKeys: keys),
                  values.quarantineProperties?[kLSQuarantineAgentNameKey as String] as? String == agent else { return nil }
            return AirDropArrival(url: url, date: values.addedToDirectoryDate ?? values.creationDate ?? .distantPast,
                                  isFolder: values.isDirectory == true && values.isPackage != true)
        }
        return Array(arrivals.sorted { $0.date > $1.date }.prefix(limit))
    }
}

/// The AirDrop page: files to send on top, the ones that came below.
struct AirDropView: View {
    @ObservedObject var tray: AirDropTray
    @EnvironmentObject var window: WindowState
    @State private var arrivals: [AirDropArrival] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                dropArea
                if let note = tray.note {
                    Label { Text(verbatim: note.text) } icon: {
                        Image(systemName: note.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.readable(note.isError ? Theme.orange : Theme.green))
                }
                if !tray.files.isEmpty { waiting }
                received
            }
            .padding(22)
        }
        .background(Theme.windowBG)
        .task { await watchArrivals() }
    }

    private var header: some View {
        ToolPageHeader(
            title: "AirDrop",
            subtitle: "Send files to devices nearby. macOS asks for the device when you click Send.",
            trailing: AnyView(
                HStack(spacing: 8) {
                    FileOSPillButton(title: "AirDrop Settings", symbol: "gearshape") { AirDrop.openSystemSettings() }
                        .help("Choose who can send files to this Mac, in System Settings")
                    FileOSPillButton(title: "Finder’s AirDrop", symbol: "macwindow") { AirDrop.openFinderWindow() }
                        .help("Open the AirDrop window of Finder")
                }
            )
        )
    }

    private var dropArea: some View {
        VStack(spacing: 12) {
            AirDropIcon()
                .foregroundStyle(Theme.accentText)
                .frame(width: 64, height: 64)
                .accessibilityHidden(true)
            Text("Drop files here to send them")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.text)
            FileOSPillButton(title: "Choose…", symbol: "plus", action: choose)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
        .background(RoundedRectangle(cornerRadius: Theme.cardRadius).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius)
            .strokeBorder(Theme.stroke, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
        .contentShape(Rectangle())
        .takesFiles { tray.add($0) }
    }

    private var waiting: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                SectionHeader(title: "Ready to Send", count: tray.files.count)
                FileOSPillButton(title: "Clear") { tray.clear() }
                FileOSPillButton(title: "Send…", symbol: "paperplane.fill", prominent: true) { tray.send() }
            }
            LazyVStack(spacing: 0) {
                ForEach(tray.files, id: \.self) { url in
                    TrayFileRow(url: url, detail: (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath) {
                        FileOSPillButton(title: "Remove", symbol: "xmark", iconOnly: true) { tray.remove(url) }
                    }
                }
            }
            .padding(.vertical, 4)
            .fileOSCard()
        }
    }

    private var received: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Received", count: arrivals.isEmpty ? nil : arrivals.count)
            if arrivals.isEmpty {
                Text("Files you receive with AirDrop are saved in Downloads and appear here.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondary)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(arrivals) { item in
                        TrayFileRow(url: item.url, detail: item.date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: L10n.locale))) {
                            FileOSPillButton(title: "Show in Folder", symbol: "folder", iconOnly: true) {
                                window.showInFolder(item.url, isFolder: false)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) { open(item) }
                        .accessibilityAction(named: Text("Open")) { open(item) }
                        .contextMenu {
                            Button("Open") { open(item) }
                            Button("Show in Folder") { window.showInFolder(item.url, isFolder: false) }
                        }
                    }
                }
                .padding(.vertical, 4)
                .fileOSCard()
            }
        }
    }

    private func open(_ item: AirDropArrival) {
        if item.isFolder { window.openFolder(item.url) } else { window.openFile(item.url) }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK { tray.add(panel.urls) }
    }

    /// Lists what came, and again whenever Downloads changes while the page is open.
    private func watchArrivals() async {
        let folder = AirDropArrival.folder
        var seen: Date?
        while !Task.isCancelled {
            let last = seen
            let (changed, found) = await Task.detached(priority: .utility) { () -> (Date?, [AirDropArrival]?) in
                let changed = (try? FileManager.default.attributesOfItem(atPath: folder.path))?[.modificationDate] as? Date
                return (changed, changed != last || last == nil ? AirDropArrival.recent(in: folder) : nil)
            }.value
            if Task.isCancelled { return }
            if let found, found != arrivals { arrivals = found }
            seen = changed
            try? await Task.sleep(for: .seconds(2))
        }
    }
}

/// A file on the AirDrop page or in the Drop Area.
struct TrayFileRow<Trailing: View>: View {
    let url: URL
    let detail: String
    /// For a file that is gone; its buttons stay as they are.
    var dimmed = false
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            AsyncFileIcon(url: url, size: 28).frame(width: 28, height: 28).accessibilityHidden(true)
                .opacity(dimmed ? 0.55 : 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: url.labelName)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Theme.text)
                Text(verbatim: detail)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.secondary)
            }
            .lineLimit(1)
            .truncationMode(.middle)
            .opacity(dimmed ? 0.55 : 1)
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }
}
