import Foundation
import Combine
import AppKit
import SwiftUI

struct FolderBookmark: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var path: String

    /// The saved name, unless it is just macOS's own name for the folder, which
    /// is shown in the app's current language.
    var displayName: String {
        SystemFolderNames.isStandardName(name, forPath: path) ? URL(fileURLWithPath: path).displayName : name
    }
}

enum WorkspaceResourceKind: String, Codable, CaseIterable {
    case note, webpage
}

struct WorkspaceResource: Identifiable, Codable, Hashable {
    var id = UUID()
    var kind: WorkspaceResourceKind
    var title: String
    var value: String
    var details: String? = nil
    var added = Date()
}

struct Workspace: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var paths: [String] = []
    var note: String = ""
    var cover: String = "Purple"
    // Optional on disk so older stores decode without data loss.
    var resources: [WorkspaceResource]? = nil
    var content: [WorkspaceResource] {
        get { resources ?? [] }
        set { resources = newValue }
    }
    /// Whether deleting it loses something written here. Its files stay on disk.
    var holdsWriting: Bool {
        !content.isEmpty || !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

struct NetworkServer: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var address: String
    var username: String = ""
    var mountPath: String?
    // Transient indicator that the on-disk record must be rewritten.
    private(set) var needsCredentialCleanup = false

    enum CodingKeys: String, CodingKey { case id, name, address, username, mountPath }

    init(name: String, address: String, username: String = "") {
        self.name = name
        self.address = NetworkEndpoint.sanitizedAddress(address)
        self.username = username
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        let raw = try c.decode(String.self, forKey: .address)
        address = NetworkEndpoint.sanitizedAddress(raw)
        needsCredentialCleanup = address != raw
        username = try c.decodeIfPresent(String.self, forKey: .username) ?? ""
        mountPath = try c.decodeIfPresent(String.self, forKey: .mountPath)
        if needsCredentialCleanup {
            if name == raw { name = NetworkEndpoint(address)?.host ?? L("Server") }
            mountPath = nil
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name == address ? NetworkEndpoint.sanitizedAddress(name) : name, forKey: .name)
        try c.encode(NetworkEndpoint.sanitizedAddress(address), forKey: .address)
        try c.encode(username, forKey: .username)
        try c.encodeIfPresent(mountPath, forKey: .mountPath)
    }
}

struct PersistedTab: Codable, Hashable {
    var path: String
    var pinned: Bool = false
    var title: String?
    var color: String?
    // Optional so sessions saved by older builds still decode.
    var paneLayout: String?
    var panePaths: [String]?
    var focusedPaneIndex: Int?
    var tagName: String? = nil
    var showsComputer: Bool? = nil
    /// The same for the panes in `panePaths`.
    var panesShowComputer: [Bool]? = nil
    /// The pane that shows the tag.
    var tagPane: Int? = nil
    /// A page over the panes, as `SidebarItem.pageID`.
    var page: String? = nil
    /// The folder of the Tidy page.
    var tidyPath: String? = nil
}

struct SavedLayout: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var layoutMode: String
    var paths: [String]
    /// The panes at the computer page, as indices of `paths`.
    var computerPanes: [Int]? = nil
    /// A tag shown in one of the panes, and which one.
    var tagName: String? = nil
    var tagPane: Int? = nil
}

struct PersistedState: Codable {
    var folderBookmarks: [FolderBookmark] = []
    var collections: [FileCollection]?
    var workspaces: [Workspace] = []
    var networkServers: [NetworkServer] = []
    var pinnedFolders: [String] = []
    var recentPaths: [String] = []
    var collapsedHomeSections: [String]?
    var lastFolder: String?
    var openLastFolderOnLaunch: Bool?
    var iconDensity: String?
    var iconSpacing: Int?
    var filePreviewStyle: String?
    var appearance: String?
    var darkBackground: String?
    var lightBackground: String?
    var themeAccent: UInt32?
    var systemAccent: Bool?
    var folderIconStyle: String?
    var customLocationPaths: [String]?
    var sidebarGroupOrders: [String: [String]]?
    var tagSeedPaths: [String]?
    var tagColors: [String: Int]?
    var deletedTags: [String]?
    var createdTags: [String]?
    var tabBarPosition: String?
    var tabStyle: String?
    var restoreTabs: Bool?
    var newPaneLocation: String?
    var newTabLocation: String?
    var newWindowLocation: String?
    var newWindowFolder: String?
    var showPreviewByDefault: Bool?
    var nativeQuickPreview: Bool?
    var finderInfoWindow: Bool?
    var finderAirDrop: Bool?
    var showItemCards: Bool?
    var showFolderInfoButton: Bool?
    var showFolderSizes: Bool?
    var detectIPhone: Bool?
    var openShelfAtNotch: Bool?
    var searchViews: [String: String]?
    var fullDiskAccessDeclined: Bool?
    var showSidebarShelf: Bool?
    var showWorkspaces: Bool?
    var showCollections: Bool?
    var showFavorites: Bool?
    var showNetwork: Bool?
    var showAirDrop: Bool?
    var persistedTabs: [PersistedTab]?
    var activeTabIndex: Int?
    var enabledWidgets: [String]?
    var homeNote: String?
    var countdown: Countdown?
    var editorApp: String?
    var terminalApp: String?
    var runScriptsOnOpen: Bool?
    var downloadsFolder: String?
    var phoneCopies: [String: String]?
    var convertPhoneHEIC: Bool?
    var clockCities: [String]?
    var savedLayouts: [SavedLayout]?
    var homeWallpaperPath: String?
    var photoFrameFolder: String?
    var customAgentProjects: [String]?
    var hiddenSidebarItems: [String]?
    var sidebarLabels: [String: String]?
    var sidebarIcons: [String: String]?
    var language: String?
    var appIcon: String?
    var weatherCity: WeatherCity?
    var syncAutomations: [SyncAutomation]?
    var iCloudSync: Bool?
    var phoneAccess: Bool?
    var phoneShares: [PhoneShare]?
}

