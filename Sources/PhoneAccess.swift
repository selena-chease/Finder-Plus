import AppKit
import Combine
import Network
import SwiftUI
import SystemConfiguration

/// iPhone Access: turns the server on and off with the setting, and gives it
/// what it shows of the app.
@MainActor
final class PhoneAccess: ObservableObject {
    static let shared = PhoneAccess()

    enum Status: Equatable {
        case off, needsPassword, starting, on, failed(String)
    }

    @Published private(set) var status = Status.off
    /// The address by name, and by number for networks where names don't work.
    @Published private(set) var address: URL?
    @Published private(set) var numericAddress: URL?
    /// How many phones are unlocked now.
    @Published private(set) var openPhones = 0

    static let port: UInt16 = {
        let chosen = UserDefaults.standard.integer(forKey: "phoneAccessPort")
        return (1024...65_535).contains(chosen) ? UInt16(chosen) : 48_737
    }()

    private weak var store: AppStore?
    private var windows: [WeakWindow] = []
    private struct WeakWindow { weak var window: WindowState?; weak var screen: NSWindow? }
    private var openWindow: (() -> Void)?
    /// The next window shows the Sharing page.
    private var opensSharing = false

    private var watching: Set<AnyCancellable> = []
    private var server: PhoneServer?
    /// Keeps macOS from slowing down the app in the background, which is where it is when a phone asks.
    private var activity: NSObjectProtocol?
    private let gate = PhoneGate(keys: .standard)
    private let network = NWPathMonitor()
    /// The names and addresses the running server answers to.
    private var hosts: [String] = []
    private var run = UUID()
    private var icons: [String: Data] = [:]

    private init() {}

    // MARK: On and off

    func attach(store: AppStore, window: WindowState, openWindow: @escaping () -> Void) {
        windows.removeAll { $0.window == nil }
        if !windows.contains(where: { $0.window === window }) { windows.append(WeakWindow(window: window)) }
        self.openWindow = openWindow
        if opensSharing {
            opensSharing = false
            window.selection = .sharing
        }
        guard self.store == nil else { return }
        self.store = store
        gate.changed = { [weak self] in Task { @MainActor in self?.countPhones() } }
        store.$phoneAccess.removeDuplicates().combineLatest(ProtectionController.shared.$configured.removeDuplicates())
            .sink { [weak self] isOn, hasPassword in self?.apply(isOn: isOn, hasPassword: hasPassword) }
            .store(in: &watching)
        store.$appIcon.removeDuplicates().sink { [weak self] _ in self?.icons = [:] }.store(in: &watching)
        // Idle phones are locked by the clock, not by an event.
        Timer.publish(every: 60, on: .main, in: .common).autoconnect()
            .sink { [weak self] _ in self?.countPhones() }.store(in: &watching)
        // In another network the Mac has another address, which the certificate must name.
        network.pathUpdateHandler = { [weak self] _ in Task { @MainActor in self?.networkChanged() } }
        network.start(queue: .global(qos: .utility))
    }

    func detach(window: WindowState) {
        windows.removeAll { $0.window == nil || $0.window === window }
    }

    /// Which window on the screen shows what `window` holds.
    fileprivate func link(_ window: WindowState, to screen: NSWindow) {
        guard let index = windows.firstIndex(where: { $0.window === window }) else {
            return windows.append(WeakWindow(window: window, screen: screen))
        }
        windows[index].screen = screen
    }

    /// The window used last. One in the Dock counts too, a closed one doesn't.
    private var frontWindow: (state: WindowState, screen: NSWindow)? {
        let open = windows.compactMap { entry -> (state: WindowState, screen: NSWindow)? in
            guard let state = entry.window, let screen = entry.screen,
                  screen.isVisible || screen.isMiniaturized || NSApp.isHidden else { return nil }
            return (state, screen)
        }
        let order = NSApp.orderedWindows
        return open.min { (order.firstIndex(of: $0.screen) ?? .max) < (order.firstIndex(of: $1.screen) ?? .max) }
    }

