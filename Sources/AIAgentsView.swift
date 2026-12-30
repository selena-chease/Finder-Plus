import SwiftUI
import AppKit

enum UsageRange: String, CaseIterable, Identifiable {
    case today = "Today"
    case week = "Week"
    case month = "Month"
    var id: String { rawValue }
    var days: Int {
        switch self {
        case .today: return 1
        case .week: return 7
        case .month: return 30
        }
    }
}

struct UsageBucket: Identifiable {
    let id = UUID()
    let label: String
    var claude: Int64 = 0
    var codex: Int64 = 0
    var total: Int64 { claude + codex }
}

struct LocalServer: Identifiable, Hashable {
    let pid: Int32
    let command: String
    let port: String
    let address: String
    var cwd: String = ""
    var id: String { "\(pid)-\(port)" }
}

struct AgentProject: Identifiable {
    let id: String
    let name: String
    let path: String
    var branch: String?
    var configFiles: [String]
    var mcpCount: Int
    var tokens: Int64
    var agents: [String]
    var activePort: String?
}

enum AgentScanner {
    static func formatTokens(_ count: Int64) -> String {
        // From here on, one decimal would round up to “1000.0K”.
        if count >= 999_950 { return String(format: "%.1fM", Double(count) / 1_000_000.0) }
        if count >= 1_000 { return String(format: "%.1fK", Double(count) / 1_000.0) }
        return "\(count)"
    }

    static func usageBuckets(days: Int) -> ([UsageBucket], Int64, Int64) {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let cal = Calendar.current
        let cutoff = cal.startOfDay(for: Date().addingTimeInterval(-Double(days - 1) * 86400))

        var dayClaude: [Date: Int64] = [:]
        var dayCodex: [Date: Int64] = [:]

        // Claude Code JSONL logs, with those of subagents in the folders below.
        let claudeRoot = home.appendingPathComponent(".claude/projects")
        var counted: Set<String> = []
        if let files = fm.enumerator(at: claudeRoot, includingPropertiesForKeys: [.contentModificationDateKey]) {
            for case let file as URL in files where file.pathExtension == "jsonl" {
                let mod = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
                // Mapped, not read: a long session's log can be hundreds of megabytes.
                guard mod >= cutoff, let data = try? Data(contentsOf: file, options: .mappedIfSafe) else { continue }
                addClaudeUsage(in: data, fallback: mod, calendar: cal, counted: &counted, to: &dayClaude)
            }
        }

        // Codex logs (if present)
        let codexRoot = home.appendingPathComponent(".codex/sessions")
        if let en = fm.enumerator(at: codexRoot, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey]) {
            var count = 0
            for case let file as URL in en where file.pathExtension == "jsonl" {
                count += 1
                if count > 80 { break }
                let rv = try? file.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
                let mod = rv?.contentModificationDate ?? .distantPast
                guard mod >= cutoff, (rv?.fileSize ?? 0) < 20_000_000,
                      let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
                let day = cal.startOfDay(for: mod)
                for line in text.split(separator: "\n") where line.contains("total_tokens") {
                    guard let data = line.data(using: .utf8),
                          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                          let payload = obj["payload"] as? [String: Any],
                          let total = payload["total_tokens"] as? Int else { continue }
                    dayCodex[day, default: 0] += Int64(total)
                }
            }
        }

