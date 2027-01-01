import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// A Quick Action made in Automator and installed for this user or this Mac.
struct WorkflowAction: Equatable, Identifiable {
    /// The name macOS runs it by.
    let service: String
    /// The name to show, in the user's language if the workflow has it.
    let title: String
    /// The kinds of files it takes.
    let types: [String]
    var id: String { service }

    private static let message = "runWorkflowAsService"

    static var folders: [URL] {
        FileManager.default.urls(for: .libraryDirectory, in: [.userDomainMask, .localDomainMask]).map { $0.appendingPathComponent("Services", isDirectory: true) }
    }

    /// The installed Quick Actions that take files, by name, without those
    /// turned off in System Settings.
    static func installed(in folders: [URL] = folders,
                          status: [String: Any] = QuickActionSettings.dictionary("NSServicesStatus")) -> [WorkflowAction] {
        var names: Set<String> = []
        return folders.flatMap { (try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil)) ?? [] }
            .filter { $0.pathExtension == "workflow" }
            .flatMap(actions)
            // macOS runs them by name, so a second one of the same name can't be reached.
            .filter { isOn($0.service, status) && names.insert($0.service).inserted }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    private static func actions(of workflow: URL) -> [WorkflowAction] {
        // Read the file: a `Bundle` would keep showing the workflow as it was at first.
        guard let data = try? Data(contentsOf: workflow.appendingPathComponent("Contents/Info.plist")),
              let info = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any],
              let services = info["NSServices"] as? [[String: Any]] else { return [] }
        return services.compactMap { service in
            guard service["NSMessage"] as? String == message, isForFinder(service["NSRequiredContext"]),
                  let name = (service["NSMenuItem"] as? [String: Any])?["default"] as? String,
                  let types = service["NSSendFileTypes"] as? [String], !types.isEmpty else { return nil }
            let title = Bundle(url: workflow)?.localizedString(forKey: name, value: name, table: "ServicesMenu") ?? name
            return WorkflowAction(service: name, title: title, types: types)
        }
    }

    /// A workflow can be limited to certain apps. Those for Finder belong here too.
    private static func isForFinder(_ context: Any?) -> Bool {
        let contexts = context as? [[String: Any]] ?? (context as? [String: Any]).map { [$0] } ?? []
        return contexts.isEmpty || contexts.contains { context in
            let apps = context["NSApplicationIdentifier"]
            return apps == nil || (apps as? [String] ?? [apps as? String ?? ""]).contains("com.apple.finder")
        }
    }

    private static func isOn(_ name: String, _ status: [String: Any]) -> Bool {
        // The key starts with the app the service belongs to. Another workflow's name can end with this one's.
        guard let entry = status.first(where: { key, _ in
            key.range(of: " - ").map { key[$0.upperBound...] == "\(name) - \(message)" } == true
        })?.value as? [String: Any] else { return true }
        if let modes = entry["presentation_modes"] as? [String: Any] {
            let shown = ["ContextMenu", "FinderPreview"].compactMap { modes[$0] as? Bool }
            return shown.isEmpty || shown.contains(true)
        }
        return entry["enabled_context_menu"] as? Bool ?? true
    }

    /// Whether it takes every one of the files.
    func takes(_ kinds: [UTType]) -> Bool {
        kinds.allSatisfy { kind in
            types.contains { type in type == UTType.item.identifier || UTType(type).map(kind.conforms) == true }
        }
    }

    static func kinds(of urls: [URL]) -> [UTType] {
        Array(Set(urls.map { url in
            let file = url.resolvingSymlinksInPath()
            return (try? file.resourceValues(forKeys: [.contentTypeKey]))?.contentType ?? UTType(filenameExtension: file.pathExtension) ?? .data
        }))
    }

    /// Hands the files to macOS, which runs the workflow as it does for Finder:
    /// outside this app and with its own permissions. Replaced in tests.
    @MainActor static var run: (WorkflowAction, [URL]) -> Bool = { action, urls in
        let board = NSPasteboard.withUniqueName()
        board.clearContents()
        let started = board.writeObjects(urls.map { $0.absoluteURL as NSURL }) && NSPerformService(action.service, board)
        // The workflow reads the files after the call has returned.
        DispatchQueue.main.asyncAfter(deadline: .now() + (started ? 60 : 0)) { board.releaseGlobally() }
        return started
    }
}