    /// Shows the page where the shared folders are chosen.
    func showSharing() {
        if let (window, screen) = frontWindow {
            window.openInOwnTab(.sharing)
            if screen.isMiniaturized { screen.deminiaturize(nil) }
            screen.makeKeyAndOrderFront(nil)
        } else if let openWindow {
            opensSharing = true
            openWindow()
        }
    }

    private func apply(isOn: Bool, hasPassword: Bool) {
        guard isOn, hasPassword else {
            stop()
            gate.lockAll()
            status = isOn ? .needsPassword : .off
            return
        }
        start()
    }

    private func networkChanged() {
        guard server != nil || isFailed, Self.currentHosts() != hosts else { return }
        start()
    }

    private var isFailed: Bool { if case .failed = status { return true } else { return false } }

    /// Also after a failure.
    func restart() {
        guard let store else { return }
        apply(isOn: store.phoneAccess, hasPassword: ProtectionController.shared.configured)
    }

    private static func currentHosts() -> [String] {
        let name = (SCDynamicStoreCopyLocalHostName(nil) as String?).map { $0.lowercased() + ".local" }
        return [name].compactMap { $0 } + LocalAddress.current() + ["localhost"]
    }

    private func start() {
        stop()
        status = .starting
        let hosts = Self.currentHosts(), run = UUID(), port = Self.port
        self.hosts = hosts
        self.run = run
        do {
            let identity = try authority().identity(for: hosts)
            let router = PhoneRouter(gate: gate, hosts: Set(hosts.map { "\($0):\(port)" }), app: app)
            let server = try PhoneServer(port: port, identity: identity) { await router.respond(to: $0) }
            self.server = server
            // The Mac itself may still go to sleep.
            activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "iPhone Access")
            server.start { [weak self] result in
                Task { @MainActor in
                    guard let self, self.run == run else { return }
                    switch result {
                    case .success:
                        self.address = hosts.first { $0.hasSuffix(".local") }.flatMap { URL(string: "https://\($0):\(port)") }
                        self.numericAddress = hosts.first(where: LocalAddress.isPrivate).flatMap { URL(string: "https://\($0):\(port)") }
                        self.status = .on
                    case .failure(let error):
                        self.stop()
                        self.status = .failed(error as? NWError == .posix(.EADDRINUSE)
                            ? L("Another app, or a second copy of Finder Plus, uses port \(String(port)).") : error.localizedDescription)
                    }
                }
            }
        } catch {
            stop()
            status = .failed(error.localizedDescription)
        }
    }

    private func stop() {
        run = UUID()
        server?.stop()
        server = nil
        activity.map(ProcessInfo.processInfo.endActivity)
        activity = nil
        address = nil
        numericAddress = nil
    }

    func lockAll() { gate.lockAll() }

    private func countPhones() {
        let count = gate.count
        if openPhones != count { openPhones = count }
    }

    // MARK: Certificate

    private func authority() throws -> PhoneAuthority {
        guard let store else { throw ProtectionError.randomFailure }
        return try PhoneAuthority.load(from: store.supportDir.appendingPathComponent("iPhone Access/authority.json"), macName: ComputerInfo.displayName)
    }

    /// The certificate as a file, to be sent to the phone. It holds no secret.
    func certificateFile() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Finder Plus iPhone Access", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("Finder Plus.cer")
        try authority().certificate.write(to: file, options: .atomic)
        return file
    }

    // MARK: What the phone sees

    private var app: PhoneRouter.App {
        PhoneRouter.App(
            home: { await self.home() },
            scope: { await self.scope() },
            texts: { await self.texts() },
            asset: { await self.asset($0) },
            apps: { item in await Task.detached { Self.apps(for: item) }.value },
            open: { await self.open($0, with: $1) },
            reveal: { await self.reveal($0) })
    }

    private func home() async -> PhoneRouter.Home {
        guard let store else { return PhoneRouter.Home(sections: []) }
        let home = Self.home(of: store)
        guard store.phoneShares != nil else { return home }
        let scope = await scope()
        return await Task.detached { home.within(scope) }.value
    }

    /// A row of the sidebar that is a folder, a drive or a file.
    struct Place { let id: String; let name: String; let path: String; let symbol: String }

    /// The rows of the sidebar that are folders or files, under their own names. Also those removed from it.
    static func places(of store: AppStore) -> (favorites: [Place], locations: [Place], drives: [Place]) {
        func place(_ group: String, _ id: String, _ name: String, _ path: String, _ symbol: String) -> Place {
            Place(id: id, name: group == "favorites" ? name : store.sidebarLabel(group, id, default: name), path: path, symbol: symbol)
        }
        let homeFolder = FileManager.default.homeDirectoryForCurrentUser
        let favorites = store.folderBookmarks.map {
            place("favorites", "bookmark:" + $0.id.uuidString, $0.displayName, $0.path, symbol(URL(fileURLWithPath: $0.path)))
        }
        var locations = [place("locations", "home", homeFolder.displayName, homeFolder.path, "house")]
        if let cloud = store.iCloudDrive { locations.append(place("locations", "icloud", store.t("sidebar.iCloudDrive"), cloud.path, "cloud")) }
        locations += store.userFolders.map { place("locations", "user:" + $0.path, $0.displayName, $0.path, symbol($0)) }
        locations += store.customLocationPaths.map { place("locations", "custom:" + $0, URL(fileURLWithPath: $0).displayName, $0, "folder") }
        let drives = store.volumes.map { place("drives", "drive:" + $0.path, $0.displayName, $0.path, "drive") }
        return (favorites, locations, drives)
    }

    /// The first page of the phone: the sidebar in its own order, then what else was shared.
    static func home(of store: AppStore) -> PhoneRouter.Home {
        func rows(_ group: String, _ places: [Place]) -> [PhonePlace] {
            let shown = places.filter { !store.isSidebarHidden(group, $0.id) }
            return store.sidebarOrder(group, ids: shown.map(\.id)).compactMap { id in
                shown.first { $0.id == id }.map { PhonePlace(name: $0.name, path: $0.path, symbol: $0.symbol) }
            }
        }
        let places = places(of: store), shared = store.phoneShares == nil ? [] : PhoneSharing.paths(of: store)
        let favorites = store.showFavorites ? rows("favorites", places.favorites) : []
        let locations = rows("locations", places.locations)
        let drives = rows("drives", places.drives.filter { $0.path != "/" || shared.contains("/") })
        let listed = Set((favorites + locations + drives).map(\.path)), all = places.drives + places.locations + places.favorites
        let others = shared.filter { !listed.contains($0) }.map { path in
            let known = all.first { $0.path == path }, url = URL(fileURLWithPath: path)
            return PhonePlace(name: known?.name ?? url.displayName, path: path, symbol: known?.symbol ?? symbol(url))
        }
        return PhoneRouter.Home(sections: [
            .init(title: store.t("Favorites"), places: favorites),
            .init(title: store.t("sidebar.locations"), places: locations + others.filter { $0.symbol != "drive" }),
            .init(title: L("Drives"), places: drives + others.filter { $0.symbol == "drive" }),
        ].filter { !$0.places.isEmpty })
    }

    private static func symbol(_ url: URL) -> String {
        switch url.lastPathComponent {
        case "Desktop": return "desktop"
        case "Documents": return "document"
        case "Downloads": return "download"
        case "Pictures": return "photo"
        case "Movies": return "film"
        case "Music": return "music"
        default: return url.pathExtension.isEmpty ? "folder" : "document"
        }
    }

    private func scope() async -> PhoneScope {
        guard let store else { return PhoneScope(roots: [], denied: []) }
        let roots = PhoneSharing.roots(of: store), own = store.supportDir
        // A server that doesn't answer must not hold up the app.
        return await Task.detached { PhoneScope(roots: roots, denied: [own]) }.value
    }

    /// What is shared, without the app's own files.
    static func scope(of store: AppStore) -> PhoneScope {
        PhoneScope(roots: PhoneSharing.roots(of: store), denied: [store.supportDir])
    }

    private func texts() -> Data {
        let language = (AppLanguage(rawValue: store?.language ?? "system") ?? .system).localeIdentifier
        let accent = String(format: "#%06X", AccentPalette.shared.hex)
        let values: [String: Any] = ["language": language, "accent": accent, "mac": ComputerInfo.displayName, "texts": PhoneTexts.all]
        return (try? JSONSerialization.data(withJSONObject: values, options: .sortedKeys)) ?? Data("{}".utf8)
    }

    private func asset(_ name: String) -> (Data, String)? {
        if let size = ["app-icon-192.png": 192, "app-icon-512.png": 512][name] {
            if let known = icons[name] { return (known, "image/png") }
            let drawn = Self.icon(store.map { AppIconVariant.from($0.appIcon) } ?? .finderPlus, size: size)
            icons[name] = drawn
            return drawn.map { ($0, "image/png") }
        }
        return Self.webFolder.flatMap { Self.asset(name, in: $0) }
    }

    private static let webFolder = Bundle.main.url(forResource: "Web", withExtension: nil)
    nonisolated private static let types = [
        "index.html": "text/html; charset=utf-8", "app.js": "text/javascript; charset=utf-8", "sw.js": "text/javascript; charset=utf-8",
        "style.css": "text/css; charset=utf-8", "manifest.webmanifest": "application/manifest+json",
    ]

    /// Only the files listed above are ever read.
    nonisolated static func asset(_ name: String, in folder: URL) -> (Data, String)? {
        guard let type = types[name], let data = try? Data(contentsOf: folder.appendingPathComponent(name)) else { return nil }
        return (data, type)
    }

    /// The icon of the app for the Home Screen. Without transparency, which iOS shows in black.
    static func icon(_ variant: AppIconVariant, size: Int) -> Data? {
        let image = variant.image(size: size, edgeToEdge: true)
        guard let source = image.cgImage(forProposedRect: nil, context: nil, hints: nil), let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.draw(source, in: CGRect(x: 0, y: 0, width: size, height: size))
        return context.makeImage().flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }
    }

    // MARK: Opening on the Mac

    /// The apps macOS has for a document, the usual one first. Without terminals
    /// and the like: some of them run what they open.
    nonisolated static func apps(for url: URL) -> [PhoneApp] {
        let found = OpenWithApps.find(for: [url])
        let usual = found.preferred.map { [PhoneApp(id: $0.url.path, name: L("\($0.name) (default)"))] } ?? []
        return (usual + found.others.map { PhoneApp(id: $0.url.path, name: $0.name) }).filter { !runsFiles(Bundle(url: URL(fileURLWithPath: $0.id))) }
    }

    nonisolated static func runsFiles(_ app: Bundle?) -> Bool {
        guard let app, let id = app.bundleIdentifier?.lowercased() else { return true }
        let known = ["com.apple.terminal", "com.googlecode.iterm2", "com.apple.scripteditor2", "com.apple.automator", "com.mitchellh.ghostty", "dev.warp.warp-stable",
                     "net.kovidgoyal.kitty", "org.alacritty", "com.github.wez.wezterm", "co.zeit.hyper"]
        let types = app.object(forInfoDictionaryKey: "CFBundleDocumentTypes") as? [[String: Any]] ?? []
        return known.contains(id) || types.contains { ($0["CFBundleTypeRole"] as? String)?.lowercased() == "shell" }
    }

    private func open(_ url: URL, with app: PhoneApp?) async -> Bool {
        let configuration = NSWorkspace.OpenConfiguration()
        guard let app else {
            guard let usual = NSWorkspace.shared.urlForApplication(toOpen: url), !Self.runsFiles(Bundle(url: usual)) else { return false }
            return (try? await NSWorkspace.shared.open(url, configuration: configuration)) != nil
        }
        // Nobody may be at the Mac to answer a question.
        configuration.promptsUserIfNeeded = false
        return (try? await NSWorkspace.shared.open([url], withApplicationAt: URL(fileURLWithPath: app.id), configuration: configuration)) != nil
    }

    private func reveal(_ url: URL) async -> Bool {
        let isFolder = await Task.detached { url.isBrowsableDirectory }.value
        let folder = isFolder ? url : url.deletingLastPathComponent()
        NSApp.activate(ignoringOtherApps: true)
        if let (window, screen) = frontWindow {
            // In a tab of its own: what is on the Mac's screen stays open.
            window.openInNewTab(folder)
            if !isFolder { window.focusedBrowser.selectWhenListed(url) }
            if screen.isMiniaturized { screen.deminiaturize(nil) }
            screen.makeKeyAndOrderFront(nil)
            return true
        }
        guard let openWindow, let store else { return false }
        store.foldersForNewWindows.append(folder)
        openWindow()
        return true
    }
}

