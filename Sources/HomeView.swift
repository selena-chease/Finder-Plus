import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct HomeView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var window: WindowState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var downloads: [FileItem] = []
    @State private var diskTotal: Int64 = 0
    @State private var diskFree: Int64 = 0
    @State private var editingWidgets = false
    @State private var editingStickers = false
    @State private var showStickerPicker = false
    @State private var showBackdropPicker = false
    @State private var showClockEditor = false
    @State private var photoURL: URL?
    @State private var pinnedChildren: [FileItem] = []

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: .now)
        switch hour {
        case 5..<12: return store.t("home.morning")
        case 12..<18: return store.t("home.afternoon")
        case 18..<22: return store.t("home.evening")
        default: return store.t("home.windingDown")
        }
    }

    private var todaySubtitle: String {
        let f = DateFormatter()
        f.dateFormat = "EEEE d MMMM"
        let base = f.string(from: .now)
        if newThisWeek > 0 {
            return "\(base) · \(newThisWeek) new in Downloads"
        }
        return base
    }

    private var newThisWeek: Int {
        let weekAgo = Date().addingTimeInterval(-7 * 86400)
        return downloads.filter { ($0.created ?? $0.modified ?? .distantPast) > weekAgo }.count
    }

    private var hasWallpaper: Bool {
        guard let wp = store.homeWallpaperPath else { return false }
        return !wp.isEmpty && wp != "none"
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                wallpaperBackground(size: geo.size)

                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        VStack(alignment: .center, spacing: 14) {
                            VStack(spacing: 4) {
                                Text(greeting)
                                    .font(.system(size: 32, weight: .bold))
                                    .foregroundStyle(hasWallpaper ? Color.white : Theme.text)
                                    .shadow(color: hasWallpaper ? .black.opacity(0.35) : .clear, radius: 6, y: 2)
                                Text(todaySubtitle)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(hasWallpaper ? Color.white.opacity(0.85) : Theme.secondary)
                                    .shadow(color: hasWallpaper ? .black.opacity(0.35) : .clear, radius: 4, y: 1)
                            }
                            .padding(.top, hasWallpaper ? 28 : 10)

                            VStack(spacing: 10) {
                                UniversalSearchField()
                                    .padding(.horizontal, 12)
                                    .padding(.top, 12)

                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 7) {
                                        quickChip(store.t("home.addedThisWeek"), color: Theme.green, symbol: "clock.fill") { openSearch(term: "", scope: .addedThisWeek) }
                                        quickChip(store.t("home.screenshots"), color: Theme.blue, symbol: "camera.viewfinder") { openSearch(term: "", scope: .screenshots) }
                                        quickChip(store.t("home.largeFiles"), color: Theme.orange, symbol: "externaldrive.fill") { openSearch(term: "", scope: .largeFiles) }
                                        quickChip(store.t("home.pdfs"), color: Theme.red, symbol: "doc.richtext.fill") { openSearch(term: "", scope: .pdfs) }
                                        quickChip("Try “invoice”", color: Theme.accent, symbol: "sparkles") { openSearch(term: "invoice", scope: .all) }
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.bottom, 10)
                                }
                            }
                            .frame(maxWidth: 620)
                            .background {
                                if hasWallpaper {
                                    RoundedRectangle(cornerRadius: 16).fill(Color.black.opacity(0.45))
                                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                                } else {
                                    RoundedRectangle(cornerRadius: 16).fill(Theme.card)
                                }
                            }
                            .overlay(
                                RoundedRectangle(cornerRadius: 16)
                                    .strokeBorder(hasWallpaper ? Color.white.opacity(0.18) : Theme.stroke, lineWidth: 1)
                            )
                            .shadow(color: .black.opacity(hasWallpaper ? 0.3 : 0.08), radius: 18, y: 8)
                        }
                        .frame(maxWidth: .infinity)

                        if window.showSearch {
                            InlineSearchView(embedded: true)
                                .transition(.opacity)
                                .padding(.bottom, 44)
                        } else {
                            recentsSection
                            HomeDrivesSection(hasWallpaper: hasWallpaper)
                            HomeWorkspacesSection(hasWallpaper: hasWallpaper)
                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    Text(store.t("home.widgets"))
                                        .font(.system(size: 10.5, weight: .bold))
                                        .foregroundStyle(hasWallpaper ? Color.white.opacity(0.8) : Theme.tertiary)
                                    Spacer()
                                    Button(editingWidgets ? store.t("home.done") : store.t("home.edit")) {
                                        editingWidgets.toggle()
                                    }
                                    .buttonStyle(.plain)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(hasWallpaper ? Color.white : Theme.accent)
                                }
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 12)], spacing: 12) {
                                    ForEach(store.enabledWidgets, id: \.self) { id in
                                        widget(id)
                                    }
                                }
                                if editingWidgets {
                                    HStack(spacing: 6) {
                                        Text("Add:")
                                            .font(.system(size: 11))
                                            .foregroundStyle(Theme.secondary)
                                        ForEach(allWidgets.filter { !store.enabledWidgets.contains($0.id) }, id: \.id) { w in
                                            Chip(label: w.title) {
                                                store.enabledWidgets.append(w.id)
                                            }
                                        }
                                        Spacer()
                                        Button("Reset") {
                                            store.enabledWidgets = allWidgets.map(\.id)
                                        }
                                        .buttonStyle(.plain)
                                        .font(.system(size: 11))
                                        .foregroundStyle(Theme.accent)
                                    }
                                    .padding(10)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(Theme.card.opacity(0.92)))
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.top, 6)
                            .padding(.bottom, 54)
                        }
                    }
                    .padding(24)
                }

                if !window.showSearch {
                    ForEach($store.stickers) { $sticker in
                        StickerView(sticker: $sticker, editing: editingStickers, container: geo.size) {
                            store.stickers.removeAll { $0.id == sticker.id }
                        }
                    }

                    VStack {
                        Spacer()
                        HStack(spacing: 8) {
                            Spacer()
                            Button {
                                showBackdropPicker.toggle()
                            } label: {
                                Label(store.t("home.backdrop"), systemImage: "photo.on.rectangle")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(Theme.text)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 5.5)
                                    .background(Capsule().fill(Theme.card.opacity(0.92)))
                                    .overlay(Capsule().strokeBorder(Theme.stroke))
                            }
                            .buttonStyle(.plain)
                            .popover(isPresented: $showBackdropPicker) {
                                backdropPicker
                            }

                            Button {
                                editingStickers.toggle()
                            } label: {
                                Label(editingStickers ? store.t("home.done") : store.t("home.stickers"), systemImage: "face.smiling")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(editingStickers ? Color.white : Theme.text)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 5.5)
                                    .background(Capsule().fill(editingStickers ? Theme.accent : Theme.card.opacity(0.92)))
                                    .overlay(Capsule().strokeBorder(Theme.stroke))
                            }
                            .buttonStyle(.plain)

                            if editingStickers {
                                Button {
                                    showStickerPicker = true
                                } label: {
                                    Image(systemName: "plus")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(.white)
                                        .frame(width: 26, height: 26)
                                        .background(Circle().fill(Theme.accent))
                                }
                                .buttonStyle(.plain)
                                .popover(isPresented: $showStickerPicker) {
                                    stickerPicker
                                }
                            }
                        }
                        .padding(14)
                    }
                }
            }
        }
        .background(Theme.windowBG)
        .task {
            let root = URL(fileURLWithPath: "/")
            if let rv = try? root.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]) {
                diskTotal = Int64(rv.volumeTotalCapacity ?? 0)
                diskFree = rv.volumeAvailableCapacityForImportantUsage ?? 0
            }
            let url = store.downloadsURL
            downloads = await Task.detached(priority: .userInitiated) {
                DirectoryLoader.load(url, showHidden: false)
            }.value
            await loadPhotoFrame()
            if let first = store.pinnedFolders.first {
                let folder = URL(fileURLWithPath: first)
                pinnedChildren = await Task.detached(priority: .utility) {
                    Array(DirectoryLoader.load(folder, showHidden: false).prefix(4))
                }.value
            }
        }
    }

    @ViewBuilder
    private func wallpaperBackground(size: CGSize) -> some View {
        switch store.homeWallpaperPath ?? "none" {
        case "none", "":
            Theme.windowBG.ignoresSafeArea()
        case "aurora":
            ZStack {
                LinearGradient(
                    colors: [Color(hex: 0x1A1B3A), Color(hex: 0x2B2560), Color(hex: 0x182A3D)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
                RadialGradient(colors: [Theme.accent.opacity(0.45), .clear], center: .topTrailing, startRadius: 40, endRadius: 520)
                RadialGradient(colors: [Theme.teal.opacity(0.22), .clear], center: .bottomLeading, startRadius: 30, endRadius: 460)
                Color.black.opacity(0.18)
            }
            .ignoresSafeArea()
        case "meadow":
            ZStack {
                LinearGradient(
                    colors: [Color(hex: 0x3A4E6C), Color(hex: 0x6F8291), Color(hex: 0x2E4735)],
                    startPoint: .top, endPoint: .bottom
                )
                RadialGradient(colors: [Color(hex: 0xFFE8B5).opacity(0.28), .clear], center: .init(x: 0.72, y: 0.25), startRadius: 10, endRadius: 380)
                Color.black.opacity(0.22)
            }
            .ignoresSafeArea()
        case "midnight":
            ZStack {
                LinearGradient(
                    colors: [Color(hex: 0x0F0F18), Color(hex: 0x1E1B3A), Color(hex: 0x11121A)],
                    startPoint: .top, endPoint: .bottom
                )
                RadialGradient(colors: [Color(hex: 0x5B4FD0).opacity(0.35), .clear], center: .top, startRadius: 20, endRadius: 440)
            }
            .ignoresSafeArea()
        case let path:
            if let img = NSImage(contentsOfFile: path) {
                ZStack {
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: size.width, height: size.height)
                        .clipped()
                    Color.black.opacity(0.32)
                }
                .ignoresSafeArea()
            } else {
                Theme.windowBG.ignoresSafeArea()
            }
        }
    }

    private func quickChip(_ label: String, color: Color, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(color)
                Text(label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(hasWallpaper ? Color.white.opacity(0.92) : Theme.text)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(hasWallpaper ? Color.white.opacity(0.11) : Theme.subtleFill))
            .overlay(Capsule().strokeBorder(hasWallpaper ? Color.white.opacity(0.15) : Theme.stroke, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var recentsSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            Button {
                store.recentsCollapsed.toggle()
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: store.recentsCollapsed ? "chevron.right" : "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                    Text(store.t("home.recent"))
                        .font(.system(size: 12, weight: .semibold))
                    Text("\(store.recentPaths.count)")
                        .font(.system(size: 10, weight: .medium))
                        .opacity(0.7)
                    Spacer()
                }
                .foregroundStyle(hasWallpaper ? Color.white.opacity(0.85) : Theme.secondary)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(store.recentsCollapsed ? "Expand recent items" : "Collapse recent items")
            if !store.recentsCollapsed {
                if store.recentPaths.isEmpty {
                    Text("Files and folders you open appear here.")
                        .font(.system(size: 11))
                        .foregroundStyle(hasWallpaper ? Color.white.opacity(0.7) : Theme.tertiary)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 9) {
                            ForEach(store.recentPaths, id: \.self) { path in
                                let url = URL(fileURLWithPath: path)
                                Button { window.open([url]) } label: {
                                    HStack(spacing: 10) {
                                        Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                                            .resizable().aspectRatio(contentMode: .fit)
                                            .frame(width: 34, height: 34)
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(url.displayName)
                                                .font(.system(size: 12, weight: .medium))
                                                .foregroundStyle(Theme.text)
                                                .lineLimit(1)
                                            Text(url.deletingLastPathComponent().displayName)
                                                .font(.system(size: 10))
                                                .foregroundStyle(Theme.secondary)
                                                .lineLimit(1)
                                        }
                                        Spacer(minLength: 0)
                                    }
                                    .padding(10)
                                    .frame(width: 180, height: 58)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(hasWallpaper ? Theme.card.opacity(0.9) : Theme.card))
                                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.stroke))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    Button(store.isBookmarked(url) ? "Remove from Bookmarks" : "Add to Bookmarks") {
                                        store.toggleBookmark(url)
                                    }
                                    Button("Remove from Recents") { store.recentPaths.removeAll { $0 == path } }
                                }
                            }
                        }
                    }
                    .frame(height: 60)
                }
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: store.recentsCollapsed)
    }

    private func openSearch(term: String, scope: SearchScope) {
        window.searchTerm = term
        window.searchScope = scope
        window.showSearch = true
    }

    private func loadPhotoFrame() async {
        let folder = store.photoFrameFolder.map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Pictures")
        let photos = await Task.detached(priority: .utility) {
            DirectoryLoader.load(folder, showHidden: false).filter { $0.group == .images }
        }.value
        if !photos.isEmpty {
            let day = Calendar.current.ordinality(of: .day, in: .year, for: .now) ?? 0
            photoURL = photos[day % photos.count].url
        } else {
            photoURL = nil
        }
    }

    private var backdropPicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Home Backdrop")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Theme.text)
            HStack(spacing: 8) {
                ForEach([("none", "Clean", Theme.windowBG), ("aurora", "Aurora", Color(hex: 0x2B2560)), ("meadow", "Meadow", Color(hex: 0x3A4E6C)), ("midnight", "Midnight", Color(hex: 0x1E1B3A))], id: \.0) { id, label, col in
                    Button {
                        store.homeWallpaperPath = id
                    } label: {
                        VStack(spacing: 4) {
                            RoundedRectangle(cornerRadius: 6)
                                .fill(col)
                                .frame(width: 52, height: 34)
                                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(store.homeWallpaperPath == id ? Theme.accent : Theme.stroke, lineWidth: store.homeWallpaperPath == id ? 2 : 1))
                            Text(label)
                                .font(.system(size: 10))
                                .foregroundStyle(Theme.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            Divider().overlay(Theme.stroke)
            Button("Choose Custom Image…") {
                let panel = NSOpenPanel()
                panel.allowedContentTypes = [.image]
                panel.canChooseFiles = true
                panel.canChooseDirectories = false
                if panel.runModal() == .OK, let url = panel.url {
                    store.homeWallpaperPath = url.path
                }
                showBackdropPicker = false
            }
        }
        .padding(14)
        .frame(width: 268)
    }

    private var allWidgets: [(id: String, title: String)] {
        [
            ("today", "Today"), ("downloads", "Downloads Inbox"), ("disk", "Disk Space"),
            ("clock", "World Clock"), ("photo", "Photo Frame"), ("pinned", "Pinned Folder"),
        ]
    }

    @ViewBuilder
    private func widget(_ id: String) -> some View {
        ZStack(alignment: .topTrailing) {
            switch id {
            case "today": todayWidget
            case "downloads": downloadsWidget
            case "disk": diskWidget
            case "clock": clockWidget
            case "photo": photoWidget
            case "pinned": pinnedWidget
            default: EmptyView()
            }
            if editingWidgets {
                Button {
                    store.enabledWidgets.removeAll { $0 == id }
                } label: {
                    Image(systemName: "minus.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.red)
                        .background(Circle().fill(Theme.card))
                }
                .buttonStyle(.plain)
                .padding(6)
            }
        }
    }

    private var todayWidget: some View {
        let cal = Calendar.current
        let day = cal.component(.day, from: .now)
        let weekday = DateFormatter().weekdaySymbols[cal.component(.weekday, from: .now) - 1]
        let monthYear = DateFormatter.dateFormat(fromTemplate: "MMMM yyyy", options: 0, locale: .current)
            .flatMap { template -> String? in
                let f = DateFormatter()
                f.dateFormat = template
                return f.string(from: .now)
            } ?? ""
        let week = cal.component(.weekOfYear, from: .now)
        return WidgetCard("TODAY", symbol: "calendar", translucent: hasWallpaper) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(day)")
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.text)
                Text(weekday)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Text("\(monthYear) · Week \(week)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.secondary)
            }
        }
    }

    private var downloadsWidget: some View {
        WidgetCard("DOWNLOADS INBOX", symbol: "arrow.down.circle", translucent: hasWallpaper) {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(newThisWeek)")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.text)
                Text("new this week")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.secondary)
                Button("Tidy Downloads ›") {
                    window.tidyFolder(store.downloadsURL)
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .padding(.top, 4)
            }
        }
    }

    private var diskWidget: some View {
        WidgetCard("DISK SPACE", symbol: "internaldrive", translucent: hasWallpaper) {
            if diskTotal > 0 {
                let usedFraction = 1 - Double(diskFree) / Double(diskTotal)
                HStack(spacing: 12) {
                    DonutChart(fraction: usedFraction, color: Theme.orange, lineWidth: 7) {
                        Text("\(Int(usedFraction * 100))%")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Theme.text)
                    }
                    .frame(width: 52, height: 52)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(ByteCountFormatter.string(fromByteCount: diskFree, countStyle: .file)) free")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.text)
                        if let hint = store.freeableHint, hint > 0 {
                            Text("\(ByteCountFormatter.string(fromByteCount: hint, countStyle: .file)) could be freed")
                                .font(.system(size: 10))
                                .foregroundStyle(Theme.green)
                        }
                        Button("Free Up Space ›") {
                            window.selection = .smartClean
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                    }
                }
            } else {
                Text("Reading disk…").font(.caption).foregroundStyle(Theme.secondary)
            }
        }
    }

    private var clockWidget: some View {
        WidgetCard("WORLD CLOCK", symbol: "clock", translucent: hasWallpaper) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(store.clockCities, id: \.self) { zoneID in
                        if let zone = TimeZone(identifier: zoneID) {
                            HStack {
                                Text(zoneID.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? zoneID)
                                    .font(.system(size: 11))
                                    .foregroundStyle(Theme.secondary)
                                Spacer()
                                Text(clockText(context.date, zone: zone))
                                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                                    .foregroundStyle(Theme.text)
                            }
                        }
                    }
                    if editingWidgets {
                        Button("Edit cities…") { showClockEditor = true }
                            .buttonStyle(.plain)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(Theme.accent)
                            .popover(isPresented: $showClockEditor) {
                                clockEditorPopover
                            }
                    }
                }
            }
        }
    }

    private var clockEditorPopover: some View {
        let presets = ["America/New_York", "America/Los_Angeles", "Europe/London", "Europe/Paris", "Europe/Budapest", "Asia/Tokyo", "Asia/Singapore", "Australia/Sydney"]
        return VStack(alignment: .leading, spacing: 6) {
            Text("World Clock Cities").font(.system(size: 12, weight: .semibold))
            ForEach(presets, id: \.self) { id in
                Toggle(id.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? id,
                       isOn: Binding(
                        get: { store.clockCities.contains(id) },
                        set: { on in
                            if on {
                                if !store.clockCities.contains(id) { store.clockCities.append(id) }
                            } else {
                                store.clockCities.removeAll { $0 == id }
                            }
                        }
                       ))
                .toggleStyle(.checkbox)
                .font(.system(size: 11.5))
            }
        }
        .padding(12)
        .frame(width: 210)
    }

    private func clockText(_ date: Date, zone: TimeZone) -> String {
        let f = DateFormatter()
        f.dateFormat = "h:mm a"
        f.timeZone = zone
        return f.string(from: date)
    }

    private var photoWidget: some View {
        WidgetCard("PHOTO FRAME", symbol: "photo", translucent: hasWallpaper) {
            VStack(alignment: .leading, spacing: 6) {
                if let photoURL {
                    FileThumbnail(url: photoURL, size: 170, corner: 8)
                        .frame(maxWidth: .infinity)
                        .onTapGesture {
                            window.openFolder(photoURL.deletingLastPathComponent())
                        }
                } else {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(LinearGradient(colors: [Theme.accent.opacity(0.4), Theme.pink.opacity(0.3)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(height: 92)
                        .overlay {
                            Text("Add photos to Pictures")
                                .font(.system(size: 10.5))
                                .foregroundStyle(Theme.secondary)
                        }
                }
                if editingWidgets {
                    Button("Choose folder…") {
                        let panel = NSOpenPanel()
                        panel.canChooseDirectories = true
                        panel.canChooseFiles = false
                        if panel.runModal() == .OK, let url = panel.url {
                            store.photoFrameFolder = url.path
                            Task { await loadPhotoFrame() }
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Theme.accent)
                }
            }
        }
    }

    private var pinnedWidget: some View {
        WidgetCard("PINNED FOLDER", symbol: "pin", translucent: hasWallpaper) {
            if let first = store.pinnedFolders.first {
                let url = URL(fileURLWithPath: first)
                VStack(alignment: .leading, spacing: 4) {
                    Button {
                        window.openFolder(url)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "folder.fill")
                                .foregroundStyle(Theme.accent)
                                .font(.system(size: 12))
                            Text(url.displayName)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Theme.text)
                                .lineLimit(1)
                            Spacer()
                        }
                    }
                    .buttonStyle(.plain)
                    ForEach(pinnedChildren) { item in
                        HStack(spacing: 6) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
                                .resizable().frame(width: 13, height: 13)
                            Text(item.name)
                                .font(.system(size: 10.5))
                                .foregroundStyle(Theme.secondary)
                                .lineLimit(1)
                            Spacer()
                        }
                    }
                    if pinnedChildren.isEmpty {
                        Text("Empty folder")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.tertiary)
                    }
                }
            } else {
                Text("Pin folders from the context menu in any folder.")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.tertiary)
            }
        }
    }

    private var stickerPicker: some View {
        let emojis = ["🇯🇵", "🌸", "⛩️", "🗻", "🌊", "🍣", "🎌", "🏔️", "🌴", "☀️", "🌙", "⭐️", "🔥", "💜", "📌", "📎", "✏️", "📷", "🎧", "🚀", "🍀", "🎯", "💡", "🧭", "🗂️", "📦", "🎨", "🧩", "🐈", "🦊", "🌈", "⚡️"]
        return VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 36))], spacing: 6) {
                ForEach(emojis, id: \.self) { emoji in
                    Button {
                        store.stickers.append(Sticker(
                            emoji: emoji,
                            x: Double.random(in: 0.15...0.85),
                            y: Double.random(in: 0.15...0.7),
                            rotation: Double.random(in: -15...15)
                        ))
                        showStickerPicker = false
                    } label: {
                        Text(emoji).font(.system(size: 24))
                    }
                    .buttonStyle(.plain)
                }
            }
            Divider().overlay(Theme.stroke)
            Button("Add Picture Sticker…") {
                let panel = NSOpenPanel()
                panel.allowedContentTypes = [.image]
                if panel.runModal() == .OK, let url = panel.url {
                    let dest = store.stickersDir.appendingPathComponent("\(UUID().uuidString)-\(url.lastPathComponent)")
                    try? FileManager.default.copyItem(at: url, to: dest)
                    store.stickers.append(Sticker(
                        emoji: "",
                        imagePath: dest.path,
                        x: Double.random(in: 0.2...0.8),
                        y: Double.random(in: 0.2...0.65),
                        size: 92,
                        rotation: Double.random(in: -8...8)
                    ))
                }
                showStickerPicker = false
            }
            .font(.system(size: 11.5))
        }
        .padding(12)
        .frame(width: 280)
    }
}