        let df = DateFormatter()
        df.locale = L10n.locale
        df.dateFormat = days <= 7 ? "EEE" : "d"
        var buckets: [UsageBucket] = []
        var claudeSum: Int64 = 0
        var codexSum: Int64 = 0
        let count = days == 1 ? 1 : (days <= 7 ? 7 : 10)
        let step = days <= 7 ? 1 : 3
        let today = cal.startOfDay(for: Date())
        for i in stride(from: count - 1, through: 0, by: -1) {
            // The last bar ends with today, so ten bars of three days are the 30 days named.
            let start = cal.date(byAdding: .day, value: -(i * step + step - 1), to: today) ?? today
            let end = cal.date(byAdding: .day, value: step, to: start) ?? start
            var c: Int64 = 0
            var x: Int64 = 0
            for (d, v) in dayClaude where d >= start && d < end { c += v }
            for (d, v) in dayCodex where d >= start && d < end { x += v }
            claudeSum += c
            codexSum += x
            buckets.append(UsageBucket(label: i == 0 && step == 1 ? "Today" : df.string(from: start), claude: c, codex: x))
        }
        return (buckets, claudeSum, codexSum)
    }

    /// Adds the tokens of one Claude Code log to the days they were used on.
    ///
    /// A reply is written once per block of its content, each line repeating the
    /// same usage, and a resumed session copies earlier lines: each reply counts
    /// once, by its message and request. The day is the line's own, since a
    /// session can run over several; `fallback` is for lines without a time.
    static func addClaudeUsage(in data: Data, fallback: Date, calendar: Calendar,
                               counted: inout Set<String>, to days: inout [Date: Int64]) {
        let marker = Array("\"usage\"".utf8)
        let stamps = ISO8601DateFormatter()
        stamps.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plain = ISO8601DateFormatter()
        // Parsing a date is slow next to reading a line; lines of the same hour share one.
        var hours: [Substring: Date] = [:]
        data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            guard let base = bytes.baseAddress else { return }
            var offset = 0
            while offset < bytes.count {
                let start = base + offset
                let rest = bytes.count - offset
                let length = memchr(start, 0x0A, rest).map { start.distance(to: UnsafeRawPointer($0)) } ?? rest
                offset += length + 1
                // Most lines hold no usage, and are passed over without being parsed.
                guard length > 0, memmem(start, length, marker, marker.count) != nil else { continue }
                let line = Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: start), count: length, deallocator: .none)
                guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                      let msg = obj["message"] as? [String: Any],
                      let u = msg["usage"] as? [String: Any] else { continue }
                if let id = msg["id"] as? String {
                    guard counted.insert(id + "|" + (obj["requestId"] as? String ?? "")).inserted else { continue }
                }
                var day = calendar.startOfDay(for: fallback)
                if let stamp = obj["timestamp"] as? String, stamp.count >= 13 {
                    let hour = stamp.prefix(13)
                    if let known = hours[hour] { day = known }
                    else if let date = stamps.date(from: stamp) ?? plain.date(from: stamp) {
                        day = calendar.startOfDay(for: date)
                        hours[hour] = day
                    }
                }
                let tok = Int64(u["input_tokens"] as? Int ?? 0) + Int64(u["output_tokens"] as? Int ?? 0) + Int64(u["cache_read_input_tokens"] as? Int ?? 0)
                days[day, default: 0] += tok
            }
        }
    }

    /// Reads lsof's field output: a "p<pid>" line, then "n<path>" for its folder.
    static func workingFolders(_ output: String) -> [Int32: String] {
        var folders: [Int32: String] = [:]
        var pid: Int32?
        for line in output.split(separator: "\n") {
            if line.hasPrefix("p") { pid = Int32(line.dropFirst()) }
            else if line.hasPrefix("n/"), let pid { folders[pid] = String(line.dropFirst()) }
        }
        return folders
    }

    static func servers() -> [LocalServer] {
        guard let out = Shell.run("/usr/sbin/lsof", ["-iTCP", "-sTCP:LISTEN", "-P", "-n"]) else { return [] }
        var seen: Set<String> = []
        var result: [LocalServer] = []
        for line in out.split(separator: "\n").dropFirst() {
            let cols = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
            guard cols.count >= 9, let pid = Int32(cols[1]) else { continue }
            let name = cols[8]
            guard let colon = name.lastIndex(of: ":") else { continue }
            let port = String(name[name.index(after: colon)...])
            let address = String(name[name.startIndex..<colon])
            let server = LocalServer(pid: pid, command: cols[0], port: port, address: address)
            if !seen.contains(server.id) {
                seen.insert(server.id)
                result.append(server)
            }
        }
        guard !result.isEmpty else { return [] }
        // Without -a, lsof would list the folders of every process instead.
        // It fails if one process has ended, but still lists the others.
        let pids = Set(result.map(\.pid)).map(String.init).joined(separator: ",")
        let folders = workingFolders(Shell.run("/usr/sbin/lsof", ["-a", "-p", pids, "-d", "cwd", "-Fn"], requireSuccess: false) ?? "")
        for index in result.indices { result[index].cwd = folders[result[index].pid] ?? "" }
        return result.sorted { ($0.port as NSString).integerValue < ($1.port as NSString).integerValue }
    }

    static func projects(customPaths: [String], servers: [LocalServer]) -> [AgentProject] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let candidates = ["CLAUDE.md", "AGENTS.md", ".mcp.json", ".cursor/rules", ".claude/settings.json", ".gemini/settings.json"]
        var dirsToInspect: [URL] = customPaths.map { URL(fileURLWithPath: $0) }
        var seenPaths: Set<String> = Set(customPaths)

        if let topDirs = try? fm.contentsOfDirectory(at: home, includingPropertiesForKeys: [.isDirectoryKey]) {
            for dir in topDirs.prefix(120) {
                guard (try? dir.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true,
                      !dir.lastPathComponent.hasPrefix("."),
                      dir.lastPathComponent != "Library" else { continue }
                let subDirs = [dir] + ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey])) ?? []).prefix(40)
                for candidateDir in subDirs where !seenPaths.contains(candidateDir.path) {
                    if candidates.contains(where: { fm.fileExists(atPath: candidateDir.appendingPathComponent($0).path) }) {
                        seenPaths.insert(candidateDir.path)
                        dirsToInspect.append(candidateDir)
                    }
                }
            }
        }

        let globalMCPCount: Int = {
            let url = home.appendingPathComponent(".claude.json")
            guard let data = try? Data(contentsOf: url),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let mcp = obj["mcpServers"] as? [String: Any] else { return 0 }
            return mcp.count
        }()

        return dirsToInspect.prefix(30).map { dir in
            let files = candidates.filter { fm.fileExists(atPath: dir.appendingPathComponent($0).path) }
            var agents: [String] = []
            if files.contains("CLAUDE.md") || files.contains(".claude/settings.json") { agents.append("Claude") }
            if files.contains("AGENTS.md") { agents.append("Codex") }
            if files.contains(".cursor/rules") { agents.append("Cursor") }
            if files.contains(".gemini/settings.json") { agents.append("Gemini") }
            // Read only a bounded local HEAD file, without running Git or following
            // repository-controlled gitdir pointers.
            let branch = GitStatus.localBranch(for: dir)
            // With the slash, so a server in “app-old” isn't taken for one in “app”.
            let port = servers.first { $0.cwd == dir.path || $0.cwd.hasPrefix(dir.path + "/") }?.port
            return AgentProject(
                id: dir.path,
                name: dir.displayName,
                path: dir.path,
                branch: branch,
                configFiles: files,
                mcpCount: files.contains(".mcp.json") ? 1 : (agents.contains("Claude") ? globalMCPCount : 0),
                tokens: 0,
                agents: agents,
                activePort: port
            )
        }
    }
}

