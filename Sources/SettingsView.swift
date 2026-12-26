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
                Picker("Appearance", selection: $store.appearance) {
                    Text("Dark").tag("dark")
                    Text("Light").tag("light")
                    Text("System").tag("system")
                }
                .pickerStyle(.segmented)

                Picker("Icon density", selection: $store.iconDensity) {
                    Text("Small").tag("small")
                    Text("Medium").tag("medium")
                    Text("Large").tag("large")
                }
                .pickerStyle(.segmented)

                Picker("Terminal", selection: Binding(
                    get: { store.terminalApp ?? installedTerminals.first ?? "Terminal" },
                    set: { store.terminalApp = $0 }
                )) {
                    ForEach(installedTerminals, id: \.self) { Text($0).tag($0) }
                }

                Picker("Editor", selection: Binding(
                    get: { store.editorApp ?? installedEditors.first ?? "Xcode" },
                    set: { store.editorApp = $0 }
                )) {
                    ForEach(installedEditors, id: \.self) { Text($0).tag($0) }
                }

                LabeledContent("Downloads folder") {
                    HStack(spacing: 8) {
                        Text(store.downloadsURL.shortPath)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Button("Choose…") {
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

                LabeledContent("Full Disk Access") {
                    Button("Open System Settings…") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .controlSize(.small)
                }

                LabeledContent("State file") {
                    Text("~/Library/Application Support/Finder Plus/store.json")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
            .padding(20)
            .tabItem { Label("General", systemImage: "gearshape") }

            // Window & Tabs Tab
            Form {
                Toggle("Open last folder on launch instead of Home", isOn: $store.openLastFolderOnLaunch)
                Toggle("Restore tabs across launches", isOn: $store.restoreTabs)
                Toggle("Show inspector pane by default", isOn: $store.showPreviewByDefault)
                Picker("Tab bar position", selection: $store.tabBarPosition) {
                    Text("In toolbar").tag("top")
                    Text("Under toolbar").tag("under")
                    Text("In sidebar").tag("side")
                }
                .pickerStyle(.segmented)
            }
            .padding(20)
            .tabItem { Label("Window & Tabs", systemImage: "macwindow") }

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
                    shortcutRow("⇧⌘L", "Add link to Bookmarks")
                    shortcutRow("⇧⌘P", "Toggle inspector pane")
                    shortcutRow("⇧⌘.", "Toggle hidden files")
                    shortcutRow("⌘1 / ⌘2 / ⌘4 / ⌘3", "Icons / List / Columns / Gallery view")
                    shortcutRow("⌘+ / ⌘−", "Larger / smaller icons")
                    shortcutRow("⌘T / ⌘W", "New tab / Close tab")
                    shortcutRow("⌃1–⌃9", "Switch workspace")
                    shortcutRow("⌥⇧⌘T", "Open folder in Terminal")
                    shortcutRow("⌥⇧⌘E", "Open folder in Editor")
                    shortcutRow("⌥Space", "Drop Shelf (from any app)")
                }
                .padding(18)
            }
            .tabItem { Label("Shortcuts", systemImage: "keyboard") }
        }
        .frame(width: 520, height: 340)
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
