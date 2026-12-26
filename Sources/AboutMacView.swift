import SwiftUI
import AppKit

struct MacInfo {
    var modelName = "Mac"
    var chip = "…"
    var cores = "…"
    var memory = "…"
    var macOS = "…"
    var build = "—"
    var architecture = "—"
    var modelIdentifier = "—"
    var kernel = "—"
    var diskFree: Int64 = 0
    var diskTotal: Int64 = 0
    var fileSystem = "APFS"
    var battery = "No battery"
    var batteryPercent = "—"
    var batteryMaxCapacity = "—"
    var batteryCycles = "—"
    var batteryHealth = "—"
    var batteryState = "—"
    var lowPowerMode = "Off"
    var displays: [String] = []
    var fileVault = "—"
    var firewall = "—"
    var sip = "—"
    var uptime = "—"
}

struct AboutMacView: View {
    @State private var info = MacInfo()
    @State private var loading = true

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                // Hero header
                VStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 18)
                            .fill(LinearGradient(colors: [Theme.accent.opacity(0.25), Theme.blue.opacity(0.18)], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: 78, height: 62)
                        Image(systemName: "laptopcomputer")
                            .font(.system(size: 38, weight: .light))
                            .foregroundStyle(Theme.text)
                    }
                    Text(info.modelName)
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(Theme.text)
                    Text("\(info.chip) · \(info.memory)")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.secondary)
                    HStack(spacing: 8) {
                        StatusPill(text: "Uptime \(info.uptime)", color: Theme.blue, symbol: "clock")
                        StatusPill(text: "\(info.cores) cores", color: Theme.accent, symbol: "cpu")
                        StatusPill(text: info.fileVault.lowercased().contains("on") ? "Encrypted" : "FileVault Off", color: info.fileVault.lowercased().contains("on") ? Theme.green : Theme.orange, symbol: "lock.shield.fill")
                        if loading { ProgressView().controlSize(.small) }
                    }
                }
                .padding(.top, 14)

                // 2-column cards: Battery Health + Startup Disk
                EqualHeightCards(spacing: 14) {
                    PanelCard(padding: 18, minHeight: 226, matchHeight: true) {
                        HStack {
                            Label("Battery Health", systemImage: "battery.100")
                                .font(.system(size: 13.5, weight: .bold))
                                .foregroundStyle(Theme.text)
                            Spacer()
                            StatusPill(text: info.batteryHealth, color: info.batteryHealth == "Normal" ? Theme.green : Theme.orange)
                        }
                        HStack(spacing: 18) {
                            metric("Condition", info.batteryHealth)
                            metric("Max Capacity", info.batteryMaxCapacity)
                            metric("Cycles", info.batteryCycles)
                        }
                        Divider().overlay(Theme.stroke)
                        specRow("Current Charge", info.batteryPercent)
                        specRow("Power State", info.batteryState)
                        specRow("Low Power Mode", info.lowPowerMode)
                    }
                    .frame(maxWidth: .infinity)

                    PanelCard(padding: 18, minHeight: 226, matchHeight: true) {
                        HStack {
                            Label("Startup Disk", systemImage: "internaldrive")
                                .font(.system(size: 13.5, weight: .bold))
                                .foregroundStyle(Theme.text)
                            Spacer()
                            if info.diskTotal > 0 {
                                Text("\(Int((1 - Double(info.diskFree) / Double(info.diskTotal)) * 100))% used")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(Theme.secondary)
                            }
                        }
                        if info.diskTotal > 0 {
                            let used = max(0, info.diskTotal - info.diskFree)
                            HStack(spacing: 18) {
                                metric("Free", ByteCountFormatter.string(fromByteCount: info.diskFree, countStyle: .file))
                                metric("Used", ByteCountFormatter.string(fromByteCount: used, countStyle: .file))
                                metric("Capacity", ByteCountFormatter.string(fromByteCount: info.diskTotal, countStyle: .file))
                            }
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Theme.subtleFill)
                                    Capsule()
                                        .fill(LinearGradient(colors: [Theme.accent, Theme.blue], startPoint: .leading, endPoint: .trailing))
                                        .frame(width: max(6, geo.size.width * CGFloat(Double(used) / Double(info.diskTotal))))
                                }
                            }
                            .frame(height: 8)
                        }
                        Divider().overlay(Theme.stroke)
                        specRow("File system", info.fileSystem)
                        specRow("FileVault", info.fileVault)
                        specRow("SIP", info.sip)
                        specRow("Firewall", info.firewall)
                    }
                    .frame(maxWidth: .infinity)
                }

                // Displays card
                PanelCard(padding: 18) {
                    HStack {
                        Label("Displays", systemImage: "display")
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(Theme.text)
                        Spacer()
                        FileOSPillButton(title: "Refresh", symbol: "arrow.clockwise") { load() }
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(info.displays, id: \.self) { display in
                            HStack {
                                Image(systemName: "tv").foregroundStyle(Theme.accent)
                                Text(display).font(.system(size: 12.5)).foregroundStyle(Theme.text)
                                Spacer()
                            }
                        }
                    }
                }
                PanelCard(padding: 18) {
                    Label("System Information", systemImage: "info.circle")
                        .font(.system(size: 13.5, weight: .bold)).foregroundStyle(Theme.text)
                    specRow("macOS version", info.macOS)
                    specRow("Build", info.build)
                    specRow("Model identifier", info.modelIdentifier)
                    specRow("Architecture", info.architecture)
                    specRow("Kernel", info.kernel)
                    specRow("Uptime", info.uptime)
                }
            }
            .padding(24)
        }
        .background(Theme.windowBG)
        .task { load() }
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(Theme.tertiary)
            Text(value)
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.text)
        }
    }

    private func specRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(.system(size: 11.5)).foregroundStyle(Theme.secondary)
            Spacer()
            Text(value).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Theme.text).lineLimit(1)
        }
    }

    private func load() {
        loading = true
        let displays = NSScreen.screens.map { screen in
            let scale = screen.backingScaleFactor
            let px = CGSize(width: screen.frame.width * scale, height: screen.frame.height * scale)
            let fps = screen.maximumFramesPerSecond
            return "\(screen.localizedName) — \(Int(px.width)) × \(Int(px.height)) @ \(fps) Hz"
        }
        Task {
            var gathered = await Task.detached(priority: .userInitiated) { () -> MacInfo in
                var m = MacInfo()
                m.modelName = Host.current().localizedName ?? "Mac"
                m.chip = Shell.run("/usr/sbin/sysctl", ["-n", "machdep.cpu.brand_string"])?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? "Apple Silicon"
                m.cores = Shell.run("/usr/sbin/sysctl", ["-n", "hw.ncpu"])?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? "—"
                m.memory = ByteCountFormatter.string(fromByteCount: Int64(ProcessInfo.processInfo.physicalMemory), countStyle: .memory)
                let version = ProcessInfo.processInfo.operatingSystemVersion
                m.macOS = "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
                m.build = Shell.run("/usr/bin/sw_vers", ["-buildVersion"])?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "—"
                m.modelIdentifier = Shell.run("/usr/sbin/sysctl", ["-n", "hw.model"])?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "—"
                m.architecture = Shell.run("/usr/bin/uname", ["-m"])?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "—"
                m.kernel = Shell.run("/usr/bin/uname", ["-r"])?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "—"
                let root = URL(fileURLWithPath: "/")
                if let rv = try? root.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]) {
                    m.diskTotal = Int64(rv.volumeTotalCapacity ?? 0)
                    m.diskFree = rv.volumeAvailableCapacityForImportantUsage ?? 0
                }
                if let batt = Shell.run("/usr/bin/pmset", ["-g", "batt"]),
                   let range = batt.range(of: #"\d+%"#, options: .regularExpression) {
                    m.batteryPercent = String(batt[range])
                    if batt.contains("discharging") { m.batteryState = "On battery" }
                    else if batt.contains("charging") { m.batteryState = "Charging" }
                    else { m.batteryState = "Plugged in" }
                }
                if let power = Shell.run("/usr/sbin/system_profiler", ["SPPowerDataType"]) {
                    for line in power.split(separator: "\n") {
                        let t = line.trimmingCharacters(in: .whitespaces)
                        if t.hasPrefix("Cycle Count:") {
                            m.batteryCycles = t.dropFirst("Cycle Count:".count).trimmingCharacters(in: .whitespaces)
                        } else if t.hasPrefix("Condition:") {
                            m.batteryHealth = t.dropFirst("Condition:".count).trimmingCharacters(in: .whitespaces)
                        } else if t.hasPrefix("Maximum Capacity:") {
                            m.batteryMaxCapacity = t.dropFirst("Maximum Capacity:".count).trimmingCharacters(in: .whitespaces)
                        }
                    }
                }
                m.lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled ? "On" : "Off"
                m.fileVault = Shell.run("/usr/bin/fdesetup", ["status"])?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? "Unknown"
                m.firewall = Shell.run("/usr/libexec/ApplicationFirewall/socketfilterfw", ["--getglobalstate"])?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? "Unknown"
                m.sip = Shell.run("/usr/bin/csrutil", ["status"])?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? "Unknown"
                let up = ProcessInfo.processInfo.systemUptime
                m.uptime = String(format: "%.0f d %.0f h", up / 86400, up.truncatingRemainder(dividingBy: 86400) / 3600)
                return m
            }.value
            gathered.displays = displays
            info = gathered
            loading = false
        }
    }
}

private struct EqualHeightCards: Layout {
    let spacing: CGFloat
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? max(460, subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 230) * 2 + spacing
        let column = max(0, (width - spacing * CGFloat(max(0, subviews.count - 1))) / CGFloat(max(1, subviews.count)))
        let height = subviews.map { $0.sizeThatFits(ProposedViewSize(width: column, height: nil)).height }.max() ?? 0
        return CGSize(width: width, height: height)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let column = max(0, (bounds.width - spacing * CGFloat(max(0, subviews.count - 1))) / CGFloat(max(1, subviews.count)))
        for (index, subview) in subviews.enumerated() {
            subview.place(at: CGPoint(x: bounds.minX + CGFloat(index) * (column + spacing), y: bounds.minY), anchor: .topLeading,
                          proposal: ProposedViewSize(width: column, height: bounds.height))
        }
    }
}