struct StickerView: View {
    @Binding var sticker: Sticker
    let editing: Bool
    let container: CGSize
    let onDelete: () -> Void
    @State private var dragOffset: CGSize = .zero

    var body: some View {
        Group {
            if let path = sticker.imagePath, let img = NSImage(contentsOfFile: path) {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: sticker.size, height: sticker.size)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            } else {
                Text(sticker.emoji)
                    .font(.system(size: sticker.size))
            }
        }
        .rotationEffect(.degrees(sticker.rotation))
        .shadow(color: .black.opacity(0.32), radius: 5, y: 2)
        .overlay(alignment: .topTrailing) {
            if editing {
                Button(action: onDelete) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.red)
                        .background(Circle().fill(Theme.card))
                }
                .buttonStyle(.plain)
                .offset(x: 8, y: -8)
            }
        }
        .position(
            x: sticker.x * container.width + dragOffset.width,
            y: sticker.y * container.height + dragOffset.height
        )
        .gesture(DragGesture()
            .onChanged { value in
                guard editing else { return }
                dragOffset = value.translation
            }
            .onEnded { value in
                guard editing else { return }
                sticker.x = min(0.97, max(0.03, (sticker.x * container.width + value.translation.width) / container.width))
                sticker.y = min(0.97, max(0.03, (sticker.y * container.height + value.translation.height) / container.height))
                dragOffset = .zero
            })
        .allowsHitTesting(editing)
    }
}