@MainActor
final class AppStore: ObservableObject {
    @Published var folderBookmarks: [FolderBookmark] = [] { didSet { save() } }
    @Published var collections: [FileCollection] = [] { didSet { save() } }
    @Published var workspaces: [Workspace] = [] { didSet { save() } }
    @Published var networkServers: [NetworkServer] = [] { didSet { save() } }
    @Published var pinnedFolders: [String] = [] { didSet { save() } }
    @Published var recentPaths: [String] = [] { didSet { save() } }
    @Published var collapsedHomeSections: Set<String> = [] { didSet { save() } }
    @Published var lastFolder: String? { didSet { save() } }
    @Published var openLastFolderOnLaunch = false { didSet { save() } }
    @Published var iconDensity = "medium" { didSet { save() } }
    /// Step of the space between items in icon view, an index into `iconSpacings`.
    @Published var iconSpacing = AppStore.defaultIconSpacing { didSet { save() } }
    /// How files look in icon view.
    @Published var filePreviewStyle = FilePreviewStyle.filled { didSet { save() } }
    @Published var appearance = "dark" { didSet { save(); applyAppearance() } }
    @Published var darkBackground = DarkWindowBackground.finder {
        didSet { WindowBackgroundPalette.shared.dark = darkBackground; save() }
    }
    @Published var lightBackground = LightWindowBackground.finder {
        didSet { WindowBackgroundPalette.shared.light = lightBackground; save() }
    }
    /// The accent color follows macOS, and `themeAccent` waits until it is turned off.
    @Published var systemAccent = true { didSet { applyAccent(); save() } }
    @Published var themeAccent: UInt32 = Theme.defaultAccent { didSet { applyAccent(); save() } }
    @Published var folderIconStyle = FolderIconStyle.glass {
        didSet { FolderIconSettings.shared.style = folderIconStyle; save() }
    }
    @Published var customLocationPaths: [String] = [] { didSet { save() } }
    @Published var sidebarGroupOrders: [String: [String]] = [:] {
        didSet { save(); if sidebarGroupOrders["tags"] != oldValue["tags"] { syncTags() } }
    }
    @Published var tagSeedPaths: [String] = [] { didSet { save() } }
    /// The colour of each tag, chosen here, as 0xRRGGBB. Finder's own tag
    /// colours are not read or changed.
    @Published var tagColors: [String: Int] = [:] { didSet { save(); syncTags() } }
    /// Tags deleted here, kept out of the lists even if Finder still names them.
    @Published var deletedTags: [String] = [] { didSet { save(); syncTags() } }
    /// Tags made here, listed even while no file carries them.
    @Published var createdTags: [String] = [] { didSet { save(); syncTags() } }
    @Published var tabBarPosition = "top" { didSet { save() } }
    @Published var tabStyle = TabStyle.glass { didSet { save() } }
    @Published var restoreTabs = true { didSet { save() } }
    /// What the panes added by splitting a tab show.
    @Published var newPaneLocation = NewPaneLocation.tab { didSet { save() } }
    /// What a new tab opens with.
    @Published var newTabLocation = NewTabLocation.duplicate { didSet { save() } }
    /// What a new window opens with.
    @Published var newWindowLocation = NewWindowLocation.home { didSet { save() } }
    /// The folder for new windows, used when `newWindowLocation` is `.folder`.
    @Published var newWindowFolder: String? { didSet { save() } }
    /// Set by the first window, the only one that opens the last folder.
    var hasOpenedWindow = false
    /// Folders chosen with Open in > New Window. Each window that opens takes the first one.
    var foldersForNewWindows: [URL] = []
    @Published var showPreviewByDefault = false { didSet { save() } }
    /// Space bar preview: macOS Quick Look when true, the built-in Peek otherwise.
    @Published var nativeQuickPreview = false { didSet { save() } }
    /// Get Info opens Finder's own window instead of the one in the app.
    @Published var finderInfoWindow = false { didSet { save() } }
    /// AirDrop opens Finder's window rather than the page of Finder Plus.
    @Published var finderAirDrop = false { didSet { save() } }
    /// The card (background and border) drawn around each file and folder in icon view.
    @Published var showItemCards = true { didSet { save() } }
    /// The info button on folder icons in icon view.
    @Published var showFolderInfoButton = true { didSet { save() } }
    /// Off, folders show how many items they have, and nothing looks through them for their size.
    @Published var showFolderSizes = true { didSet { FolderStats.shared.measuresSizes = showFolderSizes; save() } }
    /// Off, the app doesn't look for a connected iPhone.
    @Published var detectIPhone = true { didSet { save() } }
    /// The Drop Shelf opens when the pointer is moved to the notch. Off until asked for.
    @Published var openShelfAtNotch = false { didSet { save() } }
    /// Views chosen for kinds of search results, where not the default one.
    @Published private(set) var searchViews: [String: String] = [:] { didSet { save() } }
    /// The user chose "Not Now" on the first-start Full Disk Access screen.
    @Published var fullDiskAccessDeclined = false { didSet { save() } }
    /// The Drop Shelf area at the top of the sidebar.
    @Published var showSidebarShelf = true { didSet { save() } }
    @Published var showWorkspaces = true { didSet { save() } }
    @Published var showCollections = true { didSet { save() } }
    @Published var showFavorites = true { didSet { save() } }
    @Published var showNetwork = true {
        didSet {
            save()
            if !showNetwork { BonjourBrowser.shared.stop() }
        }
    }
    /// The AirDrop row under Locations. Removing the row turns this off.
    @Published var showAirDrop = true { didSet { save() } }
    @Published var persistedTabs: [PersistedTab] = [] { didSet { save() } }
    @Published var activeTabIndex: Int? { didSet { save() } }
    @Published var enabledWidgets = HomeWidgets.defaults { didSet { save() } }
    /// The text of the Quick Note widget.
    @Published var homeNote = "" { didSet { save() } }
    /// The day the Countdown widget counts to.
    @Published var countdown: Countdown? { didSet { save() } }
    @Published var editorApp: String? { didSet { save() } }
    @Published var terminalApp: String? { didSet { ScriptRunner.preferredTerminal = terminalApp; save() } }
    /// Opening a shell script runs it; otherwise it opens in the editor.
    @Published var runScriptsOnOpen = true { didSet { ScriptRunner.runsOnOpen = runScriptsOnOpen; save() } }
    @Published var downloadsFolder: String? { didSet { save() } }
    @Published var phoneCopies: [String: String] = [:] { didSet { save() } }
    /// Photos copied from a phone are saved as JPG instead of HEIC.
    @Published var convertPhoneHEIC = false { didSet { save() } }
    @Published var clockCities = ["Asia/Tokyo", "Europe/London", "Europe/Paris"] { didSet { save() } }
    @Published var weatherCity: WeatherCity = WeatherCity.presets[0] { didSet { save() } }
    @Published var savedLayouts: [SavedLayout] = [] { didSet { save() } }
    @Published var homeWallpaperPath: String? = "aurora" { didSet { save() } }
    @Published var photoFrameFolder: String? { didSet { save() } }
    @Published var customAgentProjects: [String] = [] { didSet { save() } }
    @Published var syncAutomations: [SyncAutomation] = [] { didSet { save() } }
    /// Sidebar rows removed by the user, as "group/id". Restorable per group.
    @Published var hiddenSidebarItems: [String] = [] {
        didSet { save(); if hiddenTags != Self.hiddenTags(in: oldValue) { syncTags() } }
    }
    /// Custom sidebar names for rows without a name of their own, by "group/id".
    @Published var sidebarLabels: [String: String] = [:] { didSet { save() } }
    /// Icons chosen for rows of Locations and Drives, by "group/id".
    @Published var sidebarIcons: [String: String] = [:] { didSet { save() } }
    @Published var language = "system" { didSet { L10n.setActive(language: language); save() } }
    @Published var appIcon = AppIconVariant.finderPlus.rawValue {
        didSet {
            save()
            // Whoever loads the settings applies the icon after them.
            if !isLoading { applyAppIcon() }
        }
    }

    /// An iPhone in the same network can browse the files, after the master password. Off until asked for.
    @Published var phoneAccess = false { didSet { save() } }
    /// What was chosen on the Sharing page. Nil until then: everything in the sidebar.
    @Published var phoneShares: [PhoneShare]? { didSet { save() } }
    /// The page Settings shows when it opens.
    @Published var requestedSettings: SettingsSection?
    /// Shares favorites, workspaces, layouts, the appearance and the Home page through iCloud Drive.
    @Published var iCloudSync = false {
        didSet {
            save()
            if !isLoading { cloud.set(on: iCloudSync) }
        }
    }
    private(set) lazy var cloud = CloudSync(store: self, support: supportDir, drive: cloudDrive, home: home)
    private let cloudDrive: URL, home: String

    // Transient hints shown in the sidebar (not persisted)
    @Published var freeableHint: Int64?
    @Published var packageCountHint: Int?
    @Published private(set) var cachedVolumes: [URL] = []
    /// Those of them that are drives of this Mac, and not a server's.
    private(set) var localVolumes: Set<String> = []
    /// What tells a drive from another one at the same path, where macOS knows it.
    @Published private(set) var volumeIDs: [String: String] = [:]
    /// The paths of the drives that can be ejected.
    @Published private(set) var ejectableVolumes: Set<String> = []
    /// Goes up whenever the drives were looked up, also when they are still the same.
    @Published private(set) var volumeScans = 0
    /// The standard user folders, listed under Locations.
    @Published private(set) var userFolders: [URL] = AppStore.standardFolders
    @Published private(set) var cachedICloudDrive: URL?
    @Published private(set) var appIconImage = NSImage()
    /// The one `appIconImage` shows.
    private var drawnIcon: AppIconVariant?

