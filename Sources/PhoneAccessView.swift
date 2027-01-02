import AppKit
import CoreImage.CIFilterBuiltins
import SwiftUI

/// Settings → iPhone Access: the switch, and how to set up the phone.
struct PhoneAccessSettingsTab: View {
    let showProtection: () -> Void
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var access = PhoneAccess.shared
    @ObservedObject private var protection = ProtectionController.shared
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("See the files of this Mac in Safari on your iPhone, and open them there or on the Mac. It needs the master password and only reads: nothing can be changed, moved or deleted from the phone.")
                .font(.system(size: 12)).foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            PanelCard(padding: 14) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Browse this Mac from an iPhone").font(.system(size: 13, weight: .medium))
                        statusLine
                    }
                    Spacer()
                    Toggle("Browse this Mac from an iPhone", isOn: $store.phoneAccess)
                        .labelsHidden().toggleStyle(.switch).controlSize(.small)
                        .disabled(!protection.configured && !store.phoneAccess)
                }
                if !protection.configured {
                    HStack {
                        Text("Set a master password first. The iPhone asks for it.")
                            .font(.caption).foregroundStyle(Theme.secondary)
                        Spacer()
                        Button("Set Master Password…", action: showProtection)
                    }
                }
                if case .failed = access.status {
                    Button("Try Again") { access.restart() }
                }
                if access.status == .on {
                    HStack {
                        Text("Unlocked iPhones: \(access.openPhones)").font(.caption).foregroundStyle(Theme.secondary)
                        Spacer()
                        Button("Lock All") { access.lockAll() }.disabled(access.openPhones == 0)
                    }
                }
            }
            PanelCard(padding: 14) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Shared drives and folders").font(.system(size: 13, weight: .medium))
                        Text(store.phoneShares == nil ? "Everything in the sidebar" : "Only what you chose")
                            .font(.caption).foregroundStyle(Theme.secondary)
                    }
                    Spacer()
                    Button("Choose…") { access.showSharing() }
                }
            }
            if access.status == .on { setUp }
            Text("The iPhone has to be in the same network as the Mac, and Finder Plus has to be running. A phone is locked after 30 minutes without use. The Library and other hidden files are not shown.")
                .font(.caption).foregroundStyle(Theme.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var statusLine: some View {
        switch access.status {
        case .off, .needsPassword: Text("Off").font(.caption).foregroundStyle(Theme.secondary)
        case .starting: Text("Starting…").font(.caption).foregroundStyle(Theme.secondary)
        case .on: Text("On").font(.caption).foregroundStyle(Theme.greenText)
        case .failed(let reason):
            Label(reason, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(Theme.redText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var setUp: some View {
        PanelCard(padding: 14) {
            Text("Set up your iPhone once").font(.headline)
            step(1, "Send the certificate to the iPhone with AirDrop. It lets the iPhone recognize this Mac, so that the password and the files travel encrypted.") {
                HStack {
                    Button("Send Certificate…") { sendCertificate() }
                    Button("Show in Finder") { showCertificate() }
                }
                if let problem { Text(problem).font(.caption).foregroundStyle(Theme.redText) }
            }
            step(2, "On the iPhone, install it under Settings → General → VPN & Device Management. Then turn it on under Settings → General → About → Certificate Trust Settings.") { EmptyView() }
            step(3, "Scan this code with the Camera of the iPhone. In Safari, tap Share, then Add to Home Screen.") {
                HStack(alignment: .top, spacing: 14) {
                    if let address = access.address ?? access.numericAddress, let code = Self.code(for: address) {
                        Image(nsImage: code).interpolation(.none).resizable().frame(width: 132, height: 132)
                            .padding(8).background(RoundedRectangle(cornerRadius: 8).fill(.white))
                            .accessibilityLabel(address.absoluteString)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        if let address = access.address { addressText(address) }
                        if let address = access.numericAddress {
                            Text("If that doesn’t open:").font(.caption).foregroundStyle(Theme.secondary)
                            addressText(address)
                        }
                    }
                }
            }
        }
    }

    private func addressText(_ url: URL) -> some View {
        Text(verbatim: url.absoluteString).font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func step<Content: View>(_ number: Int, _ text: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(verbatim: "\(number)").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.onAccent)
                .frame(width: 20, height: 20).background(Circle().fill(Theme.accent))
            VStack(alignment: .leading, spacing: 8) {
                Text(text).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                content()
            }
            Spacer(minLength: 0)
        }
    }

    private func sendCertificate() {
        problem = nil
        do {
            if !AirDrop.deliver([try access.certificateFile()], nil) { problem = L("AirDrop isn’t available. Turn on Wi-Fi and Bluetooth.") }
        } catch { problem = error.localizedDescription }
    }

    private func showCertificate() {
        problem = nil
        do { NSWorkspace.shared.activateFileViewerSelecting([try access.certificateFile()]) } catch { problem = error.localizedDescription }
    }

    static func code(for url: URL) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(url.absoluteString.utf8)
        guard let output = filter.outputImage else { return nil }
        let picture = NSCIImageRep(ciImage: output), image = NSImage(size: picture.size)
        image.addRepresentation(picture)
        return image
    }
}