struct AIAgentsView: View {
    @EnvironmentObject var window: WindowState
    @EnvironmentObject var store: AppStore
    @State private var range: UsageRange = .week
    @State private var buckets: [UsageBucket] = []
    @State private var claudeTotal: Int64 = 0
    @State private var codexTotal: Int64 = 0
    @State private var servers: [LocalServer] = []
    @State private var projects: [AgentProject] = []
    @State private var scanning = false
    @State private var serverToStop: LocalServer?
    @State private var inspectedProject: AgentProject?

    private var grandTotal: Int64 { claudeTotal + codexTotal }
    private var estCost: Double { Double(grandTotal) / 1_000_000.0 * 4.2 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ToolPageHeader(
                    title: "AI Agents",
                    subtitle: "Every project set up for Claude Code, Codex, Cursor and Gemini: their files, MCP servers, local dev servers and token usage.",
                    trailing: AnyView(
                        HStack(spacing: 8) {
                            if scanning { ProgressView().controlSize(.small) }
                            FileOSPillButton(title: "Add a Project…", symbol: "plus") { addProject() }
                            FileOSPillButton(title: "Refresh", symbol: "arrow.clockwise") { scan() }
                        }
                    )
                )

                // Top 2-column dashboard: Usage + On localhost
                HStack(alignment: .top, spacing: 14) {
                    PanelCard(padding: 16) {
                        HStack {
                            Label("Usage", systemImage: "chart.bar.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Theme.text)
                            Spacer()
                            HStack(spacing: 1) {
                                ForEach(UsageRange.allCases) { r in
                                    Button(L10n.ui(r.rawValue)) {
                                        range = r
                                        refreshUsage()
                                    }
                                    .buttonStyle(.plain)
                                    .font(.system(size: 10.5, weight: range == r ? .semibold : .medium))
                                    .foregroundStyle(range == r ? Theme.text : Theme.secondary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Capsule().fill(range == r ? Theme.strongFill : Color.clear))
                                }
                            }
                            .padding(2)
                            .background(Capsule().fill(Theme.subtleFill))
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text(AgentScanner.formatTokens(grandTotal))
                                    .font(.system(size: 26, weight: .bold, design: .rounded))
                                    .foregroundStyle(Theme.text)
                                Text("tokens in the last \(range.days) day\(L10n.s(range.days))")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(Theme.secondary)
                            }
                            Text("About $\(String(format: "%.0f", estCost)) at API prices")
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.tertiary)
                        }

                        // Stacked bar chart
                        let maxVal = max(buckets.map(\.total).max() ?? 1, 1)
                        HStack(alignment: .bottom, spacing: 8) {
                            ForEach(buckets) { bucket in
                                VStack(spacing: 4) {
                                    ZStack(alignment: .bottom) {
                                        RoundedRectangle(cornerRadius: 4)
                                            .fill(Theme.subtleFill)
                                            .frame(height: 92)
                                        VStack(spacing: 1) {
                                            if bucket.codex > 0 {
                                                RoundedRectangle(cornerRadius: 3)
                                                    .fill(Theme.orange)
                                                    .frame(height: max(3, CGFloat(Double(bucket.codex) / Double(maxVal)) * 90))
                                            }
                                            if bucket.claude > 0 {
                                                RoundedRectangle(cornerRadius: 3)
                                                    .fill(Theme.accent)
                                                    .frame(height: max(3, CGFloat(Double(bucket.claude) / Double(maxVal)) * 90))
                                            }
                                        }
                                    }
                                    Text(L10n.ui(bucket.label))
                                        .font(.system(size: 9.5))
                                        .foregroundStyle(Theme.tertiary)
                                }
                                .frame(maxWidth: .infinity)
                            }
                        }
                        .padding(.top, 4)

                        HStack(spacing: 12) {
                            HStack(spacing: 5) {
                                Circle().fill(Theme.accent).frame(width: 7, height: 7)
                                Text("Claude Code").font(.system(size: 10.5)).foregroundStyle(Theme.secondary)
                                Text(AgentScanner.formatTokens(claudeTotal)).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Theme.text)
                            }
                            HStack(spacing: 5) {
                                Circle().fill(Theme.orange).frame(width: 7, height: 7)
                                Text("Codex").font(.system(size: 10.5)).foregroundStyle(Theme.secondary)
                                Text(AgentScanner.formatTokens(codexTotal)).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Theme.text)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)

                    PanelCard(padding: 16) {
                        HStack {
                            Label("On localhost", systemImage: "dot.radiowaves.left.and.right")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Theme.text)
                            Text("\(servers.count) server\(L10n.s(servers.count))")
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.tertiary)
                            Spacer()
                        }

