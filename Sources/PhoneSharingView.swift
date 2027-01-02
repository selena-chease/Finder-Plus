import AppKit
import SwiftUI

/// The Sharing page: which drives and folders iPhone Access shows.
struct PhoneSharingView: View {
    static let symbol = "externaldrive.badge.wifi"

    @EnvironmentObject private var store: AppStore
    @Environment(\.openSettings) private var openSettings
    @ObservedObject private var access = PhoneAccess.shared
    /// Nil until the disk was looked at.
    @State private var findings: PhoneSharing.Findings?
    @State private var refused: String?

    private struct Look: Equatable { let rows: [PhoneSharing.Row]; let scans: Int }

    var body: some View {
        let sections = PhoneSharing.sections(of: store), rows = sections.flatMap(\.rows)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ToolPageHeader(
                    title: "Sharing",
                    subtitle: "Choose the drives and folders you can see on your iPhone with iPhone Access. It can only read them.",
                    trailing: AnyView(FileOSPillButton(title: "Add Folder…", symbol: "plus", action: choose))
                )
                statusCard
                choiceCard
                if let refused {
                    Label(refused, systemImage: "exclamationmark.triangle").font(.system(size: 12)).foregroundStyle(Theme.redText)
                }
                ForEach(sections) { section in
                    VStack(alignment: .leading, spacing: 8) {
                        SectionHeader(title: title(of: section.kind))
                        VStack(spacing: 0) {
                            ForEach(section.rows) { row($0, in: section.kind) }
                        }
                        .padding(.vertical, 4)
                        .fileOSCard()
                    }
                }
                Text("Everything in a shared folder is shared, except hidden files, the Library and the data of Finder Plus. Items protected with a password stay locked.")
                    .font(.caption).foregroundStyle(Theme.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.windowBG)
        .takesFiles(Rectangle(), filled: false) { urls in
            let folders = urls.filter(\.isBrowsableDirectory)
            add(folders)
            return !folders.isEmpty
        }
        .task(id: Look(rows: rows, scans: store.volumeScans)) {
            let own = store.supportDir
            let found = await Task.detached { PhoneSharing.look(at: rows, own: own) }.value
            if !Task.isCancelled, findings != found { findings = found }
        }
    }

    private func title(of kind: PhoneSharing.Section.Kind) -> String {
        switch kind {
        case .drives: return "Drives"
        case .folders: return "Folders"
        case .favorites: return "Favorites"
        case .other: return "Other Folders"
        }
    }

    // MARK: Above the list

    private var statusCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "iphone").font(.system(size: 18)).foregroundStyle(access.status == .on ? Theme.greenText : Theme.secondary)
                .frame(width: 28).accessibilityHidden(true)
            Text(status).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            FileOSPillButton(title: "iPhone Access Settings…") {
                store.requestedSettings = .phone
                openSettings()
            }
        }
        .padding(12)
        .fileOSCard()
    }

    private var status: LocalizedStringKey {
        switch access.status {
        case .on, .starting: return "iPhone Access is on."
        case .off, .needsPassword: return "iPhone Access is off. Nothing is shared until you turn it on."
        case .failed: return "iPhone Access couldn’t be started."
        }
    }

    private var choiceCard: some View {
        HStack(spacing: 12) {
            Text(store.phoneShares == nil
                 ? "Everything in the sidebar is shared, also drives you connect later. The startup disk as a whole is not. Change a switch to choose for yourself."
                 : "Only what is turned on here is shared. Drives you connect later stay private until you turn them on.")
                .font(.system(size: 12)).foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if store.phoneShares != nil {
                FileOSPillButton(title: "Share Everything in Sidebar") { store.phoneShares = nil }
            }
        }
    }

    // MARK: Rows

    private func row(_ row: PhoneSharing.Row, in kind: PhoneSharing.Section.Kind) -> some View {
        let within = findings?.within[row.path], isGone = !row.isConnected || findings?.missing.contains(row.path) == true
        return HStack(spacing: 12) {
            Group {
                if isGone {
                    Image(systemName: kind == .drives ? "externaldrive" : "folder").font(.system(size: 18)).foregroundStyle(Theme.secondary)
                } else {
                    AsyncFileIcon(url: URL(fileURLWithPath: row.path), size: 28)
                }
            }
            .frame(width: 28, height: 28)
            .opacity(isGone ? 0.55 : 1)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: row.name).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Theme.text)
                detail(of: row, within: within, isGone: isGone).font(.system(size: 11)).foregroundStyle(Theme.secondary)
            }
            .lineLimit(1)
            .truncationMode(.middle)
            .opacity(isGone ? 0.55 : 1)
            Spacer(minLength: 8)
            if kind == .other {
                FileOSPillButton(title: "Stop Sharing", symbol: "xmark", iconOnly: true) { row.share.map { PhoneSharing.remove($0, in: store) } }
            } else {
                // What is in a shared folder can't be left out.
                Toggle(isOn: Binding(get: { row.share != nil || within != nil }, set: { PhoneSharing.set(row, shared: $0, in: store) })) {
                    Text(verbatim: row.name)
                }
                .labelsHidden().toggleStyle(.switch).controlSize(.small)
                .disabled(within != nil)
                .opacity(findings == nil ? 0 : 1)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    private func detail(of row: PhoneSharing.Row, within: String?, isGone: Bool) -> Text {
        if !row.isConnected { return Text("Not connected") }
        if isGone { return Text("No longer there") }
        if let within { return Text("Included in “\(within)”") }
        if row.path == "/" { return Text("The whole startup disk, except hidden folders") }
        return Text(verbatim: (row.path as NSString).abbreviatingWithTildeInPath)
    }

    // MARK: Adding

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = L("Share")
        if panel.runModal() == .OK { add(panel.urls) }
    }

    private func add(_ folders: [URL]) {
        refused = nil
        for folder in folders {
            let path = folder.standardizedFileURL.path
            // The app's own files, which the phone never gets.
            guard PhoneScope(roots: [folder], denied: [store.supportDir]).item(at: path) != nil else {
                refused = L("“\(folder.labelName)” can’t be shared.")
                continue
            }
            PhoneSharing.set(path, shared: true, in: store)
        }
    }
}
