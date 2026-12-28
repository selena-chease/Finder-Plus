import SwiftUI
import AppKit

@MainActor
final class ProtectionController: ObservableObject {
    static let shared = ProtectionController()
    let keys = ProtectionKeyStore.standard
    @Published private(set) var configured: Bool
    @Published private(set) var busy = false

    private init() { configured = ProtectionKeyStore.standard.isConfigured }

    func create(_ password: String) async throws {
        try await run { keys in try keys.create(password: password) }
        configured = keys.isConfigured
    }
    func change(current: String, new: String) async throws {
        try await run { keys in try keys.change(current: current, new: new) }
    }
    func recover(from url: URL, password: String) async throws {
        try await run { keys in try keys.restore(from: url, password: password) }
        configured = keys.isConfigured
    }
    func backup(to url: URL) async throws { try await run { keys in try keys.backup(to: url) } }

    struct Outcome: Identifiable {
        let id = UUID()
        let source: URL
        let output: URL?
        let message: String
        let isWarning: Bool
    }

    func protect(_ urls: [URL], password: String, trashOriginal: Bool) async throws -> [Outcome] {
        try await run { keys in
            let master = try keys.unlock(password: password)
            return urls.map { url in
                do {
                    let sourcePath = url.resolvingSymlinksInPath().standardizedFileURL.path
                    let keyPath = keys.recordURL.resolvingSymlinksInPath().standardizedFileURL.path
                    guard keyPath != sourcePath, !keyPath.hasPrefix(sourcePath.hasSuffix("/") ? sourcePath : sourcePath + "/") else {
                        throw ProtectionError.io(L("Do not protect the folder containing the master recovery record."))
                    }
                    let result = try ProtectedArchive.protect(url, master: master, trashOriginal: trashOriginal)
                    return Outcome(source: url, output: result.archive,
                        message: result.warning ?? (result.originalTrashed ? L("Encrypted; original moved to Trash") : L("Encrypted copy created; original unchanged")),
                        isWarning: result.warning != nil)
                } catch { return Outcome(source: url, output: nil, message: error.localizedDescription, isWarning: true) }
            }
        }
    }

    func unlock(_ urls: [URL], password: String, destination: URL) async throws -> [Outcome] {
        try await run { keys in
            let master = try keys.unlock(password: password)
            return urls.map { url in
                do {
                    let output = try ProtectedArchive.restore(url, into: destination, master: master)
                    return Outcome(source: url, output: output, message: L("Decrypted copy created; encrypted item retained"), isWarning: false)
                } catch { return Outcome(source: url, output: nil, message: error.localizedDescription, isWarning: true) }
            }
        }
    }

    private func run<T>(_ operation: @escaping (ProtectionKeyStore) throws -> T) async throws -> T {
        guard !busy else { throw ProtectionError.busy }
        busy = true
        defer { busy = false }
        let keys = keys
        return try await Task.detached(priority: .userInitiated) { try operation(keys) }.value
    }
}

