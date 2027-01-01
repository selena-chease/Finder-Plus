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
        ("calendar", "Calendar"), ("countdown", "Countdown"), ("todo", "To-Do"),
        ("favorites", "Favorites"), ("servers", "Local Servers"),
    ]

    /// The saved widgets this version can draw, each once. Another Mac on a newer
    /// version may have synced one this build doesn't have; it stays saved.
    static func known(_ ids: [String]) -> [String] {
        let drawn = Set(all.map(\.id))
        var seen: Set<String> = []
        return ids.filter { drawn.contains($0) && seen.insert($0).inserted }
    }

    /// Added by the user: AI Usage reads the agents' logs, Local Servers lists
    /// processes, and the others would crowd a new Home.
    private static let optional: Set = ["usage", "calendar", "countdown", "todo", "favorites", "servers"]
    static let defaults = all.map(\.id).filter { !optional.contains($0) }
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
                    // Asked for any earlier, the editor is not in the window yet and
                    // the typing goes to Home's search field.
                    .onAppear { DispatchQueue.main.async { focused = true } }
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
    var uptime = MacStatus.sinceStartup()

    var memoryFraction: Double { memoryTotal > 0 ? Double(memoryUsed) / Double(memoryTotal) : 0 }

    /// The time since the Mac was started. `systemUptime` leaves out the time
    /// asleep, so a laptop would seem to have been restarted days later than it was.
    static func sinceStartup() -> TimeInterval {
        var started = timeval()
        var size = MemoryLayout<timeval>.stride
        guard sysctlbyname("kern.boottime", &started, &size, nil, 0) == 0, started.tv_sec > 0 else {
            return ProcessInfo.processInfo.systemUptime
        }
        return max(0, Date().timeIntervalSince1970 - TimeInterval(started.tv_sec))
    }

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
            window.openInOwnTab(.aboutMac)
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
            window.openInOwnTab(.allTags)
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
        Button { window.openTagInOwnTab(tag.name) } label: {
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
                    ForEach(shelf.holding.prefix(limit), id: \.self) { ShelfTile(url: $0, size: 38) }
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
                        .foregroundStyle(Theme.accentText)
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
            window.openInOwnTab(.aiAgents)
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

// MARK: - Calendar

enum MonthGrid {
    /// The app's language with the week start chosen in System Settings.
    static var calendar: Calendar {
        var calendar = Calendar.current
        let firstWeekday = calendar.firstWeekday
        calendar.locale = L10n.locale
        calendar.firstWeekday = firstWeekday
        return calendar
    }

    /// The days of the month holding `date`, after a nil for each weekday before the 1st.
    static func days(of date: Date, calendar: Calendar) -> [Date?] {
        guard let month = calendar.dateInterval(of: .month, for: date),
              let count = calendar.range(of: .day, in: .month, for: date)?.count else { return [] }
        let blanks = (calendar.component(.weekday, from: month.start) - calendar.firstWeekday + 7) % 7
        return Array(repeating: nil, count: blanks)
            + (0..<count).map { calendar.date(byAdding: .day, value: $0, to: month.start) }
    }
}

struct CalendarWidget: View {
    let translucent: Bool
    let editingWidgets: Bool
    let openCalendar: () -> Void
    @State private var monthOffset = 0

    var body: some View {
        WidgetCard("Calendar", symbol: "calendar", translucent: translucent, onTap: editingWidgets ? nil : openCalendar) {
            // Redrawn every minute, so the marked day changes at midnight.
            TimelineView(.everyMinute) { context in month(today: context.date) }
        }
    }

    private func month(today: Date) -> some View {
        let calendar = MonthGrid.calendar
        let shown = calendar.date(byAdding: .month, value: monthOffset, to: today) ?? today
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return VStack(spacing: 5) {
            HStack(spacing: 2) {
                Button { monthOffset = 0 } label: {
                    Text(shown.formatted(Date.FormatStyle(locale: L10n.locale).month(.wide).year()))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                }
                .help("Today")
                Spacer(minLength: 4)
                step("chevron.left", "Previous", -1)
                step("chevron.right", "Next", 1)
            }
            .buttonStyle(.plain)
            .disabled(editingWidgets)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 1) {
                ForEach(0..<7, id: \.self) { index in
                    Text(verbatim: symbols[(first + index) % 7])
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Theme.tertiary)
                }
                ForEach(Array(MonthGrid.days(of: shown, calendar: calendar).enumerated()), id: \.offset) { _, day in
                    if let day {
                        let isToday = calendar.isDate(day, inSameDayAs: today)
                        Text(verbatim: "\(calendar.component(.day, from: day))")
                            .font(.system(size: 10, weight: isToday ? .bold : .regular).monospacedDigit())
                            .foregroundStyle(isToday ? Theme.onAccent : calendar.isDateInWeekend(day) ? Theme.tertiary : Theme.secondary)
                            .frame(width: 17, height: 17)
                            .background(Circle().fill(isToday ? Theme.accent : .clear))
                    } else {
                        Color.clear.frame(height: 17)
                    }
                }
            }
        }
    }

    private func step(_ symbol: String, _ label: LocalizedStringKey, _ months: Int) -> some View {
        Button { monthOffset += months } label: {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(Theme.secondary)
                .frame(width: 18, height: 16)
                .contentShape(Rectangle().inset(by: -2))
        }
        .help(label)
        .accessibilityLabel(Text(label))
    }
}

