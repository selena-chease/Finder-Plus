import SwiftUI
import AppKit
import IOKit.ps

enum HomeWidgets {
    static let all: [(id: String, title: String)] = [
        ("today", "Today"), ("weather", "Weather"), ("downloads", "Downloads Inbox"),
        ("disk", "Disk Space"), ("clock", "World Clock"), ("photo", "Photo Frame"),
        ("pinned", "Pinned Folder"), ("sync", "Synchronization"),
        ("note", "Quick Note"), ("status", "Mac Status"), ("tags", "Tags"),
        ("shelf", "Drop Shelf"), ("usage", "AI Usage"),
    ]

    /// AI Usage reads the agents' logs, so it runs only once the user adds it.
    static let defaults = all.map(\.id).filter { $0 != "usage" }
}

// MARK: - Quick Note

/// Shown as plain text until clicked: a text view that is always present would
/// accept other widgets dragged over it as text.
struct QuickNoteWidget: View {
    let translucent: Bool
    let editingWidgets: Bool
    let draggedWidgetID: String?
    @EnvironmentObject var store: AppStore
    @State private var writing = false
    @FocusState private var focused: Bool

    var body: some View {
        WidgetCard("Quick Note", symbol: "note.text", translucent: translucent) {
            if writing {
                TextEditor(text: $store.homeNote)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.text)
                    .scrollContentBackground(.hidden)
                    .padding(.horizontal, -5)
                    .frame(height: 92)
                    .focused($focused)
                    .onAppear { focused = true }
                    .onChange(of: focused) { _, isFocused in if !isFocused { writing = false } }
                    .onKeyPress(.escape) { writing = false; return .handled }
                    .accessibilityLabel("Quick Note")
            } else {
                Button { writing = true } label: {
                    Group {
                        if store.homeNote.isEmpty {
                            Text("Click to write a note…").foregroundStyle(Theme.tertiary)
                        } else {
                            Text(verbatim: store.homeNote).foregroundStyle(Theme.text)
                        }
                    }
                    .font(.system(size: 12))
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: 92, maxHeight: 92, alignment: .topLeading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(editingWidgets)
            }
        }
        .onChange(of: draggedWidgetID) { _, dragged in if dragged != nil { writing = false } }
        .onChange(of: editingWidgets) { _, editing in if editing { writing = false } }
    }
}

// MARK: - Mac Status

struct MacStatus: Equatable {
    /// Nil on a Mac without a battery.
    var battery: Int?
    var charging = false
    var pluggedIn = true
    var memoryUsed: Int64 = 0
    var memoryTotal = Int64(ProcessInfo.processInfo.physicalMemory)
    var uptime = ProcessInfo.processInfo.systemUptime

    var memoryFraction: Double { memoryTotal > 0 ? Double(memoryUsed) / Double(memoryTotal) : 0 }

    static func read() -> MacStatus {
        var status = MacStatus()
        if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] {
            for source in sources {
                guard let details = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                      details[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                      let current = details[kIOPSCurrentCapacityKey] as? Int,
                      let capacity = details[kIOPSMaxCapacityKey] as? Int, capacity > 0 else { continue }
                status.battery = min(100, current * 100 / capacity)
                status.charging = details[kIOPSIsChargingKey] as? Bool ?? false
                status.pluggedIn = details[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            }
        }
        status.memoryUsed = usedMemory()
        return status
    }

    /// App, wired and compressed memory, as Activity Monitor counts "Memory Used".
    private static func usedMemory() -> Int64 {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        let app = max(0, Int64(stats.internal_page_count) - Int64(stats.purgeable_count))
        let pages = app + Int64(stats.wire_count) + Int64(stats.compressor_page_count)
        return pages * Int64(sysconf(_SC_PAGESIZE))
    }
}

struct MacStatusWidget: View {
    let translucent: Bool
    let editingWidgets: Bool
    @EnvironmentObject var window: WindowState
    @State private var status: MacStatus?