struct ProtectionSettingsTab: View {
    @ObservedObject private var protection = ProtectionController.shared
    @State private var currentPassword = ""
    @State private var newPassword = ""
    @State private var confirmation = ""
    @State private var recoveryURL: URL?
    @State private var recoveryPassword = ""
    @State private var status: String?
    @State private var failed = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    Image(systemName: protection.configured ? "lock.shield.fill" : "lock.shield")
                        .font(.system(size: 30)).foregroundStyle(Theme.accentText)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Master Password").font(.title2.bold())
                        Text(protection.configured ? "Password protection is configured" : "Set up password protection")
                            .font(.subheadline).foregroundStyle(Theme.secondary)
                    }
                    Spacer()
                }
                Text("Protect files and folders from their context menu. Finder Plus encrypts the contents, and asks for your master password whenever you unlock a protected item.")
                    .font(.system(size: 12)).foregroundStyle(Theme.secondary)
                PanelCard(padding: 14) {
                    if protection.configured {
                        SecureField("Current password", text: $currentPassword).textFieldStyle(.roundedBorder)
                    }
                    SecureField(protection.configured ? "New password" : "Password", text: $newPassword)
                        .textFieldStyle(.roundedBorder)
                    SecureField("Confirm password", text: $confirmation).textFieldStyle(.roundedBorder)
                    HStack {
                        if protection.busy { ProgressView().controlSize(.small) }
                        Spacer()
                        Button(protection.configured ? "Change Master Password" : "Set Master Password") { savePassword() }
                            .disabled(protection.busy || newPassword.isEmpty || newPassword != confirmation || (protection.configured && currentPassword.isEmpty))
                    }
                }
                PanelCard(padding: 14) {
                    Text("Recovery record").font(.headline)
                    Text("Keep a backup of the encrypted recovery record somewhere safe. You need both the record and its password to unlock your items on another Mac or after reinstalling. There is no password reset.")
                        .font(.caption).foregroundStyle(Theme.secondary)
                    if protection.configured {
                        Button("Back Up Recovery Record…") { backup() }.disabled(protection.busy)
                        Text("After changing your password, create a new backup. Older recovery records still work with their old password.")
                            .font(.caption).foregroundStyle(Theme.tertiary)
                    } else {
                        Button("Restore Recovery Record…") { chooseRecovery() }.disabled(protection.busy)
                        if let url = recoveryURL {
                            Text(url.lastPathComponent).font(.caption).lineLimit(1)
                            SecureField("Recovery record password", text: $recoveryPassword).textFieldStyle(.roundedBorder)
                            Button("Restore") { restore(url) }.disabled(protection.busy || recoveryPassword.isEmpty)
                        }
                    }
                }
                if let status {
                    Label(status, systemImage: failed ? "exclamationmark.triangle" : "checkmark.circle")
                        .font(.system(size: 12)).foregroundStyle(failed ? Theme.redText : Theme.greenText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(20)
        }
    }

    private func savePassword() {
        let current = currentPassword, new = newPassword, change = protection.configured
        currentPassword = ""; newPassword = ""; confirmation = ""; status = nil
        Task {
            do {
                if change { try await protection.change(current: current, new: new) }
                else { try await protection.create(new) }
                failed = false; status = change ? L("Master password changed. Existing protected items still work.") : L("Master password set. Back up your recovery record.")
            } catch { failed = true; status = error.localizedDescription }
        }
    }
    private func backup() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Finder Plus Recovery.json"
        panel.canCreateDirectories = true
        panel.prompt = L("Back Up")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            do { try await protection.backup(to: url); failed = false; status = L("Recovery record saved.") }
            catch { failed = true; status = error.localizedDescription }
        }
    }
    private func chooseRecovery() {
        let panel = NSOpenPanel(); panel.canChooseFiles = true; panel.canChooseDirectories = false
        panel.prompt = L("Choose Recovery Record")
        if panel.runModal() == .OK { recoveryURL = panel.url }
    }
    private func restore(_ url: URL) {
        let password = recoveryPassword; recoveryPassword = ""
        Task {
            do { try await protection.recover(from: url, password: password); recoveryURL = nil; failed = false; status = L("Recovery record restored.") }
            catch { failed = true; status = error.localizedDescription }
        }
    }
}

struct ProtectionActionSheet: View {
    enum Action { case protect, unlock }
    let urls: [URL]
    let action: Action
    @EnvironmentObject var window: WindowState
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var protection = ProtectionController.shared
    @State private var password = ""
    @State private var confirmation = ""
    @State private var trashOriginal = false
    @State private var destination: URL?
    @State private var error: String?
    @State private var outcomes: [ProtectionController.Outcome]?
    @State private var confirmTrash = false

