import SwiftUI
import AppKit
import ImageCaptureCore
import UniformTypeIdentifiers

struct PhoneMediaItem: Identifiable {
    let id: String
    let file: ICCameraFile
    let name: String
    let date: Date
    let isVideo: Bool
    let isScreenshot: Bool
    let duration: Double
    let size: Int64
}

@MainActor
final class IPhoneManager: NSObject, ObservableObject, ICDeviceBrowserDelegate, ICCameraDeviceDelegate, ICCameraDeviceDownloadDelegate {
    static let shared = IPhoneManager()

    @Published var deviceName: String?
    @Published var batteryLevel: Int?
    @Published var mediaItems: [PhoneMediaItem] = []
    @Published var thumbnails: [String: NSImage] = [:]
    @Published var isLoading = false
    @Published var isCopying = false
    @Published var isConverting = false
    @Published var statusMessage: String?

    private var browser: ICDeviceBrowser?
    private var device: ICCameraDevice?
    private var started = false
    /// Set once the iPhone page has been opened: only then is the phone read.
    private var wantsMedia = false
    private var pendingDownloadIDs: [String: URL] = [:]
    private var downloadContinuation: CheckedContinuation<[(String, URL)], Never>?
    private var downloadedBuffer: [(String, URL)] = []
    private var thumbnailBuffer: [String: NSImage] = [:]
    private var thumbnailFlush: Task<Void, Never>?
    private var catalogRebuild: Task<Void, Never>?

    /// Watches for a phone, without opening it.
    func start() {
        guard !started else { return }
        started = true
        let b = ICDeviceBrowser()
        b.delegate = self
        let mask = ICDeviceTypeMask.camera.rawValue | ICDeviceLocationTypeMask.local.rawValue
        b.browsedDeviceTypeMask = ICDeviceTypeMask(rawValue: mask) ?? .camera
        b.start()
        browser = b
    }

    /// Stops watching, and lets go of a connected phone.
    func stop() {
        guard started else { return }
        started = false
        wantsMedia = false
        browser?.stop()
        browser?.delegate = nil
        browser = nil
        device?.requestCloseSession()
        catalogRebuild?.cancel()
        forgetDevice()
    }

    private func forgetDevice() {
        device = nil
        deviceName = nil
        batteryLevel = nil
        mediaItems = []
        thumbnails = [:]
        isLoading = false
        abandonDownloads()
    }

    /// Reads the photos of the connected phone, now or when one is connected.
    func openMedia() {
        start()
        guard !wantsMedia else { return }
        wantsMedia = true
        openSession()
    }

    private func openSession() {
        guard wantsMedia, let device else { return }
        isLoading = true
        device.requestOpenSession()
    }

    // MARK: - ICDeviceBrowserDelegate

    nonisolated func deviceBrowser(_ browser: ICDeviceBrowser, didAdd device: ICDevice, moreComing: Bool) {
        // A memory card reports itself as a camera too; it is listed under Drives.
        guard let cam = device as? ICCameraDevice, cam.transportType != ICDeviceTransport.transportTypeMassStorage.rawValue else { return }
        Task { @MainActor in
            // It can still be reported just after watching was stopped.
            if self.started, self.device == nil {
                self.device = cam
                self.deviceName = cam.name ?? "iPhone"
                cam.delegate = self
                self.openSession()
            }
        }
    }

    nonisolated func deviceBrowser(_ browser: ICDeviceBrowser, didRemove device: ICDevice, moreGoing: Bool) {
        Task { @MainActor in
            if self.device === device {
                self.forgetDevice()
            }
        }
    }

    // MARK: - ICDeviceDelegate / ICCameraDeviceDelegate

    nonisolated func device(_ device: ICDevice, didOpenSessionWithError error: Error?) {
        Task { @MainActor in
            if let error {
                self.statusMessage = error.localizedDescription
                self.isLoading = false
            }
        }
    }

    nonisolated func device(_ device: ICDevice, didCloseSessionWithError error: Error?) {
        Task { @MainActor in
            self.isLoading = false
            self.abandonDownloads()
        }
    }

    nonisolated func didRemove(_ device: ICDevice) {
        Task { @MainActor in
            if self.device === device {
                self.device = nil
                self.deviceName = nil
                self.mediaItems = []
                self.thumbnails = [:]
                self.abandonDownloads()
            }
        }
    }

