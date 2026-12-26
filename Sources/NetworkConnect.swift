import SwiftUI
import AppKit
import NetFS
import Security

struct DiscoveredServer: Identifiable, Hashable {
    let name: String
    let host: String
    var address: String { "smb://\(host)" }
    var id: String { "\(name)|\(host)" }
}

@MainActor
final class BonjourBrowser: NSObject, ObservableObject, NetServiceBrowserDelegate, NetServiceDelegate {
    static let shared = BonjourBrowser()
    @Published var servers: [DiscoveredServer] = []
    @Published private(set) var isDiscovering = false

    private let browser = NetServiceBrowser()
    private var services: [NetService] = []

    func start() {
        guard !isDiscovering else { return }
        isDiscovering = true
        browser.delegate = self
        browser.searchForServices(ofType: "_smb._tcp.", inDomain: "local.")
    }

    nonisolated func netServiceBrowser(_ browser: NetServiceBrowser, didNotSearch errorDict: [String: NSNumber]) {
        Task { @MainActor in self.isDiscovering = false }
    }

    nonisolated func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        Task { @MainActor in
            guard !self.services.contains(where: { $0.name == service.name }) else { return }
            self.services.append(service)
            service.delegate = self
            service.resolve(withTimeout: 5)
        }
    }

    nonisolated func netServiceBrowser(_ browser: NetServiceBrowser, didRemove service: NetService, moreComing: Bool) {
        Task { @MainActor in
            self.services.removeAll { $0.name == service.name }
            self.servers.removeAll { $0.name == service.name }
        }
    }

    nonisolated func netServiceDidResolveAddress(_ sender: NetService) {
        let name = sender.name
        let host = sender.hostName?.trimmingCharacters(in: CharacterSet(charactersIn: ".")) ?? "\(name).local"
        Task { @MainActor in
            let entry = DiscoveredServer(name: name, host: host)
            if !self.servers.contains(entry) {
                self.servers.append(entry)
                self.servers.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            }
        }
    }
}

enum NetworkMount {
    struct MountError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static func mount(address: String, user: String, password: String) async -> Result<String, MountError> {
        await Task.detached(priority: .userInitiated) {
            guard let url = URL(string: address),
                  let scheme = url.scheme?.lowercased(),
                  ["smb", "afp", "nfs"].contains(scheme),
                  url.host != nil else {
                return .failure(MountError(message: "Enter a valid server address, e.g. smb://server.local/share"))
            }
            var mountpoints: Unmanaged<CFArray>?
            let status = NetFSMountURLSync(
                url as CFURL,
                nil,
                user.isEmpty ? nil : user as CFString,
                password.isEmpty ? nil : password as CFString,
                nil,
                nil,
                &mountpoints
            )
            if status == 0,
               let points = mountpoints?.takeRetainedValue() as? [String],
               let first = points.first {
                return .success(first)
            }
            let reason = String(cString: strerror(status))
            return .failure(MountError(message: "Couldn’t connect (\(status)): \(reason)"))
        }.value
    }
}

