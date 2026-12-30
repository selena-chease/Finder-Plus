import SwiftUI
import AppKit

struct PackageEntry: Identifiable {
    let id = UUID()
    let name: String
    let tool: String
    let version: String
    let description: String
    let size: Int64
    let date: Date?
    let reason: Reason
    let reasonText: String
    let cleanup: String
    let duplicateCount: Int

    enum Reason: String {
        case app = "App"
        case explicit = "You installed it"
        case dependency = "Came with others"
    }
}

struct ToolCacheInfo: Identifiable {
    let id = UUID()
    let tool: String
    let size: Int64
    let command: String
}

enum PackageScanner {
    static func toolColor(_ tool: String) -> Color {
        switch tool {
        case "Homebrew": return Theme.orange
        case "npm": return Theme.red
        case "pip": return Theme.blue
        case "Cargo": return Color(hex: 0xF59E0B)
        case "Go": return Theme.teal
        default: return Theme.accent
        }
    }

    static func scan() -> ([PackageEntry], [ToolCacheInfo]) {
        var entries: [PackageEntry] = []
        var caches: [ToolCacheInfo] = []
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser

        func mtime(_ url: URL) -> Date? {
            (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        }

        // Homebrew (single fast JSON query for formulae & casks + dependency reverse-map)
        if let brew = ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"].first(where: { fm.isExecutableFile(atPath: $0) }) {
            let prefix = Shell.run(brew, ["--prefix"])?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "/opt/homebrew"
            let cellar = URL(fileURLWithPath: prefix).appendingPathComponent("Cellar")
            let caskroom = URL(fileURLWithPath: prefix).appendingPathComponent("Caskroom")

            if let jsonStr = Shell.run(brew, ["info", "--installed", "--json=v2"]),
               let data = jsonStr.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let formulae = obj["formulae"] as? [[String: Any]] ?? []
                var reverseDeps: [String: [String]] = [:]
                for f in formulae {
                    guard let name = f["name"] as? String else { continue }
                    for dep in (f["dependencies"] as? [String] ?? []) {
                        reverseDeps[dep, default: []].append(name)
                    }
                }
                for f in formulae {
                    guard let name = f["name"] as? String else { continue }
                    let desc = f["desc"] as? String ?? ""
                    let installed = f["installed"] as? [[String: Any]] ?? []
                    let versions = installed.compactMap { $0["version"] as? String }
                    let onRequest = installed.first?["installed_on_request"] as? Bool ?? true
                    let dir = cellar.appendingPathComponent(name)
                    let parents = reverseDeps[name] ?? []
                    let reason: PackageEntry.Reason = onRequest || parents.isEmpty ? .explicit : .dependency
                    let reasonText: String
                    if reason == .explicit {
                        reasonText = "You installed it"
                    } else if parents.count == 1 {
                        reasonText = L("Came with \(parents[0])")
                    } else {
                        reasonText = L("Came with \(parents[0]) +\(parents.count - 1)")
                    }
                    entries.append(PackageEntry(
                        name: name, tool: "Homebrew",
                        version: versions.joined(separator: ", "),
                        description: desc,
                        size: FileOps.directorySize(dir, maxFiles: 5_000),
                        date: mtime(dir),
                        reason: reason, reasonText: reasonText,
                        cleanup: "brew uninstall \(name)",
                        duplicateCount: max(1, versions.count)
                    ))
                }
                for c in (obj["casks"] as? [[String: Any]] ?? []) {
                    guard let token = c["token"] as? String else { continue }
                    let desc = c["desc"] as? String ?? ""
                    let version = c["installed"] as? String ?? (c["version"] as? String ?? "")
                    let dir = caskroom.appendingPathComponent(token)
                    entries.append(PackageEntry(
                        name: token, tool: "Homebrew",
                        version: version, description: desc,
                        size: FileOps.directorySize(dir, maxFiles: 5_000),
                        date: mtime(dir),
                        reason: .app, reasonText: "App",
                        cleanup: "brew uninstall --cask \(token)",
                        duplicateCount: 1
                    ))
                }
            }
            let brewCache = home.appendingPathComponent("Library/Caches/Homebrew")
            let brewCacheSize = FileOps.directorySize(brewCache, maxFiles: 5_000)
            if brewCacheSize > 0 {
                caches.append(ToolCacheInfo(tool: "Homebrew", size: brewCacheSize, command: "brew cleanup -s"))
            }
        }