    private var isProtecting: Bool { action == .protect }
    private var title: String { isProtecting ? L("Protect Files & Folders") : L("Unlock Protected Items") }
    private var firstOutput: URL? { outcomes?.compactMap(\.output).first }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: isProtecting ? "lock.shield.fill" : "lock.open.fill")
                    .font(.system(size: 30)).foregroundStyle(Theme.accentText)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.title2.bold())
                    Text(urls.count == 1 ? urls[0].lastPathComponent : L("\(urls.count) selected items"))
                        .font(.subheadline).foregroundStyle(Theme.secondary).lineLimit(1)
                }
                Spacer()
            }
            if let outcomes {
                resultsView(outcomes)
            } else if !protection.configured {
                if isProtecting {
                    Text("Create your master password first. It will be required for all protected items.")
                        .font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    SecureField("Master password", text: $password).textFieldStyle(.roundedBorder)
                    SecureField("Confirm master password", text: $confirmation).textFieldStyle(.roundedBorder)
                    Text("There is no password reset. Back up your recovery record in Settings → Protection.")
                        .font(.caption).foregroundStyle(Theme.secondary)
                    HStack {
                        Spacer()
                        Button("Cancel") { dismiss() }.disabled(protection.busy)
                        Button("Set Password") { configure() }
                            .disabled(protection.busy || password.isEmpty || password != confirmation)
                            .keyboardShortcut(.defaultAction)
                    }
                } else {
                    Text("Restore your recovery record in Settings → Protection before unlocking this item. Creating a different master password will not unlock existing protected files.")
                        .font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    HStack { Spacer(); Button("Close") { dismiss() } }
                }
            } else {
                Text(isProtecting ? "Create an encrypted .finderlock item alongside each original. The file or folder name may remain visible, but its contents are encrypted." : "Enter the master password to restore a decrypted copy. The encrypted item stays locked and unchanged.")
                    .font(.system(size: 12)).foregroundStyle(Theme.secondary)
                SecureField("Master password", text: $password).textFieldStyle(.roundedBorder)
                    .disabled(protection.busy)
                if isProtecting {
                    Toggle("Move originals to Trash after verifying encryption", isOn: $trashOriginal)
                        .toggleStyle(.checkbox).disabled(protection.busy)
                    Text(trashOriginal ? "The originals in Trash remain unencrypted until you remove them. Backups and other copies are unaffected." : "The original files will remain unencrypted and unchanged. Remove the originals separately if you want only the encrypted copies.")
                        .font(.caption).foregroundStyle(trashOriginal ? Theme.orangeText : Theme.secondary)
                } else {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Restore to").font(.caption).foregroundStyle(Theme.secondary)
                            Text(destination?.path ?? urls.first?.deletingLastPathComponent().path ?? L("Choose a folder"))
                                .font(.system(size: 12)).lineLimit(2)
                        }
                        Spacer()
                        Button("Choose…") { chooseDestination() }.disabled(protection.busy)
                    }
                    Text("The restored copy is not password protected. Existing files are never overwritten.")
                        .font(.caption).foregroundStyle(Theme.orangeText)
                }
                HStack {
                    if protection.busy { ProgressView().controlSize(.small); Text("Processing…").font(.caption) }
                    Spacer()
                    Button("Cancel") { dismiss() }.disabled(protection.busy)
                    Button(isProtecting ? "Protect" : "Unlock Copy") {
                        if isProtecting && trashOriginal { confirmTrash = true } else { perform() }
                    }
                    .disabled(protection.busy || password.isEmpty || urls.isEmpty)
                    .keyboardShortcut(.defaultAction)
                }
            }
            if protection.busy && !protection.configured { ProgressView().controlSize(.small) }
            if let error { Label(error, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(Theme.redText) }
        }
        .padding(22).frame(width: 460)
        .interactiveDismissDisabled(protection.busy)
        .confirmationDialog("Move originals to Trash after successful protection?", isPresented: $confirmTrash, titleVisibility: .visible) {
            Button("Encrypt and Move Originals to Trash", role: .destructive) { perform() }
            Button("Cancel", role: .cancel) { }
        } message: { Text("Only successfully encrypted and verified items will be moved. Trash is not password protected.") }
    }

    private func resultsView(_ outcomes: [ProtectionController.Outcome]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("\(outcomes.filter { $0.output != nil }.count) of \(outcomes.count) items completed")
                .font(.headline)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(outcomes) { outcome in
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: outcome.isWarning ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                                .foregroundStyle(outcome.isWarning ? Theme.orangeText : Theme.greenText)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(outcome.output?.lastPathComponent ?? outcome.source.lastPathComponent).font(.system(size: 12, weight: .semibold)).lineLimit(2)
                                Text(outcome.message).font(.caption).foregroundStyle(Theme.secondary)
                            }
                            Spacer()
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.frame(maxHeight: 230)
            HStack {
                if let output = firstOutput {
                    Button("Show in Folder") { dismiss(); window.openFolder(output.deletingLastPathComponent()); window.focusedBrowser.selection = [output] }
                    if !isProtecting { Button("Open Restored Item") { dismiss(); window.open([output]) } }
                }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
    }

    private func configure() {
        let entered = password; password = ""; confirmation = ""; error = nil
        Task {
            do { try await protection.create(entered); password = entered }
            catch { self.error = error.localizedDescription }
        }
    }
    private func chooseDestination() {
        let panel = NSOpenPanel(); panel.canChooseDirectories = true; panel.canChooseFiles = false
        panel.canCreateDirectories = true; panel.prompt = L("Restore Here")
        if panel.runModal() == .OK { destination = panel.url }
    }
    private func perform() {
        let entered = password; password = ""; error = nil
        let selected = urls
        let trash = trashOriginal
        let outputDirectory = destination ?? selected.first?.deletingLastPathComponent()
        Task {
            do {
                if isProtecting { outcomes = try await protection.protect(selected, password: entered, trashOriginal: trash) }
                else if let outputDirectory { outcomes = try await protection.unlock(selected, password: entered, destination: outputDirectory) }
                else { throw ProtectionError.unsafeOutput }
                await window.reloadAllPanes()
            } catch { self.error = error.localizedDescription }
        }
    }
}