    nonisolated func deviceDidBecomeReady(withCompleteContentCatalog device: ICCameraDevice) {
        let level = device.batteryLevel
        Task { @MainActor in
            self.batteryLevel = level
            self.rebuildCatalog()
            self.isLoading = false
        }
    }

    nonisolated func cameraDevice(_ camera: ICCameraDevice, didAdd items: [ICCameraItem]) {
        Task { @MainActor in self.scheduleCatalogRebuild() }
    }

    nonisolated func cameraDevice(_ camera: ICCameraDevice, didRemove items: [ICCameraItem]) {
        Task { @MainActor in self.scheduleCatalogRebuild() }
    }

    /// The device reports its catalog in many small batches; rebuild and
    /// re-sort the whole list once they settle, not once per batch.
    private func scheduleCatalogRebuild() {
        catalogRebuild?.cancel()
        catalogRebuild = Task {
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            rebuildCatalog()
        }
    }

    /// The device went away: outstanding downloads will never report back, so
    /// finish the copy with what has arrived instead of waiting forever.
    private func abandonDownloads() {
        pendingDownloadIDs = [:]
        guard let cont = downloadContinuation else { return }
        let result = downloadedBuffer
        downloadedBuffer = []
        downloadContinuation = nil
        cont.resume(returning: result)
    }

    nonisolated func cameraDevice(_ camera: ICCameraDevice, didRenameItems items: [ICCameraItem]) {}

    nonisolated func cameraDevice(_ camera: ICCameraDevice, didReceiveThumbnail thumbnail: CGImage?, for item: ICCameraItem, error: Error?) {
        guard let thumbnail, let name = item.name else { return }
        let key = "\(name)|\(item.creationDate?.timeIntervalSince1970 ?? 0)"
        let nsImage = NSImage(cgImage: thumbnail, size: NSSize(width: thumbnail.width, height: thumbnail.height))
        Task { @MainActor in
            // Publish thumbnails in batches: each publish re-renders the list.
            self.thumbnailBuffer[key] = nsImage
            guard self.thumbnailFlush == nil else { return }
            self.thumbnailFlush = Task {
                try? await Task.sleep(nanoseconds: 150_000_000)
                self.thumbnails.merge(self.thumbnailBuffer) { _, new in new }
                self.thumbnailBuffer = [:]
                self.thumbnailFlush = nil
            }
        }
    }

    nonisolated func cameraDevice(_ camera: ICCameraDevice, didReceiveMetadata metadata: [AnyHashable: Any]?, for item: ICCameraItem, error: Error?) {}
    nonisolated func cameraDeviceDidChangeCapability(_ camera: ICCameraDevice) {}
    nonisolated func cameraDevice(_ camera: ICCameraDevice, didReceivePTPEvent eventData: Data) {}
    nonisolated func cameraDeviceDidRemoveAccessRestriction(_ device: ICDevice) {}
    nonisolated func cameraDeviceDidEnableAccessRestriction(_ device: ICDevice) {}

    @objc nonisolated func didDownloadFile(_ file: ICCameraFile, error: Error?, options: [String: Any] = [:], contextInfo: UnsafeMutableRawPointer?) {
        let savedName = options[ICDownloadOption.savedFilename.rawValue] as? String ?? file.name ?? ""
        let key = "\(file.name ?? "")|\(file.creationDate?.timeIntervalSince1970 ?? 0)"
        Task { @MainActor in
            if error == nil, let dir = self.pendingDownloadIDs.removeValue(forKey: key) {
                let dest = dir.appendingPathComponent(savedName)
                self.downloadedBuffer.append((key, dest))
            } else {
                self.pendingDownloadIDs.removeValue(forKey: key)
            }
            if self.pendingDownloadIDs.isEmpty, let cont = self.downloadContinuation {
                let result = self.downloadedBuffer
                self.downloadedBuffer = []
                self.downloadContinuation = nil
                cont.resume(returning: result)
            }
        }
    }

    private func rebuildCatalog() {
        guard let files = device?.mediaFiles as? [ICCameraFile] else { return }
        var out: [PhoneMediaItem] = []
        for f in files {
            let name = f.name ?? L("Item")
            let key = "\(name)|\(f.creationDate?.timeIntervalSince1970 ?? 0)"
            let lower = name.lowercased()
            let uti = f.uti ?? ""
            let isVideo = uti.contains("movie") || uti.contains("video") || lower.hasSuffix(".mov") || lower.hasSuffix(".mp4")
            let isScreenshot = lower.hasSuffix(".png") || lower.contains("screenshot")
            out.append(PhoneMediaItem(
                id: key, file: f, name: name,
                date: f.creationDate ?? .now,
                isVideo: isVideo, isScreenshot: isScreenshot,
                duration: f.duration, size: f.fileSize
            ))
        }
        mediaItems = out.sorted { $0.date > $1.date }
    }