/// What the user chose under Finder in the Extensions settings of macOS.
enum QuickActionSettings {
    static func dictionary(_ key: String) -> [String: Any] {
        CFPreferencesAppSynchronize("pbs" as CFString)
        return CFPreferencesCopyAppValue(key as CFString, "pbs" as CFString) as? [String: Any] ?? [:]
    }
}

/// Finder's own Quick Actions, which macOS doesn't offer to other apps.
enum BuiltInQuickAction: String, CaseIterable, Identifiable {
    case rotateLeft = "Rotate Left"
    case rotateRight = "Rotate Right"
    case createPDF = "Create PDF"
    case removeBackground = "Remove Background"

    var id: String { rawValue }

    private var setting: String {
        switch self {
        // macOS has one switch for both directions.
        case .rotateLeft, .rotateRight: return "APPEXTENSION-com.apple.finder.RotateQuickAction"
        case .createPDF: return "APPEXTENSION-com.apple.finder.CreatePDFQuickAction"
        case .removeBackground: return "is.workflow.actions.image.removebackground"
        }
    }

    static func available(for urls: [URL], active: [String: Any] = QuickActionSettings.dictionary("FinderActive")) -> [BuiltInQuickAction] {
        allCases.filter { active[$0.setting] as? Bool != false && $0.takes(urls) }
    }

    private func takes(_ urls: [URL]) -> Bool {
        guard !urls.isEmpty else { return false }
        switch self {
        case .rotateLeft, .rotateRight: return urls.allSatisfy(ImageTools.canRotate)
        // A single PDF is one already.
        case .createPDF: return urls.allSatisfy(ImageTools.isCompressible) && (urls.count > 1 || ImageTools.isImage(urls[0]))
        case .removeBackground: return urls.allSatisfy(ImageTools.isImage)
        }
    }
}

struct QuickActionMenuItems: View {
    let urls: [URL]
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore

    var body: some View {
        let builtIn = BuiltInQuickAction.available(for: urls)
        let kinds = WorkflowAction.kinds(of: urls)
        let workflows = WorkflowAction.installed().filter { $0.takes(kinds) }
        ForEach(builtIn) { action in Button(store.t(action.rawValue)) { window.perform(action, on: urls, store: store) } }
        if !builtIn.isEmpty, !workflows.isEmpty { Divider() }
        ForEach(workflows) { action in
            Button { window.run(action, on: urls, store: store) } label: { Text(verbatim: action.title) }
        }
        if builtIn.isEmpty, workflows.isEmpty { Button(store.t("No Quick Actions")) {}.disabled(true) }
    }
}

extension WindowState {
    func run(_ action: WorkflowAction, on urls: [URL], store: AppStore) {
        if WorkflowAction.run(action, shownOrder(urls)) { statusMessage = String(format: store.t("Started “%@”"), action.title) }
        else { errorMessage = String(format: store.t("“%@” could not be started."), action.title) }
    }

    func perform(_ action: BuiltInQuickAction, on urls: [URL], store: AppStore) {
        let urls = shownOrder(urls), suffix = store.t("background removed")
        let done: String
        switch action {
        case .rotateLeft, .rotateRight: done = "Rotated pictures: %d"
        case .createPDF: done = "Created PDFs: %d"
        case .removeBackground: done = "Backgrounds removed: %d"
        }
        runFileTool(label: action.rawValue, done: done, showsSizes: false, total: urls.count, store: store) { flag, progress in
            switch action {
            case .rotateLeft, .rotateRight: return ImageTools.rotate(urls, right: action == .rotateRight, cancelFlag: flag, onProgress: progress)
            case .createPDF: return ImageTools.createPDF(urls, cancelFlag: flag, onProgress: progress)
            case .removeBackground: return ImageTools.removeBackground(urls, suffix: suffix, cancelFlag: flag, onProgress: progress)
            }
        }
    }
}
