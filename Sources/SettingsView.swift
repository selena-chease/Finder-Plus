import SwiftUI
import AppKit

enum SettingsSection: String, CaseIterable, Identifiable {
    case general
    case appearance
    case windowTabs
    case features
    case protection
    case phone
    case shortcuts
    case support

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .general: return "gearshape.fill"
        case .appearance: return "paintbrush.fill"
        case .windowTabs: return "macwindow"
        case .features: return "square.grid.2x2.fill"
        case .protection: return "lock.shield.fill"
        case .phone: return "iphone"
        case .shortcuts: return "keyboard.fill"
        case .support: return "heart.fill"
        }
    }

    var tint: Color {
        switch self {
        case .general: return Theme.accent
        case .appearance: return Theme.pink
        case .windowTabs: return Theme.blue
        case .features: return Theme.teal
        case .protection: return Theme.green
        case .phone: return Theme.blue
        case .shortcuts: return Theme.orange
        case .support: return Theme.red
        }
    }

    @MainActor
    func title(using store: AppStore) -> String {
        switch self {
        case .general: return store.t("settings.general")
        case .appearance: return store.t("settings.appearance")
        case .windowTabs: return store.t("settings.windowTabs")
        case .features: return L("Features")
        case .protection: return L("Protection")
        case .phone: return L("iPhone Access")
        case .shortcuts: return store.t("settings.shortcuts")
        case .support: return store.t("Support")
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var store: AppStore
    @State private var selectedSection: SettingsSection = .general
    @State private var confirmReset = false

    private var installedTerminals: [String] {
        let found = store.installedApps(named: AppStore.terminalCandidates)
        return found.isEmpty ? ["Terminal"] : found
    }

    private var installedEditors: [String] {
        let found = store.installedApps(named: AppStore.editorCandidates)
        return found.isEmpty ? ["Xcode"] : found
    }

    var body: some View {
        HStack(spacing: 0) {
            settingsSidebar
            Divider().overlay(Theme.stroke)
            settingsContent
        }
        .frame(width: 800, height: 560)
        .background(Theme.windowBG)
        .background(HiddenWindowTitle())
        .tint(Theme.accent)
        .onChange(of: store.requestedSettings, initial: true) { _, requested in
            guard let requested else { return }
            selectedSection = requested
            store.requestedSettings = nil
        }
    }

    private var settingsSidebar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 9) {
                Image(nsImage: store.appIconImage)
                    .resizable()
                    .frame(width: 26, height: 26)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                VStack(alignment: .leading, spacing: 0) {
                    Text("Finder Plus")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Theme.text)
                    Text(store.t("settings.title"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.tertiary)
                }
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.top, 14)
            .padding(.bottom, 10)

            ForEach(SettingsSection.allCases) { section in
                let active = selectedSection == section
                Button {
                    selectedSection = section
                } label: {
                    HStack(spacing: 9) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 6)
                                .fill(active ? Theme.onAccent.opacity(0.22) : section.tint.opacity(0.18))
                                .frame(width: 24, height: 24)
                            Image(systemName: section.symbol)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(active ? Theme.onAccent : section.tint)
                        }
                        Text(section.title(using: store))
                            .font(.system(size: 13, weight: active ? .semibold : .regular))
                            .foregroundStyle(active ? Theme.onAccent : Theme.text)
                            .lineLimit(2).minimumScaleFactor(0.9)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(active ? Theme.accent : Color.clear)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
            }

            Spacer()

            Text(verbatim: "v\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") · macOS")
                .font(.system(size: 10))
                .foregroundStyle(Theme.tertiary)
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
        }
        .padding(.horizontal, 10)
        .frame(width: 210)
        .windowChrome()
    }

    private var settingsContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(selectedSection.title(using: store))
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Theme.text)

                switch selectedSection {
                case .general:
                    generalPane
                case .appearance:
                    appearancePane
                case .windowTabs:
                    windowTabsPane
                case .features:
                    featuresPane
                case .protection:
                    ProtectionSettingsTab()
                case .phone:
                    PhoneAccessSettingsTab { selectedSection = .protection }
                case .shortcuts:
                    shortcutsPane
                case .support:
                    supportPane
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        // Keep scrolled content out of the transparent title bar.
        .clipped()
        .background(Theme.windowBG)
    }

    private var generalPane: some View {
        VStack(alignment: .leading, spacing: 16) {
            SettingsCard(title: "LANGUAGE & TOOLS") {
                settingsRow(store.t("settings.language"), subtitle: "Updates interface text immediately") {
                    Picker("", selection: $store.language) {
                        Text(AppLanguage.system.displayLabel).tag(AppLanguage.system.rawValue)
                        Divider()
                        ForEach(AppLanguage.explicitLanguages) { lang in
                            Text(lang.displayLabel).tag(lang.rawValue)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .tint(nil)
                    .fixedSize()
                }

                Divider().overlay(Theme.hairline)

                settingsRow(store.t("settings.terminal"), subtitle: "Used by Open in Terminal (⌥⇧⌘T)") {
                    Picker("", selection: Binding(
                        get: { store.preferredTerminal },
                        set: { store.terminalApp = $0 }
                    )) {
                        ForEach(installedTerminals, id: \.self) { Text($0).tag($0) }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .tint(nil)
                    .fixedSize()
                }

                Divider().overlay(Theme.hairline)

                settingsToggle("Run scripts when opened", subtitle: "When off, .sh, .bash, .zsh and .command files open in the editor instead of running in the terminal", isOn: $store.runScriptsOnOpen)

                Divider().overlay(Theme.hairline)

                settingsRow(store.t("settings.editor"), subtitle: "Used by Open in Editor (⌥⇧⌘E)") {
                    Picker("", selection: Binding(
                        get: { store.preferredEditor ?? "Xcode" },
                        set: { store.editorApp = $0 }
                    )) {
                        ForEach(installedEditors, id: \.self) { Text($0).tag($0) }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .tint(nil)
                    .fixedSize()
                }
            }

            SettingsCard(title: "FOLDERS & PERMISSIONS") {
                settingsRow(store.t("settings.downloadsFolder"), subtitle: store.downloadsURL.shortPath) {
                    settingsButton(store.t("Choose…")) {
                        let panel = NSOpenPanel()
                        panel.canChooseDirectories = true
                        panel.canChooseFiles = false
                        if panel.runModal() == .OK, let url = panel.url {
                            store.downloadsFolder = url.path
                        }
                    }
                }

                Divider().overlay(Theme.hairline)

                settingsRow(store.t("settings.fullDiskAccess"), subtitle: "Optional — one grant for protected files and folders") {
                    settingsButton(store.t("settings.openSystemSettings")) {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                            NSWorkspace.shared.openInBackground(url)
                        }
                    }
                }

                Text(store.t("settings.fullDiskAccessHint"))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Divider().overlay(Theme.hairline)

                settingsRow(store.t("settings.stateFile"), subtitle: "~/Library/Application Support/Finder Plus/store.json") {
                    settingsButton(store.t("Show in Finder")) {
                        let url = store.supportDir.appendingPathComponent("store.json")
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    }
                }
            }

            SettingsCard(title: "ICLOUD") {
                CloudSyncRow(sync: store.cloud, isOn: $store.iCloudSync) { isOn in
                    settingsToggle("Sync through iCloud Drive", subtitle: "Keeps favorites, tags, workspaces, saved layouts, the appearance and the Home page the same on your Macs", isOn: isOn)
                }
            }

            SettingsCard(title: "RESET") {
                settingsRow("Reset to defaults", subtitle: "Restores settings, recents, the Home page and the sidebar order") {
                    settingsButton(L("Reset…")) { confirmReset = true }
                }
            }
        }
        .alert(L("Reset Finder Plus to its defaults?"), isPresented: $confirmReset) {
            Button(L("Reset"), role: .destructive) { store.resetToDefaults() }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text(L("Settings, recents, the Home page, the sidebar order, added locations and saved layouts are cleared. Favorites, tags, network servers, workspaces, collections, notes and syncs are kept. This can’t be undone."))
        }
    }

    private var appearancePane: some View {
        VStack(alignment: .leading, spacing: 16) {
            SettingsCard(title: "THEME") {
                settingsRow(store.t("settings.appearance"), subtitle: "Choose dark, light, or follow macOS") {
                    Picker("", selection: $store.appearance) {
                        Text(store.t("settings.dark")).tag("dark")
                        Text(store.t("settings.light")).tag("light")
                        Text(store.t("settings.system")).tag("system")
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .fixedSize()
                }

                Divider().overlay(Theme.hairline)

                if store.appearance == "dark" {
                    settingsRow(L("Window background"), subtitle: L("Window background color in dark mode")) {
                        darkBackgroundPicker
                    }
                } else if store.appearance == "light" {
                    settingsRow(L("Window background"), subtitle: L("Window background color in light mode")) {
                        lightBackgroundPicker
                    }
                } else {
                    settingsRow(L("Dark background"), subtitle: L("Window background color in dark mode")) {
                        darkBackgroundPicker
                    }
                    Divider().overlay(Theme.hairline)
                    settingsRow(L("Light background"), subtitle: L("Window background color in light mode")) {
                        lightBackgroundPicker
                    }
                }

                Divider().overlay(Theme.hairline)

                settingsRow(L("Accent color"), subtitle: store.systemAccent ? L("Follows the accent color of macOS") : L("Highlights active tabs, folders, and buttons")) {
                    HStack(spacing: 8) {
                        Button { store.systemAccent = true } label: {
                            Circle().fill(Color(nsColor: .controlAccentColor)).frame(width: 20, height: 20)
                                .overlay(Image(systemName: "gearshape.fill").font(.system(size: 10)).foregroundStyle(Color(hex: Contrast.text(onFill: Theme.systemAccent))))
                                .overlay(Circle().strokeBorder(store.systemAccent ? Theme.text : .clear, lineWidth: 2))
                        }
                        .buttonStyle(.plain)
                        .help(L("System color"))
                        .accessibilityLabel(L("System color"))
                        .accessibilityAddTraits(store.systemAccent ? .isSelected : [])
                        ForEach([Theme.defaultAccent, 0x0A84FF, 0x30A46C, 0xE5484D, 0xF5A524, 0xD946A8] as [UInt32], id: \.self) { hex in
                            Button { chooseAccent(hex) } label: {
                                Circle().fill(Color(hex: hex)).frame(width: 20, height: 20)
                                    .overlay(Circle().strokeBorder(!store.systemAccent && store.themeAccent == hex ? Theme.text : .clear, lineWidth: 2))
                            }
                            .buttonStyle(.plain)
                        }
                        ColorPicker("", selection: Binding(
                            get: { Color(hex: store.systemAccent ? Theme.systemAccent : store.themeAccent) },
                            set: { chooseAccent($0.hex) }
                        ), supportsOpacity: false)
                        .labelsHidden()
                    }
                }

            }

            SettingsCard(title: L("Files & Folders").uppercased()) {
                settingsRow(L("Folder icons"), subtitle: L("How folders look throughout the app")) {
                    Picker("", selection: $store.folderIconStyle) {
                        Text(L("Liquid Glass")).tag(FolderIconStyle.glass)
                        Text(L("Traditional Finder")).tag(FolderIconStyle.finder)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .fixedSize()
                    .accessibilityLabel(L("Folder icons"))
                }

                Divider().overlay(Theme.hairline)

                settingsRow(store.t("settings.iconDensity"), subtitle: L("Seven sizes for files and folders in icon view")) {
                    IconSizeSlider(width: 170)
                }

                Divider().overlay(Theme.hairline)

                settingsRow(L("Space between icons"), subtitle: L("Seven steps for the gap between items in icon view")) {
                    IconSpacingSlider(width: 170)
                }

                Divider().overlay(Theme.hairline)

                settingsRow(L("File previews"), subtitle: L("How files look in icon view: filled previews, or drawn as in Finder")) {
                    Picker("", selection: $store.filePreviewStyle) {
                        Text(L("Filled")).tag(FilePreviewStyle.filled)
                        Text(L("Finder")).tag(FilePreviewStyle.finder)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .fixedSize()
                    .accessibilityLabel(L("File previews"))
                }

                Divider().overlay(Theme.hairline)

                settingsToggle(L("Item backgrounds"), subtitle: L("Draw a card with a border behind each file and folder in icon view"), isOn: $store.showItemCards)

                Divider().overlay(Theme.hairline)

                settingsToggle(L("Info button and type labels"), subtitle: L("In icon view, show a small “i” on folders that opens the inspector, and the type on files"), isOn: $store.showFolderInfoButton)

                Divider().overlay(Theme.hairline)

                settingsToggle(L("Folder sizes"), subtitle: L("Measure the folders on screen. When off, only their items are counted, which is faster on slow and network drives"), isOn: $store.showFolderSizes)
            }

            SettingsCard(title: store.t("settings.appIcon").uppercased()) {
                AppIconSettingsTab()
                    .environmentObject(store)
            }
        }
    }

    private func chooseAccent(_ hex: UInt32) {
        store.themeAccent = hex
        store.systemAccent = false
    }

    private var darkBackgroundPicker: some View {
        HStack(spacing: 8) {
            ForEach(DarkWindowBackground.allCases) { option in
                backgroundOptionButton(
                    title: L10n.ui(option.title),
                    swatch: Color(hex: option.windowBG),
                    selected: store.darkBackground == option
                ) {
                    store.darkBackground = option
                }
            }
        }
    }

    private var lightBackgroundPicker: some View {
        HStack(spacing: 8) {
            ForEach(LightWindowBackground.allCases) { option in
                backgroundOptionButton(
                    title: L10n.ui(option.title),
                    swatch: Color(hex: option.windowBG),
                    selected: store.lightBackground == option
                ) {
                    store.lightBackground = option
                }
            }
        }
    }

    private func backgroundOptionButton(title: String, swatch: Color, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Circle()
                    .fill(swatch)
                    .frame(width: 14, height: 14)
                    .overlay(Circle().strokeBorder(Theme.text.opacity(0.25), lineWidth: 1))
                Text(title)
                    .font(.system(size: 12, weight: selected ? .semibold : .regular))
                    .foregroundStyle(Theme.text)
                    .fixedSize()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7).fill(selected ? Theme.accentSoft : Theme.subtleFill))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(selected ? Theme.accent : Theme.stroke, lineWidth: selected ? 1.5 : 1))
            .contentShape(RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(.plain)
    }

    /// The location of the chosen folder, as for the Downloads folder.
    private var newWindowSubtitle: String {
        if store.newWindowLocation == .folder, let url = store.newWindowURL { return url.shortPath }
        return "What a window opened with ⌘N or at launch starts with"
    }

    /// The chosen folder has its own name in the menu.
    private func newWindowLabel(_ location: NewWindowLocation) -> String {
        if location == .folder, store.newWindowLocation == .folder, let url = store.newWindowURL {
            return FileManager.default.displayName(atPath: url.path)
        }
        return L10n.ui(location.label)
    }

    /// The last choice asks for the folder first, and changes nothing when that is canceled.
    private var newWindowLocation: Binding<NewWindowLocation> {
        Binding(get: { store.newWindowLocation }, set: { location in
            if location == .folder { chooseNewWindowFolder() } else { store.newWindowLocation = location }
        })
    }

    private func chooseNewWindowFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = store.newWindowFolder.map { URL(fileURLWithPath: $0) }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        store.newWindowFolder = url.path
        store.newWindowLocation = .folder
    }

    private var windowTabsPane: some View {
        VStack(alignment: .leading, spacing: 16) {
            SettingsCard(title: "STARTUP & BEHAVIOR") {
                settingsToggle(store.t("settings.openLastFolder"), subtitle: store.t("settings.openLastFolderSub"), isOn: $store.openLastFolderOnLaunch)
                Divider().overlay(Theme.hairline)
                settingsToggle(store.t("settings.restoreTabs"), subtitle: store.t("settings.restoreTabsSub"), isOn: $store.restoreTabs)
                Divider().overlay(Theme.hairline)
                settingsToggle(store.t("settings.showInspectorDefault"), subtitle: store.t("settings.showInspectorDefaultSub"), isOn: $store.showPreviewByDefault)
                Divider().overlay(Theme.hairline)
                settingsRow(store.t("settings.quickPreview"), subtitle: store.t("settings.quickPreviewSub")) {
                    Picker("", selection: $store.nativeQuickPreview) {
                        Text(store.t("Peek")).tag(false)
                        Text(store.t("Quick Look")).tag(true)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .fixedSize()
                }
                Divider().overlay(Theme.hairline)
                settingsRow("Get Info", subtitle: "Show details in Finder Plus or in Finder’s own window. More than 10 items always open in Finder Plus.") {
                    Picker("", selection: $store.finderInfoWindow) {
                        Text(L("Finder Plus")).tag(false)
                        Text(L("Finder")).tag(true)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .fixedSize()
                    .accessibilityLabel(L("Get Info"))
                }
                Divider().overlay(Theme.hairline)
                settingsRow("AirDrop", subtitle: "Custom is the AirDrop page of Finder Plus. Built-in is Finder’s own AirDrop window.") {
                    Picker("", selection: $store.finderAirDrop) {
                        Text(L("Custom")).tag(false)
                        Text(L("Built-in")).tag(true)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .fixedSize()
                    .accessibilityLabel("AirDrop")
                }
            }

            SettingsCard(title: "NEW WINDOWS, TABS & PANES") {
                settingsRow("New windows show", subtitle: newWindowSubtitle) {
                    HStack(spacing: 8) {
                        if store.newWindowLocation == .folder {
                            settingsButton(store.t("Choose…")) { chooseNewWindowFolder() }
                        }
                        Picker("", selection: newWindowLocation) {
                            ForEach(NewWindowLocation.allCases, id: \.self) { Text(newWindowLabel($0)).tag($0) }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .tint(nil)
                        .fixedSize()
                        .accessibilityLabel(L10n.ui("New windows show"))
                    }
                }
                Divider().overlay(Theme.hairline)
                settingsRow("New tabs show", subtitle: "What a tab opened with ⌘T or the + button starts with") {
                    Picker("", selection: $store.newTabLocation) {
                        ForEach(NewTabLocation.allCases, id: \.self) { Text(L10n.ui($0.label)).tag($0) }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .tint(nil)
                    .fixedSize()
                    .accessibilityLabel(L10n.ui("New tabs show"))
                }
                Divider().overlay(Theme.hairline)
                settingsRow("New panes show", subtitle: "What the added panes open with when you split a tab") {
                    Picker("", selection: $store.newPaneLocation) {
                        ForEach(NewPaneLocation.allCases, id: \.self) { Text(L10n.ui($0.label)).tag($0) }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .tint(nil)
                    .fixedSize()
                    .accessibilityLabel(L10n.ui("New panes show"))
                }
            }

            SettingsCard(title: store.t("settings.inSidebar").uppercased()) {
                settingsToggle("Drop Shelf in sidebar", subtitle: L("Show an area at the top of the sidebar that holds files you drop on it"), isOn: $store.showSidebarShelf)
            }

            SettingsCard(title: L("Tabs").uppercased()) {
                settingsRow(store.t("settings.tabBarPosition"), subtitle: "Show open tabs in the top bar or inside the sidebar") {
                    Picker("", selection: $store.tabBarPosition) {
                        Text(store.t("settings.topTabBar")).tag("top")
                        Text(store.t("settings.inSidebar")).tag("side")
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .fixedSize()
                }

                Divider().overlay(Theme.hairline)

                settingsRow(L("Tab style"), subtitle: L("Appearance of tabs in the top bar")) {
                    Picker("", selection: $store.tabStyle) {
                        Text(L("Liquid Glass")).tag(TabStyle.glass)
                        Text(L("Finder")).tag(TabStyle.finder)
                        Text(L("Legacy")).tag(TabStyle.legacy)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .fixedSize()
                    .accessibilityLabel(L("Tab style"))
                    // Tabs in the sidebar have a look of their own.
                    .disabled(store.tabBarPosition == "side")
                }
            }
        }
    }

    private var featuresPane: some View {
        VStack(alignment: .leading, spacing: 16) {
            SettingsCard(title: "SIDEBAR & MENUS") {
                settingsToggle(store.t("Workspaces"), subtitle: "Show Workspaces in the sidebar, Home, and menus", isOn: $store.showWorkspaces)
                Divider().overlay(Theme.hairline)
                settingsToggle("Collections", subtitle: "Show Collections in the sidebar and menus", isOn: $store.showCollections)
                Divider().overlay(Theme.hairline)
                settingsToggle(store.t("Favorites"), subtitle: "Show Favorites in the sidebar, toolbar, and menus", isOn: $store.showFavorites)
                Divider().overlay(Theme.hairline)
                settingsToggle(store.t("Network"), subtitle: "Show Network in the sidebar and menus", isOn: $store.showNetwork)
                Divider().overlay(Theme.hairline)
                settingsToggle("iPhone", subtitle: L("Look for a connected iPhone and show it in the sidebar"), isOn: $store.detectIPhone)
                Divider().overlay(Theme.hairline)
                settingsToggle("AirDrop", subtitle: L("Show AirDrop in the sidebar"), isOn: $store.showAirDrop)
            }

            Text(L("Hiding a feature removes it from the sidebar and menus without deleting your saved items. Turn it back on anytime."))
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.secondary)
                .padding(.horizontal, 4)

            SettingsCard(title: L("Drop Shelf").uppercased()) {
                settingsToggle("Open Drop Shelf at the notch", subtitle: L("Opens when you move the mouse or drag files to the notch, and closes when the mouse leaves it"), isOn: $store.openShelfAtNotch)
            }
        }
    }

    private var shortcutsPane: some View {
        VStack(alignment: .leading, spacing: 16) {
            SettingsCard(title: "NAVIGATION & SEARCH") {
                shortcutRow("⌘F", store.t("settings.sc.findAnything"))
                shortcutRow("⌘K", store.t("Filter the open folder by name"))
                shortcutRow("⌘L", store.t("settings.sc.goToFolder"))
                shortcutRow("Space / ⌘Y", store.t("settings.sc.peek"))
                shortcutRow("⇧⌘H", store.t("settings.sc.goHome"))
                shortcutRow("⇧⌘R", store.t("AirDrop"))
                shortcutRow("⌃1–⌃9", store.t("settings.sc.switchWorkspace"))
                shortcutRow("⌘T / ⌘W", store.t("settings.sc.newCloseTab"))
                shortcutRow("⌃Tab / ⌃⇧Tab", store.t("settings.sc.nextPrevTab"))
            }

            SettingsCard(title: L("Files").uppercased()) {
                shortcutRow("← → ↑ ↓", store.t("Select the next item; with ⇧, extend the selection"))
                shortcutRow("Home / End", store.t("First / last item"))
                shortcutRow("A–Z", store.t("Select an item by typing its name"))
                shortcutRow("⌘↓ / ⌘↑", store.t("Open / Enclosing Folder"))
                shortcutRow("⌘C / ⌘X / ⌘V", store.t("Copy / Cut / Paste"))
                shortcutRow("⌘Z / ⇧⌘Z", store.t("Undo / Redo"))
                shortcutRow("⌥⌘Z", store.t("Show History"))
                shortcutRow("⇧⌘D / ⌃⌘A", store.t("Duplicate / Make Alias"))
                shortcutRow("⌃⌘N", store.t("New Folder with Selection…"))
                shortcutRow("⌘I", store.t("Get Info"))
                shortcutRow("⌘⌫ / ⇧⌘⌫", store.t("Move to Trash or Put Back / Empty Trash"))
            }

            SettingsCard(title: "PANES & VIEWS") {
                shortcutRow("⌘D / ⌘U", store.t("settings.sc.dualPane"))
                shortcutRow("F5 / F6", store.t("settings.sc.copyMove"))
                shortcutRow("⌃⌘C", store.t("Compare Folders"))
                shortcutRow("⌘1 / ⌘2 / ⌘4 / ⌘3 / ⌘5", store.t("settings.sc.viewModes"))
                shortcutRow("⌥⌘S / ⇧⌘P", store.t("settings.sc.sidebarInspector"))
                shortcutRow("⇧⌘.", store.t("settings.sc.hiddenFiles"))
            }

            SettingsCard(title: "TOOLS & DEVELOPERS") {
                shortcutRow("⌥⌘T / ⌥⌘K", store.t("settings.sc.tidyClean"))
                shortcutRow("⌥Space", store.t("settings.sc.dropShelf"))
                shortcutRow("⇧⌘K", store.t("settings.sc.connectServer"))
                shortcutRow("⌥⇧⌘T / ⌥⇧⌘E", store.t("settings.sc.openInTerminalEditor"))
            }
        }
    }

    private var supportPane: some View {
        SettingsCard(title: "FINDER PLUS") {
            linkRow("GitHub", subtitle: store.t("Source code, new versions and issue reports"),
                    url: "https://github.com/selena-chease/Finder-Plus")
            Divider().overlay(Theme.hairline)
            linkRow("Buy Me a Coffee", subtitle: store.t("Support the development of Finder Plus"),
                    url: "https://buymeacoffee.com/waikiki.com")
        }
    }

    private func linkRow(_ title: String, subtitle: String, url: String) -> some View {
        settingsRow(title, subtitle: subtitle) {
            settingsButton(store.t("Open")) {
                if let url = URL(string: url) { NSWorkspace.shared.openInBackground(url) }
            }
            .help(url)
            .accessibilityLabel("\(store.t("Open")): \(title)")
        }
    }

    /// A standard macOS push button, sized like the other controls in the row.
    private func settingsButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.bordered)
            .controlSize(.regular)
            // Standard push buttons carry primary-coloured titles, not the accent.
            .tint(nil)
            .fixedSize()
    }

    private func settingsRow<Control: View>(_ title: String, subtitle: String, @ViewBuilder control: () -> Control) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.ui(title))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.text)
                Text(L10n.ui(subtitle))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 6)
            control()
        }
    }

    private func settingsToggle(_ title: String, subtitle: String, isOn: Binding<Bool>) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.ui(title))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.text)
                Text(L10n.ui(subtitle))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            Toggle(L10n.ui(title), isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
    }

    private func shortcutRow(_ keys: String, _ desc: String) -> some View {
        HStack {
            Text(keys)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(Theme.text)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 6).fill(Theme.subtleFill))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.stroke))
                .frame(width: 150, alignment: .leading)
            Text(desc)
                .font(.system(size: 12))
                .foregroundStyle(Theme.secondary)
            Spacer()
        }
    }
}