    func requestThumbnail(for item: PhoneMediaItem) {
        guard thumbnails[item.id] == nil else { return }
        item.file.requestThumbnail()
    }

    func copy(items: [PhoneMediaItem], to destination: URL, store: AppStore) async -> [(from: URL, to: URL)] {
        guard let device, !items.isEmpty else { return [] }
        isCopying = true
        defer { isCopying = false }
        try? FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        pendingDownloadIDs = [:]
        downloadedBuffer = []

        // Photos to convert wait in hidden folders, one each, so that only the
        // finished JPG gets a name in the destination.
        let staging = destination.appendingPathComponent(".finderplus-phone-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: staging) }
        var stages: [String: URL] = [:]
        if store.convertPhoneHEIC {
            for (index, item) in items.enumerated() where ImageTools.isHEIC(item.name) {
                let stage = staging.appendingPathComponent(String(index), isDirectory: true)
                if (try? FileManager.default.createDirectory(at: stage, withIntermediateDirectories: true)) != nil {
                    stages[item.id] = stage
                }
            }
        }

        let downloaded = await withCheckedContinuation { (cont: CheckedContinuation<[(String, URL)], Never>) in
            self.downloadContinuation = cont
            for item in items {
                let folder = stages[item.id] ?? destination
                let opts: [ICDownloadOption: Any] = [
                    .downloadsDirectoryURL: folder,
                    .deleteAfterSuccessfulDownload: false,
                ]
                self.pendingDownloadIDs[item.id] = folder
                device.requestDownloadFile(item.file, options: opts, downloadDelegate: self, didDownloadSelector: #selector(self.didDownloadFile(_:error:options:contextInfo:)), contextInfo: nil)
            }
        }

        var copied = downloaded.filter { stages[$0.0] == nil }
        let staged = downloaded.filter { stages[$0.0] != nil }
        var unconverted = 0
        if !staged.isEmpty {
            isConverting = true
            defer { isConverting = false }
            let urls = staged.map(\.1)
            let imported = await Task.detached(priority: .userInitiated) { ImageTools.importAsJPG(urls, into: destination) }.value
            for ((key, _), url) in zip(staged, imported) {
                guard let url else { continue }
                copied.append((key, url))
                if ImageTools.isHEIC(url.lastPathComponent) { unconverted += 1 }
            }
        }

        for (key, url) in copied {
            store.phoneCopies[key] = url.path
        }
        var message = L("Copied \(copied.count) item\(L10n.s(copied.count)) to \(destination.displayName)")
        if unconverted > 0 { message += " · " + String(format: store.t("Kept as HEIC: %d"), unconverted) }
        statusMessage = message
        return copied.map { (from: $0.1, to: $0.1) }
    }
}

struct IPhoneView: View {
    @ObservedObject private var manager = IPhoneManager.shared
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var window: WindowState
    @State private var rangeFilter = "All"
    @State private var kindFilter = "Not on Mac yet"
    @State private var searchText = ""
    @State private var selectedIDs: Set<String> = []
    @State private var destinationPath: String = ""
    @State private var lastCopied: [URL] = []

    private var filteredItems: [PhoneMediaItem] {
        let now = Date()
        return manager.mediaItems.filter { item in
            switch rangeFilter {
            case "Last 30 days":
                if now.timeIntervalSince(item.date) > 30 * 86400 { return false }
            case "This year":
                if Calendar.current.component(.year, from: item.date) != Calendar.current.component(.year, from: now) { return false }
            default: break
            }
            switch kindFilter {
            case "Not on Mac yet":
                if store.phoneCopies[item.id] != nil { return false }
            case "Photos":
                if item.isVideo || item.isScreenshot { return false }
            case "Videos":
                if !item.isVideo { return false }
            case "Screenshots":
                if !item.isScreenshot { return false }
            default: break
            }
            if !searchText.isEmpty && !item.name.localizedCaseInsensitiveContains(searchText) {
                return false
            }
            return true
        }
    }

    private var groupedByDay: [(label: String, items: [PhoneMediaItem])] {
        let cal = Calendar.current
        // Grouped by the day itself and named once per day: naming every one of
        // some ten thousand photos on each redraw made the page slow to scroll.
        var buckets: [Date: [PhoneMediaItem]] = [:]
        var order: [Date] = []
        for item in filteredItems {
            let day = cal.startOfDay(for: item.date)
            if buckets[day] == nil { order.append(day) }
            buckets[day, default: []].append(item)
        }
        let thisYear = cal.component(.year, from: Date())
        let recent = Date.FormatStyle(locale: L10n.locale).weekday(.wide).day().month(.wide)
        // With the year for earlier ones: the same weekday falls on the same date
        // every few years, and those days were shown as one.
        let earlier = recent.year()
        return order.map { day in
            let label: String
            if cal.isDateInToday(day) { label = "Today" }
            else if cal.isDateInYesterday(day) { label = "Yesterday" }
            else { label = day.formatted(cal.component(.year, from: day) == thisYear ? recent : earlier) }
            return (label, buckets[day] ?? [])
        }
    }

    private var defaultDestination: URL {
        if !destinationPath.isEmpty { return URL(fileURLWithPath: destinationPath) }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Pictures")
    }

    var body: some View {
        VStack(spacing: 0) {
            if let name = manager.deviceName {
                // Header
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .center, spacing: 12) {
                        Image(systemName: "iphone")
                            .font(.system(size: 28, weight: .light))
                            .foregroundStyle(Theme.accentText)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(name)
                                .font(.system(size: 20, weight: .bold))
                                .foregroundStyle(Theme.text)
                            let batteryText = manager.batteryLevel.map { "\($0)% · " } ?? ""
                            Text("\(batteryText)\(manager.mediaItems.count) photos and videos on the phone")
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.secondary)
                        }
                        Spacer()
                        HStack(spacing: 1) {
                            ForEach(["Last 30 days", "This year", "All"], id: \.self) { label in
                                Button(L10n.ui(label)) { rangeFilter = label }
                                    .buttonStyle(.plain)
                                    .font(.system(size: 11, weight: rangeFilter == label ? .semibold : .medium))
                                    .foregroundStyle(rangeFilter == label ? Theme.text : Theme.secondary)
                                    .padding(.horizontal, 9).padding(.vertical, 4)
                                    .background(Capsule().fill(rangeFilter == label ? Theme.strongFill : Color.clear))
                            }
                        }
                        .padding(2)
                        .background(Capsule().fill(Theme.subtleFill))

                        HStack(spacing: 5) {
                            Image(systemName: "magnifyingglass").font(.system(size: 10.5)).foregroundStyle(Theme.tertiary)
                            TextField("Search screenshots", text: $searchText)
                                .textFieldStyle(.plain)
                                .font(.system(size: 11.5))
                                .frame(width: 130)
                        }
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Capsule().fill(Theme.subtleFill))
                    }

                    // Filter chips
                    HStack(spacing: 6) {
                        Chip(label: "Not on Mac yet", count: manager.mediaItems.filter { store.phoneCopies[$0.id] == nil }.count, active: kindFilter == "Not on Mac yet") { kindFilter = "Not on Mac yet" }
                        Chip(label: "Photos", count: manager.mediaItems.filter { !$0.isVideo && !$0.isScreenshot }.count, active: kindFilter == "Photos") { kindFilter = "Photos" }
                        Chip(label: "Videos", count: manager.mediaItems.filter(\.isVideo).count, active: kindFilter == "Videos") { kindFilter = "Videos" }
                        Chip(label: "Screenshots", count: manager.mediaItems.filter(\.isScreenshot).count, active: kindFilter == "Screenshots") { kindFilter = "Screenshots" }
                        Chip(label: "All", count: manager.mediaItems.count, active: kindFilter == "All") { kindFilter = "All" }
                        Spacer()
                        if manager.isLoading { ProgressView().controlSize(.small) }
                    }
                }
                .padding(18)