// MARK: - Countdown

struct Countdown: Codable, Equatable {
    var name = ""
    var date = Date()

    func days(from now: Date = .now, calendar: Calendar = .current) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
    }

    /// "In 12 days", "Tomorrow" or "3 days ago", in the app's language.
    static func text(days: Int) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = L10n.locale
        formatter.dateTimeStyle = .named
        formatter.formattingContext = .beginningOfSentence
        return formatter.localizedString(from: DateComponents(day: days))
    }
}

struct CountdownWidget: View {
    let translucent: Bool
    @EnvironmentObject var store: AppStore
    @State private var choosing = false

    var body: some View {
        WidgetCard("Countdown", symbol: "hourglass", translucent: translucent, onTap: { choosing = true }) {
            if let countdown = store.countdown {
                TimelineView(.everyMinute) { context in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(Countdown.text(days: countdown.days(from: context.date)))
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.text)
                            .lineLimit(2)
                            .minimumScaleFactor(0.7)
                        if !countdown.name.isEmpty {
                            Text(verbatim: countdown.name)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(Theme.text)
                                .lineLimit(1)
                        }
                        Text(countdown.date.formatted(Date.FormatStyle(date: .long, time: .omitted, locale: L10n.locale)))
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.secondary)
                    }
                }
            } else {
                Text("Click to choose a date to count down to.")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.tertiary)
            }
        }
        .popover(isPresented: $choosing) { editor }
    }

    private var editor: some View {
        let value = Binding(get: { store.countdown ?? Countdown() }, set: { store.countdown = $0 })
        return VStack(alignment: .leading, spacing: 10) {
            TextField("Name", text: value.name)
                .textFieldStyle(.roundedBorder)
                .onSubmit { choosing = false }
            DatePicker("Date", selection: value.date, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
            HStack {
                if store.countdown != nil {
                    Button("Remove") { store.countdown = nil; choosing = false }
                }
                Spacer()
                Button("Done") {
                    // Today is a valid choice even if nothing was changed.
                    store.countdown = value.wrappedValue
                    choosing = false
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(14)
        .frame(width: 240)
    }
}

// MARK: - To-Do

/// Open "- [ ]" lines from the Quick Note.
struct TodoWidget: View {
    struct Item: Identifiable, Equatable {
        let index: Int
        let title: String
        var id: Int { index }
    }

    let translucent: Bool
    let editingWidgets: Bool
    @EnvironmentObject var store: AppStore
    private let limit = 5

    static func items(homeNote: String) -> [Item] {
        FolderNote(text: homeNote).todos.enumerated().compactMap { index, todo in
            todo.done || todo.title.isEmpty ? nil : Item(index: index, title: todo.title)
        }
    }

    var body: some View {
        let items = Self.items(homeNote: store.homeNote)
        WidgetCard("To-Do", symbol: "checklist", translucent: translucent) {
            if items.isEmpty {
                Text("Start a line with “- [ ]” in the Quick Note to see it here.")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.tertiary)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(items.prefix(limit)) { row($0) }
                    if items.count > limit {
                        Text("\(items.count - limit) more")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.tertiary)
                    }
                }
                .disabled(editingWidgets)
            }
        }
    }

    private func row(_ item: Item) -> some View {
        HStack(spacing: 7) {
            Button { complete(item) } label: {
                Image(systemName: "circle")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.accentText)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(Text(verbatim: item.title))
            Text(verbatim: item.title)
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .help(item.title)
            Spacer(minLength: 4)
        }
        .buttonStyle(.plain)
    }

    private func complete(_ item: Item) {
        store.homeNote = FolderNote(text: store.homeNote).toggling(item.index)
    }
}

// MARK: - Favorites

