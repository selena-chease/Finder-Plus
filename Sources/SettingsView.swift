import SwiftUI
import AppKit

struct SettingsView: View {
    @EnvironmentObject var store: AppStore

    private var installedTerminals: [String] {
        let found = store.installedApps(named: AppStore.terminalCandidates)
        return found.isEmpty ? ["Terminal"] : found
    }

    private var installedEditors: [String] {
        let found = store.installedApps(named: AppStore.editorCandidates)
        return found.isEmpty ? ["Xcode"] : found
    }

    var body: some View {
        TabView {
            // General Tab
            Form {
                Picker(store.t("settings.language"), selection: $store.language) {
                    Text(AppLanguage.system.displayLabel).tag(AppLanguage.system.rawValue)
                    Divider()
                    ForEach(AppLanguage.explicitLanguages) { lang in
                        Text(lang.displayLabel).tag(lang.rawValue)
                    }
                }

                Picker(store.t("settings.appearance"), selection: $store.appearance) {
                    Text(store.t("settings.dark")).tag("dark")
                    Text(store.t("settings.light")).tag("light")
                    Text(store.t("settings.system")).tag("system")
                }
                .pickerStyle(.segmented)

                LabeledContent("Theme color") {
                    HStack(spacing: 8) {
                        ForEach([Theme.defaultAccent, 0x0A84FF, 0x30A46C, 0xE5484D, 0xF5A524, 0xD946A8] as [UInt32], id: \.self) { hex in
                            Button { store.themeAccent = hex } label: {
                                Circle().fill(Color(hex: hex)).frame(width: 20, height: 20)
                                    .overlay(Circle().strokeBorder(store.themeAccent == hex ? Theme.text : .clear, lineWidth: 2))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(String(format: "Color #%06X", hex))
                            .accessibilityAddTraits(store.themeAccent == hex ? .isSelected : [])
                        }
                        ColorPicker("Custom theme color", selection: Binding(
                            get: { Color(hex: store.themeAccent) },
                            set: { color in
                                guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return }
                                store.themeAccent = UInt32((rgb.redComponent * 255).rounded()) << 16
                                    | UInt32((rgb.greenComponent * 255).rounded()) << 8
                                    | UInt32((rgb.blueComponent * 255).rounded())
                            }
                        ), supportsOpacity: false)
                        .labelsHidden()
                    }
                }

                Picker(store.t("settings.iconDensity"), selection: $store.iconDensity) {
                    Text(store.t("settings.small")).tag("small")
                    Text(store.t("settings.medium")).tag("medium")
                    Text(store.t("settings.large")).tag("large")
                }
                .pickerStyle(.segmented)

                Picker(store.t("settings.terminal"), selection: Binding(
                    get: { store.terminalApp ?? installedTerminals.first ?? "Terminal" },
                    set: { store.terminalApp = $0 }
                )) {
                    ForEach(installedTerminals, id: \.self) { Text($0).tag($0) }
                }

                Picker(store.t("settings.editor"), selection: Binding(
                    get: { store.editorApp ?? installedEditors.first ?? "Xcode" },
                    set: { store.editorApp = $0 }
                )) {
                    ForEach(installedEditors, id: \.self) { Text($0).tag($0) }
                }

                LabeledContent(store.t("settings.downloadsFolder")) {
                    HStack(spacing: 8) {
                        Text(store.downloadsURL.shortPath)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Button(store.t("settings.choose")) {
                            let panel = NSOpenPanel()
                            panel.canChooseDirectories = true
                            panel.canChooseFiles = false
                            if panel.runModal() == .OK, let url = panel.url {
                                store.downloadsFolder = url.path
                            }
                        }
                        .controlSize(.small)
                    }
                }

                LabeledContent(store.t("settings.fullDiskAccess")) {
                    Button(store.t("settings.openSystemSettings")) {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .controlSize(.small)
                }

                LabeledContent(store.t("settings.stateFile")) {
                    Text("~/Library/Application Support/Finder Plus/store.json")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
            .padding(20)
            .tabItem { Label(store.t("settings.general"), systemImage: "gearshape") }

            // App Icon Tab
            AppIconSettingsTab()
                .environmentObject(store)
                .tabItem { Label(store.t("settings.appIcon"), systemImage: "app.badge") }

            ProtectionSettingsTab()
                .tabItem { Label("Protection", systemImage: "lock.shield") }

            // Window & Tabs Tab
            Form {
                Toggle(store.t("settings.openLastFolder"), isOn: $store.openLastFolderOnLaunch)
                Toggle(store.t("settings.restoreTabs"), isOn: $store.restoreTabs)
                Toggle(store.t("settings.showInspectorDefault"), isOn: $store.showPreviewByDefault)
                Picker(store.t("settings.tabBarPosition"), selection: $store.tabBarPosition) {
                    Text("Top tab bar").tag("top")
                    Text(store.t("settings.inSidebar")).tag("side")
                }
                .pickerStyle(.segmented)
            }
            .padding(20)
            .tabItem { Label(store.t("settings.windowTabs"), systemImage: "macwindow") }

            // Shortcuts Tab
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    shortcutRow("⌘K", "Find anything: folders, files & words inside")
                    shortcutRow("⌘L", "Go to folder, search by name, or run command")
                    shortcutRow("Space", "Peek at a file")
                    shortcutRow("⌘Y", "System Quick Look")
                    shortcutRow("⌘D", "Toggle dual pane")
                    shortcutRow("⌘U", "Swap panes")
                    shortcutRow("F5 / F6", "Copy / Move selection to other pane")
                    shortcutRow("⌥⌘T", "Tidy current folder")
                    shortcutRow("⌥⌘K", "Open Smart Clean")
                    shortcutRow("⇧⌘H", "Go Home")
                    shortcutRow("⇧⌘K", "Connect to Server (SMB/NAS)")
                    shortcutRow("⇧⌘L", "Bookmark selection")
                    shortcutRow("⌥⌘S", "Toggle sidebar")
                    shortcutRow("⇧⌘P", "Toggle inspector pane")
                    shortcutRow("⇧⌘.", "Toggle hidden files")
                    shortcutRow("⌘1 / ⌘2 / ⌘4 / ⌘3", "Icons / List / Columns / Gallery view")
                    shortcutRow("⌘T / ⌘W", "New tab / Close tab")
                    shortcutRow("⌃Tab / ⌃⇧Tab", "Next / Previous tab")
                    shortcutRow("⇧⌘W", "Close window")
                    shortcutRow("⌃1–⌃9", "Switch workspace")
                    shortcutRow("⌥⇧⌘T", "Open folder in Terminal")
                    shortcutRow("⌥⇧⌘E", "Open folder in Editor")
                    shortcutRow("⌥Space", "Drop Shelf (from any app)")
                }
                .padding(18)
            }
            .tabItem { Label(store.t("settings.shortcuts"), systemImage: "keyboard") }
        }
        .frame(width: 590, height: 430)
        .tint(Theme.accent)
    }

    private func shortcutRow(_ keys: String, _ desc: String) -> some View {
        HStack {
            Text(keys)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(RoundedRectangle(cornerRadius: 5).fill(Color.secondary.opacity(0.16)))
                .frame(width: 145, alignment: .leading)
            Text(desc)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            Spacer()
        }
    }
}

private struct AppIconSettingsTab: View {
    @EnvironmentObject var store: AppStore
    @State private var previews: [AppIconVariant: NSImage] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(store.t("settings.chooseAppIcon"))
                    .font(.system(size: 14, weight: .semibold))
                Text(store.t("settings.appIconHint"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 5), spacing: 12) {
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
                                    .frame(width: 68, height: 68)
                            } else {
                                RoundedRectangle(cornerRadius: 14)
                                    .fill(Color.secondary.opacity(0.15))
                                    .frame(width: 68, height: 68)
                            }
                            Text(variant.title)
                                .font(.system(size: 11, weight: selected ? .bold : .medium))
                                .lineLimit(1)
                            Text(variant.subtitle)
                                .font(.system(size: 9.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .padding(.vertical, 10)
                        .padding(.horizontal, 6)
                        .frame(maxWidth: .infinity)
                        .background(
                            RoundedRectangle(cornerRadius: 12)
                                .fill(selected ? Theme.accent.opacity(0.18) : Color.secondary.opacity(0.06))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .strokeBorder(selected ? Theme.accent : Color.secondary.opacity(0.18), lineWidth: selected ? 2 : 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            Spacer()
        }
        .padding(20)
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