                Divider().overlay(Theme.stroke)

                // Day-grouped media grid
                ScrollView {
                    let groups = groupedByDay
                    VStack(alignment: .leading, spacing: 18) {
                        if groups.isEmpty && !manager.isLoading {
                            Text("No items match this filter.")
                                .font(.system(size: 12.5))
                                .foregroundStyle(Theme.secondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 60)
                        }
                        ForEach(groups, id: \.label) { group in
                            SectionHeader(title: group.label, count: group.items.count)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 135), spacing: 10)], spacing: 10) {
                                ForEach(group.items) { item in
                                    phoneCell(item)
                                }
                            }
                        }
                    }
                    .padding(18)
                }

                Divider().overlay(Theme.stroke)

                // Bottom Copy bar
                HStack(spacing: 12) {
                    Text("\(selectedIDs.count) picked")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.text)
                    if !lastCopied.isEmpty {
                        Button("Undo last copy") {
                            window.trash(urls: lastCopied)
                            // Forget the copies too, or the photos stay marked "On Mac".
                            let removed = Set(lastCopied.map(\.path))
                            store.phoneCopies = store.phoneCopies.filter { !removed.contains($0.value) }
                            lastCopied = []
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Theme.accentText)
                    }
                    Spacer()
                    Toggle(store.t("Convert HEIC to JPG"), isOn: $store.convertPhoneHEIC)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.secondary)
                        .help(store.t("JPG opens on practically every phone and computer."))
                        .disabled(manager.isCopying)
                    Text("Copy to")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.secondary)
                    Button(defaultDestination.displayName) {
                        let panel = NSOpenPanel()
                        panel.canChooseDirectories = true
                        panel.canChooseFiles = false
                        if panel.runModal() == .OK, let url = panel.url {
                            destinationPath = url.path
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Theme.subtleFill))

                    FileOSPillButton(title: manager.isConverting ? store.t("Converting") + "…" : manager.isCopying ? "Copying…" : "Copy", symbol: "arrow.down.doc", prominent: true) {
                        let chosen = manager.mediaItems.filter { selectedIDs.contains($0.id) }
                        let dest = defaultDestination
                        Task {
                            let pairs = await manager.copy(items: chosen, to: dest, store: store)
                            lastCopied = pairs.map(\.to)
                            selectedIDs = []
                            window.statusMessage = manager.statusMessage
                        }
                    }
                    .disabled(selectedIDs.isEmpty || manager.isCopying)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(Theme.sidebarBG.opacity(0.7))
            } else {
                // Empty state when no iPhone connected
                VStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 20)
                            .fill(Theme.accentSoft)
                            .frame(width: 78, height: 78)
                        Image(systemName: "iphone")
                            .font(.system(size: 38, weight: .light))
                            .foregroundStyle(Theme.accentText)
                    }
                    Text("Your iPhone")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(Theme.text)
                    Text("Plug in your iPhone with a USB cable and unlock it to browse photos, videos and screenshots here. Always copies — nothing on your phone changes.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 420)
                    HStack(spacing: 8) {
                        StatusPill(text: "On Mac badge tracks copies", color: Theme.green, symbol: "checkmark.circle.fill")
                        StatusPill(text: "Copy with Undo", color: Theme.accent, symbol: "arrow.uturn.backward")
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Theme.windowBG)
        .onAppear { if store.detectIPhone { manager.openMedia() } }
    }

    private func phoneCell(_ item: PhoneMediaItem) -> some View {
        let selected = selectedIDs.contains(item.id)
        let onMac = store.phoneCopies[item.id] != nil
        return ZStack(alignment: .bottomLeading) {
            Group {
                if let img = manager.thumbnails[item.id] {
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    ZStack {
                        Theme.card
                        Image(systemName: item.isVideo ? "film" : item.isScreenshot ? "camera.viewfinder" : "photo")
                            .font(.system(size: 24))
                            .foregroundStyle(Theme.tertiary)
                    }
                }
            }
            .frame(height: 112)
            .frame(maxWidth: .infinity)
            .clipped()

            HStack(spacing: 4) {
                if onMac {
                    HStack(spacing: 2) {
                        Image(systemName: "checkmark").font(.system(size: 8, weight: .bold))
                        Text("On Mac").font(.system(size: 9, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .background(Capsule().fill(Color.black.opacity(0.68)))
                }
                if item.isVideo && item.duration > 0 {
                    let secs = Int(item.duration.rounded())
                    Text(String(format: "▶ %d:%02d", secs / 60, secs % 60))
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5).padding(.vertical, 2)
                        .background(Capsule().fill(Color.black.opacity(0.68)))
                }
            }
            .padding(6)

            if selected {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.accent)
                    .background(Circle().fill(Color.white))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(6)
            }
        }
        .frame(height: 112)
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(selected ? Theme.accent : Theme.stroke, lineWidth: selected ? 2.5 : 1))
        .contentShape(RoundedRectangle(cornerRadius: 9))
        .onTapGesture {
            if selected { selectedIDs.remove(item.id) }
            else { selectedIDs.insert(item.id) }
        }
        .task(id: item.id) { manager.requestThumbnail(for: item) }
    }
}