enum KeychainHelper {
    static func save(password: String, server: String, account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassInternetPassword,
            kSecAttrServer as String: server,
            kSecAttrAccount as String: account,
            kSecAttrProtocol as String: kSecAttrProtocolSMB,
            kSecValueData as String: Data(password.utf8),
        ]
        SecItemDelete(query as CFDictionary)
        SecItemAdd(query as CFDictionary, nil)
    }

    static func load(server: String, account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassInternetPassword,
            kSecAttrServer as String: server,
            kSecAttrAccount as String: account,
            kSecAttrProtocol as String: kSecAttrProtocolSMB,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

struct ConnectServerSheet: View {
    let server: NetworkServer
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var window: WindowState
    @ObservedObject private var bonjour = BonjourBrowser.shared
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var address = ""
    @State private var username = ""
    @State private var password = ""
    @State private var rememberPassword = true
    @State private var connecting = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "network")
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.accent)
                Text("Connect to Server")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Theme.text)
                Spacer()
                StatusPill(text: "BETA", color: Theme.accent)
            }

            HStack {
                Button {
                    bonjour.start()
                } label: {
                    Label(bonjour.isDiscovering ? "Discovering nearby servers…" : "Discover Nearby Servers", systemImage: "network")
                }
                .disabled(bonjour.isDiscovering)
                Spacer()
            }

            if !bonjour.servers.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("ON YOUR NETWORK")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Theme.tertiary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(bonjour.servers) { found in
                                Chip(label: found.name, active: address == found.address, symbol: "externaldrive.connected.to.line.below") {
                                    name = found.name
                                    address = found.address
                                }
                            }
                        }
                    }
                }
            }

            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 9) {
                GridRow {
                    Text("Address").font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    TextField("smb://server.local/share", text: $address)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 340)
                }
                GridRow {
                    Text("Name").font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    TextField("Shown in sidebar", text: $name)
                        .textFieldStyle(.roundedBorder)
                }
                GridRow {
                    Text("User").font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    TextField("Optional (blank for Guest)", text: $username)
                        .textFieldStyle(.roundedBorder)
                }
                GridRow {
                    Text("Password").font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    SecureField("Optional", text: $password)
                        .textFieldStyle(.roundedBorder)
                }
            }

            Toggle("Remember password in Keychain", isOn: $rememberPassword)
                .toggleStyle(.checkbox)
                .font(.caption)
                .foregroundStyle(Theme.secondary)

            if let error {
                Text(error).font(.caption).foregroundStyle(Theme.red)
            }

            HStack {
                if connecting { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save Server") { saveServer() }
                    .disabled(connecting || address.isEmpty)
                Button("Connect") { connect() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(connecting || address.isEmpty)
            }
        }
        .padding(20)
        .background(Theme.card)
        .onAppear {
            name = server.name
            address = server.address == "smb://" ? "" : server.address
            username = server.username
            if let host = URL(string: server.address)?.host, !server.username.isEmpty {
                password = KeychainHelper.load(server: host, account: server.username) ?? ""
            }
        }
    }

    private func saveServer() {
        let addr = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: addr), let scheme = url.scheme?.lowercased(),
              ["smb", "afp", "nfs"].contains(scheme), let host = url.host, !host.isEmpty else {
            error = "Enter a valid server address, e.g. smb://server.local/share"
            return
        }
        let display = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        if let idx = store.networkServers.firstIndex(where: { $0.id == server.id || $0.address == addr }) {
            store.networkServers[idx].name = display.isEmpty ? host : display
            if store.networkServers[idx].address != addr { store.networkServers[idx].mountPath = nil }
            store.networkServers[idx].address = addr
            store.networkServers[idx].username = user
        } else {
            store.networkServers.append(NetworkServer(name: display.isEmpty ? host : display, address: addr, username: user))
        }
        if rememberPassword && !password.isEmpty && !user.isEmpty { KeychainHelper.save(password: password, server: host, account: user) }
        dismiss()
    }

    private func connect() {
        connecting = true
        error = nil
        let addr = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let user = username
        let pass = password
        Task {
            let result = await NetworkMount.mount(address: addr, user: user, password: pass)
            connecting = false
            switch result {
            case .success(let mountPath):
                if rememberPassword, !pass.isEmpty, !user.isEmpty, let host = URL(string: addr)?.host {
                    KeychainHelper.save(password: pass, server: host, account: user)
                }
                let displayName = name.isEmpty ? (URL(string: addr)?.host ?? addr) : name
                if let idx = store.networkServers.firstIndex(where: { $0.id == server.id }) {
                    store.networkServers[idx].name = displayName
                    store.networkServers[idx].address = addr
                    store.networkServers[idx].username = user
                    store.networkServers[idx].mountPath = mountPath
                } else {
                    var newServer = NetworkServer(name: displayName, address: addr, username: user)
                    newServer.mountPath = mountPath
                    store.networkServers.append(newServer)
                }
                window.openFolder(URL(fileURLWithPath: mountPath))
                dismiss()
            case .failure(let mountError):
                error = mountError.localizedDescription
            }
        }
    }
}
