import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct HomeView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var window: WindowState
    @State private var downloads: [FileItem] = []
    @State private var diskTotal: Int64 = 0
    @State private var diskFree: Int64 = 0
    @State private var editingWidgets = false
    @State private var showBackdropPicker = false
    @State private var showClockEditor = false
    @State private var showWeatherEditor = false
    @State private var weather: WeatherSnapshot?
    /// The last request failed and there is no earlier forecast to show.
    @State private var weatherFailed = false
    @State private var weatherQuery = ""
    @State private var weatherResults: [WeatherCity] = []
    @State private var draggedWidgetID: String?
    @State private var draggedClockID: String?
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
        let base = Date.now.formatted(Date.FormatStyle(locale: L10n.locale).weekday(.wide).day().month(.wide))
        if newThisWeek > 0 {
            return L("\(base) · \(newThisWeek) new in Downloads")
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
                                UniversalSearchField(browser: window.focusedBrowser, prefersInitialFocus: true)
                                    .padding(.horizontal, 12)
                                    .padding(.top, 12)

                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 7) {
                                        quickChip(store.t("home.addedThisWeek"), color: Theme.green, symbol: "clock.fill") { openSearch(term: "", scope: .addedThisWeek) }
                                        quickChip(store.t("Screenshots"), color: Theme.blue, symbol: "camera.viewfinder") { openSearch(term: "", scope: .screenshots) }
                                        quickChip(store.t("Large files"), color: Theme.orange, symbol: "externaldrive.fill") { openSearch(term: "", scope: .largeFiles) }
                                        quickChip(store.t("PDFs"), color: Theme.red, symbol: "doc.richtext.fill") { openSearch(term: "", scope: .pdfs) }
                                        quickChip(store.t("Images"), color: Theme.accent, symbol: "photo") { openSearch(term: "", scope: .images) }
                                        quickChip(store.t("Videos"), color: Theme.pink, symbol: "film") { openSearch(term: "", scope: .videos) }
                                        quickChip(store.t("Trashed"), color: hasWallpaper ? .white.opacity(0.92) : Theme.secondary, symbol: "trash.fill") { openSearch(term: "", scope: .trashed) }
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.bottom, 10)
                                }
                            }
                            .frame(maxWidth: 700)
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
                            if store.showWorkspaces { HomeWorkspacesSection(hasWallpaper: hasWallpaper) }
                            HomeTagsSection(hasWallpaper: hasWallpaper)
                            let visibleWidgets = HomeWidgets.known(store.enabledWidgets).filter { $0 != "favorites" || store.showFavorites }
                            HomeSection(id: "widgets", title: store.t("home.widgets"), count: visibleWidgets.count, hasWallpaper: hasWallpaper) {
                                Button(editingWidgets ? store.t("Done") : store.t("Edit")) {
                                    editingWidgets.toggle()
                                    if editingWidgets { store.collapsedHomeSections.remove("widgets") }
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(hasWallpaper ? Color.white : Theme.accentText)
                            } content: {
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 12)], spacing: 12) {
                                    ForEach(visibleWidgets, id: \.self) { id in
                                        widget(id)
                                            .opacity(draggedWidgetID == id ? 0.45 : 1)
                                            .onDrag {
                                                draggedWidgetID = id
                                                // Let go where nothing takes it, the widget would stay dimmed.
                                                let dragged = $draggedWidgetID
                                                SidebarRowDrag.afterDrag { dragged.wrappedValue = nil }
                                                return NSItemProvider(object: id as NSString)
                                            }
                                            .onDrop(of: fileDrop(id) != nil ? [.plainText, .fileURL] : [.plainText], delegate: WidgetReorderDropDelegate(
                                                targetID: id,
                                                items: $store.enabledWidgets,
                                                draggedID: $draggedWidgetID,
                                                onFiles: fileDrop(id)
                                            ))
                                    }
                                }
                                .animation(Theme.motion(.easeInOut(duration: 0.2)), value: visibleWidgets)
                                if editingWidgets {
                                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                                        Text(store.t("home.add"))
                                            .font(.system(size: 11))
                                            .foregroundStyle(Theme.secondary)
                                        FlowLayout(spacing: 6) {
                                            ForEach(HomeWidgets.all.filter { !store.enabledWidgets.contains($0.id) && ($0.id != "favorites" || store.showFavorites) }, id: \.id) { w in
                                                Chip(label: w.title) {
                                                    store.enabledWidgets.append(w.id)
                                                }
                                            }
                                        }
                                        Spacer(minLength: 6)
                                        Button(store.t("Reset")) {
                                            store.enabledWidgets = HomeWidgets.defaults
                                        }
                                        .buttonStyle(.plain)
                                        .font(.system(size: 11))
                                        .foregroundStyle(Theme.accentText)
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
                                    .contentShape(Capsule())
                                    .hoverFill()
                            }
                            .buttonStyle(.plain)
                            .popover(isPresented: $showBackdropPicker) {
                                backdropPicker
                            }
                        }
                        .padding(14)
                    }
                }
            }
        }
        .background(Theme.windowBG)
        .task {
            if let disk = await DiskSpace.read() { diskTotal = disk.total; diskFree = disk.free }
        }
        // Disabled widgets must not access their folders or trigger privacy prompts.
        .task(id: HomeWidgetSources(widgets: store.enabledWidgets, downloads: store.downloadsURL)) {
            if store.enabledWidgets.contains("downloads") {
                let url = store.downloadsURL
                let loaded = await Task.detached(priority: .userInitiated) {
                    DirectoryLoader.load(url, showHidden: false)
                }.value
                guard !Task.isCancelled else { return }
                downloads = loaded
            } else { downloads = [] }
            if store.enabledWidgets.contains("photo") { await loadPhotoFrame() }
        }
        // Its own task: the folder shown changes when another one is pinned first,
        // not only when widgets are added or removed.
        .task(id: store.enabledWidgets.contains("pinned") ? store.pinnedFolders.first : nil) {
            guard store.enabledWidgets.contains("pinned"), let first = store.pinnedFolders.first else { pinnedChildren = []; return }
            let folder = URL(fileURLWithPath: first)
            let children = await Task.detached(priority: .utility) {
                Array(DirectoryLoader.load(folder, showHidden: false).prefix(4))
            }.value
            guard !Task.isCancelled else { return }
            pinnedChildren = children
        }
    }

    @ViewBuilder
    private func wallpaperBackground(size: CGSize) -> some View {
        switch store.homeWallpaperPath ?? "none" {
        case "none", "":
            Theme.windowBG.ignoresSafeArea()
        case let name where HomeBackdrop(rawValue: name) != nil:
            HomeBackdropView(backdrop: HomeBackdrop(rawValue: name) ?? .aurora)
                .ignoresSafeArea()
        case let path:
            DiskImage(path: path) { img in
                ZStack {
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: size.width, height: size.height)
                        .clipped()
                    Color.black.opacity(0.32)
                }
                .ignoresSafeArea()
            } placeholder: {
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
            .contentShape(Capsule())
            .hoverFill()
        }
        .buttonStyle(.plain)
    }

    /// A recent item deleted or moved since says so and leaves the list, rather
    /// than only beeping. One on a drive that isn't connected stays listed.
    private func openRecent(_ url: URL) {
        Task {
            let found = await Task.detached { () -> (exists: Bool, driveAway: Bool) in
                let fm = FileManager.default
                if fm.fileExists(atPath: url.path) { return (true, false) }
                let parts = url.pathComponents
                let away = parts.count > 2 && parts[1] == "Volumes" && !fm.fileExists(atPath: "/Volumes/" + parts[2])
                return (false, away)
            }.value
            guard !found.exists else { window.open([url], inNewTab: true); return }
            window.errorMessage = L("“\(url.labelName)” is no longer available.")
            if !found.driveAway { store.recentPaths.removeAll { $0 == url.path } }
        }
    }

    private var recentsSection: some View {
        HomeSection(id: "recents", title: store.t("home.recent"), count: store.recentPaths.count, hasWallpaper: hasWallpaper) {
            if !store.recentPaths.isEmpty {
                Button("Clear") { store.recentPaths = [] }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(hasWallpaper ? Color.white : Theme.accentText)
                    .help("Clear recent items")
            }
        } content: {
            if store.recentPaths.isEmpty {
                Text(store.t("home.recentEmpty"))
                    .font(.system(size: 11))
                    .foregroundStyle(hasWallpaper ? Color.white.opacity(0.7) : Theme.tertiary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 9) {
                        ForEach(store.recentPaths, id: \.self) { path in
                            let url = URL(fileURLWithPath: path)
                            Button { openRecent(url) } label: {
                                HStack(spacing: 10) {
                                    AsyncFileIcon(url: url)
                                        .aspectRatio(contentMode: .fit)
                                        .frame(width: 34, height: 34)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(url.labelName)
                                            .font(.system(size: 12, weight: .medium))
                                            .foregroundStyle(Theme.text)
                                            .lineLimit(1)
                                        Text(url.deletingLastPathComponent().labelName)
                                            .font(.system(size: 10))
                                            .foregroundStyle(Theme.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(10)
                                .frame(width: 180, height: 58)
                                .hoverCard(RoundedRectangle(cornerRadius: 10), opacity: hasWallpaper ? 0.9 : 1)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                FileShareMenuItem(urls: [url], title: store.t("browser.share"))
                                if store.showFavorites {
                                    Button(store.isBookmarked(url) ? store.t("sidebar.removeFromBookmarks") : store.t("sidebar.addToBookmarks")) {
                                        store.toggleBookmark(url)
                                    }
                                }
                                Button(store.t("home.removeFromRecents")) { store.recentPaths.removeAll { $0 == path } }
                            }
                        }
                    }
                }
                .frame(height: 60)
            }
        }
    }

    private func openSearch(term: String, scope: SearchScope) {
        window.searchTerm = term
        window.searchScope = scope
        window.showSearch = true
    }

    private func loadPhotoFrame() async {
        guard let customPath = store.photoFrameFolder, !customPath.isEmpty else {
            photoURL = nil
            return
        }
        let folder = URL(fileURLWithPath: customPath)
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
            Text(store.t("home.homeBackdrop"))
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Theme.text)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(76), spacing: 8), count: 5), spacing: 10) {
                backdropOption("none", title: "Clean") { Theme.windowBG }
                ForEach(HomeBackdrop.allCases) { backdrop in
                    backdropOption(backdrop.rawValue, title: backdrop.title) { HomeBackdropView(backdrop: backdrop) }
                }
            }
            Divider().overlay(Theme.stroke)
            Button(store.t("home.chooseCustomImage")) {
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
    }

    private func backdropOption<Preview: View>(_ id: String, title: String, @ViewBuilder preview: () -> Preview) -> some View {
        let selected = (store.homeWallpaperPath ?? "none") == id
        return Button { store.homeWallpaperPath = id } label: {
            VStack(spacing: 4) {
                preview()
                    .frame(width: 76, height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(selected ? Theme.accent : Theme.stroke, lineWidth: selected ? 2 : 1))
                Text(L10n.ui(title))
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// What a widget does with files dropped on it; nil when it takes none.
    private func fileDrop(_ id: String) -> (([URL]) -> Void)? {
        switch id {
        case "shelf": return { ShelfController.shared.hold($0) }
        case "favorites": return { $0.forEach(store.bookmarkFolder) }
        default: return nil
        }
    }

    @ViewBuilder
    private func widget(_ id: String) -> some View {
        ZStack(alignment: .topTrailing) {
            switch id {
            case "today": todayWidget
            case "weather": weatherWidget
            case "downloads": downloadsWidget
            case "disk": diskWidget
            case "clock": clockWidget
            case "photo": photoWidget
            case "pinned": pinnedWidget
            case "sync": syncWidget
            case "note": QuickNoteWidget(translucent: hasWallpaper, editingWidgets: editingWidgets, draggedWidgetID: draggedWidgetID)
            case "status": MacStatusWidget(translucent: hasWallpaper, editingWidgets: editingWidgets)
            case "tags": TagsWidget(translucent: hasWallpaper, editingWidgets: editingWidgets)
            case "shelf": ShelfWidget(translucent: hasWallpaper, editingWidgets: editingWidgets)
            case "usage": AgentUsageWidget(translucent: hasWallpaper, editingWidgets: editingWidgets)
            case "calendar": CalendarWidget(translucent: hasWallpaper, editingWidgets: editingWidgets) {
                openSystemApp(["/System/Applications/Calendar.app", "/Applications/Calendar.app"])
            }
            case "countdown": CountdownWidget(translucent: hasWallpaper)
            case "todo": TodoWidget(translucent: hasWallpaper, editingWidgets: editingWidgets)
            case "favorites": FavoritesWidget(translucent: hasWallpaper, editingWidgets: editingWidgets)
            case "servers": LocalServersWidget(translucent: hasWallpaper, editingWidgets: editingWidgets)
            default: EmptyView()
            }
            if editingWidgets {
                HStack(spacing: 4) {
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.tertiary)
                        .padding(4)
                    Button {
                        store.enabledWidgets.removeAll { $0 == id }
                    } label: {
                        Image(systemName: "minus.circle.fill")
                            .font(.system(size: 15))
                            .foregroundStyle(Theme.redText)
                            .background(Circle().fill(Theme.card))
                            .contentShape(Circle().inset(by: -4))
                    }
                    .buttonStyle(.plain)
                    .help("Remove")
                    .accessibilityLabel("Remove")
                }
                .padding(6)
            }
        }
    }

    private func openSystemApp(_ paths: [String]) {
        Task {
            let found = await Task.detached { paths.first { FileManager.default.fileExists(atPath: $0) } }.value
            if let found { NSWorkspace.shared.openInBackground(URL(fileURLWithPath: found)) }
        }
    }

    private var todayWidget: some View {
        let cal = Calendar.current
        let day = cal.component(.day, from: .now)
        let dateStyle = Date.FormatStyle(locale: L10n.locale)
        let weekday = Date.now.formatted(dateStyle.weekday(.wide))
        let monthYear = Date.now.formatted(dateStyle.month(.wide).year())
        let week = cal.component(.weekOfYear, from: .now)
        return WidgetCard("Today", symbol: "calendar", translucent: hasWallpaper, onTap: editingWidgets ? nil : {
            openSystemApp(["/System/Applications/Calendar.app", "/Applications/Calendar.app"])
        }) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(day)")
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.text)
                Text(weekday)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Text("\(monthYear) · \(store.t("Week")) \(week)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.secondary)
            }
        }
    }

    private var weatherWidget: some View {
        WidgetCard("Weather", symbol: weather?.symbol ?? "cloud.sun.fill", translucent: hasWallpaper, onTap: editingWidgets ? {
            showWeatherEditor = true
        } : {
            openSystemApp(["/System/Applications/Weather.app", "/Applications/Weather.app"])
        }) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .center, spacing: 10) {
                    if let w = weather {
                        Text("\(Int(w.temperature.rounded()))°")
                            .font(.system(size: 36, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.text)
                        Image(systemName: w.symbol)
                            .font(.system(size: 24))
                            .foregroundStyle(w.tint)
                    } else {
                        Text("—°")
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.secondary)
                        if weatherFailed {
                            Image(systemName: "wifi.exclamationmark")
                                .font(.system(size: 18))
                                .foregroundStyle(Theme.tertiary)
                        } else {
                            ProgressView().controlSize(.small)
                        }
                    }
                    Spacer()
                }
                Text(store.weatherCity.name)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                if let w = weather {
                    let hiLo = (w.high != nil && w.low != nil)
                        ? " · H:\(Int(w.high!.rounded()))° L:\(Int(w.low!.rounded()))°"
                        : ""
                    Text("\(L10n.ui(w.condition))\(hiLo)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                } else {
                    Text(weatherFailed ? L10n.ui("Weather unavailable", store.locale) : store.t("home.loadingForecast"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.tertiary)
                }
                if editingWidgets {
                    Button(store.t("home.changeCity")) { showWeatherEditor = true }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Theme.accentText)
                }
            }
        }
        .popover(isPresented: $showWeatherEditor) {
            weatherCityPopover
        }
        .contextMenu {
            Button(store.t("home.changeCity")) { showWeatherEditor = true }
            Button(store.t("home.refreshWeather")) {
                Task { await refreshWeather() }
            }
            Button(store.t("home.openWeatherApp")) {
                openSystemApp(["/System/Applications/Weather.app", "/Applications/Weather.app"])
            }
        }
        .task(id: store.weatherCity) {
            // The forecast read earlier shows at once; another city's never does.
            let known = WeatherService.cached(for: store.weatherCity)
            weather = known?.snapshot
            weatherFailed = false
            var wait: TimeInterval = known?.isFresh == true ? WeatherService.freshFor : 0
            // Home left open keeps the forecast current, and a failed request is
            // tried again: soon at first, then less and less often.
            var retry: TimeInterval = 15
            while !Task.isCancelled {
                if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                guard !Task.isCancelled else { return }
                if await refreshWeather() {
                    wait = WeatherService.freshFor; retry = 15
                } else {
                    wait = retry; retry = min(retry * 2, WeatherService.freshFor)
                }
            }
        }
    }

    /// Asks for the forecast again. A failure keeps what is shown.
    @discardableResult private func refreshWeather() async -> Bool {
        let city = store.weatherCity
        let fresh = await WeatherService.fetch(for: city)
        guard store.weatherCity == city else { return fresh != nil }
        if let fresh { weather = fresh }
        weatherFailed = fresh == nil && weather == nil
        return fresh != nil
    }

    private var weatherCityPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(store.t("home.weatherLocation"))
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Theme.text)
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.tertiary)
                TextField("Search any city…", text: $weatherQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    // Debounced and cancelled per keystroke, so an older, slower
                    // response can't replace the results for the current text.
                    .task(id: weatherQuery) {
                        let query = weatherQuery
                        try? await Task.sleep(nanoseconds: 250_000_000)
                        guard !Task.isCancelled else { return }
                        let results = await WeatherService.searchCities(query)
                        if !Task.isCancelled { weatherResults = results }
                    }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 7).fill(Theme.subtleFill))

            let list = weatherQuery.trimmingCharacters(in: .whitespaces).count >= 2 ? weatherResults : WeatherCity.presets
            ScrollView {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(list) { city in
                        let isCurrent = city.name == store.weatherCity.name && city.country == store.weatherCity.country
                        Button {
                            store.weatherCity = city
                            showWeatherEditor = false
                            weatherQuery = ""
                        } label: {
                            HStack {
                                Text(city.displayName)
                                    .font(.system(size: 11.5, weight: isCurrent ? .semibold : .regular))
                                    .foregroundStyle(Theme.text)
                                    .lineLimit(1)
                                Spacer()
                                if isCurrent {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(Theme.accentText)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(RoundedRectangle(cornerRadius: 6).fill(isCurrent ? Theme.accentSoft : Color.clear))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxHeight: 200)
        }
        .padding(14)
        .frame(width: 260)
    }

    private var downloadsWidget: some View {
        WidgetCard("Downloads Inbox", symbol: "arrow.down.circle", translucent: hasWallpaper, onTap: editingWidgets ? nil : {
            window.tidyFolder(store.downloadsURL)
        }) {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(newThisWeek)")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.text)
                Text(store.t("home.newThisWeek"))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.secondary)
                Text(store.t("home.tidyDownloads"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.accentText)
                    .padding(.top, 4)
            }
        }
    }

    private var diskWidget: some View {
        WidgetCard("Disk Space", symbol: "internaldrive", translucent: hasWallpaper, onTap: editingWidgets ? nil : {
            window.openInOwnTab(.smartClean)
        }) {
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
                        Text("\(Formatters.amount(diskFree)) \(store.t("sidebar.free"))")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.text)
                        if let hint = store.freeableHint, hint > 0 {
                            Text("\(Formatters.amount(hint)) \(store.t("home.couldBeFreed"))")
                                .font(.system(size: 10))
                                .foregroundStyle(Theme.greenText)
                        }
                        Text(store.t("home.freeUpSpace"))
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Theme.accentText)
                    }
                }
            } else {
                Text(store.t("home.readingDisk")).font(.caption).foregroundStyle(Theme.secondary)
            }
        }
    }

    private var clockWidget: some View {
        WidgetCard("World Clock", symbol: "clock", translucent: hasWallpaper, onTap: editingWidgets ? {
            showClockEditor = true
        } : {
            openSystemApp(["/System/Applications/Clock.app", "/Applications/Clock.app"])
        }) {
            // Minutes are shown, so the clocks are drawn again once a minute.
            TimelineView(.everyMinute) { context in
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(store.clockCities, id: \.self) { zoneID in
                        if let zone = TimeZone(identifier: zoneID) {
                            HStack {
                                Text(cityDisplayName(zoneID))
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
                        Button(store.t("home.editReorderCities")) { showClockEditor = true }
                            .buttonStyle(.plain)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(Theme.accentText)
                    }
                }
            }
        }
        .popover(isPresented: $showClockEditor) {
            clockEditorPopover
        }
        .contextMenu {
            Button(store.t("home.editReorderCities")) { showClockEditor = true }
            Button(store.t("home.openClockApp")) {
                openSystemApp(["/System/Applications/Clock.app", "/Applications/Clock.app"])
            }
        }
    }

    private func cityDisplayName(_ zoneID: String) -> String {
        zoneID.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? zoneID
    }

    private var clockEditorPopover: some View {
        let presets = [
            "America/New_York", "America/Los_Angeles", "America/Sao_Paulo",
            "Europe/London", "Europe/Paris", "Europe/Berlin", "Europe/Budapest",
            "Asia/Dubai", "Asia/Singapore", "Asia/Seoul", "Asia/Tokyo", "Australia/Sydney",
        ]
        return VStack(alignment: .leading, spacing: 10) {
            Text("World Clock Cities")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Theme.text)
            Text("Drag or use arrows to reorder.")
                .font(.system(size: 10.5))
                .foregroundStyle(Theme.tertiary)

            if !store.clockCities.isEmpty {
                VStack(spacing: 4) {
                    ForEach(Array(store.clockCities.enumerated()), id: \.element) { idx, zoneID in
                        HStack(spacing: 6) {
                            Image(systemName: "line.3.horizontal")
                                .font(.system(size: 9.5))
                                .foregroundStyle(Theme.tertiary)
                            Text(cityDisplayName(zoneID))
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(Theme.text)
                            Spacer()
                            Button {
                                guard idx > 0 else { return }
                                store.clockCities.swapAt(idx, idx - 1)
                            } label: {
                                Image(systemName: "chevron.up")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(idx > 0 ? Theme.secondary : Theme.tertiary.opacity(0.35))
                                    .listButtonArea()
                            }
                            .buttonStyle(.plain)
                            .disabled(idx == 0)

                            Button {
                                guard idx + 1 < store.clockCities.count else { return }
                                store.clockCities.swapAt(idx, idx + 1)
                            } label: {
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(idx + 1 < store.clockCities.count ? Theme.secondary : Theme.tertiary.opacity(0.35))
                                    .listButtonArea()
                            }
                            .buttonStyle(.plain)
                            .disabled(idx + 1 >= store.clockCities.count)

                            Button {
                                store.clockCities.removeAll { $0 == zoneID }
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(Theme.tertiary)
                                    .listButtonArea()
                            }
                            .buttonStyle(.plain)
                            .help("Remove")
                            .accessibilityLabel("Remove")
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Theme.subtleFill))
                        .onDrag {
                            draggedClockID = zoneID
                            return NSItemProvider(object: zoneID as NSString)
                        }
                        .onDrop(of: [.plainText], delegate: WidgetReorderDropDelegate(
                            targetID: zoneID,
                            items: $store.clockCities,
                            draggedID: $draggedClockID
                        ))
                    }
                }
            }

            Divider().overlay(Theme.stroke)

            Text("ADD CITY")
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(Theme.tertiary)
            ScrollView {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(presets.filter { !store.clockCities.contains($0) }, id: \.self) { id in
                        Button {
                            store.clockCities.append(id)
                        } label: {
                            HStack {
                                Image(systemName: "plus.circle.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Theme.accentText)
                                Text(cityDisplayName(id))
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(Theme.text)
                                Spacer()
                            }
                            .padding(.vertical, 3)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxHeight: 140)
        }
        .padding(14)
        .frame(width: 248)
    }

    // One formatter per time zone and language, reused instead of rebuilt.
    private static var clockFormatters: [String: DateFormatter] = [:]

    private func clockText(_ date: Date, zone: TimeZone) -> String {
        let locale = store.locale
        let key = zone.identifier + "|" + locale.identifier
        if let cached = Self.clockFormatters[key] { return cached.string(from: date) }
        let f = DateFormatter()
        f.locale = locale
        f.timeZone = zone
        // "j" is the hour as the Mac shows it: 24-hour, or 12-hour with AM and PM.
        f.setLocalizedDateFormatFromTemplate("jmm")
        Self.clockFormatters[key] = f
        return f.string(from: date)
    }

    private var photoWidget: some View {
        let targetFolder = photoURL?.deletingLastPathComponent()
            ?? store.photoFrameFolder.map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Pictures")
        return WidgetCard("Photo Frame", symbol: "photo", translucent: hasWallpaper, onTap: editingWidgets ? nil : {
            window.openFolder(targetFolder)
        }) {
            VStack(alignment: .leading, spacing: 6) {
                if let photoURL {
                    FileThumbnail(url: photoURL, size: 170, corner: 8)
                        .frame(maxWidth: .infinity)
                } else {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(LinearGradient(colors: [Theme.accent.opacity(0.4), Theme.pink.opacity(0.3)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(height: 92)
                        .overlay {
                            Text("Choose a photo folder")
                                .font(.system(size: 10.5))
                                .foregroundStyle(Theme.secondary)
                        }
                }
                if editingWidgets {
                    Button("Choose Folder…") {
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
                    .foregroundStyle(Theme.accentText)
                }
            }
        }
    }

    private var pinnedWidget: some View {
        let firstURL = store.pinnedFolders.first.map { URL(fileURLWithPath: $0) }
        return WidgetCard("Pinned Folder", symbol: "pin", translucent: hasWallpaper, onTap: editingWidgets ? nil : {
            if let firstURL { window.openFolder(firstURL) }
        }) {
            if let url = firstURL {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        FolderGlyph(url: url, size: 12)
                        Text(url.labelName)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.text)
                            .lineLimit(1)
                        Spacer()
                    }
                    ForEach(pinnedChildren) { item in
                        HStack(spacing: 6) {
                            AsyncFileIcon(url: item.url).frame(width: 13, height: 13)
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

    private var syncWidget: some View {
        WidgetCard("Synchronization", symbol: "arrow.triangle.2.circlepath", translucent: hasWallpaper, onTap: editingWidgets ? nil : {
            window.openInOwnTab(.sync)
        }) {
            SyncWidgetContent(editing: editingWidgets)
        }
    }
}

struct WidgetReorderDropDelegate: DropDelegate {
    let targetID: String
    @Binding var items: [String]
    @Binding var draggedID: String?
    /// Set on a target that also takes files.
    var onFiles: (([URL]) -> Void)?

    private func hasFiles(_ info: DropInfo) -> Bool {
        onFiles != nil && info.hasItemsConforming(to: [.fileURL])
    }

    func dropEntered(info: DropInfo) {
        guard !hasFiles(info), let dragged = draggedID,
              dragged != targetID,
              let from = items.firstIndex(of: dragged),
              let to = items.firstIndex(of: targetID) else { return }
        withAnimation(Theme.motion(.easeInOut(duration: 0.18))) {
            items.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: hasFiles(info) ? .copy : .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        draggedID = nil
        if hasFiles(info), let onFiles {
            for provider in info.itemProviders(for: [.fileURL]) {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    DispatchQueue.main.async { onFiles([url]) }
                }
            }
        }
        return true
    }
}

struct WidgetCard<Content: View>: View {
    let title: String
    let symbol: String
    var translucent = false
    var onTap: (() -> Void)? = nil
    @ViewBuilder let content: Content
    @State private var hovered = false

    init(_ title: String, symbol: String, translucent: Bool = false, onTap: (() -> Void)? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.symbol = symbol
        self.translucent = translucent
        self.onTap = onTap
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 5) {
                Label(L10n.ui(title), systemImage: symbol)
                    .textCase(.uppercase)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Theme.tertiary)
                Spacer()
                if onTap != nil && hovered {
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Theme.accentText)
                }
            }
            content
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 136, alignment: .topLeading)
        .background {
            if translucent {
                RoundedRectangle(cornerRadius: Theme.cardRadius).fill(hovered && onTap != nil ? Theme.cardHover.opacity(0.9) : Theme.card.opacity(0.82))
            } else {
                RoundedRectangle(cornerRadius: Theme.cardRadius).fill(hovered && onTap != nil ? Theme.cardHover : Theme.card)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: Theme.cardRadius)
                .strokeBorder(hovered && onTap != nil ? Theme.accent.opacity(0.55) : Theme.stroke, lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
        .onHover { isOver in
            hovered = isOver
        }
        .onTapGesture {
            onTap?()
        }
    }
}

private extension View {
    /// Room to hit a small icon in a row, without making the row higher.
    func listButtonArea() -> some View {
        frame(width: 20, height: 20)
            .contentShape(Rectangle())
            .hoverFill(RoundedRectangle(cornerRadius: 5))
            .padding(.vertical, -4)
    }
}

/// A part of the Home page under a heading that folds it away.
private struct HomeSection<Accessory: View, Content: View>: View {
    let id: String
    let title: String
    let count: Int
    let hasWallpaper: Bool
    @ViewBuilder let accessory: () -> Accessory
    @ViewBuilder let content: () -> Content
    @EnvironmentObject var store: AppStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var collapsed: Bool { store.collapsedHomeSections.contains(id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Button { store.collapsedHomeSections.formSymmetricDifference([id]) } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .rotationEffect(.degrees(collapsed ? 0 : 90))
                            .frame(width: 11)
                        Text(L10n.ui(title, store.locale)).font(.system(size: 12, weight: .semibold))
                        Text("\(count)").font(.system(size: 10, weight: .medium)).opacity(0.7)
                        Spacer()
                    }
                    .foregroundStyle(hasWallpaper ? Color.white.opacity(0.85) : Theme.secondary)
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(collapsed ? "Expand" : "Collapse")
                .accessibilityValue(Text(collapsed ? "Collapsed" : "Expanded"))
                accessory()
            }
            if !collapsed { content() }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(Theme.motion(.easeInOut(duration: 0.22), reduce: reduceMotion), value: collapsed)
    }
}

/// The tags shown in the sidebar, in the same order.
private struct HomeTagsSection: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var window: WindowState
    @ObservedObject private var catalog = FinderTagCatalog.shared
    @State private var drag = ReorderDrag()
    let hasWallpaper: Bool

    var body: some View {
        let shown = catalog.tags.map(\.name).filter { !store.isSidebarHidden("tags", $0) }
        let names = store.sidebarOrder("tags", ids: shown)
        HomeSection(id: "tags", title: "Tags", count: names.count, hasWallpaper: hasWallpaper) {
            Button { window.openInOwnTab(.allTags) } label: {
                Label("All Tags", systemImage: "tag").font(.system(size: 11, weight: .medium))
                    .foregroundStyle(hasWallpaper ? .white : Theme.accentText)
            }.buttonStyle(.plain)
        } content: {
            if names.isEmpty {
                Text("No tags yet")
                    .font(.system(size: 11)).foregroundStyle(hasWallpaper ? .white.opacity(0.75) : Theme.secondary)
            } else {
                FlowLayout(spacing: 8) {
                    ForEach(names, id: \.self) { name in
                        chip(name).reorderable(name, in: names, spacing: 8, drag: $drag) { source, target in
                            store.reorderSidebar("tags", ids: names, source: source, target: target)
                        }
                    }
                }
            }
        }
        // The sidebar starts the catalog too, but it can be hidden.
        .task { catalog.start() }
    }

    private func chip(_ name: String) -> some View {
        Button { window.openTagInOwnTab(name) } label: {
            HStack(spacing: 7) {
                Group {
                    if let color = FinderTag.color(for: name) { Circle().fill(color) }
                    else { Circle().strokeBorder(Theme.tertiary, lineWidth: 1) }
                }
                .frame(width: 10, height: 10)
                Text(verbatim: name).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.text).lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .hoverCard(Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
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
        HomeSection(id: "drives", title: "Drives", count: drives.count, hasWallpaper: hasWallpaper) {} content: {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 205), spacing: 10)], spacing: 10) {
                ForEach(drives, id: \.path) { url in
                    let detail = details[url.path]
                    Button { window.openInNewTab(url) } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 10) {
                                AsyncFileIcon(url: url)
                                    .aspectRatio(contentMode: .fit).frame(width: 42, height: 42)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(detail?.name ?? url.displayName)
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
                                Text("\(Formatters.amount(detail.free)) free of \(Formatters.amount(detail.total))")
                                    .font(.system(size: 10.5)).foregroundStyle(Theme.secondary).lineLimit(1)
                            } else {
                                Capsule().fill(Theme.strongFill).frame(height: 5)
                                Text(detail == nil ? "Loading capacity…" : "Capacity unavailable")
                                    .font(.system(size: 10.5)).foregroundStyle(Theme.tertiary)
                            }
                        }
                        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .hoverCard()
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
                    let disk = DiskSpace.measure(url), rv = try? url.resourceValues(forKeys: [.volumeIsInternalKey])
                    result[url.path] = DriveDetails(name: disk?.name ?? url.displayName, total: disk?.total ?? 0, free: disk?.free ?? 0,
                                                    internalDrive: rv?.volumeIsInternal ?? false)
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
        HomeSection(id: "workspaces", title: "Workspaces", count: store.workspaces.count, hasWallpaper: hasWallpaper) {
            Button { window.showNewWorkspace = true } label: {
                Label("New Workspace", systemImage: "plus").font(.system(size: 11, weight: .medium))
                    .foregroundStyle(hasWallpaper ? .white : Theme.accentText)
            }.buttonStyle(.plain)
        } content: {
            if store.workspaces.isEmpty {
                Text("Create a workspace to keep related files, notes and webpages together.")
                    .font(.system(size: 11)).foregroundStyle(hasWallpaper ? .white.opacity(0.75) : Theme.secondary)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 205), spacing: 10)], spacing: 10) {
                    ForEach(store.sidebarOrder("workspaces", ids: store.workspaces.map { $0.id.uuidString }), id: \.self) { id in
                        if let workspace = store.workspaces.first(where: { $0.id.uuidString == id }) {
                            Button { window.openInOwnTab(.workspace(workspace.id)) } label: {
                                HStack(spacing: 12) {
                                    FolderIcon(color: WorkspaceCover.color(workspace.cover), width: 48)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(workspace.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1)
                                        Text("\(workspace.paths.count + workspace.content.count) items")
                                            .font(.system(size: 11)).foregroundStyle(Theme.secondary)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(12).frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
                                .hoverCard()
                                .contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            .takesFiles { urls in urls.map { store.addWorkspaceURL($0, to: workspace.id) }.contains(true) }
                        }
                    }
                }
            }
        }
    }
}

/// What the Home widgets that read folders depend on.
private struct HomeWidgetSources: Equatable {
    let widgets: [String]
    let downloads: URL
}