    private var saveWorkItem: DispatchWorkItem?
    private let saveQueue = DispatchQueue(label: "com.kristof.finderplus.store.save", qos: .utility)

    let supportDir: URL

    private static func defaultSupportDir() -> URL {
        let fm = FileManager.default
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let base = appSupport.appendingPathComponent("Finder Plus", isDirectory: true)
        try? fm.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    private var saveURL: URL { supportDir.appendingPathComponent("store.json") }
    private var isLoading = false

    /// The folders are only given by tests, to stand in for two Macs.
    init(support: URL? = nil, cloudDrive: URL? = nil, home: String? = nil) {
        supportDir = support ?? Self.defaultSupportDir()
        self.cloudDrive = cloudDrive ?? CloudFile.iCloudDrive
        self.home = home ?? FileManager.default.homeDirectoryForCurrentUser.path
        ScriptRunner.editor = { [weak self] in self?.scriptEditor }
        isLoading = true
        let data = try? Data(contentsOf: saveURL)
        let decoded = data.flatMap { try? JSONDecoder().decode(PersistedState.self, from: $0) }
        if let data, decoded == nil, !data.isEmpty {
            // The next save would replace an unreadable store with defaults.
            // Keep a copy so bookmarks, workspaces and notes can be recovered.
            let stamp = Int(Date().timeIntervalSince1970)
            try? data.write(to: supportDir.appendingPathComponent("store.corrupt-\(stamp).json"), options: .atomic)
        }
        if let decoded { apply(decoded) }
        L10n.setActive(language: language)
        applyAccent()
        isLoading = false
        syncTags()
        if networkServers.contains(where: \.needsCredentialCleanup) { save(immediately: true) }
        applyAppIcon()
        refreshSystemLocations()
        cloud.set(on: iCloudSync, atLaunch: true)
        NotificationCenter.default.addObserver(forName: NSColor.systemColorsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.applyAccent() }
        }
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refreshSystemLocations() }
        }
        nc.addObserver(forName: NSWorkspace.didUnmountNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refreshSystemLocations() }
        }
        nc.addObserver(forName: NSWorkspace.didRenameVolumeNotification, object: nil, queue: .main) { [weak self] note in
            let old = note.userInfo?["NSWorkspaceVolumeOldURLKey"] as? URL, new = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL
            Task { @MainActor in
                URL.forgetDriveNames()
                if let old, let new { self?.driveMoved(from: old, to: new) }
                self?.refreshSystemLocations()
            }
        }
    }

    /// Takes over saved values; anything missing gets its default.
    private func apply(_ state: PersistedState) {
        folderBookmarks = state.folderBookmarks
        collections = state.collections ?? (FileManager.default.fileExists(atPath: VaultDisk.url.path) ? [.original] : [])
        workspaces = state.workspaces
        networkServers = state.networkServers
        pinnedFolders = state.pinnedFolders
        recentPaths = state.recentPaths
        collapsedHomeSections = Set(state.collapsedHomeSections ?? [])
        lastFolder = state.lastFolder
        openLastFolderOnLaunch = state.openLastFolderOnLaunch ?? false
        iconDensity = state.iconDensity ?? "medium"
        iconSpacing = min(max(state.iconSpacing ?? Self.defaultIconSpacing, 0), Self.iconSpacings.count - 1)
        filePreviewStyle = state.filePreviewStyle.flatMap(FilePreviewStyle.init) ?? .filled
        appearance = state.appearance ?? "dark"
        darkBackground = state.darkBackground.flatMap(DarkWindowBackground.init) ?? .finder
        lightBackground = state.lightBackground.flatMap(LightWindowBackground.init) ?? .finder
        // Settings saved before the system color could be chosen keep the color they have.
        systemAccent = state.systemAccent ?? (state.themeAccent == nil)
        themeAccent = (state.themeAccent ?? Theme.defaultAccent) & 0xFFFFFF
        folderIconStyle = state.folderIconStyle.flatMap(FolderIconStyle.init) ?? .glass
        customLocationPaths = state.customLocationPaths ?? []
        sidebarGroupOrders = state.sidebarGroupOrders ?? [:]
        tagSeedPaths = state.tagSeedPaths ?? []
        tagColors = state.tagColors ?? [:]
        deletedTags = state.deletedTags ?? []
        createdTags = state.createdTags ?? []
        tabBarPosition = state.tabBarPosition == "side" ? "side" : "top"
        tabStyle = state.tabStyle.flatMap(TabStyle.init) ?? .glass
        restoreTabs = state.restoreTabs ?? true
        newPaneLocation = state.newPaneLocation.flatMap(NewPaneLocation.init) ?? .tab
        newTabLocation = state.newTabLocation.flatMap(NewTabLocation.init) ?? .duplicate
        newWindowLocation = state.newWindowLocation.flatMap(NewWindowLocation.init) ?? .home
        newWindowFolder = state.newWindowFolder
        showPreviewByDefault = state.showPreviewByDefault ?? false
        nativeQuickPreview = state.nativeQuickPreview ?? false
        finderInfoWindow = state.finderInfoWindow ?? false
        finderAirDrop = state.finderAirDrop ?? false
        showItemCards = state.showItemCards ?? true
        showFolderInfoButton = state.showFolderInfoButton ?? true
        showFolderSizes = state.showFolderSizes ?? true
        detectIPhone = state.detectIPhone ?? true
        openShelfAtNotch = state.openShelfAtNotch ?? false
        searchViews = state.searchViews ?? [:]
        fullDiskAccessDeclined = state.fullDiskAccessDeclined ?? false
        showSidebarShelf = state.showSidebarShelf ?? true
        showWorkspaces = state.showWorkspaces ?? true
        showCollections = state.showCollections ?? true
        showFavorites = state.showFavorites ?? true
        showNetwork = state.showNetwork ?? true
        showAirDrop = state.showAirDrop ?? true
        persistedTabs = state.persistedTabs ?? []
        activeTabIndex = state.activeTabIndex
        enabledWidgets = state.enabledWidgets ?? HomeWidgets.defaults
        homeNote = state.homeNote ?? ""
        countdown = state.countdown
        editorApp = state.editorApp
        terminalApp = state.terminalApp
        runScriptsOnOpen = state.runScriptsOnOpen ?? true
        downloadsFolder = state.downloadsFolder
        phoneCopies = state.phoneCopies ?? [:]
        convertPhoneHEIC = state.convertPhoneHEIC ?? false
        clockCities = state.clockCities ?? ["Asia/Tokyo", "Europe/London", "Europe/Paris"]
        savedLayouts = state.savedLayouts ?? []
        homeWallpaperPath = state.homeWallpaperPath ?? "aurora"
        photoFrameFolder = state.photoFrameFolder
        customAgentProjects = state.customAgentProjects ?? []
        hiddenSidebarItems = state.hiddenSidebarItems ?? []
        sidebarLabels = state.sidebarLabels ?? [:]
        sidebarIcons = state.sidebarIcons ?? [:]
        removeAirDropFromLocations()
        language = state.language ?? "system"
        appIcon = state.appIcon ?? AppIconVariant.finderPlus.rawValue
        weatherCity = state.weatherCity ?? WeatherCity.presets[0]
        syncAutomations = state.syncAutomations ?? []
        iCloudSync = state.iCloudSync ?? false
        phoneAccess = state.phoneAccess ?? false
        phoneShares = state.phoneShares
    }

    /// AirDrop had a row with this name under Locations up to 1.4. What is left of
    /// it doesn't count for `airDropRow`, which the switch in Settings shows.
    private func removeAirDropFromLocations() {
        sidebarGroupOrders["locations"]?.removeAll { $0 == "airdrop" }
        hiddenSidebarItems.removeAll { $0 == "locations/airdrop" }
        sidebarLabels["locations/airdrop"] = nil
    }

    /// Puts every setting, the recents, the Home page and the sidebar back to how
    /// they were on first start. What the user made or collected stays, and so do
    /// the open tabs. A setting added later is reset unless it is listed here.
    func resetToDefaults() {
        let current = snapshot
        var state = PersistedState()
        state.folderBookmarks = current.folderBookmarks
        state.tagSeedPaths = current.tagSeedPaths
        state.tagColors = current.tagColors
        state.deletedTags = current.deletedTags
        // The order and the hidden rows go, but not the tags that were listed only for them.
        state.createdTags = createdTags + tagsKeptOnly(by: (sidebarGroupOrders["tags"] ?? []) + hiddenTags)
        state.networkServers = current.networkServers
        state.workspaces = current.workspaces
        state.collections = current.collections
        // Written or set up by hand, and gone for good otherwise.
        state.homeNote = current.homeNote
        state.syncAutomations = current.syncAutomations
        // Without it, turning iPhone Access on again would share more than before.
        state.phoneShares = current.phoneShares
        // Records rather than settings.
        state.phoneCopies = current.phoneCopies
        state.fullDiskAccessDeclined = current.fullDiskAccessDeclined
        state.persistedTabs = current.persistedTabs
        state.activeTabIndex = current.activeTabIndex
        isLoading = true
        apply(state)
        isLoading = false
        applyAppIcon()
        for key in ["spaceLensSunburst", "tagResultsViewMode", AllTagsViewMode.key,
                    AllTagsSort.key, AllTagsSort.descendingKey, GalleryPreviewSize.key, ColumnWidths.key] { UserDefaults.standard.removeObject(forKey: key) }
        ListColumns.files.reset()
        ListColumns.drives.reset()
        ListColumns.tagged.reset()
        save(immediately: true)
        // Off after a reset, so the other Macs keep their settings.
        cloud.set(on: iCloudSync)
    }

    /// A renamed drive has another path, and so does everything on it.
    let driveMoves = PassthroughSubject<(from: String, to: String), Never>()

    func driveMoved(from old: URL, to new: URL) {
        let old = old.standardizedFileURL.path, new = new.standardizedFileURL.path
        guard old != new, old != "/", new != "/" else { return }
        // Its row in the sidebar keeps its place, name, icon or removal.
        let from = "drive:" + old, to = "drive:" + new
        if let order = sidebarGroupOrders["drives"], order.contains(from) {
            sidebarGroupOrders["drives"] = order.filter { $0 != to }.map { $0 == from ? to : $0 }
        }
        if isSidebarHidden("drives", from) { showSidebarItem("drives", from); hideSidebarItem("drives", to) }
        if let label = sidebarLabels["drives/" + from] { sidebarLabels["drives/" + from] = nil; sidebarLabels["drives/" + to] = label }
        if let icon = sidebarIcons["drives/" + from] { sidebarIcons["drives/" + from] = nil; sidebarIcons["drives/" + to] = icon }
        moveNote(from: old, to: new)
        driveMoves.send((old, new))
    }

    func refreshSystemLocations() {
        Task.detached(priority: .utility) {
            let vols = FileManager.default.mountedVolumeURLs(
                includingResourceValuesForKeys: [.volumeNameKey],
                options: [.skipHiddenVolumes]
            ) ?? []
            let cloudURL = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")
            let cloud = FileManager.default.fileExists(atPath: cloudURL.path) ? cloudURL : nil
            let folders = Self.standardFolders.filter { FileManager.default.fileExists(atPath: $0.path) }
            let ejectable = Set(vols.filter { (try? $0.resourceValues(forKeys: URLResourceValues.ejectKeys))?.canEject == true }.map(\.path))
            let local = Set(vols.filter { (try? $0.resourceValues(forKeys: [.volumeIsLocalKey]))?.volumeIsLocal != false }.map(\.path))
            let ids = Dictionary(vols.compactMap { url in (try? url.resourceValues(forKeys: [.volumeUUIDStringKey]))?.volumeUUIDString.map { (url.path, $0) } },
                                 uniquingKeysWith: { first, _ in first })
            await MainActor.run {
                // First, so that no drive is listed with the identifier of another one.
                if self.volumeIDs != ids { self.volumeIDs = ids }
                self.cachedVolumes = vols
                if self.localVolumes != local { self.localVolumes = local }
                if self.ejectableVolumes != ejectable { self.ejectableVolumes = ejectable }
                self.volumeScans += 1
                if self.userFolders != folders { self.userFolders = folders }
                self.cachedICloudDrive = cloud
            }
        }
    }

    func flushState() { save(immediately: true) }

    /// Changes that came from another Mac: saved at once, and not reported as made here.
    func takeOver(_ change: () -> Void) {
        isLoading = true
        change()
        isLoading = false
        applyAppIcon()
        save(immediately: true)
    }

    private var snapshot: PersistedState {
        var state = PersistedState()
        state.folderBookmarks = folderBookmarks
        state.collections = collections
        state.workspaces = workspaces
        state.networkServers = networkServers
        state.pinnedFolders = pinnedFolders
        state.recentPaths = recentPaths
        state.collapsedHomeSections = collapsedHomeSections.sorted()
        state.lastFolder = lastFolder
        state.openLastFolderOnLaunch = openLastFolderOnLaunch
        state.iconDensity = iconDensity
        state.iconSpacing = iconSpacing
        state.filePreviewStyle = filePreviewStyle.rawValue
        state.appearance = appearance
        state.darkBackground = darkBackground.rawValue
        state.lightBackground = lightBackground.rawValue
        state.themeAccent = themeAccent
        state.systemAccent = systemAccent
        state.folderIconStyle = folderIconStyle.rawValue
        state.customLocationPaths = customLocationPaths
        state.sidebarGroupOrders = sidebarGroupOrders
        state.tagSeedPaths = tagSeedPaths
        state.tagColors = tagColors
        state.deletedTags = deletedTags
        state.createdTags = createdTags
        state.tabBarPosition = tabBarPosition
        state.tabStyle = tabStyle.rawValue
        state.restoreTabs = restoreTabs
        state.newPaneLocation = newPaneLocation.rawValue
        state.newTabLocation = newTabLocation.rawValue
        state.newWindowLocation = newWindowLocation.rawValue
        state.newWindowFolder = newWindowFolder
        state.showPreviewByDefault = showPreviewByDefault
        state.nativeQuickPreview = nativeQuickPreview
        state.finderInfoWindow = finderInfoWindow
        state.finderAirDrop = finderAirDrop
        state.showItemCards = showItemCards
        state.showFolderInfoButton = showFolderInfoButton
        state.showFolderSizes = showFolderSizes
        state.detectIPhone = detectIPhone
        state.openShelfAtNotch = openShelfAtNotch
        state.searchViews = searchViews
        state.fullDiskAccessDeclined = fullDiskAccessDeclined
        state.showSidebarShelf = showSidebarShelf
        state.showWorkspaces = showWorkspaces
        state.showCollections = showCollections
        state.showFavorites = showFavorites
        state.showNetwork = showNetwork
        state.showAirDrop = showAirDrop
        state.persistedTabs = persistedTabs
        state.activeTabIndex = activeTabIndex
        state.enabledWidgets = enabledWidgets
        state.homeNote = homeNote
        state.countdown = countdown
        state.editorApp = editorApp
        state.terminalApp = terminalApp
        state.runScriptsOnOpen = runScriptsOnOpen
        state.downloadsFolder = downloadsFolder
        state.phoneCopies = phoneCopies
        state.convertPhoneHEIC = convertPhoneHEIC
        state.clockCities = clockCities
        state.savedLayouts = savedLayouts
        state.homeWallpaperPath = homeWallpaperPath
        state.photoFrameFolder = photoFrameFolder
        state.customAgentProjects = customAgentProjects
        state.hiddenSidebarItems = hiddenSidebarItems
        state.sidebarLabels = sidebarLabels
        state.sidebarIcons = sidebarIcons
        state.language = language
        state.appIcon = appIcon
        state.weatherCity = weatherCity
        state.syncAutomations = syncAutomations
        state.iCloudSync = iCloudSync
        state.phoneAccess = phoneAccess
        state.phoneShares = phoneShares
        return state
    }

    private func save(immediately: Bool = false) {
        guard !isLoading else { return }
        let state = snapshot
        let url = saveURL
        saveWorkItem?.cancel()
        let work = DispatchWorkItem {
            if let data = try? JSONEncoder().encode(state) {
                try? data.write(to: url, options: .atomic)
            }
        }
        saveWorkItem = work
        if immediately { saveQueue.sync { work.perform() } }
        else {
            saveQueue.asyncAfter(deadline: .now() + 0.2, execute: work)
            cloud.storeChanged()
        }
    }

    func searchView(for kind: SearchResult.Kind) -> SearchViewMode {
        searchViews[kind.rawValue].flatMap(SearchViewMode.init) ?? kind.defaultView
    }

    func setSearchView(_ view: SearchViewMode, for kind: SearchResult.Kind) {
        searchViews[kind.rawValue] = view == kind.defaultView ? nil : view.rawValue
    }

    func addRecent(_ url: URL) {
        let path = url.path
        recentPaths.removeAll { $0 == path }
        recentPaths.insert(path, at: 0)
        if recentPaths.count > 40 { recentPaths.removeLast(recentPaths.count - 40) }
    }

    func isPinned(_ url: URL) -> Bool { pinnedFolders.contains(url.path) }

    func togglePin(_ url: URL) {
        if let idx = pinnedFolders.firstIndex(of: url.path) {
            pinnedFolders.remove(at: idx)
        } else {
            pinnedFolders.append(url.path)
        }
    }

    func isBookmarked(_ url: URL) -> Bool {
        folderBookmarks.contains { $0.path == url.standardizedFileURL.path }
    }

    func bookmarkFolder(_ url: URL) {
        guard url.isFileURL, !isBookmarked(url) else { return }
        folderBookmarks.append(FolderBookmark(name: url.displayName, path: url.standardizedFileURL.path))
    }

    func toggleBookmark(_ url: URL) {
        if isBookmarked(url) {
            folderBookmarks.removeAll { $0.path == url.standardizedFileURL.path }
        } else {
            bookmarkFolder(url)
        }
    }

    @discardableResult
    func addWorkspaceURL(_ url: URL, to id: UUID) -> Bool {
        guard let index = workspaces.firstIndex(where: { $0.id == id }) else { return false }
        if url.isFileURL {
            let path = url.standardizedFileURL.path
            guard !workspaces[index].paths.contains(path) else { return false }
            workspaces[index].paths.append(path)
        } else {
            guard ["http", "https"].contains(url.scheme?.lowercased() ?? ""), let host = url.host, !host.isEmpty,
                  !workspaces[index].content.contains(where: { $0.kind == .webpage && $0.value == url.absoluteString }) else { return false }
            workspaces[index].content.append(WorkspaceResource(kind: .webpage, title: host, value: url.absoluteString))
        }
        return true
    }

    /// macOS lists what is in /tmp as /private/tmp, but folders are shown and
    /// stored without that. The item itself may be gone, its folder is not.
    private static func shownPath(_ path: String) -> String {
        guard path.hasPrefix("/private/") else { return path }
        let url = URL(fileURLWithPath: path)
        return url.deletingLastPathComponent().standardizedFileURL.appendingPathComponent(url.lastPathComponent).path
    }

    /// Follows a rename or move: updates every stored path that is the item
    /// itself or lies inside it.
    func moveNote(from oldPath: String, to newPath: String) {
        let oldPath = Self.shownPath(oldPath), newPath = Self.shownPath(newPath)
        guard oldPath != newPath, !oldPath.isEmpty else { return }
        let prefix = oldPath.hasSuffix("/") ? oldPath : oldPath + "/"
        func moved(_ path: String) -> String? {
            if path == oldPath { return newPath }
            if path.hasPrefix(prefix) { return newPath + "/" + path.dropFirst(prefix.count) }
            return nil
        }
        func rebase(_ paths: [String]) -> [String]? {
            guard paths.contains(where: { moved($0) != nil }) else { return nil }
            return paths.map { moved($0) ?? $0 }
        }
        if let paths = rebase(customLocationPaths) { customLocationPaths = paths }
        if let shares = phoneShares, shares.contains(where: { moved($0.path) != nil }) {
            phoneShares = shares.map { share in
                guard let path = moved(share.path) else { return share }
                // A renamed drive isn't listed under its new name yet.
                return PhoneShare(path: path, volume: PhoneShare.drive(of: path).flatMap { volumeIDs[$0] ?? share.volume })
            }
        }
        // The row of an added location keeps its place, name and icon.
        func movedRow(_ id: String) -> String? {
            id.hasPrefix("custom:") ? moved(String(id.dropFirst(7))).map { "custom:" + $0 } : nil
        }
        if let order = sidebarGroupOrders["locations"] {
            let targets = Set(order.compactMap(movedRow))
            // The new path may still have a place from an earlier row.
            if !targets.isEmpty { sidebarGroupOrders["locations"] = order.filter { !targets.contains($0) }.map { movedRow($0) ?? $0 } }
        }
        let group = "locations/"
        func rekey(_ values: [String: String]) -> [String: String]? {
            let rows = values.compactMap { key, value in
                key.hasPrefix(group) ? movedRow(String(key.dropFirst(group.count))).map { (old: key, new: group + $0, value: value) } : nil
            }
            guard !rows.isEmpty else { return nil }
            var values = values
            for row in rows { values[row.old] = nil }
            for row in rows { values[row.new] = row.value }
            return values
        }
        if let labels = rekey(sidebarLabels) { sidebarLabels = labels }
        if let icons = rekey(sidebarIcons) { sidebarIcons = icons }
        if let paths = rebase(tagSeedPaths) { tagSeedPaths = paths }
        if let paths = rebase(pinnedFolders) { pinnedFolders = paths }
        if let paths = rebase(recentPaths) { recentPaths = paths }
        if folderBookmarks.contains(where: { moved($0.path) != nil }) {
            var bookmarks = folderBookmarks
            for index in bookmarks.indices {
                guard let target = moved(bookmarks[index].path) else { continue }
                // Only a bookmark of the renamed item itself takes the new name.
                if bookmarks[index].path == oldPath { bookmarks[index].name = URL(fileURLWithPath: target).displayName }
                bookmarks[index].path = target
            }
            folderBookmarks = bookmarks
        }
        if workspaces.contains(where: { rebase($0.paths) != nil }) {
            var updated = workspaces
            for index in updated.indices {
                if let paths = rebase(updated[index].paths) { updated[index].paths = paths }
            }
            workspaces = updated
        }
        let syncs = syncAutomations.map { sync in
            var sync = sync
            sync.source = moved(sync.source) ?? sync.source
            sync.target = moved(sync.target) ?? sync.target
            return sync
        }
        if syncs != syncAutomations { syncAutomations = syncs }
        let layouts = savedLayouts.map { layout in
            var layout = layout
            layout.paths = rebase(layout.paths) ?? layout.paths
            return layout
        }
        if layouts != savedLayouts { savedLayouts = layouts }
        let kept = collections.map { collection in
            var collection = collection
            collection.paths = collection.paths.map { rebase($0) ?? $0 }
            collection.itemOrder = collection.itemOrder.map { rebase($0) ?? $0 }
            collection.coverPath = collection.coverPath.map { moved($0) ?? $0 }
            return collection
        }
        if kept != collections { collections = kept }
        if let folder = downloadsFolder.flatMap(moved) { downloadsFolder = folder }
        if let folder = photoFrameFolder.flatMap(moved) { photoFrameFolder = folder }
        if let folder = newWindowFolder.flatMap(moved) { newWindowFolder = folder }
    }

    func updateCollection(_ id: UUID, _ change: (inout FileCollection) -> Void) {
        guard let index = collections.firstIndex(where: { $0.id == id }) else { return }
        var item = collections[index]
        change(&item)
        if item != collections[index] { collections[index] = item }
    }

    /// Adds files and folders to a memories collection; returns how many were new.
    @discardableResult
    func addToCollection(_ urls: [URL], id: UUID) -> Int {
        var added = 0
        updateCollection(id) { item in
            var paths = item.paths ?? []
            for url in urls where url.isFileURL {
                let path = url.standardizedFileURL.path
                if !paths.contains(path) { paths.append(path); added += 1 }
            }
            item.paths = paths
        }
        return added
    }

    private nonisolated static var standardFolders: [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return ["Downloads", "Desktop", "Pictures", "Music", "Documents"].map { home.appendingPathComponent($0) }
    }

    nonisolated static let airDropRow = "airdrop-page"

    /// The rows under Locations in their default order. The iPhone is listed only while it is connected.
    func locationRows(phoneConnected: Bool) -> [String] {
        var rows: [String] = []
        if showAirDrop { rows.append(Self.airDropRow) }
        rows.append("applications")
        if iCloudDrive != nil { rows.append("icloud") }
        rows.append(contentsOf: userFolders.map { "user:" + $0.path })
        if phoneConnected { rows.append("iphone") }
        rows.append("trash")
        rows.append(contentsOf: customLocationPaths.map { "custom:" + $0 })
        return rows
    }

    /// Whether a path is on a drive that is mounted now, from what macOS last
    /// reported. Asking the drive itself can hang when its server is gone.
    func isMounted(_ path: String) -> Bool {
        cachedVolumes.contains { $0.path != "/" && (path == $0.path || path.hasPrefix($0.path + "/")) }
    }

    /// Whether a saved server is connected at the place it was last seen at.
    /// That place is a path in /Volumes, which a drive plugged in later can get
    /// when it has the name of the server's share: the row then showed the
    /// drive as the server, and its Disconnect button ejected the drive.
    func isConnected(_ server: NetworkServer) -> Bool {
        guard let mount = server.mountPath, isMounted(mount) else { return false }
        return !cachedVolumes.contains { $0.path != "/" && (mount == $0.path || mount.hasPrefix($0.path + "/")) && localVolumes.contains($0.path) }
    }

    /// Whether a folder is the top folder of a mounted drive.
    func isDriveRoot(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        return path == "/" || cachedVolumes.contains { $0.standardizedFileURL.path == path }
    }

    /// The top folder of the drive a folder is on, from what macOS last reported.
    func driveRoot(of url: URL) -> URL {
        let path = url.standardizedFileURL.path
        return cachedVolumes.map(\.standardizedFileURL)
            .filter { $0.path != "/" && (path == $0.path || path.hasPrefix($0.path + "/")) }
            .max { $0.path.count < $1.path.count } ?? URL(fileURLWithPath: "/", isDirectory: true)
    }

    // MARK: Tags

    private func syncTags() {
        let catalog = FinderTagCatalog.shared
        catalog.onTagFound = { [weak self] name in self?.restoreTag(name) }
        // A tag any setting is kept for is listed, also while no file carries it.
        let kept = Set(createdTags).union(tagColors.keys).union(sidebarGroupOrders["tags"] ?? []).union(hiddenTags)
        catalog.configure(colors: tagColors, deleted: Set(deletedTags), kept: kept)
    }

    private static func hiddenTags(in items: [String]) -> [String] { items.filter { $0.hasPrefix("tags/") }.map { String($0.dropFirst(5)) } }
    /// Tags hidden from the sidebar.
    var hiddenTags: [String] { Self.hiddenTags(in: hiddenSidebarItems) }

    /// Those of `names` that nothing but the settings knows, each once.
    private func tagsKeptOnly(by names: [String]) -> [String] {
        var seen = Set(createdTags + deletedTags)
        return names.filter { !FinderTagCatalog.shared.finds($0) && seen.insert($0).inserted }
    }

    /// Before the user takes back a setting: the tag must not leave the lists with it.
    private func keepListed(_ names: [String]) {
        let names = tagsKeptOnly(by: names)
        if !names.isEmpty { createdTags += names }
    }

    /// Lists a new tag without putting it on any file.
    func createTag(_ name: String, color: Int?) {
        restoreTag(name)
        if !createdTags.contains(name) { createdTags.append(name) }
        setTagColor(name, color)
    }

    /// `hex` is 0xRRGGBB; nil clears the colour.
    func setTagColor(_ name: String, _ hex: Int?) {
        let value = hex.map { $0 & 0xFFFFFF }
        guard tagColors[name] != value else { return }
        if value == nil { keepListed([name]) }
        tagColors[name] = value
    }

    /// A deleted tag that is in use again is listed again.
    func restoreTag(_ name: String) {
        if deletedTags.contains(name) { deletedTags.removeAll { $0 == name } }
    }

    /// Settings kept per tag name follow a rename, or go away with the tag.
    func tagRenamed(_ old: String, to new: String?) {
        let color = tagColors[old]
        let wasHidden = isSidebarHidden("tags", old)
        if color != nil { tagColors[old] = nil }
        if wasHidden { hiddenSidebarItems.removeAll { $0 == "tags/" + old } }
        if !deletedTags.contains(old) { deletedTags.append(old) }
        if createdTags.contains(old) {
            createdTags.removeAll { $0 == old }
            if let new, !createdTags.contains(new) { createdTags.append(new) }
        }
        // A deleted tag stays in the filter of a sync: without it all files would be copied.
        if let new, syncAutomations.contains(where: { $0.filter.tags.contains(old) }) {
            syncAutomations = syncAutomations.map { sync in
                var sync = sync, seen = Set<String>()
                sync.filter.tags = sync.filter.tags.map { $0 == old ? new : $0 }.filter { seen.insert($0).inserted }
                return sync
            }
        }
        if let new {
            restoreTag(new)
            if let color, tagColors[new] == nil { tagColors[new] = color }
            if wasHidden { hideSidebarItem("tags", new) }
            if var order = sidebarGroupOrders["tags"], let index = order.firstIndex(of: old) {
                if order.contains(new) { order.remove(at: index) } else { order[index] = new }
                sidebarGroupOrders["tags"] = order
            }
        } else {
            sidebarGroupOrders["tags"]?.removeAll { $0 == old }
        }
    }

    // MARK: Sidebar rows the user removed or renamed

    func isSidebarHidden(_ group: String, _ id: String) -> Bool { hiddenSidebarItems.contains(group + "/" + id) }

    func hideSidebarItem(_ group: String, _ id: String) {
        if !isSidebarHidden(group, id) { hiddenSidebarItems.append(group + "/" + id) }
    }

    func showSidebarItem(_ group: String, _ id: String) {
        if group == "tags", isSidebarHidden(group, id) { keepListed([id]) }
        hiddenSidebarItems.removeAll { $0 == group + "/" + id }
    }

    func hiddenSidebarCount(_ group: String) -> Int {
        hiddenSidebarItems.filter { $0.hasPrefix(group + "/") }.count
    }

    func restoreHiddenSidebarItems(_ group: String) {
        if group == "tags" { keepListed(hiddenTags) }
        hiddenSidebarItems.removeAll { $0.hasPrefix(group + "/") }
    }

    /// What a page that fills a tab is called there and in the header.
    func title(of page: SidebarItem, tidying folder: URL? = nil) -> String? {
        switch page {
        case .smartDownloads: return L("Tidy \((folder ?? downloadsURL).displayName)")
        case .smartClean: return t("sidebar.freeUpSpace")
        case .packages: return t("sidebar.installed")
        case .aiAgents: return t("AI Agents")
        case .spaceLens: return t("sidebar.spaceLens")
        case .sync: return t("Synchronization")
        case .aboutMac: return t("sidebar.aboutMac")
        case .history: return t("History")
        case .airDrop: return t("AirDrop")
        case .dropArea: return t("Drop Area")
        case .sharing: return L("Sharing")
        case .iphone: return t("Your iPhone")
        case .vault(let id): return collections.first { $0.id == id }.map { L10n.ui($0.name) } ?? L("Collections")
        case .workspace(let id): return workspaces.first { $0.id == id }?.name ?? t("Workspaces")
        case .allTags: return L("All Tags")
        case .markdown(let url): return url.labelName
        case .home, .computer, .folder, .location, .trash, .network, .tag: return nil
        }
    }

    /// Its icon in the tab, as in the sidebar.
    func symbol(of page: SidebarItem) -> String? {
        switch page {
        case .smartDownloads: return "wand.and.stars"
        case .smartClean: return "sparkles"
        case .packages: return "shippingbox"
        case .aiAgents: return "cpu"
        case .spaceLens: return "circle.hexagongrid"
        case .sync: return "arrow.triangle.2.circlepath"
        case .aboutMac: return "desktopcomputer"
        case .history: return "clock.arrow.circlepath"
        // macOS offers no symbol with the sign of AirDrop.
        case .airDrop: return "dot.radiowaves.left.and.right"
        case .dropArea: return DropAreaView.symbol
        case .sharing: return PhoneSharingView.symbol
        case .iphone: return "iphone"
        case .vault(let id): return collections.first { $0.id == id }?.symbol
        case .workspace: return "square.stack.3d.up"
        case .allTags: return "tag"
        case .markdown: return "doc.text"
        case .home, .computer, .folder, .location, .trash, .network, .tag: return nil
        }
    }

    /// Whether the page can still be opened.
    func hasPage(_ page: SidebarItem) -> Bool {
        switch page {
        case .workspace(let id): return showWorkspaces && workspaces.contains { $0.id == id }
        case .vault(let id): return showCollections && collections.contains { $0.id == id }
        case .iphone: return detectIPhone
        default: return true
        }
    }

    func sidebarLabel(_ group: String, _ id: String, default fallback: String) -> String {
        sidebarLabels[group + "/" + id] ?? fallback
    }

    func setSidebarLabel(_ group: String, _ id: String, _ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        sidebarLabels[group + "/" + id] = trimmed.isEmpty ? nil : trimmed
    }

    /// The icon chosen for a row. One this version doesn't offer counts as none.
    func sidebarIcon(_ group: String, _ id: String) -> String? {
        sidebarIcons[group + "/" + id].flatMap { SidebarIcons.all.contains($0) ? $0 : nil }
    }

    /// nil gives the row its own icon back.
    func setSidebarIcon(_ group: String, _ id: String, _ symbol: String?) {
        sidebarIcons[group + "/" + id] = symbol
    }

    func sidebarOrder(_ group: String, ids: [String]) -> [String] {
        SidebarOrdering.apply(saved: sidebarGroupOrders[group] ?? [], current: ids)
    }

    func reorderSidebar(_ group: String, ids: [String], source: String, target: SidebarInsertion) {
        // `ids` is the order on screen, which a group may seed itself: Drives puts
        // the Computer first until it has a saved place. Ordering it again from the
        // saved list alone would move such a row to the end.
        let current = ids
        let next = SidebarOrdering.insert(current, source: source, at: target)
        // Rows that are away, such as an ejected drive, keep their place.
        if next != current { sidebarGroupOrders[group] = SidebarOrdering.keepingAbsent(from: sidebarGroupOrders[group] ?? [], in: next) }
    }

    func addLocation(_ url: URL) {
        guard url.isFileURL, url.isBrowsableDirectory else { return }
        let path = url.standardizedFileURL.path
        guard !customLocationPaths.contains(path) else { return }
        customLocationPaths.append(path)
    }

    var iCloudDrive: URL? { cachedICloudDrive }

    var volumes: [URL] { cachedVolumes }

    var trashURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")
    }

    var downloadsURL: URL {
        if let custom = downloadsFolder {
            return URL(fileURLWithPath: custom)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
    }

    /// The folder a new window opens; nil when it shows a page instead.
    var newWindowURL: URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        switch newWindowLocation {
        case .home, .drives: return nil
        case .desktop: return home.appendingPathComponent("Desktop")
        case .documents: return home.appendingPathComponent("Documents")
        case .downloads: return downloadsURL
        case .folder: return newWindowFolder.map { URL(fileURLWithPath: $0) }
        }
    }

    /// Icon size steps, smallest first. `iconDensity` stores one of these names.
    static let iconSizeSteps = ["xxsmall", "xsmall", "small", "medium", "large", "xlarge", "xxlarge"]

    /// Index into `iconSizeSteps` (0...6); unknown stored values read as medium.
    var iconSizeStep: Int {
        get { Self.iconSizeSteps.firstIndex(of: iconDensity) ?? 3 }
        set {
            let name = Self.iconSizeSteps[min(max(newValue, 0), Self.iconSizeSteps.count - 1)]
            if name != iconDensity { iconDensity = name }
        }
    }

    var iconGridMin: CGFloat { iconPx + 24 }

    /// Points between items in icon view, tightest first.
    static let iconSpacings: [CGFloat] = [2, 6, 10, 14, 22, 32, 44]
    static let defaultIconSpacing = 3

    var iconGridSpacing: CGFloat { Self.iconSpacings[min(max(iconSpacing, 0), Self.iconSpacings.count - 1)] }

    var iconPx: CGFloat { [72, 95, 121, 154, 201, 250, 320][iconSizeStep] }

    /// The look the setting asks for; nil follows macOS.
    var nsAppearance: NSAppearance? {
        switch appearance {
        case "light": return NSAppearance(named: .aqua)
        case "system": return nil
        default: return NSAppearance(named: .darkAqua)
        }
    }

    func applyAccent() { Theme.setAccent(systemAccent ? Theme.systemAccent : themeAccent) }

    /// Set on the app rather than with `preferredColorScheme`: going back to nil
    /// there leaves open windows in their old look until they are redrawn.
    func applyAppearance() { NSApp?.appearance = nsAppearance }

    var locale: Locale {
        Locale(identifier: (AppLanguage(rawValue: language) ?? .system).localeIdentifier)
    }

    func t(_ key: String) -> String {
        L10n.t(key, language: language)
    }

    /// Shows the chosen icon. It is drawn only when another one was chosen, also when
    /// this is asked again for each window.
    func applyAppIcon() {
        let variant = AppIconVariant.from(appIcon)
        guard variant != drawnIcon else {
            // The app was not there yet when the settings were loaded.
            if let app = NSApp, app.applicationIconImage !== appIconImage { app.applicationIconImage = appIconImage }
            return
        }
        drawnIcon = variant
        let image = variant.image(size: 512)
        appIconImage = image
        NSApp?.applicationIconImage = image
        let bundle = Bundle.main.bundleURL
        guard bundle.pathExtension.lowercased() == "app" else { return }
        // One after the other, so the icon chosen last stays.
        saveQueue.async { Self.saveIcon(variant, image, on: bundle) }
    }

    /// Puts the icon on the app itself, for Finder and the Dock, unless it has it already.
    /// An update replaces the app, and its icon with it. Says whether anything was written.
    @discardableResult
    nonisolated static func saveIcon(_ variant: AppIconVariant, _ image: NSImage, on bundle: URL, defaults: UserDefaults = .standard) -> Bool {
        let key = "bundleIcon", wanted = variant.rawValue + "|" + bundle.path
        let exists = FileManager.default.fileExists(atPath: bundle.appendingPathComponent("Icon\r").path)
        // The usual icon is the app's own, without one put on it.
        let custom = variant != .finderPlus
        guard custom ? !exists || defaults.string(forKey: key) != wanted : exists else { return false }
        guard NSWorkspace.shared.setIcon(custom ? image : nil, forFile: bundle.path, options: []) else { return false }
        defaults.set(wanted, forKey: key)
        NSWorkspace.shared.noteFileSystemChanged(bundle.path)
        return true
    }

    // MARK: - Installed tools detection

    static let terminalCandidates = ["Terminal", "iTerm", "Warp", "Ghostty"]
    /// The first one installed is the default, so the AI apps come last.
    static let editorCandidates = ["Visual Studio Code", "Cursor", "Zed", "Xcode", "Sublime Text", "Nova", "BBEdit", "Antigravity", "Claude", "ChatGPT"]

    /// Settings and the toolbar ask on every redraw; the answer is kept for a
    /// while instead of querying Launch Services and the disk each time.
    private var installedAppsCache: [[String]: (found: [String], at: Date)] = [:]

    func installedApps(named names: [String]) -> [String] {
        if let hit = installedAppsCache[names], Date().timeIntervalSince(hit.at) < 30 { return hit.found }
        let found = names.filter { appURL(named: $0) != nil }
        installedAppsCache[names] = (found, Date())
        return found
    }

    /// Bundle identifiers an app is known by, the preferred one first.
    private func bundleIDs(for name: String) -> [String] {
        switch name {
        case "Terminal": return ["com.apple.Terminal"]
        case "iTerm": return ["com.googlecode.iterm2"]
        case "Warp": return ["dev.warp.Warp-Stable"]
        case "Ghostty": return ["com.mitchellh.ghostty"]
        case "Visual Studio Code": return ["com.microsoft.VSCode"]
        case "Cursor": return ["com.todesktop.230313mzl4w4u92"]
        case "Zed": return ["dev.zed.Zed"]
        case "Xcode": return ["com.apple.dt.Xcode"]
        case "Sublime Text": return ["com.sublimetext.4"]
        case "Nova": return ["com.panic.Nova"]
        case "BBEdit": return ["com.barebones.bbedit"]
        case "Antigravity": return ["com.google.antigravity-ide", "com.google.antigravity"]
        case "Claude": return ["com.anthropic.claudefordesktop"]
        case "ChatGPT": return ["com.openai.codex"]
        default: return []
        }
    }

    /// The editor chosen in Settings, or the first one installed.
    private var scriptEditor: URL? {
        preferredEditor.flatMap(appURL)
    }

    /// The saved choice while that app is still installed, otherwise the first one
    /// found: an editor removed since must not leave the others unused.
    private func preferredApp(_ saved: String?, among candidates: [String]) -> String? {
        let installed = installedApps(named: candidates)
        if let saved, installed.contains(saved) { return saved }
        return installed.first
    }

    var preferredEditor: String? { preferredApp(editorApp, among: Self.editorCandidates) }
    var preferredTerminal: String { preferredApp(terminalApp, among: Self.terminalCandidates) ?? "Terminal" }

    func appURL(named name: String) -> URL? {
        for id in bundleIDs(for: name) {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) { return url }
        }
        for base in ["/Applications", "/System/Applications/Utilities", "/System/Applications"] {
            let url = URL(fileURLWithPath: "\(base)/\(name).app")
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return nil
    }
}