    var body: some View {
        WidgetCard("Mac Status", symbol: "laptopcomputer", translucent: translucent, onTap: editingWidgets ? nil : {
            window.selection = .aboutMac
        }) {
            if let status {
                HStack(spacing: 12) {
                    ring(status)
                    VStack(alignment: .leading, spacing: 3) {
                        if status.battery != nil {
                            Text(L10n.ui(status.charging ? "Charging" : status.pluggedIn ? "Plugged in" : "On battery"))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Theme.text)
                        }
                        Text("Memory \(size(status.memoryUsed)) / \(size(status.memoryTotal))")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.secondary)
                        Text(L("Uptime \(uptime(status.uptime))"))
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.secondary)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                }
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .task {
            while !Task.isCancelled {
                status = await Task.detached(priority: .utility) { MacStatus.read() }.value
                try? await Task.sleep(for: .seconds(10))
            }
        }
    }

    /// Battery charge, or memory use on a Mac without a battery.
    private func ring(_ status: MacStatus) -> some View {
        let percent = status.battery ?? Int(status.memoryFraction * 100)
        let color = status.battery == nil ? Theme.blue : percent <= 20 && !status.pluggedIn ? Theme.red : Theme.green
        return DonutChart(fraction: Double(percent) / 100, color: color, lineWidth: 7) {
            Text("\(percent)%")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Theme.text)
        }
        .frame(width: 52, height: 52)
    }

    private func size(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .memory) }

    private func uptime(_ seconds: TimeInterval) -> String {
        L("\(Int(seconds / 86400)) d \(Int(seconds.truncatingRemainder(dividingBy: 86400) / 3600)) h")
    }
}

// MARK: - Tags

struct TagsWidget: View {
    let translucent: Bool
    let editingWidgets: Bool
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var window: WindowState
    @ObservedObject private var catalog = FinderTagCatalog.shared
    private let limit = 7

    var body: some View {
        let tags = catalog.tags.filter { !store.isSidebarHidden("tags", $0.name) }
        WidgetCard("Tags", symbol: "tag", translucent: translucent, onTap: editingWidgets ? nil : {
            window.selection = .allTags
        }) {
            if tags.isEmpty {
                Text("No tags yet")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.tertiary)
            } else {
                FlowLayout(spacing: 6) {
                    ForEach(tags.prefix(limit)) { chip($0) }
                    if tags.count > limit {
                        Text("\(tags.count - limit) more")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.tertiary)
                            .padding(.vertical, 4)
                    }
                }
            }
        }
        // The sidebar starts the catalog too, but it can be hidden.
        .task { catalog.start() }
    }

    private func chip(_ tag: FinderTagDefinition) -> some View {
        Button { window.selection = .tag(tag.name) } label: {
            HStack(spacing: 5) {
                Circle().fill(tag.color).frame(width: 8, height: 8)
                Text(verbatim: tag.name)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(Theme.subtleFill))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(editingWidgets)
    }
}

// MARK: - Drop Shelf

/// The files held in the notch Drop Shelf. Home handles drops on the card, so
/// one drop target serves both files and widget reordering.
struct ShelfWidget: View {
    let translucent: Bool
    let editingWidgets: Bool
    @ObservedObject private var shelf = ShelfController.shared
    private let limit = 6

    var body: some View {
        WidgetCard("Drop Shelf", symbol: "tray.and.arrow.down", translucent: translucent, onTap: editingWidgets ? nil : {
            shelf.toggle()
        }) {
            if shelf.holding.isEmpty {
                Text("Drop files here to hold them for later")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.tertiary)
                    .multilineTextAlignment(.center)
                    .padding(8)
                    .frame(maxWidth: .infinity, minHeight: 82)
                    .overlay(RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(Theme.stroke, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
            } else {
                FlowLayout(spacing: 8) {
                    ForEach(shelf.holding.prefix(limit), id: \.self) { url in
                        FileThumbnail(url: url, size: 38, corner: 6)
                            .help(url.labelName)
                            .accessibilityLabel(url.labelName)
                            .draggable(url)
                            .contextMenu {
                                Button("Open") { NSWorkspace.shared.openInBackground(url) }
                                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                                Button("Remove") { shelf.holding.removeAll { $0 == url } }
                            }
                    }
                }
                HStack {
                    if shelf.holding.count > limit {
                        Text("\(shelf.holding.count - limit) more")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.tertiary)
                    }
                    Spacer()
                    Button("Clear") { shelf.holding = [] }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Theme.accent)
                        .disabled(editingWidgets)
                }
            }
        }
    }
}