struct WidgetCard<Content: View>: View {
    let title: String
    let symbol: String
    var translucent = false
    @ViewBuilder let content: Content

    init(_ title: String, symbol: String, translucent: Bool = false, @ViewBuilder content: () -> Content) {
        self.title = title
        self.symbol = symbol
        self.translucent = translucent
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: symbol)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Theme.tertiary)
            content
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 130, alignment: .topLeading)
        .background {
            if translucent {
                RoundedRectangle(cornerRadius: Theme.cardRadius).fill(Theme.card.opacity(0.82))
            } else {
                RoundedRectangle(cornerRadius: Theme.cardRadius).fill(Theme.card)
            }
        }
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(Theme.stroke))
    }
}

private struct HomeDrivesSection: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var window: WindowState
    let hasWallpaper: Bool
    @State private var details: [String: DriveDetails] = [:]
    private struct DriveDetails {
        let name: String
        let total: Int64
        let free: Int64
        let internalDrive: Bool
    }
    private var drives: [URL] {
        let root = URL(fileURLWithPath: "/", isDirectory: true)
        let urls = store.volumes.contains(where: { $0.path == "/" }) ? store.volumes : [root] + store.volumes
        var seen = Set<String>()
        return urls.filter { seen.insert($0.path).inserted }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Drives").font(.system(size: 12, weight: .semibold))
                .foregroundStyle(hasWallpaper ? .white.opacity(0.85) : Theme.secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 205), spacing: 10)], spacing: 10) {
                ForEach(drives, id: \.path) { url in
                    let detail = details[url.path]
                    Button { window.openFolder(url) } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 10) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable()
                                    .aspectRatio(contentMode: .fit).frame(width: 42, height: 42)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(detail?.name ?? (url.path == "/" ? "Startup Disk" : url.displayName))
                                        .font(.system(size: 13, weight: .semibold)).lineLimit(1).foregroundStyle(Theme.text)
                                    Text(detail?.internalDrive == true || url.path == "/" ? "Internal drive" : "Mounted drive")
                                        .font(.system(size: 10.5)).foregroundStyle(Theme.secondary)
                                }
                                Spacer(minLength: 0)
                            }
                            if let detail, detail.total > 0 {
                                let fraction = max(0, min(1, Double(detail.total - detail.free) / Double(detail.total)))
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(Theme.strongFill)
                                        Capsule().fill(Theme.accent).frame(width: geo.size.width * fraction)
                                    }
                                }.frame(height: 5)
                                Text("\(Formatters.size(detail.free)) free of \(Formatters.size(detail.total))")
                                    .font(.system(size: 10.5)).foregroundStyle(Theme.secondary).lineLimit(1)
                            } else {
                                Capsule().fill(Theme.strongFill).frame(height: 5)
                                Text(detail == nil ? "Loading capacity…" : "Capacity unavailable")
                                    .font(.system(size: 10.5)).foregroundStyle(Theme.tertiary)
                            }
                        }
                        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.stroke).allowsHitTesting(false))
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
        }
        .task(id: drives.map(\.path)) {
            let urls = drives
            let result = await Task.detached(priority: .utility) {
                var result: [String: DriveDetails] = [:]
                for url in urls {
                    let rv = try? url.resourceValues(forKeys: [.volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey, .volumeIsInternalKey])
                    result[url.path] = DriveDetails(name: rv?.volumeName ?? url.displayName,
                        total: Int64(rv?.volumeTotalCapacity ?? 0), free: Int64(rv?.volumeAvailableCapacity ?? 0), internalDrive: rv?.volumeIsInternal ?? false)
                }
                return result
            }.value
            guard !Task.isCancelled else { return }
            details = result
        }
    }
}