// MARK: - Folder notes with to-dos

struct FolderNote {
    let text: String

    var todos: [(done: Bool, title: String)] {
        text.components(separatedBy: "\n").compactMap { line in
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("- [x]") || t.hasPrefix("- [X]") {
                return (true, String(t.dropFirst(5)).trimmingCharacters(in: .whitespaces))
            }
            if t.hasPrefix("- [ ]") {
                return (false, String(t.dropFirst(5)).trimmingCharacters(in: .whitespaces))
            }
            return nil
        }
    }

    /// The text with the to-do at `index` in `todos` ticked or unticked.
    func toggling(_ index: Int) -> String {
        var lines = text.components(separatedBy: "\n")
        var todoIndex = 0
        for i in lines.indices {
            let t = lines[i].trimmingCharacters(in: .whitespaces)
            guard t.hasPrefix("- [ ]") || t.hasPrefix("- [x]") || t.hasPrefix("- [X]") else { continue }
            if todoIndex == index, let box = lines[i].range(of: String(t.prefix(5))) {
                lines[i].replaceSubrange(box, with: t.hasPrefix("- [ ]") ? "- [x]" : "- [ ]")
                break
            }
            todoIndex += 1
        }
        return lines.joined(separator: "\n")
    }
}

// Resolve saved ordering against live rows: disconnected/removed entries never
// appear as phantom rows, and newly discovered entries are appended.
enum SidebarInsertionEdge: Equatable {
    case before, after