/// The sidebar's favorites. Home handles files dropped on the card.
struct FavoritesWidget: View {
    let translucent: Bool
    let editingWidgets: Bool
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var window: WindowState
    private let limit = 5

    var body: some View {
        let order = store.sidebarOrder("favorites", ids: store.folderBookmarks.map { "bookmark:" + $0.id.uuidString })
        let marks = order.compactMap { id in store.folderBookmarks.first { "bookmark:" + $0.id.uuidString == id } }
        WidgetCard("Favorites", symbol: "star", translucent: translucent) {
            if marks.isEmpty {
                Text("Drop files or folders here")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.tertiary)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(marks.prefix(limit)) { mark in
                        let url = URL(fileURLWithPath: mark.path)
                        Button { window.open([url]) } label: {
                            HStack(spacing: 7) {
                                AsyncFileIcon(url: url)
                                    .aspectRatio(contentMode: .fit)
                                    .frame(width: 16, height: 16)
                                Text(verbatim: mark.displayName)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(Theme.text)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(url.shortPath)
                    }
                    if marks.count > limit {
                        Text("\(marks.count - limit) more")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.tertiary)
                    }
                }
                .disabled(editingWidgets)
            }
        }
    }
}

// MARK: - Local Servers

struct LocalServersWidget: View {
    let translucent: Bool
    let editingWidgets: Bool
    @EnvironmentObject var window: WindowState
    @State private var servers: [LocalServer]?
    private let limit = 4

    var body: some View {
        WidgetCard("Local Servers", symbol: "dot.radiowaves.left.and.right", translucent: translucent, onTap: editingWidgets ? nil : {
            window.openInOwnTab(.aiAgents)
        }) {
            if let servers {
                if servers.isEmpty {
                    Text("No servers are running from your folders.")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.tertiary)
                } else {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(servers.prefix(limit)) { row($0) }
                        if servers.count > limit {
                            Text("\(servers.count - limit) more")
                                .font(.system(size: 10.5))
                                .foregroundStyle(Theme.tertiary)
                        }
                    }
                }
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .task {
            while !Task.isCancelled {
                // System services and apps run from "/"; a dev server runs from its project.
                servers = await Task.detached(priority: .utility) {
                    AgentScanner.servers().filter { !$0.cwd.isEmpty && $0.cwd != "/" }
                }.value
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    private func row(_ server: LocalServer) -> some View {
        Button {
            if let url = URL(string: "http://localhost:\(server.port)") { NSWorkspace.shared.openInBackground(url) }
        } label: {
            HStack(spacing: 7) {
                Text(verbatim: ":\(server.port)")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(Theme.greenText)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 4).fill(Theme.green.opacity(0.14)))
                Text(verbatim: URL(fileURLWithPath: server.cwd).lastPathComponent)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(verbatim: server.command)
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.tertiary)
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(editingWidgets)
        .help("Open in browser")
    }
}

// MARK: - Layout

/// Places views in rows, starting a new row when the next one does not fit.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    /// Centers the views of a row on each other, as a horizontal stack does.
    var centersRows = false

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
        var rowStart = 0
        func centerRow() {
            guard centersRows else { return }
            for index in rowStart..<frames.count { frames[index].origin.y += (rowHeight - frames[index].height) / 2 }
        }
        for subview in subviews {
            var size = subview.sizeThatFits(.unspecified)
            size.width = min(size.width, width)
            if x > 0, x + size.width > width {
                centerRow()
                rowStart = frames.count
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            widest = max(widest, x + size.width)
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        centerRow()
        return (frames, CGSize(width: widest, height: y + rowHeight))
    }
}

/// The first arrangement for as long as it can be squeezed into the width there is,
/// and the second in less. `ViewThatFits` alone would give up the first as soon as it
/// no longer gets all the width it would like, so with any text that could still wrap.
struct WideWhileItFits<Wide: View, Narrow: View>: View {
    private let wide: Wide
    private let narrow: Narrow

    init(@ViewBuilder _ wide: () -> Wide, @ViewBuilder otherwise narrow: () -> Narrow) {
        self.wide = wide()
        self.narrow = narrow()
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            NarrowestAsIdeal { wide }
            narrow
        }
    }
}

/// Asked for the width it would like, answers with the least it can take.
private struct NarrowestAsIdeal: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let content = subviews.first else { return .zero }
        guard proposal.width == nil else { return content.sizeThatFits(proposal) }
        let narrowest = content.sizeThatFits(ProposedViewSize(width: 0, height: proposal.height)).width
        return content.sizeThatFits(ProposedViewSize(width: narrowest, height: proposal.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}