private struct HomeWorkspacesSection: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var window: WindowState
    let hasWallpaper: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("Workspaces").font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(hasWallpaper ? .white.opacity(0.85) : Theme.secondary)
                Spacer()
                Button { window.showNewWorkspace = true } label: {
                    Label("New Workspace", systemImage: "plus").font(.system(size: 11, weight: .medium))
                        .foregroundStyle(hasWallpaper ? .white : Theme.accent)
                }.buttonStyle(.plain)
            }
            if store.workspaces.isEmpty {
                Text("Create a workspace to keep related files, notes and webpages together.")
                    .font(.system(size: 11)).foregroundStyle(hasWallpaper ? .white.opacity(0.75) : Theme.secondary)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 205), spacing: 10)], spacing: 10) {
                    ForEach(store.sidebarOrder("workspaces", ids: store.workspaces.map { $0.id.uuidString }), id: \.self) { id in
                        if let workspace = store.workspaces.first(where: { $0.id.uuidString == id }) {
                            Button { window.selection = .workspace(workspace.id) } label: {
                                HStack(spacing: 12) {
                                    GlassFolderIcon(color: WorkspaceCover.color(workspace.cover), width: 48)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(workspace.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1)
                                        Text("\(workspace.paths.count + workspace.content.count) items")
                                            .font(.system(size: 11)).foregroundStyle(Theme.secondary)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(12).frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
                                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.stroke).allowsHitTesting(false))
                                .contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            .dropDestination(for: URL.self) { urls, _ in urls.map { store.addWorkspaceURL($0, to: workspace.id) }.contains(true) }
                        }
                    }
                }
            }
        }
    }
}