/// The sidebar already names the window. A long translated title would otherwise
/// run past the sidebar and over the page heading.
private struct HiddenWindowTitle: NSViewRepresentable {
    final class Probe: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.titleVisibility = .hidden
        }
    }

    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ view: Probe, context: Context) { view.window?.titleVisibility = .hidden }
}

private struct SettingsCard<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.ui(title))
                .font(.system(size: 11, weight: .semibold))
                .kerning(0.4)
                .foregroundStyle(Theme.secondary)
                .padding(.leading, 4)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 12) {
                content
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.stroke))
        }
    }
}

private struct AppIconSettingsTab: View {
    @EnvironmentObject var store: AppStore
    @State private var previews: [AppIconVariant: NSImage] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(store.t("settings.appIconHint"))
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.secondary)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                ForEach(AppIconVariant.allCases) { variant in
                    let selected = store.appIcon == variant.rawValue
                    Button {
                        store.appIcon = variant.rawValue
                    } label: {
                        VStack(spacing: 6) {
                            if let img = previews[variant] {
                                Image(nsImage: img)
                                    .resizable()
                                    .aspectRatio(contentMode: .fit)
                                    .frame(width: 58, height: 58)
                            } else {
                                RoundedRectangle(cornerRadius: 12)
                                    .fill(Theme.subtleFill)
                                    .frame(width: 58, height: 58)
                            }
                            Text(L10n.ui(variant.title))
                                .multilineTextAlignment(.center)
                                .font(.system(size: 10.5, weight: selected ? .bold : .medium))
                                .foregroundStyle(Theme.text)
                                // A single long word shrinks; wrapping would split it.
                                .lineLimit(L10n.ui(variant.title).contains(" ") ? 2 : 1)
                                .minimumScaleFactor(0.75)
                                .frame(height: 28)
                        }
                        .padding(.vertical, 8)
                        .padding(.horizontal, 4)
                        .frame(maxWidth: .infinity)
                        .background(
                            RoundedRectangle(cornerRadius: 10)
                                .fill(selected ? Theme.accentSoft : Theme.subtleFill.opacity(0.6))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .strokeBorder(selected ? Theme.accent : Theme.stroke, lineWidth: selected ? 2 : 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .onAppear {
            if previews.isEmpty {
                var map: [AppIconVariant: NSImage] = [:]
                for v in AppIconVariant.allCases {
                    map[v] = v.image(size: 160)
                }
                previews = map
            }
        }
    }
}