    static func at(y: CGFloat, height: CGFloat) -> Self {
        y < max(height, 1) / 2 ? .before : .after
    }
}

/// A boundary, expressed relative to a stable row identity rather than a
/// numeric index. The line displayed during a drag represents this exact value.
struct SidebarInsertion: Equatable {
    let row: String
    let edge: SidebarInsertionEdge
}

enum SidebarOrdering {
    /// The groups from top to bottom.
    static let groups = ["tabs-pinned", "tabs-unpinned", "locations", "drives", "workspaces", "collections", "favorites", "tags", "network", "tools"]

    /// A row dropped over another group goes to the end of its own group that
    /// is nearest, so letting go just past the last row still moves it there.
    static func nearestEnd(of group: String, order: [String], over other: String) -> SidebarInsertion? {
        guard let own = groups.firstIndex(of: group), let target = groups.firstIndex(of: other), own != target,
              let first = order.first, let last = order.last else { return nil }
        return target < own ? SidebarInsertion(row: first, edge: .before) : SidebarInsertion(row: last, edge: .after)
    }

    /// Puts back the saved rows missing from `order`, each after the row it used to follow.
    static func keepingAbsent(from saved: [String], in order: [String]) -> [String] {
        var result = order
        var known = Set(order)
        for (index, id) in saved.enumerated() where known.insert(id).inserted {
            let place = index == 0 ? 0 : (result.firstIndex(of: saved[index - 1]).map { $0 + 1 } ?? result.count)
            result.insert(id, at: place)
        }
        return result
    }

    /// Represent each gap only once: the bottom of a row and the top of the
    /// next row resolve to the same insertion boundary.
    static func boundary(in order: [String], row: String, edge: SidebarInsertionEdge) -> SidebarInsertion? {
        guard let index = order.firstIndex(of: row) else { return nil }
        if edge == .after, index + 1 < order.count {
            return SidebarInsertion(row: order[index + 1], edge: .before)
        }
        return SidebarInsertion(row: row, edge: edge)
    }

    static func insert(_ order: [String], source: String, at insertion: SidebarInsertion) -> [String] {
        guard source != insertion.row,
              let from = order.firstIndex(of: source),
              order.contains(insertion.row) else { return order }
        var result = order
        result.remove(at: from)
        guard let target = result.firstIndex(of: insertion.row) else { return order }
        result.insert(source, at: target + (insertion.edge == .after ? 1 : 0))
        return result
    }

    static func apply(saved: [String], current: [String]) -> [String] {
        let available = Set(current)
        var seen = Set<String>()
        return (saved + current).filter { available.contains($0) && seen.insert($0).inserted }
    }}
