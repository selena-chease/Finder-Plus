import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The apps that can open a group of files.
struct OpenWithApps: Equatable {
    struct App: Equatable, Identifiable {
        let url: URL
        let name: String
        var id: String { url.path }
    }

    /// The app all of the files open in by default; `nil` when they differ.
    let preferred: App?
    /// The other apps that can open every one of the files, by name.
    let others: [App]

    static func find(for urls: [URL], in workspace: NSWorkspace = .shared) -> OpenWithApps {
        // One file of each kind is enough: a large selection must not hold up the menu.
        // For the same reason only the first files are looked at one by one.
        var kinds: Set<String> = []
        let samples = urls.enumerated().filter { index, url in
            index < 200 ? kinds.insert(kind(of: url)).inserted : !url.pathExtension.isEmpty && kinds.insert(url.pathExtension.lowercased()).inserted
        }.map(\.element)
        return combine(samples.map { (workspace.urlForApplication(toOpen: $0), workspace.urlsForApplications(toOpen: $0)) }, version: version)
    }

    /// Without an extension only the file itself says what it is.
    private static func kind(of url: URL) -> String {
        // Get Info can give one file an app of its own.
        if getxattr(url.path, "com.apple.LaunchServices.OpenWith", nil, 0, 0, 0) > 0 { return url.path }
        guard url.pathExtension.isEmpty else { return url.pathExtension.lowercased() }
        return (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType?.identifier ?? url.path
    }

    static func combine(_ found: [(preferred: URL?, all: [URL])], version: (URL) -> String?) -> OpenWithApps {
        guard let first = found.first else { return OpenWithApps(preferred: nil, others: []) }
        // The default app isn't always among the ones macOS lists.
        let lists = found.map { ($0.preferred.map { [$0] } ?? []) + $0.all }
        let everywhere = lists.dropFirst().reduce(Set(lists[0].map(\.path))) { $0.intersection($1.map(\.path)) }
        let preferred = found.allSatisfy { $0.preferred?.path == first.preferred?.path } ? first.preferred : nil

        var seen: Set<String> = []
        let shared = lists[0].filter { everywhere.contains($0.path) && seen.insert($0.path).inserted }
        let copies = Dictionary(grouping: shared, by: plainName)
        // Several copies of an app are told apart by version; the same version is listed once.
        var names: Set<String> = []
        let ordered = shared.filter { $0.path == preferred?.path } + shared.filter { $0.path != preferred?.path }
        let apps = ordered.compactMap { url -> App? in
            var name = plainName(url)
            if copies[name, default: []].count > 1, let version = version(url) { name += " (\(version))" }
            return names.insert(name).inserted ? App(url: url, name: name) : nil
        }
        return OpenWithApps(preferred: apps.first { $0.url.path == preferred?.path },
                            others: apps.filter { $0.url.path != preferred?.path }
                                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending })
    }

    private static func plainName(_ app: URL) -> String {
        let name = FileManager.default.displayName(atPath: app.path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    private static func version(_ app: URL) -> String? {
        Bundle(url: app)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    }
}

/// The contents of the Open With menu: the default app, the others, and any other app.
struct OpenWithMenuItems: View {
    let urls: [URL]
    @EnvironmentObject var window: WindowState

    var body: some View {
        let apps = OpenWithApps.find(for: urls)
        if let app = apps.preferred {
            button(app, title: Text("\(app.name) (default)"))
            Divider()
        }
        ForEach(apps.others) { button($0, title: Text(verbatim: $0.name)) }
        if !apps.others.isEmpty { Divider() }
        Button("Other…") { window.chooseAppToOpen(urls) }
    }

    private func button(_ app: OpenWithApps.App, title: Text) -> some View {
        Button { window.open(urls, with: app.url) } label: {
            Label { title } icon: { Image(nsImage: Self.icon(app.url)) }
        }
        // macOS 27 hides the pictures in menus that don't ask for them.
        .labelStyle(.titleAndIcon)
    }

    private static func icon(_ app: URL) -> NSImage {
        let full = NSWorkspace.shared.icon(forFile: app.path)
        let icon = full.copy() as? NSImage ?? full
        icon.size = NSSize(width: 16, height: 16)
        return icon
    }
}

extension WindowState {
    /// Opens files in the given app this once; their default app stays the same.
    func open(_ urls: [URL], with app: URL) {
        guard !urls.isEmpty else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        // The error is shown here; macOS's own alert would blame the file when the app is gone.
        configuration.promptsUserIfNeeded = false
        Task {
            do {
                _ = try await NSWorkspace.shared.open(urls, withApplicationAt: app, configuration: configuration)
                for url in urls { store?.addRecent(url) }
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    func chooseAppToOpen(_ urls: [URL]) {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        panel.prompt = L("Open")
        if panel.runModal() == .OK, let app = panel.url { open(urls, with: app) }
    }
}