/// Tells iPhone Access which window on the screen belongs to a window's state.
struct PhoneWindowLink: NSViewRepresentable {
    let window: WindowState

    final class Probe: NSView {
        var moved: ((NSWindow) -> Void)?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { moved?(window) }
        }
    }

    func makeNSView(context: Context) -> Probe {
        let view = Probe()
        view.moved = { [weak window] screen in window.map { PhoneAccess.shared.link($0, to: screen) } }
        return view
    }

    func updateNSView(_ view: Probe, context: Context) {}
}

/// The texts of the web app, translated with those of the app.
enum PhoneTexts {
    static var all: [String: String] {
        [
            "password": L("Master password"),
            "unlock": L("Unlock"),
            "unlockHint": L("Enter the master password of Finder Plus to see the files of this Mac."),
            "lock": L("Lock"),
            "back": L("Back"),
            "close": L("Close"),
            "retry": L("Try Again"),
            "filter": L("Filter this folder"),
            "empty": L("This folder is empty"),
            "nothingShared": L("Nothing is shared. Choose drives and folders on the Mac, in Finder Plus under Tools → Sharing."),
            "noMatch": L("No matching items"),
            "view": L("View"),
            "list": L("List"),
            "icons": L("Icons"),
            "sortBy": L("Sort by"),
            "name": L("Name"),
            "date": L("Date Modified"),
            "size": L("Size"),
            "kind": L("Kind"),
            "openOnMac": L("Open on Mac"),
            "openWith": L("Open on Mac with…"),
            "noApps": L("No app on the Mac can open this file."),
            "copyToFiles": L("Copy to iPhone Files"),
            "copy": L("Copy"),
            "copied": L("Copied"),
            "cannotCopy": L("This file can’t be copied."),
            "showOnMac": L("Show in Finder Plus on Mac"),
            "opened": L("Opened on the Mac"),
            "shown": L("Shown on the Mac"),
            "share": L("Share…"),
            "shareReady": L("Ready. Tap to share."),
            "tooLarge": L("Files over 200 MB can’t be shared. Open this one on the Mac."),
            "offline": L("Your Mac can’t be reached. It must be awake, run Finder Plus, and be in the same network as this iPhone."),
            "cannotShow": L("This file can’t be shown on the iPhone."),
            "protected": L("This item is protected. Unlock it in Finder Plus on the Mac."),
            "pdfLocked": L("This PDF has a password of its own. Open it on the Mac."),
            "install": L("For a full-screen app, tap Share in Safari, then Add to Home Screen."),
            "previous": L("Previous"),
            "next": L("Next"),
            "more": L("More"),
        ]
    }
}
