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
    @State private var showWeatherEditor = false
    @State private var weather: WeatherSnapshot?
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
                                UniversalSearchField(prefersInitialFocus: true)
                                    .padding(.horizontal, 12)
                                    .padding(.top, 12)

                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 7) {
                                        quickChip(store.t("home.addedThisWeek"), color: Theme.green, symbol: "clock.fill") { openSearch(term: "", scope: .addedThisWeek) }
                                        quickChip(store.t("home.screenshots"), color: Theme.blue, symbol: "camera.viewfinder") { openSearch(term: "", scope: .screenshots) }
                                        quickChip(store.t("home.largeFiles"), color: Theme.orange, symbol: "externaldrive.fill") { openSearch(term: "", scope: .largeFiles) }
                                        quickChip(store.t("home.pdfs"), color: Theme.red, symbol: "doc.richtext.fill") { openSearch(term: "", scope: .pdfs) }
                                        quickChip(store.t("home.images"), color: Theme.accent, symbol: "photo") { openSearch(term: "", scope: .images) }
                                        quickChip(store.t("home.videos"), color: Theme.pink, symbol: "film") { openSearch(term: "", scope: .videos) }
                                        quickChip(store.t("Trashed"), color: Theme.secondary, symbol: "trash.fill") { openSearch(term: "", scope: .trashed) }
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
                                            .opacity(draggedWidgetID == id ? 0.45 : 1)
                                            .onDrag {
                                                draggedWidgetID = id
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
                                if editingWidgets {
                                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                                        Text(store.t("home.add"))
                                            .font(.system(size: 11))
                                            .foregroundStyle(Theme.secondary)
                                        FlowLayout(spacing: 6) {
                                            ForEach(HomeWidgets.all.filter { !store.enabledWidgets.contains($0.id) }, id: \.id) { w in
                                                Chip(label: w.title) {
                                                    store.enabledWidgets.append(w.id)
                                                }
                                            }
                                        }
                                        Spacer(minLength: 6)
                                        Button(store.t("home.reset")) {
                                            store.enabledWidgets = HomeWidgets.defaults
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
            if let disk = await DiskSpace.read() { diskTotal = disk.total; diskFree = disk.free }
        }
        // Disabled widgets must not access their folders or trigger privacy prompts.
        .task(id: store.enabledWidgets) {
            if store.enabledWidgets.contains("downloads") {
                let url = store.downloadsURL
                let loaded = await Task.detached(priority: .userInitiated) {
                    DirectoryLoader.load(url, showHidden: false)
                }.value
                guard !Task.isCancelled else { return }
                downloads = loaded
            } else { downloads = [] }
            if store.enabledWidgets.contains("photo") { await loadPhotoFrame() }
            if store.enabledWidgets.contains("pinned"), let first = store.pinnedFolders.first {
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
                    Text(store.t("home.recentEmpty"))
                        .font(.system(size: 11))
                        .foregroundStyle(hasWallpaper ? Color.white.opacity(0.7) : Theme.tertiary)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 9) {
                            ForEach(store.recentPaths, id: \.self) { path in
                                let url = URL(fileURLWithPath: path)
                                Button { window.open([url]) } label: {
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
                                    .background(RoundedRectangle(cornerRadius: 10).fill(hasWallpaper ? Theme.card.opacity(0.9) : Theme.card))
                                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.stroke))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    FileShareMenuItem(urls: [url], title: store.t("browser.share"))
                                    Button(store.isBookmarked(url) ? store.t("sidebar.removeFromBookmarks") : store.t("sidebar.addToBookmarks")) {
                                        store.toggleBookmark(url)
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
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: store.recentsCollapsed)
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
                            .foregroundStyle(Theme.red)
                            .background(Circle().fill(Theme.card))
                    }
                    .buttonStyle(.plain)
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
                Text("\(monthYear) · \(store.t("home.week")) \(week)")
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
                        ProgressView().controlSize(.small)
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
                    Text(store.t("home.loadingForecast"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.tertiary)
                }
                if editingWidgets {
                    Button(store.t("home.changeCity")) { showWeatherEditor = true }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Theme.accent)
                }
            }
        }
        .popover(isPresented: $showWeatherEditor) {
            weatherCityPopover
        }
        .contextMenu {
            Button(store.t("home.changeCity")) { showWeatherEditor = true }
            Button(store.t("home.refreshWeather")) {
                let city = store.weatherCity
                Task {
                    let fresh = await WeatherService.fetch(for: city)
                    if store.weatherCity == city { weather = fresh }
                }
            }
            Button(store.t("home.openWeatherApp")) {
                openSystemApp(["/System/Applications/Weather.app", "/Applications/Weather.app"])
            }
        }
        .task(id: store.weatherCity) {
            weather = await WeatherService.fetch(for: store.weatherCity)
        }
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
                                        .foregroundStyle(Theme.accent)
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
                    .foregroundStyle(Theme.accent)
                    .padding(.top, 4)
            }
        }
    }

    private var diskWidget: some View {
        WidgetCard("Disk Space", symbol: "internaldrive", translucent: hasWallpaper, onTap: editingWidgets ? nil : {
            window.selection = .smartClean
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
                        Text("\(ByteCountFormatter.string(fromByteCount: diskFree, countStyle: .file)) \(store.t("sidebar.free"))")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.text)
                        if let hint = store.freeableHint, hint > 0 {
                            Text("\(ByteCountFormatter.string(fromByteCount: hint, countStyle: .file)) \(store.t("home.couldBeFreed"))")
                                .font(.system(size: 10))
                                .foregroundStyle(Theme.green)
                        }
                        Text(store.t("home.freeUpSpace"))
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Theme.accent)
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
            TimelineView(.periodic(from: .now, by: 1)) { context in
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
                            .foregroundStyle(Theme.accent)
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
                            }
                            .buttonStyle(.plain)
                            .disabled(idx + 1 >= store.clockCities.count)

                            Button {
                                store.clockCities.removeAll { $0 == zoneID }
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(Theme.tertiary)
                            }
                            .buttonStyle(.plain)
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
                                    .foregroundStyle(Theme.accent)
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

    // One formatter per time zone, reused every second instead of rebuilt.
    private static var clockFormatters: [String: DateFormatter] = [:]

    private func clockText(_ date: Date, zone: TimeZone) -> String {
        if let cached = Self.clockFormatters[zone.identifier] { return cached.string(from: date) }
        let f = DateFormatter()
        f.dateFormat = "h:mm a"
        f.timeZone = zone
        Self.clockFormatters[zone.identifier] = f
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
            window.selection = .sync
        }) {
            SyncWidgetContent(editing: editingWidgets)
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
            if let path = sticker.imagePath {
                DiskImage(path: path) { img in
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: sticker.size, height: sticker.size)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                } placeholder: {
                    Text(sticker.emoji).font(.system(size: sticker.size))
                }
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
        withAnimation(.easeInOut(duration: 0.18)) {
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
                        .foregroundStyle(Theme.accent)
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
                                    FolderIcon(color: WorkspaceCover.color(workspace.cover), width: 48)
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