                        if servers.isEmpty {
                            Text("No listening TCP servers detected.")
                                .font(.system(size: 11.5))
                                .foregroundStyle(Theme.tertiary)
                                .padding(.vertical, 36)
                        } else {
                            // About eight rows at a time; the rest can be scrolled to.
                            ScrollView {
                                VStack(spacing: 6) {
                                    ForEach(servers) { srv in
                                        HStack(spacing: 8) {
                                            Text(":\(srv.port)")
                                                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                                .foregroundStyle(Theme.greenText)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(RoundedRectangle(cornerRadius: 4).fill(Theme.green.opacity(0.14)))
                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(srv.command)
                                                    .font(.system(size: 12, weight: .semibold))
                                                    .foregroundStyle(Theme.text)
                                                    .lineLimit(1)
                                                Text(srv.cwd.isEmpty ? "PID \(srv.pid)" : URL(fileURLWithPath: srv.cwd).displayName)
                                                    .font(.system(size: 10))
                                                    .foregroundStyle(Theme.tertiary)
                                                    .lineLimit(1)
                                            }
                                            Spacer()
                                            Button {
                                                if let url = URL(string: "http://localhost:\(srv.port)") {
                                                    NSWorkspace.shared.openInBackground(url)
                                                }
                                            } label: {
                                                Image(systemName: "arrow.up.right.square")
                                                    .font(.system(size: 12))
                                                    .foregroundStyle(Theme.secondary)
                                                    .frame(minWidth: 20, minHeight: 20)
                                                    .contentShape(Rectangle())
                                            }
                                            .buttonStyle(.plain)
                                            .help("Open in browser")
                                            .accessibilityLabel("Open in browser")
                                            Button {
                                                serverToStop = srv
                                            } label: {
                                                Image(systemName: "stop.fill")
                                                    .font(.system(size: 10))
                                                    .foregroundStyle(Theme.secondary)
                                                    .frame(minWidth: 20, minHeight: 20)
                                                    .contentShape(Rectangle())
                                            }
                                            .buttonStyle(.plain)
                                            .help("Stop server (SIGTERM)")
                                            .accessibilityLabel("Stop server (SIGTERM)")
                                        }
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 6)
                                        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.subtleFill))
                                    }
                                }
                            }
                            .frame(maxHeight: 340)
                            .fixedSize(horizontal: false, vertical: servers.count <= 8)
                        }
                    }
                    .frame(width: 320)
                }

                // Projects section
                SectionHeader(title: "Projects", count: projects.count)
                if projects.isEmpty {
                    PanelCard {
                        Text("No agent-configured projects found. Click “Add a Project…” to track any folder.")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.secondary)
                    }
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 12)], spacing: 12) {
                        ForEach(projects) { project in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    FolderGlyph(url: URL(fileURLWithPath: project.path), size: 13)
                                    Text(project.name)
                                        .font(.system(size: 13.5, weight: .bold))
                                        .foregroundStyle(Theme.text)
                                        .lineLimit(1)
                                    Spacer()
                                    if let port = project.activePort {
                                        StatusPill(text: ":\(port)", color: Theme.green)
                                    }
                                }
                                Text("\(URL(fileURLWithPath: project.path).shortPath)" + (project.branch.map { " · \($0)" } ?? ""))
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(Theme.tertiary)
                                    .lineLimit(1)
                                HStack(spacing: 6) {
                                    ForEach(project.agents, id: \.self) { agent in
                                        StatusPill(text: agent, color: agent == "Claude" ? Theme.accent : agent == "Codex" ? Theme.orange : Theme.blue)
                                    }
                                    Spacer()
                                    Text("\(project.configFiles.count) files · \(project.mcpCount) MCP")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(Theme.secondary)
                                }
                            }
                            .padding(13)
                            .fileOSCard()
                            .contentShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
                            .onTapGesture { inspectedProject = project }
                        }
                    }
                }
            }
            .padding(22)
        }
        .background(Theme.windowBG)
        .sheet(item: $inspectedProject) { project in
            AgentProjectSheet(project: project)
                .environmentObject(window)
        }
        .confirmationDialog(
            "Stop \(serverToStop?.command ?? "") (PID \(serverToStop.map { String($0.pid) } ?? ""))?",
            isPresented: Binding(get: { serverToStop != nil }, set: { if !$0 { serverToStop = nil } }),
            titleVisibility: .visible
        ) {
            Button("Stop Process", role: .destructive) {
                if let server = serverToStop {
                    Task {
                        // The list can be old: only signal the pid if it is still
                        // the process listening on that port, never a reused pid.
                        let stillListening = await Task.detached(priority: .userInitiated) {
                            server.pid > 1 && Int(server.port) != nil && Shell.run("/usr/sbin/lsof",
                                ["-a", "-p", String(server.pid), "-iTCP:\(server.port)", "-sTCP:LISTEN", "-P", "-n"],
                                timeout: 10)?.contains(server.command) == true
                        }.value
                        if stillListening { kill(server.pid, SIGTERM) }
                        scan()
                    }
                }
                serverToStop = nil
            }
            Button("Cancel", role: .cancel) { serverToStop = nil }
        } message: {
            Text("Sends SIGTERM. Unsaved work in that process may be lost.")
        }
        .task { scan() }
    }

    private func addProject() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if !store.customAgentProjects.contains(url.path) {
            store.customAgentProjects.append(url.path)
            scan()
        }
    }

    private func refreshUsage() {
        let days = range.days
        Task {
            let u = await Task.detached(priority: .userInitiated) { AgentScanner.usageBuckets(days: days) }.value
            // A slower request for a range the user has left must not win.
            guard days == range.days else { return }
            buckets = u.0
            claudeTotal = u.1
            codexTotal = u.2
        }
    }

    private func scan() {
        scanning = true
        let days = range.days
        let custom = store.customAgentProjects
        Task {
            let gathered = await Task.detached(priority: .userInitiated) { () -> (([UsageBucket], Int64, Int64), [LocalServer], [AgentProject]) in
                let u = AgentScanner.usageBuckets(days: days)
                let srv = AgentScanner.servers()
                let proj = AgentScanner.projects(customPaths: custom, servers: srv)
                return (u, srv, proj)
            }.value
            if days == range.days {
                buckets = gathered.0.0
                claudeTotal = gathered.0.1
                codexTotal = gathered.0.2
            }
            servers = gathered.1
            projects = gathered.2
            scanning = false
        }
    }
}

struct AgentProjectSheet: View {
    let project: AgentProject
    @EnvironmentObject var window: WindowState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                FolderGlyph(url: URL(fileURLWithPath: project.path), size: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(project.name).font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.text)
                    Text(project.path).font(.system(size: 11)).foregroundStyle(Theme.secondary).lineLimit(1)
                }
                Spacer()
            }
            Divider().overlay(Theme.stroke)
            Text("CONFIGURATION FILES").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.tertiary)
            ForEach(project.configFiles, id: \.self) { rel in
                let url = URL(fileURLWithPath: project.path).appendingPathComponent(rel)
                HStack {
                    Image(systemName: "doc.text").foregroundStyle(Theme.secondary)
                    Text(rel).font(.system(size: 12.5)).foregroundStyle(Theme.text)
                    Spacer()
                    Button("Open") {
                        dismiss()
                        window.open([url])
                    }
                    Button("Reveal") {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    }
                }
                .padding(.vertical, 3)
            }
            HStack {
                Button("Open Folder") {
                    dismiss()
                    window.openFolder(URL(fileURLWithPath: project.path))
                }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 480)
        .background(Theme.card)
    }
}