        // npm global
        if let npmJSON = Shell.run("/bin/zsh", ["-lc", "npm ls -g --depth=0 --json"], requireSuccess: false),
           let data = npmJSON.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let deps = obj["dependencies"] as? [String: Any] {
            let root = Shell.run("/bin/zsh", ["-lc", "npm root -g"])?.trimmingCharacters(in: .whitespacesAndNewlines)
            for (name, value) in deps {
                let version = (value as? [String: Any])?["version"] as? String ?? ""
                let dir = root.map { URL(fileURLWithPath: $0).appendingPathComponent(name) }
                entries.append(PackageEntry(
                    name: name, tool: "npm", version: version, description: "Global npm package",
                    size: dir.map { FileOps.directorySize($0, maxFiles: 4_000) } ?? 0,
                    date: dir.flatMap(mtime),
                    reason: .explicit, reasonText: "You installed it",
                    cleanup: "npm uninstall -g \(name)", duplicateCount: 1
                ))
            }
            let npmCache = home.appendingPathComponent(".npm/_cacache")
            let npmCacheSize = FileOps.directorySize(npmCache, maxFiles: 4_000)
            if npmCacheSize > 0 {
                caches.append(ToolCacheInfo(tool: "npm", size: npmCacheSize, command: "npm cache clean --force"))
            }
        }

        // pip3. Without the developer tools, /usr/bin/pip3 is only a stand-in
        // that makes macOS ask to install them: opening this page must not.
        let pip = Shell.run("/bin/zsh", ["-lc", "command -v pip3"])?.trimmingCharacters(in: .whitespacesAndNewlines)
        let standIn = pip == "/usr/bin/pip3" && Shell.run("/usr/bin/xcode-select", ["-p"]) == nil
        if pip?.isEmpty == false, !standIn,
           let pipJSON = Shell.run("/bin/zsh", ["-lc", "pip3 list --format=json"]),
           let data = pipJSON.data(using: .utf8),
           let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
            for item in arr {
                guard let name = item["name"] as? String else { continue }
                entries.append(PackageEntry(
                    name: name, tool: "pip",
                    version: item["version"] as? String ?? "",
                    description: "Python package",
                    size: 0, date: nil,
                    reason: .explicit, reasonText: "You installed it",
                    cleanup: "pip3 uninstall \(name)", duplicateCount: 1
                ))
            }
            let pipCache = home.appendingPathComponent("Library/Caches/pip")
            let pipCacheSize = FileOps.directorySize(pipCache, maxFiles: 3_000)
            if pipCacheSize > 0 {
                caches.append(ToolCacheInfo(tool: "pip", size: pipCacheSize, command: "pip3 cache purge"))
            }
        }

        // Cargo
        let cargo = home.appendingPathComponent(".cargo/bin/cargo")
        if fm.isExecutableFile(atPath: cargo.path),
           let list = Shell.run(cargo.path, ["install", "--list"]) {
            for line in list.split(separator: "\n") where !line.hasPrefix(" ") && !line.hasPrefix("\t") {
                let parts = line.split(separator: " ").map(String.init)
                guard let name = parts.first else { continue }
                let version = parts.count > 1 ? parts[1].trimmingCharacters(in: CharacterSet(charactersIn: "v:")) : ""
                let bin = home.appendingPathComponent(".cargo/bin/\(name)")
                let size = (try? bin.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
                entries.append(PackageEntry(
                    name: name, tool: "Cargo", version: version, description: "Rust binary",
                    size: Int64(size), date: mtime(bin),
                    reason: .explicit, reasonText: "You installed it",
                    cleanup: "cargo uninstall \(name)", duplicateCount: 1
                ))
            }
        }

        // Go
        let goBin = home.appendingPathComponent("go/bin")
        if let items = try? fm.contentsOfDirectory(at: goBin, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]) {
            for url in items {
                let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
                entries.append(PackageEntry(
                    name: url.lastPathComponent, tool: "Go", version: "", description: "Go binary",
                    size: Int64(size), date: mtime(url),
                    reason: .explicit, reasonText: "You installed it",
                    cleanup: "rm \(url.path)", duplicateCount: 1
                ))
            }
        }

        return (entries.largestFirst { ($0.size, $0.name) }, caches)
    }
}

struct PackagesView: View {
    @EnvironmentObject var store: AppStore
    @State private var entries: [PackageEntry] = []
    @State private var caches: [ToolCacheInfo] = []
    @State private var scanning = false
    @State private var reasonFilter: String = "All"
    @State private var toolFilter: String?
    @State private var filter = ""
    @State private var copiedNote: String?

    private var totalSize: Int64 { entries.reduce(0) { $0 + $1.size } }
    private var totalCacheSize: Int64 { caches.reduce(0) { $0 + $1.size } }
    private var duplicateEntries: [PackageEntry] { entries.filter { $0.duplicateCount > 1 } }
    private var toolCount: Int { Set(entries.map(\.tool)).count }

