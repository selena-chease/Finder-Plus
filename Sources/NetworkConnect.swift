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

    func stop() {
        guard isDiscovering || !servers.isEmpty else { return }
        browser.stop()
        services.forEach { $0.stop() }
        isDiscovering = false
        services = []
        servers = []
    }

    nonisolated func netServiceBrowser(_ browser: NetServiceBrowser, didNotSearch errorDict: [String: NSNumber]) {
        Task { @MainActor in self.isDiscovering = false }
    }

    nonisolated func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        Task { @MainActor in
            guard self.isDiscovering, !self.services.contains(where: { $0.name == service.name }) else { return }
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
            // An answer can still arrive just after discovery was stopped.
            guard self.isDiscovering else { return }
            let entry = DiscoveredServer(name: name, host: host)
            if !self.servers.contains(entry) {
                self.servers.append(entry)
                self.servers.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            }
        }
    }
}

// Do not accept credentials in a URL. User/password have dedicated fields.
struct NetworkEndpoint {
    let url: URL
    let host: String
    let scheme: String
    let port: Int?
    var address: String { url.absoluteString }
    var keychainService: String { "com.finderplus.network.\(scheme)://\(host.lowercased()):\(port ?? 0)" }

    init?(_ raw: String) {
        guard let parts = URLComponents(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = parts.scheme?.lowercased(), ["smb", "afp", "nfs"].contains(scheme),
              let host = parts.host, !host.isEmpty,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              let url = parts.url else { return nil }
        self.url = url
        self.host = host
        self.scheme = scheme
        self.port = parts.port
    }

    // Strip secrets from older persisted records, including malformed addresses.
    // The password must be entered again if it was previously stored in a URL.
    static func sanitizedAddress(_ raw: String) -> String {
        if raw == "smb://" { return raw }
        if let endpoint = NetworkEndpoint(raw) { return endpoint.address }
        guard var parts = URLComponents(string: raw) else { return "smb://" }
        parts.user = nil
        parts.password = nil
        parts.query = nil
        parts.fragment = nil
        return parts.string.flatMap { NetworkEndpoint($0)?.address } ?? "smb://"
    }
}

enum NetworkMount {
    struct MountError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static func mount(address: String, user: String, password: String) async -> Result<String, MountError> {
        await Task.detached(priority: .userInitiated) {
            guard let endpoint = NetworkEndpoint(address) else {
                return .failure(MountError(message: L("Enter a server address without credentials, e.g. smb://server.local/share. Use the User and Password fields.")))
            }
            let url = endpoint.url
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
            return .failure(MountError(message: L("Couldn’t connect (\(status)): \(reason)")))
        }.value
    }
}

enum KeychainHelper {
    private static func query(endpoint: NetworkEndpoint, account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: endpoint.keychainService,
         kSecAttrAccount as String: account]
    }
    static func save(password: String, endpoint: NetworkEndpoint, account: String) {
        let q = query(endpoint: endpoint, account: account)
        let data = Data(password.utf8)
        let status = SecItemUpdate(q as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var entry = q
            entry[kSecValueData as String] = data
            SecItemAdd(entry as CFDictionary, nil)
        }
    }

    static func load(endpoint: NetworkEndpoint, account: String) -> String? {
        var q = query(endpoint: endpoint, account: account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        if SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess, let data = result as? Data {
            return String(data: data, encoding: .utf8)
        }
        // Compatibility with the previous SMB-only keychain entry, but never
        // use it for another protocol or nonstandard port.
        guard endpoint.scheme == "smb", endpoint.port == nil || endpoint.port == 445 else { return nil }
        let legacy: [String: Any] = [
            kSecClass as String: kSecClassInternetPassword,
            kSecAttrServer as String: endpoint.host,
            kSecAttrAccount as String: account,
            kSecAttrProtocol as String: kSecAttrProtocolSMB,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        guard SecItemCopyMatching(legacy as CFDictionary, &result) == errSecSuccess,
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
                    .foregroundStyle(Theme.accentText)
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
                                    updateAddress(found.address)
                                    name = found.name
                                }
                            }
                        }
                    }
                    .disabled(connecting)
                }
            }

            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 9) {
                GridRow {
                    Text("Address").font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    TextField("smb://server.local/share", text: Binding(get: { address }, set: updateAddress))
                        .textFieldStyle(.roundedBorder)
                        .frame(minWidth: 340)
                }
                GridRow {
                    Text("Name").font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    TextField("Shown in sidebar", text: $name)
                        .textFieldStyle(.roundedBorder)
                }
                GridRow {
                    Text("User").font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    TextField("Optional (blank for Guest)", text: Binding(get: { username }, set: { value in
                        if value != username { password = "" }
                        username = value
                    }))
                        .textFieldStyle(.roundedBorder)
                }
                GridRow {
                    Text("Password").font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    SecureField("Optional", text: $password)
                        .textFieldStyle(.roundedBorder)
                }
            }

            .disabled(connecting)

            Toggle("Remember password in Keychain", isOn: $rememberPassword)
                .toggleStyle(.checkbox)
                .font(.caption)
                .foregroundStyle(Theme.secondary)
                .disabled(connecting)

            if let error {
                Text(error).font(.caption).foregroundStyle(Theme.redText)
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
            if let endpoint = NetworkEndpoint(server.address), !server.username.isEmpty {
                password = KeychainHelper.load(endpoint: endpoint, account: server.username) ?? ""
            }
        }
    }

    private func updateAddress(_ value: String) {
        if value != address {
            password = ""
            username = ""
        }
        address = value
    }

    private func validatedEndpoint() -> NetworkEndpoint? {
        guard let endpoint = NetworkEndpoint(address) else {
            error = L("Enter a server address without credentials. Use the User and Password fields.")
            return nil
        }
        return endpoint
    }

    private func saveServer() {
        guard let endpoint = validatedEndpoint() else { return }
        let addr = endpoint.address
        let host = endpoint.host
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
        if rememberPassword && !password.isEmpty && !user.isEmpty { KeychainHelper.save(password: password, endpoint: endpoint, account: user) }
        dismiss()
    }

    private func connect() {
        guard let endpoint = validatedEndpoint() else { return }
        connecting = true
        error = nil
        let addr = endpoint.address
        let user = username
        let pass = password
        let remember = rememberPassword
        let displayName = name.isEmpty ? endpoint.host : name
        Task {
            let result = await NetworkMount.mount(address: addr, user: user, password: pass)
            connecting = false
            switch result {
            case .success(let mountPath):
                if remember, !pass.isEmpty, !user.isEmpty {
                    KeychainHelper.save(password: pass, endpoint: endpoint, account: user)
                }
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