// MARK: - AI Usage

/// Reading a week of agent logs can take seconds, so all windows share one result.
@MainActor
final class AgentUsageModel: ObservableObject {
    static let shared = AgentUsageModel()
    @Published private(set) var buckets: [UsageBucket]?
    @Published private(set) var claude: Int64 = 0
    @Published private(set) var codex: Int64 = 0
    private var loaded: Date?
    private var loading = false

    func refreshIfStale() async {
        if loading { return }
        if let loaded, Date().timeIntervalSince(loaded) < 600 { return }
        loading = true
        let result = await Task.detached(priority: .utility) { AgentScanner.usageBuckets(days: 7) }.value
        (buckets, claude, codex) = result
        loaded = .now
        loading = false
    }
}

struct AgentUsageWidget: View {
    let translucent: Bool
    let editingWidgets: Bool
    @EnvironmentObject var window: WindowState
    @ObservedObject private var usage = AgentUsageModel.shared

    var body: some View {
        WidgetCard("AI Usage", symbol: "chart.bar.fill", translucent: translucent, onTap: editingWidgets ? nil : {
            window.selection = .aiAgents
        }) {
            if let buckets = usage.buckets {
                let total = usage.claude + usage.codex
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .bottom, spacing: 12) {
                        Text(AgentScanner.formatTokens(total))
                            .font(.system(size: 26, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.text)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Spacer(minLength: 0)
                        bars(buckets)
                    }
                    Text("tokens in the last \(7) day\(L10n.s(7))")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.secondary)
                    HStack(spacing: 10) {
                        legend("Claude", usage.claude, Theme.accent)
                        legend("Codex", usage.codex, Theme.orange)
                    }
                }
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .task {
            while !Task.isCancelled {
                await usage.refreshIfStale()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    private func bars(_ buckets: [UsageBucket]) -> some View {
        let peak = Double(max(buckets.map(\.total).max() ?? 1, 1))
        func height(_ tokens: Int64) -> CGFloat { CGFloat(Double(tokens) / peak) * 34 }
        return HStack(alignment: .bottom, spacing: 3) {
            ForEach(buckets) { bucket in
                VStack(spacing: 0) {
                    Rectangle().fill(Theme.orange).frame(height: height(bucket.codex))
                    Rectangle().fill(Theme.accent).frame(height: height(bucket.claude))
                }
                .frame(width: 8)
                .frame(minHeight: 2, alignment: .bottom)
                .background(Theme.strongFill)
                .clipShape(RoundedRectangle(cornerRadius: 2))
                .help("\(L10n.ui(bucket.label)): \(AgentScanner.formatTokens(bucket.total))")
            }
        }
        .frame(height: 34, alignment: .bottom)
    }

    private func legend(_ name: String, _ tokens: Int64, _ color: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(verbatim: "\(name) \(AgentScanner.formatTokens(tokens))")
                .font(.system(size: 10))
                .foregroundStyle(Theme.secondary)
                .lineLimit(1)
        }
    }
}

// MARK: - Layout

/// Places views in rows, starting a new row when the next one does not fit.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = arrange(subviews, width: bounds.width).frames
        for (subview, frame) in zip(subviews, frames) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                          anchor: .topLeading, proposal: ProposedViewSize(frame.size))
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (frames: [CGRect], size: CGSize) {
        var frames: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            var size = subview.sizeThatFits(.unspecified)
            size.width = min(size.width, width)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            widest = max(widest, x + size.width)
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return (frames, CGSize(width: widest, height: y + rowHeight))
    }
}