    private var toolSegments: [StorageSegment] {
        let grouped = Dictionary(grouping: entries, by: \.tool)
        return ["Homebrew", "npm", "pip", "Cargo", "Go"].compactMap { tool in
            guard let list = grouped[tool], !list.isEmpty else { return nil }
            let sz = list.reduce(Int64(0)) { $0 + $1.size }
            return StorageSegment(
                label: tool,
                value: max(Double(sz), Double(list.count) * 1_000_000),
                color: PackageScanner.toolColor(tool),
                detail: "\(list.count) · \(Formatters.amount(sz))"
            )
        }
    }

    private var shown: [PackageEntry] {
        entries.filter { e in
            let matchesTool = toolFilter == nil || e.tool == toolFilter
            let matchesText = filter.isEmpty || e.name.localizedCaseInsensitiveContains(filter) || e.description.localizedCaseInsensitiveContains(filter)
            let matchesReason: Bool
            switch reasonFilter {
            case "Apps": matchesReason = e.reason == .app
            case "You installed": matchesReason = e.reason == .explicit
            case "Came with others": matchesReason = e.reason == .dependency
            case "Two of the same": matchesReason = e.duplicateCount > 1
            case "Not run lately":
                let cutoff = Date().addingTimeInterval(-180 * 86400)
                matchesReason = (e.date ?? .now) < cutoff
            default: matchesReason = true
            }
            return matchesTool && matchesText && matchesReason
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                headerView
                summaryCard
                reasonFilterRow
                tidyUpRow
                packageListSection
            }
            .padding(22)
        }
        .background(Theme.windowBG)
        .task { scan() }
    }

    private var headerView: some View {
        ToolPageHeader(
            title: "Installed Packages",
            subtitle: "What Homebrew, npm, pip, Cargo and Go installed, in one list. Cleanup commands are copied, never run.",
            trailing: AnyView(
                FlowLayout(spacing: 8, centersRows: true) {
                    if scanning { ProgressView().controlSize(.small) }
                    HStack(spacing: 5) {
                        Image(systemName: "magnifyingglass").font(.system(size: 10.5)).foregroundStyle(Theme.tertiary)
                        TextField("Search packages", text: $filter).textFieldStyle(.plain).font(.system(size: 11.5)).frame(width: 130)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Capsule().fill(Theme.subtleFill))
                    FileOSPillButton(title: "Save List…", symbol: "square.and.arrow.down") { saveList() }
                    FileOSPillButton(title: "Refresh", symbol: "arrow.clockwise") { scan() }
                }
            )
        )
    }

    private var summaryCard: some View {
        PanelCard(padding: 18) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(entries.count) packages")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.text)
                if totalSize > 0 {
                    Text("\(Formatters.amount(totalSize)) on your Mac, from \(toolCount) tool\(L10n.s(toolCount))")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.secondary)
                }
                Spacer()
                if let copiedNote {
                    StatusPill(text: copiedNote, color: Theme.green, symbol: "doc.on.doc")
                }
            }

            if !toolSegments.isEmpty {
                SegmentedStorageBar(segments: toolSegments, total: toolSegments.reduce(0) { $0 + $1.value }, height: 14, showLegend: false)
                FlowLayout(spacing: 8, centersRows: true) {
                    ForEach(toolSegments) { seg in
                        Chip(label: seg.label, active: toolFilter == seg.label, color: seg.color) {
                            toolFilter = toolFilter == seg.label ? nil : seg.label
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var reasonFilterRow: some View {
        let options: [(String, Int)] = [
            ("All", entries.count),
            ("Apps", entries.filter { $0.reason == .app }.count),
            ("You installed", entries.filter { $0.reason == .explicit }.count),
            ("Came with others", entries.filter { $0.reason == .dependency }.count),
        ]
        return FlowLayout(spacing: 6, centersRows: true) {
            ForEach(options, id: \.0) { label, count in
                Chip(label: label, count: count, active: reasonFilter == label) {
                    reasonFilter = label
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var tidyUpRow: some View {
        FlowLayout(spacing: 8, centersRows: true) {
            Text("Tidy up")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.tertiary)
            if totalCacheSize > 0 {
                Chip(label: L("Caches \(Formatters.amount(totalCacheSize))"), color: Theme.orange, symbol: "sparkles") {
                    let cmd = caches.map(\.command).joined(separator: " && ")
                    copyCommand(cmd, label: L("Copied cache command"))
                }
            }
            if !duplicateEntries.isEmpty {
                Chip(label: "Two of the same", count: duplicateEntries.count, active: reasonFilter == "Two of the same", color: Theme.accent) {
                    reasonFilter = reasonFilter == "Two of the same" ? "All" : "Two of the same"
                }
            }
            Chip(label: "Not run lately", active: reasonFilter == "Not run lately", color: Theme.yellow) {
                reasonFilter = reasonFilter == "Not run lately" ? "All" : "Not run lately"
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var packageListSection: some View {
        if entries.isEmpty && !scanning {
            PanelCard {
                Text("No Homebrew, npm, pip, Cargo or Go packages detected.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondary)
            }
        } else {
            let maxSz = max(shown.first?.size ?? 1, 1)
            let rows = Array(shown.prefix(200))
            // One decision for the whole list, so that the rows stay alike.
            WideWhileItFits {
                VStack(spacing: 4) {
                    ForEach(rows) { packageRow($0, maxSz: maxSz, stacked: false) }
                }
            } otherwise: {
                VStack(spacing: 4) {
                    ForEach(rows) { packageRow($0, maxSz: maxSz, stacked: true) }
                }
            }
        }
    }

    /// In one line, or with the tool, the reason and the date on a line of their own.
    private func packageRow(_ entry: PackageEntry, maxSz: Int64, stacked: Bool) -> some View {
        Group {
            if stacked {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 12) {
                        packageTitle(entry).frame(minWidth: 120, alignment: .leading)
                        Spacer(minLength: 0)
                        packageSize(entry, maxSz: maxSz)
                        copyButton(entry)
                    }
                    HStack(spacing: 8) {
                        toolPill(entry)
                        reasonPill(entry)
                        Spacer(minLength: 0)
                        packageDate(entry)
                    }
                }
            } else {
                HStack(spacing: 12) {
                    packageTitle(entry).frame(minWidth: 220, alignment: .leading)
                    Spacer()
                    toolPill(entry).frame(width: 96, alignment: .leading)
                    reasonPill(entry).frame(width: 145, alignment: .leading)
                    packageDate(entry).frame(width: 82, alignment: .trailing)
                    packageSize(entry, maxSz: maxSz)
                    copyButton(entry)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .fileOSCard()
    }

    private func packageTitle(_ entry: PackageEntry) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(entry.name)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.text)
                if !entry.version.isEmpty {
                    Text(entry.version)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.tertiary)
                        .lineLimit(1)
                }
            }
            if !entry.description.isEmpty {
                Text(L10n.ui(entry.description))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
            }
        }
    }

    private func toolPill(_ entry: PackageEntry) -> some View {
        StatusPill(text: entry.tool, color: PackageScanner.toolColor(entry.tool))
    }

    private func reasonPill(_ entry: PackageEntry) -> some View {
        StatusPill(
            text: entry.reasonText,
            color: entry.reason == .app ? Theme.blue : entry.reason == .explicit ? Theme.accent : Theme.tertiary
        )
    }

    private func packageDate(_ entry: PackageEntry) -> some View {
        Text(RelativeDate.string(entry.date))
            .font(.system(size: 11))
            .foregroundStyle(Theme.tertiary)
    }

    private func packageSize(_ entry: PackageEntry, maxSz: Int64) -> some View {
        HStack(spacing: 6) {
            if entry.size > 0 {
                GeometryReader { geo in
                    Capsule().fill(Theme.subtleFill)
                        .overlay(alignment: .leading) {
                            Capsule()
                                .fill(Theme.accent)
                                .frame(width: max(3, geo.size.width * CGFloat(Double(entry.size) / Double(maxSz))))
                        }
                }
                .frame(width: 48, height: 4)
            }
            Text(entry.size > 0 ? Formatters.amount(entry.size) : "")
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(Theme.text)
                .frame(width: 64, alignment: .trailing)
        }
    }

    private func copyButton(_ entry: PackageEntry) -> some View {
        Button {
            copyCommand(entry.cleanup, label: L("Copied “\(entry.cleanup)”"))
        } label: {
            Image(systemName: "doc.on.doc")
                .font(.system(size: 11))
                .foregroundStyle(Theme.secondary)
                .frame(minWidth: 20, minHeight: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Copy cleanup command: \(entry.cleanup)")
        .accessibilityLabel("Copy cleanup command: \(entry.cleanup)")
    }

    private func copyCommand(_ cmd: String, label: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(cmd, forType: .string)
        copiedNote = label
        Task {
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if copiedNote == label { copiedNote = nil }
        }
    }

    private func scan() {
        // One scan at a time: overlapping scans finish in any order.
        guard !scanning else { return }
        scanning = true
        Task {
            let result = await Task.detached(priority: .userInitiated) { PackageScanner.scan() }.value
            entries = result.0
            caches = result.1
            store.packageCountHint = result.0.count
            scanning = false
        }
    }

    private func saveList() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "packages.txt"
        panel.allowedContentTypes = [.plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let text = entries.map { "\($0.tool)\t\($0.name)\t\($0.version)" }.joined(separator: "\n")
        try? text.write(to: url, atomically: true, encoding: .utf8)
    }
}
