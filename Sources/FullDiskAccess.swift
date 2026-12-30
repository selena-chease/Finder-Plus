import SwiftUI
import AppKit

/// macOS has no prompt an app can raise for Full Disk Access: the user turns it
/// on in System Settings. This finds out whether it is on, and leads there.
enum FullDiskAccess {
    /// Files only an app with Full Disk Access can open. Trying to open one
    /// raises no prompt, and makes macOS list the app under Full Disk Access.
    static var probes: [String] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return [home + "/Library/Application Support/com.apple.TCC/TCC.db",
                "/Library/Application Support/com.apple.TCC/TCC.db",
                home + "/Library/Safari/CloudTabs.db"]
    }

    static func isGranted(probes: [String] = FullDiskAccess.probes) -> Bool {
        probes.contains { path in
            let descriptor = open(path, O_RDONLY)
            guard descriptor >= 0 else { return false }
            close(descriptor)
            return true
        }
    }

    /// The first-start screen is shown until access is on or the user declines it.
    static func shouldAsk(declined: Bool, granted: Bool) -> Bool { !declined && !granted }

    @MainActor static func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    /// A running app keeps the access it started with, so a new grant needs a restart.
    @MainActor static func relaunch() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        // Opened once this run has ended, however long its quitting takes: opening
        // an app that is still running only brings it forward, and nothing restarted.
        process.arguments = ["-c", "n=0; while kill -0 \"$1\" 2>/dev/null && [ $n -lt 150 ]; do sleep 0.1; n=$((n+1)); done; /usr/bin/open \"$0\"",
                             Bundle.main.bundlePath, String(ProcessInfo.processInfo.processIdentifier)]
        try? process.run()
        NSApp.terminate(nil)
    }
}

struct FullDiskAccessSetupView: View {
    @Binding var granted: Bool
    @EnvironmentObject var store: AppStore
    @State private var openedSettings = false
    @State private var nowOn = false

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: nowOn ? "checkmark.shield.fill" : "lock.shield.fill")
                .font(.system(size: 54))
                .foregroundStyle(nowOn ? Theme.greenText : Theme.accentText)
            Text(nowOn ? "Full Disk Access is on" : "Allow Full Disk Access")
                .font(.system(size: 26, weight: .bold)).foregroundStyle(Theme.text)
            Text("Finder Plus is a file manager, so it needs to reach all of your folders. With Full Disk Access you are asked once, instead of separately for Desktop, Documents, Downloads, external drives and network volumes.")
                .font(.system(size: 13)).foregroundStyle(Theme.secondary)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)

            if !nowOn {
                VStack(alignment: .leading, spacing: 10) {
                    step(1, "Open System Settings")
                    step(2, "Turn on Finder Plus in the list that opens. If it is not listed, add it with the + button.")
                    step(3, "Come back here and relaunch Finder Plus.")
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fileOSCard()
            }

            HStack(spacing: 10) {
                if nowOn {
                    Button("Continue") { granted = true }
                        .keyboardShortcut(.defaultAction).controlSize(.large)
                } else {
                    Button("Not Now") { store.fullDiskAccessDeclined = true }
                        .controlSize(.large)
                    if openedSettings {
                        Button("Open System Settings") { FullDiskAccess.openSettings() }
                            .controlSize(.large)
                        Button("Relaunch Finder Plus") { FullDiskAccess.relaunch() }
                            .keyboardShortcut(.defaultAction).controlSize(.large)
                    } else {
                        Button("Open System Settings") {
                            openedSettings = true
                            FullDiskAccess.openSettings()
                        }
                        .keyboardShortcut(.defaultAction).controlSize(.large)
                    }
                }
            }
            .padding(.top, 4)

            if !nowOn {
                Text("Without it, macOS asks for each folder the first time Finder Plus reads it. You can turn it on later in System Settings → Privacy & Security.")
                    .font(.system(size: 11)).foregroundStyle(Theme.tertiary)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(40)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.windowBG)
        // If macOS lets the running app in at once, no restart is needed.
        .task {
            while !Task.isCancelled, !nowOn {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                if await Task.detached(operation: { FullDiskAccess.isGranted() }).value { nowOn = true }
            }
        }
    }

    private func step(_ number: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(number)").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.accentText)
                .frame(width: 16)
            Text(text).font(.system(size: 13)).foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
