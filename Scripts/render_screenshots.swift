import SwiftUI
import AppKit

@main
struct ScreenshotRenderer {
    static func main() {
        MainActor.assumeIsolated {
            let outDir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Screenshots", isDirectory: true)
            try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

            let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            let iconURL = cwd.appendingPathComponent("Finder Plus.app/Contents/Resources/AppIcon.icns")
            let appIcon = NSImage(contentsOf: iconURL) ?? NSImage()

            render(WindowFrame(active: "Home", appIcon: appIcon) { HomeMock() }, to: outDir.appendingPathComponent("home.png"))
            render(WindowFrame(active: "Home", appIcon: appIcon) { HomeCustomizeMock() }, to: outDir.appendingPathComponent("home-customize.png"))
            render(WindowFrame(active: "Downloads", appIcon: appIcon, folderSearch: "Downloads") { BrowserMock() }, to: outDir.appendingPathComponent("browser.png"))
            render(WindowFrame(active: "Finder-Plus", appIcon: appIcon, folderSearch: "Finder-Plus") { TreeViewMock() }, to: outDir.appendingPathComponent("tree-view.png"))
            render(WindowFrame(active: "Downloads", appIcon: appIcon, folderSearch: "Downloads") { DualPaneMock() }, to: outDir.appendingPathComponent("dual-pane.png"))
            render(WindowFrame(active: "Photos 2026", appIcon: appIcon, folderSearch: "Photos 2026") { CompareFoldersMock() }, to: outDir.appendingPathComponent("compare-folders.png"))
            render(WindowFrame(active: "Product Launch", appIcon: appIcon) { WorkspacesMock() }, to: outDir.appendingPathComponent("workspaces.png"))
            render(WindowFrame(active: "Private Vault", appIcon: appIcon) { PrivateVaultMock() }, to: outDir.appendingPathComponent("private-vault.png"))
            render(WindowFrame(active: "Launch-plan.md", appIcon: appIcon) { MarkdownEditorMock() }, to: outDir.appendingPathComponent("markdown-editor.png"))
            render(DropShelfMock(appIcon: appIcon), to: outDir.appendingPathComponent("drop-shelf.png"))
            render(WindowFrame(active: "Free Up Space", appIcon: appIcon) { SmartCleanMock() }, to: outDir.appendingPathComponent("smart-clean.png"))
            render(WindowFrame(active: "Space Lens", appIcon: appIcon) { SpaceLensMock() }, to: outDir.appendingPathComponent("space-lens.png"))
            render(WindowFrame(active: "Space Lens", appIcon: appIcon) { SpaceLensSunburstMock() }, to: outDir.appendingPathComponent("space-lens-sunburst.png"))
            render(WindowFrame(active: "Synchronization", appIcon: appIcon) { SyncMock() }, to: outDir.appendingPathComponent("sync.png"))
            render(WindowFrame(active: "Japan Trip 2026", appIcon: appIcon) { MemoriesMock() }, to: outDir.appendingPathComponent("memories.png"))
            render(WindowFrame(active: "All Tags", appIcon: appIcon) { AllTagsMock() }, to: outDir.appendingPathComponent("all-tags.png"))
            render(WindowFrame(active: "Downloads", appIcon: appIcon, folderSearch: "Downloads") { FileToolsMock() }, to: outDir.appendingPathComponent("file-tools.png"))
            render(WindowFrame(active: "Installed", appIcon: appIcon) { PackagesMock() }, to: outDir.appendingPathComponent("packages.png"))
            render(WindowFrame(active: "AI Agents", appIcon: appIcon) { AIAgentsMock() }, to: outDir.appendingPathComponent("ai-agents.png"))
            render(SettingsMock(appIcon: appIcon), to: outDir.appendingPathComponent("settings.png"), size: CGSize(width: 900, height: 640))
            render(SettingsWindowTabsMock(appIcon: appIcon), to: outDir.appendingPathComponent("settings-window-tabs.png"), size: CGSize(width: 900, height: 640))

            print("Rendered 21 screenshots to \(outDir.path)")
        }
    }

    @MainActor
    static func render<V: View>(_ view: V, to url: URL, size: CGSize = CGSize(width: 1200, height: 760)) {
        let wrapped = view
            .frame(width: size.width, height: size.height)
            .preferredColorScheme(.dark)
            .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: wrapped)
        renderer.scale = 2.0
        guard let cg = renderer.cgImage else {
            fputs("Failed to render \(url.lastPathComponent)\n", stderr)
            return
        }
        let rep = NSBitmapImageRep(cgImage: cg)
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: url)
        }
    }
}

// MARK: - Window Shell + Sidebar

struct WindowFrame<Content: View>: View {
    let active: String
    let appIcon: NSImage
    var folderSearch: String? = nil
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            appHeaderBar
            HStack(spacing: 0) {
                sidebar
                Rectangle().fill(Color.white.opacity(0.08)).frame(width: 1)
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(hex: 0x141417))
            }
        }
        .background(Color(hex: 0x141417))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
    }

    private var appHeaderBar: some View {
        VStack(spacing: 0) {
            // Row 1: Traffic lights + centered current location title
            ZStack {
                HStack(spacing: 7) {
                    Circle().fill(Color(hex: 0xFF5F57)).frame(width: 11, height: 11)
                    Circle().fill(Color(hex: 0xFEBC2E)).frame(width: 11, height: 11)
                    Circle().fill(Color(hex: 0x28C840)).frame(width: 11, height: 11)
                    Spacer()
                }
                .padding(.horizontal, 14)

                Text(active)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(hex: 0xF2F2F5))
                    .lineLimit(1)
            }
            .frame(height: 28)

            // Row 2: Flush-left sidebar toggle + nav, actions right next to search field
            HStack(spacing: 10) {
                headerBtn("sidebar.left", active: true)
                HStack(spacing: 1) {
                    headerBtn("house", active: active == "Home")
                    headerBtn("chevron.left", active: false)
                    headerBtn("chevron.right", active: false, dimmed: true)
                    headerBtn("chevron.up", active: false)
                }
                .padding(2)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.05)))

                Spacer(minLength: 8)

                HStack(spacing: 2) {
                    headerBtn("folder.badge.plus", active: false)
                    headerBtn("plus.square", active: false)
                    headerBtn("wand.and.stars", active: false)
                    headerBtn("terminal", active: false)
                    headerBtn("chevron.left.forwardslash.chevron.right", active: false)
                    headerBtn("bookmark.fill", active: false)
                    headerBtn("eye.slash", active: false)
                    headerBtn("arrow.clockwise", active: false)
                }
                .padding(2)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.05)))

                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color(hex: 0x6E6E7A))
                    Text(folderSearch.map { "Search \($0)" } ?? "Search this Mac")
                        .font(.system(size: 12))
                        .foregroundStyle(Color(hex: 0x8E8E99))
                    Spacer()
                }
                .padding(.horizontal, 10)
                .frame(width: 240, height: 30)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color(hex: 0x202026)))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.white.opacity(0.09), lineWidth: 1))
            }
            .padding(.leading, 10)
            .padding(.trailing, 14)
            .padding(.top, 2)
            .padding(.bottom, 7)
        }
        .background(Color(hex: 0x1C1C21))
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
        }
    }

    private func headerBtn(_ symbol: String, active: Bool, dimmed: Bool = false) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(active ? Theme.accent : (dimmed ? Color(hex: 0x4A4A54) : Color(hex: 0xA8A8B4)))
            .frame(width: 26, height: 24)
            .background(RoundedRectangle(cornerRadius: 6).fill(active ? Theme.accentSoft : Color.clear))
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(nsImage: appIcon)
                    .resizable()
                    .frame(width: 22, height: 22)
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                Text("Finder Plus")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Color(hex: 0xF2F2F5))
                Spacer()
                Image(systemName: "plus")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Color(hex: 0x9A9AA5))
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(Color.white.opacity(0.06)))
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 10)

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 10))
                Text("Search everything").font(.system(size: 11.5))
                Spacer()
                Text("⌘K")
                    .font(.system(size: 9.5, weight: .semibold))
                    .padding(.horizontal, 5).padding(.vertical, 1.5)
                    .background(RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.09)))
            }
            .foregroundStyle(Color(hex: 0x9A9AA5))
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.05)))
            .padding(.horizontal, 12)
            .padding(.bottom, 10)

            VStack(alignment: .leading, spacing: 1) {
                row("Home", symbol: "house", color: nil)

                section("WORKSPACES")
                row("Product Launch", symbol: "folder.fill", color: Theme.accent)
                row("Taxes 2026", symbol: "folder.fill", color: Theme.green)

                section("COLLECTIONS")
                row("Private Vault", symbol: "lock.fill", color: Theme.green)
                row("Japan Trip 2026", symbol: "photo.on.rectangle.angled", color: Theme.pink)

                section("FAVORITES")
                row("Desktop", symbol: "menubar.dock.rectangle", color: nil)
                row("Documents", symbol: "doc", color: nil)
                row("Downloads", symbol: "arrow.down.circle", color: nil)

                section("TAGS")
                row("All Tags", symbol: "tag.fill", color: Theme.accent)

                section("TOOLS")
                row("Free Up Space", symbol: "sparkles", color: nil, badge: "24.6 GB", badgeColor: Theme.green)
                row("Space Lens", symbol: "circle.hexagongrid", color: nil)
                row("Synchronization", symbol: "arrow.triangle.2.circlepath", color: nil)
                row("Installed", symbol: "shippingbox", color: nil, badge: "48")
                row("AI Agents", symbol: "cpu", color: nil)

                section("LOCATIONS")
                row("Macintosh HD", symbol: "internaldrive", color: nil)
                row("Your iPhone", symbol: "iphone", color: Theme.accent)
            }
            .padding(.horizontal, 8)

            Spacer()

            Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1)
            HStack(spacing: 9) {
                Image(systemName: "laptopcomputer")
                    .font(.system(size: 19))
                    .foregroundStyle(Color(hex: 0x9A9AA5))
                VStack(alignment: .leading, spacing: 3) {
                    Text("MacBook Pro")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color(hex: 0xF2F2F5))
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.1)).frame(width: 148, height: 3)
                        Capsule().fill(Theme.accent).frame(width: 96, height: 3)
                    }
                    Text("172.9 GB free")
                        .font(.system(size: 9.5))
                        .foregroundStyle(Color(hex: 0x6E6E7A))
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .frame(width: 224)
        .background(Color(hex: 0x1C1C21))
    }

    private func section(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 9.5, weight: .bold))
            .foregroundStyle(Color(hex: 0x6E6E7A))
            .padding(.horizontal, 8)
            .padding(.top, 6)
            .padding(.bottom, 1)
    }

    private func row(_ title: String, symbol: String, color: Color?, badge: String? = nil, badgeColor: Color = Color(hex: 0x6E6E7A)) -> some View {
        let isActive = active == title
        return HStack(spacing: 7) {
            Image(systemName: symbol)
                .font(.system(size: 11.5))
                .foregroundStyle(isActive ? Color.white : (color ?? Color(hex: 0x9A9AA5)))
                .frame(width: 16)
            Text(title)
                .font(.system(size: 12, weight: isActive ? .semibold : .regular))
                .foregroundStyle(isActive ? Color.white : Color(hex: 0xD8D8E0))
                .lineLimit(1)
            Spacer()
            if let badge {
                Text(badge)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(isActive ? Color.white.opacity(0.85) : badgeColor)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 7).fill(isActive ? Theme.accent.opacity(0.85) : Color.clear))
    }
}

// MARK: - 1. Home Dashboard

struct HomeMock: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: 0x1A1B3A), Color(hex: 0x2B2560), Color(hex: 0x182A3D)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            RadialGradient(colors: [Theme.accent.opacity(0.45), .clear], center: .topTrailing, startRadius: 40, endRadius: 520)
            RadialGradient(colors: [Theme.teal.opacity(0.22), .clear], center: .bottomLeading, startRadius: 30, endRadius: 460)
            Color.black.opacity(0.18)

            VStack(spacing: 22) {
                VStack(spacing: 5) {
                    Text("Good evening")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(.white)
                    Text("Saturday 26 December · 14 new in Downloads")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white.opacity(0.82))
                }
                .padding(.top, 18)

                // Large search bar (focused by default on launch) + chips
                VStack(spacing: 10) {
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass").foregroundStyle(Theme.accent)
                        Text("Search files, folders, workspaces…").font(.system(size: 14.5)).foregroundStyle(.white.opacity(0.85))
                        Spacer()
                        Label("On this Mac", systemImage: "laptopcomputer").font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.65))
                        Text("⌘K")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.8))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.14)))
                    }
                    .padding(.horizontal, 16).padding(.vertical, 11)
                    .background(RoundedRectangle(cornerRadius: 11).fill(Color(hex: 0x202026).opacity(0.9)))
                    .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(Theme.accent.opacity(0.8), lineWidth: 1.5))
                    .padding(.horizontal, 12).padding(.top, 12)

                    HStack(spacing: 7) {
                        pill("Added this week", Theme.green, "clock.fill")
                        pill("Screenshots", Theme.blue, "camera.viewfinder")
                        pill("Large files", Theme.orange, "externaldrive.fill")
                        pill("PDFs", Theme.red, "doc.richtext.fill")
                        pill("Try “invoice”", Theme.accent, "sparkles")
                    }
                    .padding(.horizontal, 12).padding(.bottom, 12)
                }
                .frame(width: 600)
                .background(RoundedRectangle(cornerRadius: 16).fill(Color.black.opacity(0.42)))
                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.white.opacity(0.16)))

                // Widgets + Recent
                HStack(alignment: .top, spacing: 18) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("WIDGETS").font(.system(size: 10.5, weight: .bold)).foregroundStyle(.white.opacity(0.75))
                            Spacer()
                            Text("Edit").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white)
                        }
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                            widget("TODAY", "calendar") {
                                Text("26").font(.system(size: 36, weight: .bold, design: .rounded)).foregroundStyle(.white)
                                Text("Saturday").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white)
                                Text("December 2026 · Week 52").font(.system(size: 10)).foregroundStyle(.white.opacity(0.65))
                            }
                            widget("WEATHER", "cloud.sun.fill") {
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Text("12°").font(.system(size: 32, weight: .bold, design: .rounded)).foregroundStyle(.white)
                                    Image(systemName: "cloud.sun.fill").font(.system(size: 18)).foregroundStyle(Theme.yellow)
                                }
                                Text("Budapest").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                                Text("Partly Cloudy · H:14° L:6°").font(.system(size: 10)).foregroundStyle(.white.opacity(0.65))
                            }
                            widget("DISK SPACE", "internaldrive") {
                                HStack(spacing: 10) {
                                    DonutChart(fraction: 0.65, color: Theme.orange, lineWidth: 6) {
                                        Text("65%").font(.system(size: 10.5, weight: .bold)).foregroundStyle(.white)
                                    }
                                    .frame(width: 48, height: 48)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("172.9 GB free").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white)
                                        Text("24.6 GB freeable").font(.system(size: 10)).foregroundStyle(Theme.green)
                                        Text("Free Up Space ›").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.accent)
                                    }
                                }
                            }
                            widget("WORLD CLOCK", "clock") {
                                clockRow("Budapest", "5:54 PM")
                                clockRow("London", "4:54 PM")
                                clockRow("Tokyo", "1:54 AM")
                            }
                            widget("SYNCHRONIZATION", "arrow.triangle.2.circlepath") {
                                syncMiniRow("Projects Backup", "4m ago")
                                syncMiniRow("Photos Archive", "Up to date")
                            }
                            widget("MAC STATUS", "laptopcomputer") {
                                HStack(spacing: 10) {
                                    DonutChart(fraction: 0.88, color: Theme.green, lineWidth: 6) {
                                        Text("88%").font(.system(size: 10.5, weight: .bold)).foregroundStyle(.white)
                                    }
                                    .frame(width: 46, height: 46)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Plugged in").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white)
                                        Text("Memory 18 / 36 GB").font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.68))
                                        Text("Uptime 6 d 4 h").font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.68))
                                    }
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("RECENT").font(.system(size: 10.5, weight: .bold)).foregroundStyle(.white.opacity(0.75))
                        recentRow("Launch plan.md", "Today, 21:40", "doc.text.fill", Theme.blue)
                        recentRow("Invoice-0923.pdf", "Today, 18:15", "doc.richtext.fill", Theme.red)
                        recentRow("Budget-Q4.xlsx", "Yesterday", "tablecells.fill", Theme.green)
                        recentRow("team-offsite.mov", "Yesterday", "film.fill", Theme.teal)
                        recentRow("Brand Guidelines.pdf", "Monday", "doc.richtext.fill", Theme.red)
                        recentRow("logo-final.png", "Monday", "photo.fill", Theme.orange)
                    }
                    .frame(width: 215)
                }
                .padding(.horizontal, 26)
                Spacer()
            }
        }
    }

    private func pill(_ title: String, _ color: Color, _ symbol: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(color)
            Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.92))
        }
        .padding(.horizontal, 9).padding(.vertical, 5)
        .background(Capsule().fill(Color.white.opacity(0.11)))
    }

    private func widget<C: View>(_ title: String, _ symbol: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: symbol).font(.system(size: 9.5, weight: .bold)).foregroundStyle(.white.opacity(0.55))
            content()
            Spacer(minLength: 0)
        }
        .padding(13)
        .frame(maxWidth: .infinity, minHeight: 124, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0x202026).opacity(0.82)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.1)))
    }

    private func clockRow(_ city: String, _ time: String) -> some View {
        HStack {
            Text(city).font(.system(size: 11)).foregroundStyle(.white.opacity(0.7))
            Spacer()
            Text(time).font(.system(size: 11.5, weight: .semibold, design: .rounded)).foregroundStyle(.white)
        }
    }

    private func syncMiniRow(_ name: String, _ status: String) -> some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                Text(status).font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.6))
            }
            Spacer()
            Image(systemName: "play.circle.fill").font(.system(size: 16)).foregroundStyle(Theme.accent)
        }
        .padding(.horizontal, 7).padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.06)))
    }

    private func recentRow(_ name: String, _ date: String, _ symbol: String, _ color: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 14)).foregroundStyle(color).frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.system(size: 11.5, weight: .medium)).foregroundStyle(.white).lineLimit(1)
                Text(date).font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.55))
            }
            Spacer()
        }
        .padding(.horizontal, 9).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(hex: 0x202026).opacity(0.75)))
    }
}

// MARK: - 2. Browser + Folder Inspector

struct BrowserMock: View {
    var body: some View {
        VStack(spacing: 0) {
            // Tab bar
            HStack(spacing: 6) {
                tabChip("Downloads", Theme.accent, active: true, pinned: false)
                tabChip("iCloud Drive", Theme.blue, active: false, pinned: true)
                tabChip("Product Launch", Theme.green, active: false, pinned: false)
                Spacer()
                Image(systemName: "plus").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Color(hex: 0x9A9AA5))
                    .frame(width: 22, height: 22).background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.06)))
            }
            .padding(.horizontal, 14).padding(.vertical, 5)
            .background(Color(hex: 0x1C1C21).opacity(0.45))

            // Browser view/grouping bar (filter integrated into Search)
            HStack(spacing: 10) {
                HStack(spacing: 2) {
                    Text("None").padding(.horizontal, 8).padding(.vertical, 3.5).foregroundStyle(Color(hex: 0x9A9AA5))
                    Text("Kind").padding(.horizontal, 8).padding(.vertical, 3.5).foregroundStyle(Theme.accent).background(RoundedRectangle(cornerRadius: 6).fill(Theme.accentSoft))
                    Text("Date").padding(.horizontal, 8).padding(.vertical, 3.5).foregroundStyle(Color(hex: 0x9A9AA5))
                    Text("Tags").padding(.horizontal, 8).padding(.vertical, 3.5).foregroundStyle(Color(hex: 0x9A9AA5))
                }
                .font(.system(size: 11, weight: .medium))
                .padding(2)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.05)))

                HStack(spacing: 6) {
                    Image(systemName: "square.grid.2x2").foregroundStyle(Theme.accent).padding(4).background(RoundedRectangle(cornerRadius: 5).fill(Theme.accentSoft))
                    Image(systemName: "list.bullet").foregroundStyle(Color(hex: 0x9A9AA5))
                    Image(systemName: "rectangle.split.3x1").foregroundStyle(Color(hex: 0x9A9AA5))
                    Image(systemName: "rectangle.split.1x2").foregroundStyle(Color(hex: 0x9A9AA5))
                }
                .font(.system(size: 11))
                .padding(.horizontal, 6).padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.05)))

                Label("Name", systemImage: "arrow.up.arrow.down")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color(hex: 0x9A9AA5))

                Spacer()

                Image(systemName: "rectangle")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color(hex: 0x9A9AA5))
                    .padding(6)
                Image(systemName: "sidebar.right")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.accent)
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Theme.accentSoft))
            }
            .padding(.horizontal, 14).padding(.vertical, 6)
            .background(Color(hex: 0x1C1C21).opacity(0.65))

            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)

            HStack(spacing: 0) {
                // Main grid
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeader(title: "Folders", count: 3)
                    HStack(spacing: 12) {
                        folderTile("Archive", "5 items", "745 KB", Theme.accent, "archivebox")
                        folderTile("Receipts", "12 items", "14.2 MB", Theme.accent, "doc.text")
                        folderTile("Wallpapers", "24 items", "88 MB", Theme.accent, "photo")
                        Spacer()
                    }

                    SectionHeader(title: "By kind", count: 6)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        folderTile("Videos", "3 files", "1.6 GB", Theme.teal, "film")
                        folderTile("Images", "8 files", "18.4 MB", Theme.orange, "photo")
                        folderTile("PDFs", "6 files", "4.7 MB", Color(hex: 0xE5484D), "doc.richtext")
                        folderTile("Documents", "5 files", "6.2 MB", Theme.blue, "doc.text")
                        folderTile("Installers", "2 files", "188 MB", Color(hex: 0x8E8E99), "shippingbox")
                        folderTile("Archives", "4 files", "52 MB", Color(hex: 0xA78BFA), "archivebox")
                    }
                    Spacer(minLength: 0)
                }
                .padding(14)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

                Rectangle().fill(Color.white.opacity(0.07)).frame(width: 1)

                // Right Folder Inspector
                VStack(alignment: .leading, spacing: 15) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Downloads").font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text("1.97 GB").font(.system(size: 24, weight: .bold, design: .rounded)).foregroundStyle(.white)
                            Text("in all").font(.system(size: 12)).foregroundStyle(Color(hex: 0x9A9AA5))
                        }
                        Text("3 folders · 28 loose files").font(.system(size: 11.5)).foregroundStyle(Color(hex: 0x9A9AA5))
                    }

                    VStack(alignment: .leading, spacing: 9) {
                        Text("WHAT TAKES THE SPACE").font(.system(size: 9.5, weight: .bold)).foregroundStyle(Color(hex: 0x6E6E7A))
                        spaceBar("Videos", "1.6 GB", 0.92, Theme.teal)
                        spaceBar("Installers", "188 MB", 0.24, Color(hex: 0x8E8E99))
                        spaceBar("Wallpapers", "88 MB", 0.14, Theme.accent)
                        spaceBar("Archives", "52 MB", 0.10, Color(hex: 0xA78BFA))
                        spaceBar("Images", "18.4 MB", 0.06, Theme.orange)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("SUGGESTIONS").font(.system(size: 9.5, weight: .bold)).foregroundStyle(Color(hex: 0x6E6E7A))
                        VStack(alignment: .leading, spacing: 5) {
                            Text("2 installers · 188 MB").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                            Text("PhotoEditor-3.2.dmg is already installed").font(.system(size: 10.5)).foregroundStyle(Color(hex: 0x9A9AA5))
                            Text("Move to Trash…").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                                .padding(.horizontal, 10).padding(.vertical, 4)
                                .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.1)))
                        }
                        .padding(11).frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color(hex: 0x202026)))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.white.opacity(0.08)))
                    }

                    Spacer()

                    Text("Tidy Downloads…")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(RoundedRectangle(cornerRadius: 9).fill(Theme.accent))
                }
                .padding(14)
                .frame(width: 248)
                .background(Color(hex: 0x1C1C21).opacity(0.45))
            }

            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

            // Bottom status bar: path breadcrumbs + badges on left, item count + free space on right
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    Text("Macintosh HD").foregroundStyle(Color(hex: 0x9A9AA5))
                    Image(systemName: "chevron.right").font(.system(size: 8, weight: .semibold)).foregroundStyle(Color(hex: 0x6E6E7A))
                    Text("Users").foregroundStyle(Color(hex: 0x9A9AA5))
                    Image(systemName: "chevron.right").font(.system(size: 8, weight: .semibold)).foregroundStyle(Color(hex: 0x6E6E7A))
                    Text("kristof").foregroundStyle(Color(hex: 0x9A9AA5))
                    Image(systemName: "chevron.right").font(.system(size: 8, weight: .semibold)).foregroundStyle(Color(hex: 0x6E6E7A))
                    Text("Downloads").fontWeight(.semibold).foregroundStyle(.white)
                }
                .font(.system(size: 11))

                HStack(spacing: 4) {
                    Image(systemName: "note.text").font(.system(size: 9))
                    Text("Sort the invoices · 1 of 3").font(.system(size: 10, weight: .medium))
                }
                .foregroundStyle(Color(hex: 0x4A3B00))
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background(Capsule().fill(Theme.yellow.opacity(0.92)))

                Spacer()

                Text("31 items  ·  172.9 GB available")
                    .font(.system(size: 11))
                    .foregroundStyle(Color(hex: 0x9A9AA5))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color(hex: 0x1C1C21).opacity(0.55))
        }
    }

    private func tabChip(_ title: String, _ color: Color, active: Bool, pinned: Bool) -> some View {
        HStack(spacing: 5) {
            Image(systemName: "folder.fill").font(.system(size: 9.5)).foregroundStyle(color)
            Text(title).font(.system(size: 11, weight: active ? .semibold : .regular)).foregroundStyle(active ? .white : Color(hex: 0x9A9AA5))
            if pinned { Image(systemName: "pin.fill").font(.system(size: 8)).foregroundStyle(Color(hex: 0x6E6E7A)) }
        }
        .padding(.horizontal, 10).padding(.vertical, 4.5)
        .background(RoundedRectangle(cornerRadius: 7).fill(active ? color.opacity(0.24) : Color.white.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(active ? color.opacity(0.65) : Color.white.opacity(0.06)))
    }

    private func folderTile(_ name: String, _ count: String, _ size: String, _ color: Color, _ symbol: String) -> some View {
        VStack(spacing: 5) {
            GlassFolderIcon(color: color, symbol: symbol, countText: count, sizeText: size, width: 112)
            Text(name).font(.system(size: 11.5, weight: .medium)).foregroundStyle(.white)
            Text("\(count) · \(size)").font(.system(size: 9.5)).foregroundStyle(Color(hex: 0x9A9AA5))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8).padding(.horizontal, 8)
        .background(RoundedRectangle(cornerRadius: 11).fill(Color(hex: 0x202026)))
        .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(Color.white.opacity(0.07)))
    }

    private func spaceBar(_ label: String, _ size: String, _ frac: CGFloat, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Circle().fill(color).frame(width: 7, height: 7)
                Text(label).font(.system(size: 11.5, weight: .medium)).foregroundStyle(.white)
                Spacer()
                Text(size).font(.system(size: 10.5)).foregroundStyle(Color(hex: 0x9A9AA5))
            }
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.06)).frame(height: 4)
                Capsule().fill(color).frame(width: max(8, 210 * frac), height: 4)
            }
        }
    }
}

// MARK: - 3. Dual Pane

struct DualPaneMock: View {
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Dual Pane").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(.white)
                Spacer()
                StatusPill(text: "Side by Side · ⌘D", color: Theme.accent, symbol: "rectangle.split.2x1")
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(Color(hex: 0x1C1C21).opacity(0.7))

            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

            HStack(spacing: 0) {
                // Left Pane (focused)
                VStack(spacing: 0) {
                    Rectangle().fill(Theme.accent).frame(height: 2)
                    HStack {
                        Text("Macintosh HD › Users › kristof › Downloads").font(.system(size: 11, weight: .medium)).foregroundStyle(.white)
                        Spacer()
                    }
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        miniCard("Invoice-0923.pdf", "PDF · 214 KB", Color(hex: 0xE5484D), selected: true)
                        miniCard("Budget-Q4.xlsx", "XLSX · 48 KB", Theme.green, selected: true)
                        miniCard("team-offsite.mov", "MOV · 184 MB", Theme.teal, selected: false)
                        miniCard("logo-final.png", "PNG · 420 KB", Theme.orange, selected: false)
                        miniCard("Launch-plan.md", "MD · 12 KB", Theme.blue, selected: false)
                        miniCard("Wireframes.fig", "FIG · 6.4 MB", Theme.accent, selected: false)
                    }
                    .padding(14)
                    Spacer()
                }
                .frame(maxWidth: .infinity)

                Rectangle().fill(Color.white.opacity(0.08)).frame(width: 1)

                // Right Pane (List)
                VStack(spacing: 0) {
                    HStack {
                        Text("Documents › Finance › Invoices 2026").font(.system(size: 11, weight: .medium)).foregroundStyle(Color(hex: 0x9A9AA5))
                        Spacer()
                    }
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1)
                    VStack(spacing: 4) {
                        listRow("Paid", "12 items", "Today, 14:20", folder: true)
                        listRow("AWS-Invoice-Aug-2026.pdf", "3.5 MB", "Yesterday", folder: false)
                        listRow("Figma-Invoice-80114.pdf", "1.3 MB", "14 Nov 2026", folder: false)
                        listRow("Studio-Rent-Nov.pdf", "1.1 MB", "1 Nov 2026", folder: false)
                        listRow("Receipts-H1.zip", "22.6 MB", "1 Jul 2026", folder: false)
                        listRow("Tax-Summary-FY25.pdf", "880 KB", "30 Jun 2026", folder: false)
                        listRow("Vendor-List.numbers", "412 KB", "2 Jun 2026", folder: false)
                    }
                    .padding(12)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            }

            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

            // Dual Pane F5 / F6 action bar
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Text("Copy to “Invoices 2026”").font(.system(size: 11.5, weight: .semibold))
                    Text("F5").font(.system(size: 10, weight: .bold)).padding(.horizontal, 5).padding(.vertical, 1.5).background(RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.22)))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Capsule().fill(Theme.accent))

                HStack(spacing: 6) {
                    Text("Move →").font(.system(size: 11.5, weight: .medium))
                    Text("F6").font(.system(size: 10, weight: .bold)).padding(.horizontal, 5).padding(.vertical, 1.5).background(RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.1)))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Capsule().fill(Color.white.opacity(0.07)))

                Spacer()
                Text("Tab switches pane · drag to move, ⌥-drag to copy").font(.system(size: 10.5)).foregroundStyle(Color(hex: 0x6E6E7A))
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(Color(hex: 0x1C1C21).opacity(0.75))
        }
    }

    private func miniCard(_ name: String, _ meta: String, _ color: Color, selected: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 8).fill(color.opacity(0.18)).frame(height: 76)
                Text(meta.components(separatedBy: " ").first ?? "").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                    .padding(.horizontal, 6).padding(.vertical, 2.5).background(RoundedRectangle(cornerRadius: 4).fill(color)).padding(6)
            }
            Text(name).font(.system(size: 11.5, weight: .medium)).foregroundStyle(.white).lineLimit(1)
            Text(meta).font(.system(size: 10)).foregroundStyle(Color(hex: 0x9A9AA5))
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 11).fill(selected ? Theme.accentSoft : Color(hex: 0x202026)))
        .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(selected ? Theme.accent : Color.white.opacity(0.07), lineWidth: selected ? 1.5 : 1))
    }

    private func listRow(_ name: String, _ size: String, _ date: String, folder: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: folder ? "folder.fill" : "doc.fill").font(.system(size: 13)).foregroundStyle(folder ? Theme.accent : Color(hex: 0x9A9AA5))
            Text(name).font(.system(size: 12)).foregroundStyle(.white).lineLimit(1)
            Spacer()
            Text(date).font(.system(size: 10.5)).foregroundStyle(Color(hex: 0x6E6E7A)).frame(width: 85, alignment: .trailing)
            Text(size).font(.system(size: 10.5)).foregroundStyle(Color(hex: 0x9A9AA5)).frame(width: 58, alignment: .trailing)
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 7).fill(Color(hex: 0x202026).opacity(0.75)))
    }
}

// MARK: - 3b. Compare Folders

struct CompareFoldersMock: View {
    private struct Row: Identifiable {
        let id = UUID()
        let name: String
        let date: String
        let size: String
        var status: FolderComparison.Status = .same
        var selected = false
        var isFolder: Bool { !name.contains(".") }
    }

    private let left = [
        Row(name: "Kyoto", date: "Today, 10:12", size: "48 items", status: .different),
        Row(name: "Osaka", date: "14 Oct 2026", size: "31 items"),
        Row(name: "Budget.numbers", date: "2 Oct 2026", size: "412 KB"),
        Row(name: "Cover.psd", date: "Today, 09:48", size: "38.2 MB", status: .newer, selected: true),
        Row(name: "Itinerary.md", date: "3 Oct 2026", size: "9 KB", status: .older),
        Row(name: "Map.pdf", date: "28 Sep 2026", size: "2.1 MB"),
        Row(name: "Nara-041.heic", date: "12 Oct 2026", size: "3.4 MB"),
        Row(name: "Nara-042.heic", date: "12 Oct 2026", size: "3.1 MB", status: .onlyHere, selected: true),
        Row(name: "Nara-043.heic", date: "12 Oct 2026", size: "3.6 MB", status: .onlyHere, selected: true),
    ]
    private let right = [
        Row(name: "Kyoto", date: "15 Oct 2026", size: "46 items", status: .different),
        Row(name: "Osaka", date: "14 Oct 2026", size: "31 items"),
        Row(name: "Budget.numbers", date: "2 Oct 2026", size: "412 KB"),
        Row(name: "Cover.psd", date: "9 Oct 2026", size: "36.9 MB", status: .older),
        Row(name: "Itinerary.md", date: "Yesterday", size: "11 KB", status: .newer, selected: true),
        Row(name: "Map.pdf", date: "28 Sep 2026", size: "2.1 MB"),
        Row(name: "Nara-041.heic", date: "12 Oct 2026", size: "3.4 MB"),
        Row(name: "Old-cover.psd", date: "1 Oct 2026", size: "35.0 MB", status: .onlyHere, selected: true),
    ]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                capsule("Copy to “Photos Backup”")
                capsule("Move to “Photos Backup”")
                Spacer()
                HStack(spacing: 6) {
                    Image(systemName: "plus.forwardslash.minus")
                    Text("Compare")
                }
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Capsule().fill(Theme.accent))
            }
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(Color(hex: 0x1C1C21).opacity(0.7))

            Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1)
            HStack(spacing: 14) {
                count(.onlyHere, "2 only in “Photos 2026”")
                count(.onlyHere, "1 only in “Photos Backup”")
                count(.newer, "1 newer in “Photos 2026”")
                count(.newer, "1 newer in “Photos Backup”")
                count(.different, "1 different")
                count(.same, "4 identical")
                Spacer()
                HStack(spacing: 4) {
                    Text("Select")
                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
                }
                Image(systemName: "ellipsis.circle").font(.system(size: 12))
            }
            .font(.system(size: 11))
            .foregroundStyle(Color(hex: 0x9A9AA5))
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background(Color(hex: 0x1C1C21).opacity(0.7))
            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

            HStack(spacing: 0) {
                pane("Pictures › Photos 2026", left, focused: true)
                Rectangle().fill(Color.white.opacity(0.08)).frame(width: 1)
                pane("Backup Drive › Photos Backup", right, focused: false)
            }

            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
            HStack {
                Text("Macintosh HD › Users › kristof › Pictures › Photos 2026")
                Spacer()
                Text("9 items · 3 selected (44.9 MB)")
            }
            .font(.system(size: 11))
            .foregroundStyle(Color(hex: 0x9A9AA5))
            .padding(.horizontal, 14).padding(.vertical, 6)
            .background(Color(hex: 0x1C1C21).opacity(0.55))
        }
    }

    private func capsule(_ title: String) -> some View {
        Text(title).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Capsule().fill(Color.white.opacity(0.07)))
    }

    private func count(_ status: FolderComparison.Status, _ text: String) -> some View {
        HStack(spacing: 4) {
            ComparisonSymbol(status: status, size: 11)
            Text(text)
        }
        .fixedSize()
    }

    private func pane(_ path: String, _ rows: [Row], focused: Bool) -> some View {
        VStack(spacing: 0) {
            Rectangle().fill(focused ? Theme.accent : Color.clear).frame(height: 2)
            HStack {
                Text(path).font(.system(size: 11, weight: .medium)).foregroundStyle(focused ? .white : Color(hex: 0x9A9AA5))
                Spacer()
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1)
            HStack(spacing: 8) {
                Text("Name").frame(maxWidth: .infinity, alignment: .leading)
                Text("Date Modified").frame(width: 92, alignment: .leading)
                Text("Size").frame(width: 62, alignment: .trailing)
            }
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(Color(hex: 0x9A9AA5))
            .padding(.horizontal, 16).padding(.vertical, 6)
            Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1)
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in line(row, alternate: index % 2 == 1, focused: focused) }
            }
            .padding(6)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private func line(_ row: Row, alternate: Bool, focused: Bool) -> some View {
        let fill = row.selected ? (focused ? Theme.accent.opacity(0.85) : Color.white.opacity(0.16)) : Color.white.opacity(alternate ? 0.035 : 0)
        let detail = row.selected ? Color.white.opacity(0.85) : Color(hex: 0x9A9AA5)
        return HStack(spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: row.isFolder ? "folder.fill" : "doc.fill").font(.system(size: 13))
                    .foregroundStyle(row.isFolder ? Theme.accent : row.selected ? .white : Color(hex: 0x9A9AA5))
                    .frame(width: 18)
                Text(row.name).font(.system(size: 12)).foregroundStyle(.white)
                if row.status != .same { ComparisonSymbol(status: row.status) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(row.date).frame(width: 92, alignment: .leading)
            Text(row.size).frame(width: 62, alignment: .trailing)
        }
        .font(.system(size: 11))
        .foregroundStyle(detail)
        .lineLimit(1)
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 6).fill(fill))
    }
}

// MARK: - 4. Smart Clean

struct SmartCleanMock: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Smart Clean").font(.system(size: 22, weight: .bold)).foregroundStyle(.white)
                    Text("Keep your Mac roomy. Nothing goes until you’ve seen it, everything goes to the Trash, and Undo brings it back.")
                        .font(.system(size: 12)).foregroundStyle(Color(hex: 0x9A9AA5))
                }
                Spacer()
                HStack(spacing: 8) {
                    FileOSPillButton(title: "Look Again", symbol: "arrow.clockwise") {}
                    FileOSPillButton(title: "Clear 33.6 GB", symbol: "sparkles", prominent: true) {}
                }
            }

            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("172.9 GB").font(.system(size: 26, weight: .bold, design: .rounded)).foregroundStyle(.white)
                    Text("free of 500 GB · 327.1 GB used").font(.system(size: 12.5)).foregroundStyle(Color(hex: 0x9A9AA5))
                    Spacer()
                    StatusPill(text: "33.6 GB selected", color: Theme.green)
                }
                SegmentedStorageBar(segments: [
                    StorageSegment(label: "Could be freed", value: 33.6, color: Theme.green, detail: "33.6 GB", striped: true),
                    StorageSegment(label: "Your files & apps", value: 192, color: Theme.accent, detail: "192 GB"),
                    StorageSegment(label: "macOS & system", value: 101.5, color: Theme.blue, detail: "101.5 GB"),
                    StorageSegment(label: "Free", value: 172.9, color: Theme.orange, detail: "172.9 GB"),
                ], total: 500, height: 18)
            }
            .padding(18)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0x202026)))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.08)))

            HStack(spacing: 8) {
                StatusPill(text: "Safe to clear", color: Theme.green, symbol: "checkmark.shield.fill")
                Text("33.6 GB").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color(hex: 0x9A9AA5))
            }

            HStack(spacing: 14) {
                cleanCard("Developer caches", "Xcode, npm, Homebrew, pip & Yarn", "24.6 GB", Theme.teal, "chevron.left.forwardslash.chevron.right", safe: true, checked: true)
                cleanCard("Duplicates", "5 spare copies with identical SHA-256", "7.8 GB", Theme.pink, "doc.on.doc.fill", safe: true, checked: true)
                cleanCard("Installers", "For apps you already have installed", "1.2 GB", Theme.accent, "shippingbox.fill", safe: true, checked: true)
            }

            HStack(spacing: 8) {
                StatusPill(text: "Your call", color: Theme.orange, symbol: "exclamationmark.triangle.fill")
                Text("4.9 GB").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color(hex: 0x9A9AA5))
            }

            HStack(spacing: 14) {
                cleanCard("Mail attachments", "Copies of email attachments you opened", "420 MB", Theme.blue, "envelope.fill", safe: false, checked: false)
                cleanCard("Big files", "Files larger than 500 MB in Downloads", "3.6 GB", Color(hex: 0x8E8E99), "externaldrive.fill", safe: false, checked: false)
                cleanCard("Old downloads", "Untouched for over 90 days", "890 MB", Theme.yellow, "clock.arrow.circlepath", safe: false, checked: false)
            }
            Spacer()
        }
        .padding(22)
    }

    private func cleanCard(_ title: String, _ note: String, _ size: String, _ color: Color, _ symbol: String, safe: Bool, checked: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                GlassFolderIcon(color: color, symbol: symbol, width: 48)
                Spacer()
                Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 17))
                    .foregroundStyle(checked ? Theme.accent : Color(hex: 0x6E6E7A))
            }
            Text(title).font(.system(size: 13.5, weight: .bold)).foregroundStyle(.white)
            Text(note).font(.system(size: 11)).foregroundStyle(Color(hex: 0x9A9AA5)).lineLimit(2)
            HStack {
                Text(size).font(.system(size: 13.5, weight: .bold, design: .rounded)).foregroundStyle(.white)
                Spacer()
                StatusPill(text: safe ? "Safe to clear" : "Your call", color: safe ? Theme.green : Theme.orange)
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 12).fill(checked ? Theme.accentSoft : Color(hex: 0x202026)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(checked ? Theme.accent.opacity(0.7) : Color.white.opacity(0.08)))
    }
}

// MARK: - 5. Installed Packages

struct PackagesMock: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Installed Packages").font(.system(size: 22, weight: .bold)).foregroundStyle(.white)
                    Text("What Homebrew, npm, pip, Cargo and Go installed, in one list. Cleanup commands are copied, never run.")
                        .font(.system(size: 12)).foregroundStyle(Color(hex: 0x9A9AA5))
                }
                Spacer()
                HStack(spacing: 8) {
                    FileOSPillButton(title: "Save List…", symbol: "square.and.arrow.down") {}
                    FileOSPillButton(title: "Refresh", symbol: "arrow.clockwise") {}
                }
            }

            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("48 packages").font(.system(size: 24, weight: .bold, design: .rounded)).foregroundStyle(.white)
                    Text("6.2 GB on your Mac, from 5 tools").font(.system(size: 12.5)).foregroundStyle(Color(hex: 0x9A9AA5))
                    Spacer()
                }
                SegmentedStorageBar(segments: [
                    StorageSegment(label: "Homebrew", value: 3.8, color: Theme.orange, detail: "31 · 3.8 GB"),
                    StorageSegment(label: "npm", value: 1.1, color: Theme.red, detail: "7 · 1.1 GB"),
                    StorageSegment(label: "pip", value: 0.64, color: Theme.blue, detail: "5 · 640 MB"),
                    StorageSegment(label: "Cargo", value: 0.42, color: Color(hex: 0xF59E0B), detail: "3 · 420 MB"),
                    StorageSegment(label: "Go", value: 0.26, color: Theme.teal, detail: "2 · 260 MB"),
                ], total: 6.22, height: 14)
            }
            .padding(18)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0x202026)))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.08)))

            HStack(spacing: 6) {
                Chip(label: "All", count: 48, active: true)
                Chip(label: "Apps", count: 6)
                Chip(label: "You installed", count: 21)
                Chip(label: "Came with others", count: 21)
                Spacer()
                Chip(label: "Caches 3.1 GB", color: Theme.orange, symbol: "sparkles")
                Chip(label: "Two of the same", count: 2, color: Theme.accent)
            }

            VStack(spacing: 6) {
                pkgRow("docker-desktop", "4.49.0", "App to build and share containerized applications", "Homebrew", Theme.orange, "App", Theme.blue, "2.1 GB", 1.0)
                pkgRow("llvm", "19.1.7", "Next-gen compiler infrastructure", "Homebrew", Theme.orange, "Came with ffmpeg +2", Color(hex: 0x9A9AA5), "1.2 GB", 0.6)
                pkgRow("node", "22.12.0", "Open-source, cross-platform JavaScript runtime", "Homebrew", Theme.orange, "You installed it", Theme.accent, "212 MB", 0.22)
                pkgRow("ffmpeg", "7.1", "Play, record, convert, and stream audio and video", "Homebrew", Theme.orange, "You installed it", Theme.accent, "145 MB", 0.16)
                pkgRow("typescript", "5.7.2", "Typed superset of JavaScript", "npm", Theme.red, "You installed it", Theme.accent, "74 MB", 0.10)
                pkgRow("ripgrep", "14.1.1", "Search tool like grep and The Silver Searcher", "Cargo", Color(hex: 0xF59E0B), "You installed it", Theme.accent, "18 MB", 0.05)
            }
            Spacer()
        }
        .padding(22)
    }

    private func pkgRow(_ name: String, _ ver: String, _ desc: String, _ tool: String, _ toolCol: Color, _ why: String, _ whyCol: Color, _ size: String, _ frac: CGFloat) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(name).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white)
                    Text(ver).font(.system(size: 10.5)).foregroundStyle(Color(hex: 0x6E6E7A))
                }
                Text(desc).font(.system(size: 11)).foregroundStyle(Color(hex: 0x9A9AA5)).lineLimit(1)
            }
            .frame(width: 310, alignment: .leading)
            Spacer()
            StatusPill(text: tool, color: toolCol).frame(width: 90, alignment: .leading)
            StatusPill(text: why, color: whyCol).frame(width: 148, alignment: .leading)
            HStack(spacing: 6) {
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.08)).frame(width: 54, height: 4)
                    Capsule().fill(Theme.accent).frame(width: max(5, 54 * frac), height: 4)
                }
                Text(size).font(.system(size: 11)).foregroundStyle(.white).frame(width: 56, alignment: .trailing)
            }
            Image(systemName: "doc.on.doc").font(.system(size: 11)).foregroundStyle(Color(hex: 0x9A9AA5))
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(hex: 0x202026)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.white.opacity(0.07)))
    }
}

// MARK: - 6. AI Agents

struct AIAgentsMock: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("AI Agents").font(.system(size: 22, weight: .bold)).foregroundStyle(.white)
                    Text("Every project set up for Claude Code, Codex, Cursor and Gemini: their files, MCP servers, local dev servers and token usage.")
                        .font(.system(size: 12)).foregroundStyle(Color(hex: 0x9A9AA5))
                }
                Spacer()
                HStack(spacing: 8) {
                    FileOSPillButton(title: "Add a Project…", symbol: "plus") {}
                    FileOSPillButton(title: "Refresh", symbol: "arrow.clockwise") {}
                }
            }

            HStack(alignment: .top, spacing: 14) {
                // Usage card
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Label("Usage", systemImage: "chart.bar.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                        Spacer()
                        HStack(spacing: 2) {
                            Text("Today").padding(.horizontal, 8).padding(.vertical, 3).foregroundStyle(Color(hex: 0x9A9AA5))
                            Text("Week").padding(.horizontal, 8).padding(.vertical, 3).foregroundStyle(.white).background(Capsule().fill(Color.white.opacity(0.12)))
                            Text("Month").padding(.horizontal, 8).padding(.vertical, 3).foregroundStyle(Color(hex: 0x9A9AA5))
                        }
                        .font(.system(size: 10.5, weight: .medium))
                        .padding(2).background(Capsule().fill(Color.white.opacity(0.06)))
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("9.4M").font(.system(size: 26, weight: .bold, design: .rounded)).foregroundStyle(.white)
                        Text("tokens in the last 7 days · About $41 at API prices").font(.system(size: 11.5)).foregroundStyle(Color(hex: 0x9A9AA5))
                    }
                    HStack(alignment: .bottom, spacing: 10) {
                        bar("Thu", 72, 18)
                        bar("Fri", 84, 24)
                        bar("Sat", 28, 10)
                        bar("Sun", 14, 0)
                        bar("Mon", 64, 22)
                        bar("Tue", 78, 30)
                        bar("Today", 58, 16)
                    }
                    .padding(.top, 6)
                    HStack(spacing: 14) {
                        HStack(spacing: 5) {
                            Circle().fill(Theme.accent).frame(width: 7, height: 7)
                            Text("Claude Code 7.1M").font(.system(size: 10.5, weight: .medium)).foregroundStyle(.white)
                        }
                        HStack(spacing: 5) {
                            Circle().fill(Theme.orange).frame(width: 7, height: 7)
                            Text("Codex 2.3M").font(.system(size: 10.5, weight: .medium)).foregroundStyle(.white)
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0x202026)))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.08)))

                // On localhost card
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label("On localhost", systemImage: "dot.radiowaves.left.and.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                        Text("4 servers").font(.system(size: 11)).foregroundStyle(Color(hex: 0x6E6E7A))
                        Spacer()
                    }
                    srvRow(":3000", "next dev", "dashboard")
                    srvRow(":5173", "vite", "landing-page")
                    srvRow(":8000", "uvicorn", "api-server")
                    srvRow(":6006", "storybook", "ui-kit")
                }
                .padding(16)
                .frame(width: 310)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0x202026)))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.08)))
            }

            SectionHeader(title: "Projects", count: 3)
            HStack(spacing: 12) {
                projCard("dashboard", "~/Code/dashboard · main", ":3000", ["Claude", "Codex"], "4 files · 2 MCP")
                projCard("landing-page", "~/Code/landing-page · main", ":5173", ["Claude"], "3 files · 1 MCP")
                projCard("api-server", "~/Code/api-server · dev", ":8000", ["Claude", "Gemini"], "2 files · 2 MCP")
            }
            Spacer()
        }
        .padding(22)
    }

    private func bar(_ label: String, _ claudeH: CGFloat, _ codexH: CGFloat) -> some View {
        VStack(spacing: 4) {
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.05)).frame(height: 118)
                VStack(spacing: 1.5) {
                    if codexH > 0 { RoundedRectangle(cornerRadius: 3).fill(Theme.orange).frame(height: codexH) }
                    RoundedRectangle(cornerRadius: 3).fill(Theme.accent).frame(height: claudeH)
                }
            }
            Text(label).font(.system(size: 9.5)).foregroundStyle(Color(hex: 0x6E6E7A))
        }
        .frame(maxWidth: .infinity)
    }

    private func srvRow(_ port: String, _ proc: String, _ dir: String) -> some View {
        HStack(spacing: 8) {
            Text(port).font(.system(size: 10.5, weight: .bold, design: .monospaced)).foregroundStyle(Theme.green)
                .padding(.horizontal, 6).padding(.vertical, 2.5).background(RoundedRectangle(cornerRadius: 4).fill(Theme.green.opacity(0.14)))
            VStack(alignment: .leading, spacing: 1) {
                Text(proc).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                Text(dir).font(.system(size: 10)).foregroundStyle(Color(hex: 0x6E6E7A))
            }
            Spacer()
            Image(systemName: "arrow.up.right.square").font(.system(size: 11.5)).foregroundStyle(Color(hex: 0x9A9AA5))
            Image(systemName: "stop.fill").font(.system(size: 9.5)).foregroundStyle(Color(hex: 0x9A9AA5))
        }
        .padding(.horizontal, 9).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.05)))
    }

    private func projCard(_ name: String, _ path: String, _ port: String, _ agents: [String], _ meta: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "folder.fill").foregroundStyle(Theme.accent)
                Text(name).font(.system(size: 13.5, weight: .bold)).foregroundStyle(.white)
                Spacer()
                StatusPill(text: port, color: Theme.green)
            }
            Text(path).font(.system(size: 10.5)).foregroundStyle(Color(hex: 0x6E6E7A))
            HStack(spacing: 5) {
                ForEach(agents, id: \.self) { a in
                    StatusPill(text: a, color: a == "Claude" ? Theme.accent : a == "Codex" ? Theme.orange : Theme.blue)
                }
                Spacer()
                Text(meta).font(.system(size: 10)).foregroundStyle(Color(hex: 0x9A9AA5))
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0x202026)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.08)))
    }
}

// MARK: - 7. Settings & Customization (v1.1)

struct SettingsMock: View {
    let appIcon: NSImage

    var body: some View {
        HStack(spacing: 0) {
            // Left sidebar
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 7) {
                    Circle().fill(Color(hex: 0xFF5F57)).frame(width: 11, height: 11)
                    Circle().fill(Color(hex: 0xFEBC2E)).frame(width: 11, height: 11)
                    Circle().fill(Color(hex: 0x28C840)).frame(width: 11, height: 11)
                    Spacer()
                }
                .padding(.bottom, 10)

                HStack(spacing: 9) {
                    Image(nsImage: appIcon)
                        .resizable()
                        .frame(width: 30, height: 30)
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Finder Plus").font(.system(size: 13.5, weight: .bold)).foregroundStyle(.white)
                        Text("Settings").font(.system(size: 10.5)).foregroundStyle(Color(hex: 0x9A9AA5))
                    }
                }
                .padding(.bottom, 12)

                navRow("General", symbol: "gearshape.fill", tint: Theme.accent, active: false)
                navRow("Appearance", symbol: "paintbrush.fill", tint: Theme.pink, active: true)
                navRow("Window & Tabs", symbol: "macwindow", tint: Theme.blue, active: false)
                navRow("Protection", symbol: "lock.shield.fill", tint: Theme.green, active: false)
                navRow("Shortcuts", symbol: "keyboard.fill", tint: Theme.orange, active: false)
                navRow("Support", symbol: "heart.fill", tint: Theme.red, active: false)

                Spacer()
                Text("v1.6 · macOS")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color(hex: 0x6E6E7A))
            }
            .padding(16)
            .frame(width: 205)
            .background(Color(hex: 0x1C1C21))

            Rectangle().fill(Color.white.opacity(0.08)).frame(width: 1)

            // Right detail pane
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Appearance").font(.system(size: 20, weight: .bold)).foregroundStyle(.white)
                    Text("Theme, accent color, folder icons, icon density, item cards, and live app icon variants.").font(.system(size: 12)).foregroundStyle(Color(hex: 0x9A9AA5))
                }

                // Theme & Accent card
                VStack(spacing: 0) {
                    settingRow("Appearance", detail: "Choose dark, light, or follow macOS") {
                        HStack(spacing: 2) {
                            Text("Dark").padding(.horizontal, 9).padding(.vertical, 4).foregroundStyle(.white).background(RoundedRectangle(cornerRadius: 6).fill(Theme.accent))
                            Text("Light").padding(.horizontal, 9).padding(.vertical, 4).foregroundStyle(Color(hex: 0x9A9AA5))
                            Text("System").padding(.horizontal, 9).padding(.vertical, 4).foregroundStyle(Color(hex: 0x9A9AA5))
                        }
                        .font(.system(size: 11, weight: .medium))
                        .padding(2)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.06)))
                    }
                    Divider().overlay(Color.white.opacity(0.07))
                    settingRow("Accent color", detail: "Highlights active tabs, folders, and buttons") {
                        HStack(spacing: 7) {
                            ForEach([Theme.accent, Theme.blue, Theme.green, Theme.red, Theme.orange, Theme.pink], id: \.self) { c in
                                Circle().fill(c).frame(width: 17, height: 17)
                                    .overlay(Circle().strokeBorder(.white, lineWidth: c == Theme.accent ? 2 : 0))
                            }
                            Circle()
                                .strokeBorder(AngularGradient(colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red], center: .center), lineWidth: 2.5)
                                .frame(width: 17, height: 17)
                        }
                    }
                }
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0x202026)))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.08)))

                // Files & Folders card
                VStack(spacing: 0) {
                    settingRow("Folder icons", detail: "How folders look throughout the app") {
                        HStack(spacing: 2) {
                            Text("Liquid Glass").padding(.horizontal, 9).padding(.vertical, 4).foregroundStyle(.white).background(RoundedRectangle(cornerRadius: 6).fill(Theme.accent))
                            Text("Traditional Finder").padding(.horizontal, 9).padding(.vertical, 4).foregroundStyle(Color(hex: 0x9A9AA5))
                        }
                        .font(.system(size: 11, weight: .medium))
                        .padding(2)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.06)))
                    }
                    Divider().overlay(Color.white.opacity(0.07))
                    settingRow("Icon density", detail: "Seven sizes for files and folders in icon view") {
                        HStack(spacing: 8) {
                            Image(systemName: "square.grid.3x3").font(.system(size: 10)).foregroundStyle(Color(hex: 0x9A9AA5))
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.14)).frame(width: 120, height: 4)
                                Capsule().fill(Theme.accent).frame(width: 68, height: 4)
                                Circle().fill(.white).frame(width: 13, height: 13).offset(x: 62)
                            }
                            Image(systemName: "square.grid.2x2").font(.system(size: 12)).foregroundStyle(Color(hex: 0x9A9AA5))
                        }
                    }
                    Divider().overlay(Color.white.opacity(0.07))
                    settingRow("Item backgrounds", detail: "Draw a card with a border behind each file and folder in icon view") {
                        Capsule().fill(Theme.accent).frame(width: 34, height: 19)
                            .overlay(Circle().fill(.white).frame(width: 15, height: 15).offset(x: 7))
                    }
                }
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0x202026)))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.08)))

                // App Icon gallery card
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("APP ICON").font(.system(size: 10.5, weight: .bold)).foregroundStyle(Color(hex: 0x9A9AA5))
                        Spacer()
                        Text("\(AppIconVariant.allCases.count) live variants").font(.system(size: 11)).foregroundStyle(Color(hex: 0x6E6E7A))
                    }
                    HStack(spacing: 8) {
                        ForEach(AppIconVariant.allCases) { variant in
                            iconCard(variant, selected: variant == .finderPlus)
                        }
                    }
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0x202026)))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.08)))

                Spacer()
            }
            .padding(22)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color(hex: 0x141417))
        }
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
    }

    private func navRow(_ title: String, symbol: String, tint: Color, active: Bool) -> some View {
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 6)
                    .fill(active ? Color.white.opacity(0.22) : tint.opacity(0.18))
                    .frame(width: 22, height: 22)
                Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(active ? .white : tint)
            }
            Text(title).font(.system(size: 12.5, weight: active ? .semibold : .regular)).foregroundStyle(active ? .white : Color(hex: 0xD8D8E0))
            Spacer()
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(active ? Theme.accent : Color.clear))
    }

    private func settingRow<C: View>(_ title: String, detail: String, @ViewBuilder control: () -> C) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                Text(detail).font(.system(size: 11)).foregroundStyle(Color(hex: 0x9A9AA5))
            }
            Spacer()
            control()
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
    }

    private func iconCard(_ variant: AppIconVariant, selected: Bool) -> some View {
        VStack(spacing: 6) {
            Image(nsImage: variant.image(size: 256))
                .resizable()
                .interpolation(.high)
                .frame(width: 70, height: 70)
            Text(variant.title).font(.system(size: 11, weight: selected ? .semibold : .regular)).foregroundStyle(selected ? .white : Color(hex: 0x9A9AA5))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 10).fill(selected ? Theme.accentSoft : Color.white.opacity(0.03)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(selected ? Theme.accent : Color.clear, lineWidth: 1.2))
    }
}

// MARK: - 8. Space Lens

struct SpaceLensMock: View {
    private let rows: [(name: String, size: String, isDir: Bool, selected: Bool, symbol: String, color: Color)] = [
        ("Final_Cut_Pro_Assets.zip", "14.6 GB", false, true, "doc.zipper", Theme.accent),
        ("Travel_Video_2024.mov", "12.0 GB", false, false, "film.fill", Theme.teal),
        ("Photography Portfolio", "11.3 GB", true, false, "folder.fill", Color(hex: 0x5CC4FF)),
        ("Xcode_16.3.xip", "9.8 GB", false, false, "shippingbox.fill", Theme.orange),
        ("ProTools_SoundLibrary.pkg", "4.5 GB", false, false, "shippingbox.fill", Theme.yellow),
        ("LumaFusion_Project.mov", "4.3 GB", false, false, "film.fill", Theme.pink),
        ("Textures_4K_Set", "4.0 GB", true, false, "folder.fill", Color(hex: 0x5CC4FF)),
        ("Podcast_Episode_01.wav", "3.8 GB", false, false, "waveform", Theme.red),
        ("Lightroom_Collection.zip", "3.2 GB", false, false, "doc.zipper", Theme.accent),
        ("Logic_Sample_Pack.zip", "2.7 GB", false, false, "doc.zipper", Theme.accent),
    ]

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x2B0F72), Color(hex: 0x1A0A48), Color(hex: 0x120733)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [Color(hex: 0x8A4DFF).opacity(0.32), .clear],
                           center: .topTrailing, startRadius: 20, endRadius: 560)

            HStack(spacing: 0) {
                // Left panel
                VStack(spacing: 12) {
                    // Volume card
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Macintosh HD").font(.system(size: 13, weight: .semibold))
                            Spacer()
                            Text("695.9 GB of 1 TB used").font(.system(size: 11)).foregroundStyle(.white.opacity(0.7))
                        }
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.14)).frame(height: 6)
                            Capsule().fill(Color.white.opacity(0.9)).frame(width: 196, height: 6)
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.09)))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.white.opacity(0.1)))

                    // Folder entries list
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            Image(systemName: "folder.fill")
                                .font(.system(size: 28))
                                .foregroundStyle(LinearGradient(colors: [Color(hex: 0x7FD6FF), Color(hex: 0x3AA3F2)], startPoint: .top, endPoint: .bottom))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Downloads").font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                                Text("74.6 GB | 46 items").font(.system(size: 11)).foregroundStyle(.white.opacity(0.7))
                            }
                            Spacer()
                        }
                        HStack(spacing: 6) {
                            Text("Select").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
                            Text("1 selected").font(.system(size: 11.5)).foregroundStyle(Theme.accent)
                            Spacer()
                        }
                        Divider().overlay(Color.white.opacity(0.1))

                        VStack(spacing: 3) {
                            ForEach(rows, id: \.name) { row in
                                HStack(spacing: 9) {
                                    Image(systemName: row.selected ? "checkmark.square.fill" : "square")
                                        .font(.system(size: 13.5))
                                        .foregroundStyle(row.selected ? Color(hex: 0xFF4FB8) : Color.white.opacity(0.5))
                                    Image(systemName: row.symbol)
                                        .font(.system(size: 14))
                                        .foregroundStyle(row.color)
                                        .frame(width: 20)
                                    Text(row.name)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(.white.opacity(0.95))
                                        .lineLimit(1)
                                    Spacer(minLength: 4)
                                    Text(row.size)
                                        .font(.system(size: 11))
                                        .foregroundStyle(.white.opacity(0.65))
                                }
                                .padding(.horizontal, 6)
                                .padding(.vertical, 5)
                                .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(row.selected ? 0.08 : 0)))
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(14)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.09)))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.white.opacity(0.1)))
                }
                .padding(14)
                .frame(width: 318)

                // Right panel: breadcrumbs + bubble map + bottom bar
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        navBtn("chevron.left", enabled: true)
                        navBtn("chevron.right", enabled: false)
                        navBtn("chevron.up", enabled: true)
                        HStack(spacing: 4) {
                            crumb("Macintosh HD", bold: false)
                            Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold)).foregroundStyle(.white.opacity(0.45))
                            crumb("Users", bold: false)
                            Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold)).foregroundStyle(.white.opacity(0.45))
                            crumb("kristof", bold: false)
                            Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold)).foregroundStyle(.white.opacity(0.45))
                            crumb("Downloads", bold: true)
                        }
                        Spacer()
                        Label("Scan", systemImage: "scope")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.9))
                        navBtn("arrow.clockwise", enabled: true)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)

                    ZStack {
                        bubble("Final_Cut_Pro_Assets.zip", "14.6 GB", "doc.zipper", Theme.accent, diameter: 204, selected: true)
                            .position(x: 385, y: 185)
                        bubble("Travel_Video_2024.mov", "12.0 GB", "film.fill", Theme.teal, diameter: 184, selected: false)
                            .position(x: 205, y: 310)
                        bubble("Photography Portfolio", "11.3 GB", "folder.fill", Color(hex: 0x5CC4FF), diameter: 178, selected: false)
                            .position(x: 385, y: 385)
                        bubble("Xcode_16.3.xip", "9.8 GB", "shippingbox.fill", Theme.orange, diameter: 164, selected: false)
                            .position(x: 205, y: 130)
                        bubble("ProTools_SoundLibrary.pkg", "4.5 GB", "shippingbox.fill", Theme.yellow, diameter: 112, selected: false)
                            .position(x: 545, y: 290)
                        bubble("LumaFusion_Project.mov", "4.3 GB", "film.fill", Theme.pink, diameter: 108, selected: false)
                            .position(x: 540, y: 172)
                        bubble("Textures_4K_Set", "4.0 GB", "folder.fill", Color(hex: 0x5CC4FF), diameter: 104, selected: false)
                            .position(x: 280, y: 485)
                        bubble("Other items", "2.4 GB", nil, .white, diameter: 86, selected: false)
                            .position(x: 515, y: 78)
                        bubble("Podcast.wav", "3.8 GB", "waveform", Theme.red, diameter: 74, selected: false)
                            .position(x: 92, y: 235)
                        bubble("Lightroom.zip", "3.2 GB", "doc.zipper", Theme.accent, diameter: 66, selected: false)
                            .position(x: 92, y: 320)
                        bubble("Logic.zip", "2.7 GB", "doc.zipper", Theme.accent, diameter: 60, selected: false)
                            .position(x: 118, y: 392)
                        bubble("Notes", "1.9 GB", "folder.fill", Color(hex: 0x5CC4FF), diameter: 54, selected: false)
                            .position(x: 172, y: 446)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    HStack(spacing: 12) {
                        Spacer()
                        Text("1 Item Selected").font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.9))
                        Text("|").foregroundStyle(.white.opacity(0.35))
                        Text("14.6 GB").font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.9))
                        Text("Review and Remove")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 9)
                            .background(Capsule().fill(LinearGradient(colors: [Color(hex: 0xFF4FB8), Color(hex: 0xD6288F)], startPoint: .top, endPoint: .bottom)))
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 14)
                }
            }
        }
    }

    private func navBtn(_ symbol: String, enabled: Bool) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white.opacity(enabled ? 0.95 : 0.35))
            .frame(width: 28, height: 26)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(enabled ? 0.14 : 0.06)))
    }

    private func crumb(_ title: String, bold: Bool) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "folder.fill").font(.system(size: 10)).foregroundStyle(Color(hex: 0x5CC4FF))
            Text(title).font(.system(size: 11.5, weight: bold ? .semibold : .regular)).foregroundStyle(.white.opacity(bold ? 1 : 0.8))
        }
    }

    private func bubble(_ title: String, _ size: String, _ symbol: String?, _ color: Color, diameter: CGFloat, selected: Bool) -> some View {
        ZStack {
            Circle().fill(
                RadialGradient(
                    colors: [Color.white.opacity(0.28), Color(hex: 0x9366FF).opacity(0.30), Color(hex: 0x4A2AB8).opacity(0.42)],
                    center: .topLeading, startRadius: 2, endRadius: diameter
                )
            )
            Circle().strokeBorder(
                LinearGradient(colors: [Color.white.opacity(0.6), Color.white.opacity(0.08)],
                               startPoint: .topLeading, endPoint: .bottomTrailing),
                lineWidth: 1.2
            )
            if selected {
                Circle().strokeBorder(Color(hex: 0xFF4FB8), lineWidth: 3.5)
                Circle().fill(Color(hex: 0xFF4FB8).opacity(0.12))
            }
            VStack(spacing: 4) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: min(diameter * 0.28, 44)))
                        .foregroundStyle(color)
                }
                if diameter > 95 {
                    Text(title)
                        .font(.system(size: min(12.5, max(9.5, diameter * 0.07)), weight: .semibold))
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                }
                if diameter > 65 || symbol == nil {
                    Text(size)
                        .font(.system(size: min(12, max(9, diameter * 0.075)), weight: .medium))
                        .foregroundStyle(.white.opacity(0.85))
                }
            }
            .foregroundStyle(.white)
            .padding(diameter * 0.12)
        }
        .frame(width: diameter, height: diameter)
    }
}


// MARK: - 9. Synchronization

struct SyncMock: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Synchronization").font(.system(size: 22, weight: .bold)).foregroundStyle(.white)
                    Text("Copy new and changed files from one folder to another with one click. Changed files replace older copies; nothing is deleted from the target.")
                        .font(.system(size: 12)).foregroundStyle(Color(hex: 0x9A9AA5))
                }
                Spacer()
                HStack(spacing: 8) {
                    FileOSPillButton(title: "Add Widget to Home", symbol: "square.grid.2x2") {}
                    FileOSPillButton(title: "New Sync", symbol: "plus", prominent: true) {}
                }
            }

            syncCard(
                name: "Projects Backup",
                status: "18 files copied · 4m ago",
                sourceName: "Projektek",
                sourcePath: "~/Code/Projektek",
                targetName: "Backups",
                targetPath: "/Volumes/Samsung X5 SSD/Backups",
                options: "Skips .git, node_modules, .build · Keeps newer files in target"
            )
            syncCard(
                name: "Photos Archive",
                status: "Up to date · Yesterday",
                sourceName: "Camera Imports",
                sourcePath: "~/Pictures/Camera Imports",
                targetName: "Photos",
                targetPath: "/Volumes/NAS-Home/Photos",
                options: "Contents only · Keeps newer files in target"
            )
            syncCard(
                name: "Client Deliverables",
                status: "3 files copied · 2 days ago",
                sourceName: "Exports",
                sourcePath: "~/Documents/Brand-2026/Exports",
                targetName: "Shared",
                targetPath: "~/Library/Mobile Documents/iCloud Drive/Shared",
                options: "Skips .DS_Store, *.tmp · Contents only"
            )
            Spacer()
        }
        .padding(22)
    }

    private func syncCard(name: String, status: String, sourceName: String, sourcePath: String, targetName: String, targetPath: String, options: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(name).font(.system(size: 14.5, weight: .semibold)).foregroundStyle(.white)
                    Text(status).font(.system(size: 11.5)).foregroundStyle(Color(hex: 0x9A9AA5))
                }
                Spacer()
                FileOSPillButton(title: "Edit", symbol: "slider.horizontal.3") {}
                FileOSPillButton(title: "Delete", symbol: "trash") {}
                FileOSPillButton(title: "Sync Now", symbol: "arrow.triangle.2.circlepath", prominent: true) {}
            }
            HStack(spacing: 10) {
                folderBox("SOURCE", sourceName, sourcePath)
                Image(systemName: "arrow.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color(hex: 0x6E6E7A))
                folderBox("TARGET", targetName, targetPath)
            }
            Text(options).font(.system(size: 11)).foregroundStyle(Color(hex: 0x6E6E7A))
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0x202026)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.08)))
    }

    private func folderBox(_ label: String, _ name: String, _ path: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "folder.fill").font(.system(size: 16)).foregroundStyle(Theme.accent)
            VStack(alignment: .leading, spacing: 1) {
                Text(label).font(.system(size: 9, weight: .bold)).foregroundStyle(Color(hex: 0x6E6E7A))
                Text(name).font(.system(size: 12.5, weight: .medium)).foregroundStyle(.white)
                Text(path).font(.system(size: 10.5)).foregroundStyle(Color(hex: 0x6E6E7A)).lineLimit(1)
            }
            Spacer()
        }
        .padding(10)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.white.opacity(0.07)))
    }
}

// MARK: - 10. Memories Collections

struct MemoriesMock: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Hero banner
            ZStack(alignment: .bottomLeading) {
                LinearGradient(
                    colors: [Color(hex: 0x3D1F5E), Color(hex: 0x8F3A68), Color(hex: 0xD9785F)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
                RadialGradient(colors: [Color(hex: 0xFFD2A6).opacity(0.45), .clear], center: .init(x: 0.78, y: 0.25), startRadius: 10, endRadius: 340)
                LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .center, endPoint: .bottom)

                HStack(alignment: .bottom, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Japan Trip 2026").font(.system(size: 27, weight: .bold)).foregroundStyle(.white)
                        Text("Kyoto & Tokyo · Apr 2026 – May 2026 · 84 photos · 6 videos · 2 other files")
                            .font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.88))
                    }
                    Spacer()
                    heroBtn("Play", "play.fill", prominent: true)
                    heroBtn("Details", "pencil", prominent: false)
                    heroBtn("Add", "plus", prominent: false)
                }
                .padding(18)
            }
            .frame(height: 186)
            .clipShape(RoundedRectangle(cornerRadius: 14))

            // Story card
            Text("Two weeks between Kyoto’s temples, Arashiyama bamboo groves, and late-night ramen in Shinjuku. Originals stay untouched on disk.")
                .font(.system(size: 12.5)).foregroundStyle(Color(hex: 0xD8D8E0))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(13)
                .background(RoundedRectangle(cornerRadius: 11).fill(Color(hex: 0x202026)))
                .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(Color.white.opacity(0.08)))

            // Filter chips
            HStack(spacing: 8) {
                Chip(label: "All", count: 92, active: true)
                Chip(label: "Photos", count: 84, symbol: "photo")
                Chip(label: "Videos", count: 6, symbol: "film")
                Chip(label: "Other", count: 2, symbol: "doc")
                Spacer()
            }

            SectionHeader(title: "May 2026", count: 38)
            HStack(spacing: 10) {
                photoTile([Color(hex: 0x2B4A6F), Color(hex: 0x16253A)], symbol: "tram.fill", label: "Shinkansen", video: false, selected: true)
                photoTile([Color(hex: 0x6F2B4A), Color(hex: 0x2A1424)], symbol: "camera.macro", label: "Fushimi Inari", video: true, selected: false)
                photoTile([Color(hex: 0x1E5142), Color(hex: 0x0F2B23)], symbol: "leaf.fill", label: "Arashiyama", video: false, selected: false)
                photoTile([Color(hex: 0x5B3A70), Color(hex: 0x231736)], symbol: "sparkles", label: "Shibuya Night", video: true, selected: false)
                photoTile([Color(hex: 0x7A4B2A), Color(hex: 0x331E12)], symbol: "sun.horizon.fill", label: "Mt. Fuji", video: false, selected: false)
            }

            SectionHeader(title: "April 2026", count: 54)
            HStack(spacing: 10) {
                photoTile([Color(hex: 0x8F4C6E), Color(hex: 0x452035)], symbol: "wind", label: "Sakura Park", video: false, selected: false)
                photoTile([Color(hex: 0x2D4B5A), Color(hex: 0x142630)], symbol: "building.2.fill", label: "Tokyo Tower", video: false, selected: false)
                photoTile([Color(hex: 0x4A5A2D), Color(hex: 0x202A14)], symbol: "cup.and.saucer.fill", label: "Uji Matcha", video: false, selected: false)
                photoTile([Color(hex: 0x262632), Color(hex: 0x1A1A22)], symbol: "doc.richtext.fill", label: "JR-Pass.pdf", video: false, selected: false)
                photoTile([Color(hex: 0x3A4F7A), Color(hex: 0x1B263B)], symbol: "water.waves", label: "Kamakura", video: true, selected: false)
            }
            Spacer()
        }
        .padding(20)
    }

    private func heroBtn(_ title: String, _ symbol: String, prominent: Bool) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 11, weight: .semibold))
            Text(title).font(.system(size: 12, weight: .semibold))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 8).fill(prominent ? Theme.accent : Color.white.opacity(0.16)))
    }

    private func photoTile(_ colors: [Color], symbol: String, label: String, video: Bool, selected: Bool) -> some View {
        ZStack(alignment: .bottomLeading) {
            RoundedRectangle(cornerRadius: 10)
                .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(height: 118)
                .overlay(Image(systemName: symbol).font(.system(size: 28)).foregroundStyle(.white.opacity(0.32)))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(selected ? Theme.accent : Color.white.opacity(0.08), lineWidth: selected ? 2.5 : 1))
            HStack(spacing: 5) {
                if video {
                    Image(systemName: "play.circle.fill").font(.system(size: 15)).foregroundStyle(.white)
                }
                Text(label).font(.system(size: 10.5, weight: .medium)).foregroundStyle(.white.opacity(0.9)).lineLimit(1)
            }
            .padding(8)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - 11. All Tags Overview

struct AllTagsMock: View {
    private let tags: [(name: String, color: Color, inSidebar: Bool)] = [
        ("Important", Color(hex: 0xFF453A), true),
        ("Work", Color(hex: 0x0A84FF), true),
        ("Personal", Color(hex: 0x30D158), true),
        ("Invoices", Color(hex: 0xFF9F0A), true),
        ("Design", Color(hex: 0xBF5AF2), true),
        ("Photography", Color(hex: 0xFF375F), true),
        ("Archive", Color(hex: 0x8E8E93), false),
        ("Tax 2026", Color(hex: 0xFFD60A), true),
        ("Contracts", Color(hex: 0x64D2FF), false),
        ("Read Later", Color(hex: 0x5E5CE6), false),
        ("Press Kit", Color(hex: 0x30D158), true),
        ("Receipts", Color(hex: 0xFF9F0A), false),
    ]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "tag.fill").font(.system(size: 22)).foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 3) {
                    Text("All Tags").font(.system(size: 23, weight: .bold)).foregroundStyle(.white)
                    Text("12 tags on this Mac").font(.system(size: 12)).foregroundStyle(Color(hex: 0x9A9AA5))
                }
                Spacer()
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(Color(hex: 0x6E6E7A))
                    Text("Filter tags").font(.system(size: 12)).foregroundStyle(Color(hex: 0x6E6E7A))
                    Spacer()
                }
                .padding(.horizontal, 10).frame(width: 170, height: 28)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color(hex: 0x202026)))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.white.opacity(0.09)))

                FileOSPillButton(title: "New Tag", symbol: "plus", prominent: true) {}
            }
            .padding(20)

            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(tags, id: \.name) { tag in
                    HStack(spacing: 10) {
                        Circle().fill(tag.color).frame(width: 15, height: 15)
                        Text(tag.name).font(.system(size: 13, weight: .medium)).foregroundStyle(.white)
                        Spacer()
                        Image(systemName: tag.inSidebar ? "sidebar.left" : "eye.slash")
                            .font(.system(size: 12))
                            .foregroundStyle(tag.inSidebar ? Theme.accent : Color(hex: 0x6E6E7A))
                    }
                    .padding(.horizontal, 14).padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 11).fill(Color(hex: 0x202026)))
                    .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(Color.white.opacity(0.08)))
                }
            }
            .padding(20)
            Spacer()
        }
    }
}

// MARK: - 12. Batch Rename, Convert Images & Reduce File Size

struct FileToolsMock: View {
    private let previewRows: [(old: String, new: String)] = [
        ("IMG_4821.HEIC", "Kyoto-2026 001.HEIC"),
        ("IMG_4821.MOV", "Kyoto-2026 001.MOV"),
        ("IMG_4822.HEIC", "Kyoto-2026 002.HEIC"),
        ("IMG_4825.DNG", "Kyoto-2026 003.DNG"),
        ("IMG_4829.HEIC", "Kyoto-2026 004.HEIC"),
        ("IMG_4834.JPG", "Kyoto-2026 005.JPG"),
    ]

    var body: some View {
        ZStack {
            BrowserMock()
                .opacity(0.32)
                .blur(radius: 2)

            Color.black.opacity(0.38)

            HStack(spacing: 16) {
                // Main Batch Rename Sheet
                VStack(alignment: .leading, spacing: 13) {
                    Text("Rename 6 Items").font(.system(size: 16, weight: .bold)).foregroundStyle(.white)

                    HStack(spacing: 2) {
                        Text("Name and number").frame(maxWidth: .infinity).padding(.vertical, 5)
                            .foregroundStyle(.white).background(RoundedRectangle(cornerRadius: 6).fill(Theme.accent))
                        Text("Find and replace").frame(maxWidth: .infinity).padding(.vertical, 5)
                            .foregroundStyle(Color(hex: 0x9A9AA5))
                    }
                    .font(.system(size: 11.5, weight: .medium))
                    .padding(2)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.06)))

                    HStack {
                        Text("Kyoto-2026").font(.system(size: 12.5)).foregroundStyle(.white)
                        Spacer()
                    }
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Color(hex: 0x16161B)))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.accent.opacity(0.75)))

                    HStack(spacing: 12) {
                        HStack(spacing: 5) {
                            Text("Start at").foregroundStyle(Color(hex: 0x9A9AA5))
                            Text("1").foregroundStyle(.white).padding(.horizontal, 10).padding(.vertical, 3)
                                .background(RoundedRectangle(cornerRadius: 5).fill(Color(hex: 0x16161B)))
                        }
                        HStack(spacing: 5) {
                            Text("Digits: 3").foregroundStyle(.white)
                        }
                        Spacer()
                        HStack(spacing: 5) {
                            Text("Order").foregroundStyle(Color(hex: 0x9A9AA5))
                            Text("Date taken").foregroundStyle(.white).padding(.horizontal, 8).padding(.vertical, 3)
                                .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.08)))
                        }
                    }
                    .font(.system(size: 11.5))

                    Text("Files with the same name, such as the photo and video of a Live Photo, share a number.")
                        .font(.system(size: 10.5)).foregroundStyle(Color(hex: 0x9A9AA5))

                    VStack(spacing: 0) {
                        ForEach(previewRows, id: \.old) { row in
                            HStack(spacing: 8) {
                                Text(row.old).foregroundStyle(Color(hex: 0x9A9AA5)).frame(maxWidth: .infinity, alignment: .leading)
                                Image(systemName: "arrow.right").font(.system(size: 9)).foregroundStyle(Color(hex: 0x6E6E7A))
                                Text(row.new).foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .font(.system(size: 11.5))
                            .padding(.horizontal, 10).padding(.vertical, 6)
                        }
                    }
                    .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(0.04)))
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.white.opacity(0.08)))

                    HStack {
                        Spacer()
                        Text("Cancel").font(.system(size: 12, weight: .medium)).foregroundStyle(Color(hex: 0xD8D8E0))
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.08)))
                        Text("Rename").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 14).padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 7).fill(Theme.accent))
                    }
                }
                .padding(20)
                .frame(width: 480)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color(hex: 0x1E1E24)))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.white.opacity(0.14)))
                .shadow(color: .black.opacity(0.45), radius: 24, y: 12)

                // Companion cards for Convert Images & Reduce File Size
                VStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Convert Images", systemImage: "photo.on.rectangle").font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                        Text("HEIC, RAW/DNG, TIFF, WebP → JPG, PNG or HEIC").font(.system(size: 11)).foregroundStyle(Color(hex: 0x9A9AA5))
                        HStack(spacing: 2) {
                            Text("JPG").frame(maxWidth: .infinity).padding(.vertical, 4).foregroundStyle(.white).background(RoundedRectangle(cornerRadius: 5).fill(Theme.accent))
                            Text("PNG").frame(maxWidth: .infinity).padding(.vertical, 4).foregroundStyle(Color(hex: 0x9A9AA5))
                            Text("HEIC").frame(maxWidth: .infinity).padding(.vertical, 4).foregroundStyle(Color(hex: 0x9A9AA5))
                        }
                        .font(.system(size: 11, weight: .semibold)).padding(2)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.06)))
                        Text("Keeps orientation, color profile, date & location. Lossless .jpeg → .jpg copy.").font(.system(size: 10.5)).foregroundStyle(Color(hex: 0x9A9AA5))
                    }
                    .padding(16)
                    .frame(width: 280, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color(hex: 0x1E1E24)))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.white.opacity(0.14)))

                    VStack(alignment: .leading, spacing: 10) {
                        Label("Reduce File Size", systemImage: "arrow.down.right.and.arrow.up.left").font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                        Text("Target max size per photo & shrink embedded PDF images locally").font(.system(size: 11)).foregroundStyle(Color(hex: 0x9A9AA5))
                        HStack(spacing: 4) {
                            ForEach(["100 KB", "250 KB", "500 KB", "1 MB", "2 MB"], id: \.self) { label in
                                Text(label).font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(label == "500 KB" ? .white : Color(hex: 0x9A9AA5))
                                    .padding(.horizontal, 6).padding(.vertical, 4)
                                    .background(RoundedRectangle(cornerRadius: 5).fill(label == "500 KB" ? Theme.accent : Color.white.opacity(0.06)))
                            }
                        }
                        Text("Optional Move originals to Trash · 100% on-Mac with Undo.").font(.system(size: 10.5)).foregroundStyle(Color(hex: 0x9A9AA5))
                    }
                    .padding(16)
                    .frame(width: 280, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color(hex: 0x1E1E24)))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.white.opacity(0.14)))
                }
            }
        }
    }
}

// MARK: - 13. Space Lens Sunburst Chart

struct SpaceLensSunburstMock: View {
    private struct Arc: Identifiable {
        let id = UUID()
        let ring: Int
        let start: Double
        let end: Double
        let color: Color
    }

    private let arcs: [Arc] = [
        // Ring 0
        Arc(ring: 0, start: 0.00, end: 0.29, color: Color(hex: 0x7C5CFF)),
        Arc(ring: 0, start: 0.29, end: 0.51, color: Color(hex: 0x2DD4BF)),
        Arc(ring: 0, start: 0.51, end: 0.70, color: Color(hex: 0x38BDF8)),
        Arc(ring: 0, start: 0.70, end: 0.86, color: Color(hex: 0xFB923C)),
        Arc(ring: 0, start: 0.86, end: 0.95, color: Color(hex: 0xF472B6)),
        Arc(ring: 0, start: 0.95, end: 1.00, color: Color(hex: 0x94A3B8)),
        // Ring 1
        Arc(ring: 1, start: 0.00, end: 0.16, color: Color(hex: 0x7C5CFF).opacity(0.75)),
        Arc(ring: 1, start: 0.16, end: 0.26, color: Color(hex: 0x7C5CFF).opacity(0.55)),
        Arc(ring: 1, start: 0.29, end: 0.43, color: Color(hex: 0x2DD4BF).opacity(0.75)),
        Arc(ring: 1, start: 0.43, end: 0.50, color: Color(hex: 0x2DD4BF).opacity(0.55)),
        Arc(ring: 1, start: 0.51, end: 0.63, color: Color(hex: 0x38BDF8).opacity(0.75)),
        Arc(ring: 1, start: 0.63, end: 0.69, color: Color(hex: 0x38BDF8).opacity(0.55)),
        Arc(ring: 1, start: 0.70, end: 0.82, color: Color(hex: 0xFB923C).opacity(0.75)),
        Arc(ring: 1, start: 0.86, end: 0.94, color: Color(hex: 0xF472B6).opacity(0.72)),
        // Ring 2
        Arc(ring: 2, start: 0.00, end: 0.09, color: Color(hex: 0x7C5CFF).opacity(0.45)),
        Arc(ring: 2, start: 0.09, end: 0.15, color: Color(hex: 0x7C5CFF).opacity(0.32)),
        Arc(ring: 2, start: 0.29, end: 0.39, color: Color(hex: 0x2DD4BF).opacity(0.45)),
        Arc(ring: 2, start: 0.51, end: 0.59, color: Color(hex: 0x38BDF8).opacity(0.45)),
        Arc(ring: 2, start: 0.70, end: 0.78, color: Color(hex: 0xFB923C).opacity(0.45)),
    ]

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x2B0F72), Color(hex: 0x1A0A48), Color(hex: 0x120733)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [Color(hex: 0x8A4DFF).opacity(0.30), .clear],
                           center: .topTrailing, startRadius: 20, endRadius: 560)

            HStack(spacing: 0) {
                // Left summary column
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Macintosh HD").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                            Spacer()
                            Text("695.9 GB / 1 TB").font(.system(size: 11)).foregroundStyle(.white.opacity(0.7))
                        }
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.14)).frame(height: 6)
                            Capsule().fill(Color.white.opacity(0.9)).frame(width: 185, height: 6)
                        }
                    }
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.09)))

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Projects").font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                        Text("142.8 GB · 3 levels shown").font(.system(size: 11)).foregroundStyle(.white.opacity(0.7))
                        Divider().overlay(Color.white.opacity(0.12))
                        legendRow("Video Edits", "41.4 GB", Color(hex: 0x7C5CFF))
                        legendRow("Xcode Archives", "31.4 GB", Color(hex: 0x2DD4BF))
                        legendRow("Photography", "27.1 GB", Color(hex: 0x38BDF8))
                        legendRow("Docker & Models", "22.8 GB", Color(hex: 0xFB923C))
                        legendRow("Audio Stems", "12.9 GB", Color(hex: 0xF472B6))
                        legendRow("Other items", "7.2 GB", Color(hex: 0x94A3B8))
                        Spacer()
                    }
                    .padding(14)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.09)))
                }
                .padding(14)
                .frame(width: 300)

                // Right sunburst canvas
                VStack(spacing: 0) {
                    HStack {
                        Text("Macintosh HD › Users › kristof › Projects")
                            .font(.system(size: 11.5, weight: .medium)).foregroundStyle(.white.opacity(0.85))
                        Spacer()
                        HStack(spacing: 2) {
                            Text("Bubbles").padding(.horizontal, 9).padding(.vertical, 4).foregroundStyle(.white.opacity(0.65))
                            Text("Sunburst").padding(.horizontal, 9).padding(.vertical, 4).foregroundStyle(.white)
                                .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.18)))
                        }
                        .font(.system(size: 11, weight: .semibold)).padding(2)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.08)))
                    }
                    .padding(.horizontal, 18).padding(.vertical, 12)

                    ZStack {
                        Canvas { ctx, size in
                            let center = CGPoint(x: size.width / 2, y: size.height / 2)
                            let outer = min(size.width, size.height) / 2 - 22
                            let hole = outer * 0.28
                            let width = (outer - hole) / 3
                            for arc in arcs {
                                let rIn = hole + CGFloat(arc.ring) * width + 2
                                let rOut = hole + CGFloat(arc.ring + 1) * width - 2
                                let start = Angle(radians: arc.start * 2 * .pi - .pi / 2 + 0.01)
                                let end = Angle(radians: arc.end * 2 * .pi - .pi / 2 - 0.01)
                                var p = Path()
                                p.addArc(center: center, radius: rOut, startAngle: start, endAngle: end, clockwise: false)
                                p.addArc(center: center, radius: rIn, startAngle: end, endAngle: start, clockwise: true)
                                p.closeSubpath()
                                ctx.fill(p, with: .color(arc.color))
                                ctx.stroke(p, with: .color(.white.opacity(0.22)), lineWidth: 1)
                            }
                        }

                        VStack(spacing: 3) {
                            Text("Projects").font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                            Text("142.8 GB").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white.opacity(0.75))
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(10)
                }
            }
        }
    }

    private func legendRow(_ name: String, _ size: String, _ color: Color) -> some View {
        HStack(spacing: 8) {
            Circle().fill(color).frame(width: 9, height: 9)
            Text(name).font(.system(size: 12)).foregroundStyle(.white.opacity(0.92))
            Spacer()
            Text(size).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.68))
        }
        .padding(.vertical, 3)
    }
}


// MARK: - 14. Tree View (⌘5)

struct TreeViewMock: View {
    private struct TreeRow: Identifiable {
        let id = UUID()
        let depth: Int
        let name: String
        let kind: String
        let size: String
        let modified: String
        let isFolder: Bool
        let expanded: Bool
        let selected: Bool
        let symbol: String
        let color: Color
    }

    private let rows: [TreeRow] = [
        TreeRow(depth: 0, name: "Sources", kind: "Folder", size: "58 items", modified: "Today, 11:32", isFolder: true, expanded: true, selected: false, symbol: "folder.fill", color: Theme.accent),
        TreeRow(depth: 1, name: "FileTree.swift", kind: "Swift Source", size: "14.2 KB", modified: "Today, 11:20", isFolder: false, expanded: false, selected: true, symbol: "swift", color: Theme.orange),
        TreeRow(depth: 1, name: "HomeWidgets.swift", kind: "Swift Source", size: "28.6 KB", modified: "Today, 10:45", isFolder: false, expanded: false, selected: false, symbol: "swift", color: Theme.orange),
        TreeRow(depth: 1, name: "BrowserView.swift", kind: "Swift Source", size: "81.4 KB", modified: "Yesterday", isFolder: false, expanded: false, selected: false, symbol: "swift", color: Theme.orange),
        TreeRow(depth: 1, name: "SyncEngine.swift", kind: "Swift Source", size: "11.8 KB", modified: "Yesterday", isFolder: false, expanded: false, selected: false, symbol: "swift", color: Theme.orange),
        TreeRow(depth: 0, name: "Resources", kind: "Folder", size: "11 items", modified: "Yesterday", isFolder: true, expanded: true, selected: false, symbol: "folder.fill", color: Theme.accent),
        TreeRow(depth: 1, name: "Info.plist", kind: "Property List", size: "1.9 KB", modified: "Yesterday", isFolder: false, expanded: false, selected: false, symbol: "doc.text.fill", color: Theme.blue),
        TreeRow(depth: 1, name: "de.lproj", kind: "Folder", size: "1 item", modified: "Yesterday", isFolder: true, expanded: false, selected: false, symbol: "folder.fill", color: Theme.accent),
        TreeRow(depth: 1, name: "hu.lproj", kind: "Folder", size: "1 item", modified: "Yesterday", isFolder: true, expanded: false, selected: false, symbol: "folder.fill", color: Theme.accent),
        TreeRow(depth: 0, name: "docs", kind: "Folder", size: "2 items", modified: "Today, 09:07", isFolder: true, expanded: true, selected: false, symbol: "folder.fill", color: Theme.accent),
        TreeRow(depth: 1, name: "index.html", kind: "HTML Document", size: "27.6 KB", modified: "Today, 09:07", isFolder: false, expanded: false, selected: false, symbol: "chevron.left.forwardslash.chevron.right", color: Theme.teal),
        TreeRow(depth: 1, name: "assets", kind: "Folder", size: "14 items", modified: "Today, 09:07", isFolder: true, expanded: false, selected: false, symbol: "folder.fill", color: Theme.accent),
        TreeRow(depth: 0, name: "Scripts", kind: "Folder", size: "6 items", modified: "Yesterday", isFolder: true, expanded: false, selected: false, symbol: "folder.fill", color: Theme.accent),
        TreeRow(depth: 0, name: "build.sh", kind: "Shell Script", size: "1.8 KB", modified: "Yesterday", isFolder: false, expanded: false, selected: false, symbol: "terminal.fill", color: Theme.green),
        TreeRow(depth: 0, name: "README.md", kind: "Markdown", size: "21.4 KB", modified: "Yesterday", isFolder: false, expanded: false, selected: false, symbol: "doc.richtext.fill", color: Theme.blue),
    ]

    var body: some View {
        VStack(spacing: 0) {
            // View mode bar highlighting Tree (⌘5)
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "square.grid.2x2").foregroundStyle(Color(hex: 0x9A9AA5))
                    Image(systemName: "list.bullet").foregroundStyle(Color(hex: 0x9A9AA5))
                    Image(systemName: "rectangle.split.1x2").foregroundStyle(Color(hex: 0x9A9AA5))
                    Image(systemName: "rectangle.split.3x1").foregroundStyle(Color(hex: 0x9A9AA5))
                    Image(systemName: "list.bullet.indent").foregroundStyle(Theme.accent).padding(4)
                        .background(RoundedRectangle(cornerRadius: 5).fill(Theme.accentSoft))
                }
                .font(.system(size: 11))
                .padding(.horizontal, 6).padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.05)))

                StatusPill(text: "Tree View · ⌘5", color: Theme.accent, symbol: "list.bullet.indent")

                Spacer()

                Text("→ expand · ← collapse · Space peek")
                    .font(.system(size: 11))
                    .foregroundStyle(Color(hex: 0x6E6E7A))
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(Color(hex: 0x1C1C21).opacity(0.65))

            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

            // Column headers
            HStack(spacing: 8) {
                Text("Name").frame(maxWidth: .infinity, alignment: .leading)
                Text("Kind").frame(width: 120, alignment: .leading)
                Text("Size").frame(width: 85, alignment: .trailing)
                Text("Date Modified").frame(width: 110, alignment: .trailing)
            }
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(Color(hex: 0x6E6E7A))
            .padding(.horizontal, 16).padding(.vertical, 7)
            .background(Color(hex: 0x18181D))

            Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1)

            VStack(spacing: 2) {
                ForEach(rows) { row in
                    HStack(spacing: 8) {
                        HStack(spacing: 6) {
                            Spacer().frame(width: CGFloat(row.depth) * 20)
                            if row.isFolder {
                                Image(systemName: row.expanded ? "chevron.down" : "chevron.right")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(Color(hex: 0x9A9AA5))
                                    .frame(width: 12)
                            } else {
                                Spacer().frame(width: 12)
                            }
                            Image(systemName: row.symbol)
                                .font(.system(size: 13))
                                .foregroundStyle(row.selected ? .white : row.color)
                                .frame(width: 18)
                            Text(row.name)
                                .font(.system(size: 12.5, weight: row.isFolder || row.selected ? .semibold : .regular))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        Text(row.kind).font(.system(size: 11)).foregroundStyle(row.selected ? .white.opacity(0.85) : Color(hex: 0x9A9AA5)).frame(width: 120, alignment: .leading)
                        Text(row.size).font(.system(size: 11)).foregroundStyle(row.selected ? .white.opacity(0.85) : Color(hex: 0x9A9AA5)).frame(width: 85, alignment: .trailing)
                        Text(row.modified).font(.system(size: 11)).foregroundStyle(row.selected ? .white.opacity(0.8) : Color(hex: 0x6E6E7A)).frame(width: 110, alignment: .trailing)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 6.5)
                    .background(RoundedRectangle(cornerRadius: 7).fill(row.selected ? Theme.accent.opacity(0.85) : Color.clear))
                }
            }
            .padding(.horizontal, 6).padding(.vertical, 6)

            Spacer()

            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
            HStack {
                Text("Macintosh HD › Projects › Finder-Plus").font(.system(size: 11)).foregroundStyle(Color(hex: 0x9A9AA5))
                Spacer()
                Text("15 visible · 1 selected (14.2 KB)").font(.system(size: 11)).foregroundStyle(Color(hex: 0x9A9AA5))
            }
            .padding(.horizontal, 14).padding(.vertical, 6)
            .background(Color(hex: 0x1C1C21).opacity(0.55))
        }
    }
}

// MARK: - 15. Workspaces

struct WorkspacesMock: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Cover banner
            ZStack(alignment: .bottomLeading) {
                LinearGradient(colors: [Color(hex: 0x1F1E4D), Color(hex: 0x3D2E8C), Color(hex: 0x1C3B57)], startPoint: .topLeading, endPoint: .bottomTrailing)
                RadialGradient(colors: [Theme.accent.opacity(0.5), .clear], center: .topTrailing, startRadius: 10, endRadius: 360)
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("WORKSPACE").font(.system(size: 10, weight: .bold)).foregroundStyle(.white.opacity(0.7))
                        Text("Product Launch").font(.system(size: 28, weight: .bold)).foregroundStyle(.white)
                        Text("8 files · 2 notes · 3 web pages · Originals stay on disk").font(.system(size: 12)).foregroundStyle(.white.opacity(0.8))
                    }
                    Spacer()
                    FileOSPillButton(title: "Add Note", symbol: "note.text.badge.plus") {}
                    FileOSPillButton(title: "Add Link", symbol: "globe") {}
                    FileOSPillButton(title: "Add Files", symbol: "plus", prominent: true) {}
                }
                .padding(18)
            }
            .frame(height: 146)
            .clipShape(RoundedRectangle(cornerRadius: 14))

            HStack(spacing: 8) {
                Chip(label: "All", count: 13, active: true)
                Chip(label: "Files & Folders", count: 8, symbol: "folder")
                Chip(label: "Notes", count: 2, symbol: "note.text")
                Chip(label: "Web Pages", count: 3, symbol: "globe")
                Spacer()
            }

            HStack(alignment: .top, spacing: 14) {
                // Files & Folders column
                VStack(alignment: .leading, spacing: 10) {
                    SectionHeader(title: "Files & Folders", count: 8)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        wsItem("Brand Assets", "Folder · 42 items", "folder.fill", Theme.accent)
                        wsItem("Launch-plan.md", "Markdown · 14 KB", "doc.text.fill", Theme.blue)
                        wsItem("Press-Kit-2026.zip", "ZIP · 84 MB", "doc.zipper", Theme.orange)
                        wsItem("Demo-Cut-4K.mov", "Video · 1.2 GB", "film.fill", Theme.teal)
                        wsItem("Pricing-Model.xlsx", "Spreadsheet · 64 KB", "tablecells.fill", Theme.green)
                        wsItem("App-Store-Shots", "Folder · 12 items", "folder.fill", Theme.accent)
                    }
                }
                .frame(maxWidth: .infinity)

                // Notes & Web pages column
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeader(title: "Pinned Notes", count: 2)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Release Checklist").font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                        Text("✓ Finalize v1.3 release notes\n✓ Export 2x product page screenshots\n○ Publish GitHub release zip")
                            .font(.system(size: 11.5)).foregroundStyle(Color(hex: 0xC8C8D2)).lineSpacing(3)
                    }
                    .padding(13).frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 11).fill(Color(hex: 0x202026)))
                    .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(Color.white.opacity(0.08)))

                    SectionHeader(title: "Web Pages", count: 3)
                    VStack(spacing: 6) {
                        webRow("GitHub Release Draft", "github.com/selena-chease/Finder-Plus")
                        webRow("Product Landing Page", "selena-chease.github.io/Finder-Plus")
                        webRow("Launch Post Outline", "notion.so/launch-2026")
                    }
                }
                .frame(width: 310)
            }
            Spacer()
        }
        .padding(20)
    }

    private func wsItem(_ name: String, _ meta: String, _ symbol: String, _ color: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 18)).foregroundStyle(color).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                Text(meta).font(.system(size: 10.5)).foregroundStyle(Color(hex: 0x9A9AA5)).lineLimit(1)
            }
            Spacer()
        }
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(hex: 0x202026)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.white.opacity(0.07)))
    }

    private func webRow(_ title: String, _ url: String) -> some View {
        HStack(spacing: 9) {
            Image(systemName: "globe").font(.system(size: 13)).foregroundStyle(Theme.blue)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(.white).lineLimit(1)
                Text(url).font(.system(size: 10)).foregroundStyle(Color(hex: 0x6E6E7A)).lineLimit(1)
            }
            Spacer()
            Image(systemName: "arrow.up.right").font(.system(size: 10)).foregroundStyle(Color(hex: 0x6E6E7A))
        }
        .padding(.horizontal, 11).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 9).fill(Color(hex: 0x202026)))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.white.opacity(0.07)))
    }
}

// MARK: - 16. Private Vault

struct PrivateVaultMock: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Image(systemName: "lock.open.fill").font(.system(size: 18)).foregroundStyle(Theme.green)
                        Text("Private Vault").font(.system(size: 22, weight: .bold)).foregroundStyle(.white)
                        StatusPill(text: "AES-256-GCM", color: Theme.green)
                    }
                    Text("Encrypted locally with your master key. Auto-locks on sleep, screen lock, or inactivity (⌃⌘⇧L).")
                        .font(.system(size: 12)).foregroundStyle(Color(hex: 0x9A9AA5))
                }
                Spacer()
                HStack(spacing: 8) {
                    FileOSPillButton(title: "Import", symbol: "square.and.arrow.down") {}
                    FileOSPillButton(title: "New", symbol: "plus", prominent: true) {}
                    FileOSPillButton(title: "Lock", symbol: "lock.fill") {}
                }
            }

            HStack(spacing: 8) {
                Chip(label: "All", count: 14, active: true)
                Chip(label: "Logins", count: 4, symbol: "key.fill")
                Chip(label: "API Keys", count: 3, symbol: "chevron.left.forwardslash.chevron.right")
                Chip(label: "IDs & Passports", count: 2, symbol: "person.text.rectangle")
                Chip(label: "Cards", count: 2, symbol: "creditcard.fill")
                Chip(label: "Expiring", count: 1, color: Theme.orange, symbol: "exclamationmark.triangle.fill")
                Spacer()
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                vaultCard("EU Passport", "ID / Passport · Travel", "Number: •••• •••• 4821", badge: "Expires in 24 days", badgeColor: Theme.orange, symbol: "person.text.rectangle.fill", tint: Theme.orange)
                vaultCard("Production Deploy Key", "API Key · Engineering", "Secret: sk-live-••••••••••••9f3a", badge: "Copied clears in 30s", badgeColor: Theme.accent, symbol: "key.fill", tint: Theme.accent)
                vaultCard("Home NAS Admin", "Login · Network", "User: admin · Pass: ••••••••••••", badge: "Keychain-free local", badgeColor: Theme.blue, symbol: "server.rack", tint: Theme.blue)
                vaultCard("Company Amex", "Payment Card · Finance", "•••• •••••• •4092 · Exp 08/28", badge: "Finance", badgeColor: Theme.green, symbol: "creditcard.fill", tint: Theme.green)
                vaultCard("Recovery Codes", "Secure Note · Accounts", "10 single-use backup codes stored in memory", badge: "Security", badgeColor: Theme.teal, symbol: "note.text", tint: Theme.teal)
                vaultCard("Signed-Lease-2026.pdf", "Encrypted File · 1.8 MB", "Previews in memory without writing plaintext", badge: "In-memory PDF", badgeColor: Theme.pink, symbol: "doc.richtext.fill", tint: Theme.pink)
            }

            Spacer()

            HStack {
                Image(systemName: "shield.lefthalf.filled").foregroundStyle(Theme.green)
                Text("4.2 MB of 64 MiB vault capacity · Stored separately in Protection/collections.fpvault")
                    .font(.system(size: 11)).foregroundStyle(Color(hex: 0x9A9AA5))
                Spacer()
                Text("⌃⌘⇧L Lock Now").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.accent)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color(hex: 0x202026)))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.white.opacity(0.08)))
        }
        .padding(22)
    }

    private func vaultCard(_ title: String, _ sub: String, _ detail: String, badge: String, badgeColor: Color, symbol: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8).fill(tint.opacity(0.18)).frame(width: 32, height: 32)
                    Image(systemName: symbol).font(.system(size: 14)).foregroundStyle(tint)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(.white)
                    Text(sub).font(.system(size: 10.5)).foregroundStyle(Color(hex: 0x9A9AA5))
                }
                Spacer()
                Image(systemName: "doc.on.doc").font(.system(size: 12)).foregroundStyle(Color(hex: 0x9A9AA5))
            }
            Text(detail).font(.system(size: 11.5, design: .monospaced)).foregroundStyle(Color(hex: 0xC8C8D4)).lineLimit(1)
            StatusPill(text: badge, color: badgeColor)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0x202026)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.08)))
    }
}

// MARK: - 17. Markdown Viewer & Editor

struct MarkdownEditorMock: View {
    var body: some View {
        VStack(spacing: 0) {
            // Markdown top bar
            HStack(spacing: 10) {
                HStack(spacing: 5) {
                    Image(systemName: "chevron.left").font(.system(size: 11, weight: .semibold))
                    Text("Back").font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(Color(hex: 0xD8D8E0))
                .padding(.horizontal, 9).padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.06)))

                Text("Launch-plan.md").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                StatusPill(text: "Edited", color: Theme.orange)

                Spacer()

                HStack(spacing: 2) {
                    Text("Preview").padding(.horizontal, 9).padding(.vertical, 4).foregroundStyle(Color(hex: 0x9A9AA5))
                    Text("Edit").padding(.horizontal, 9).padding(.vertical, 4).foregroundStyle(Color(hex: 0x9A9AA5))
                    Text("Split").padding(.horizontal, 9).padding(.vertical, 4).foregroundStyle(.white).background(RoundedRectangle(cornerRadius: 6).fill(Theme.accent))
                }
                .font(.system(size: 11, weight: .semibold)).padding(2)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.06)))

                FileOSPillButton(title: "Revert", symbol: "arrow.uturn.backward") {}
                FileOSPillButton(title: "Save", symbol: "checkmark", prominent: true) {}
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(Color(hex: 0x1C1C21).opacity(0.75))

            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

            HStack(spacing: 0) {
                // Left: raw Markdown editor
                VStack(alignment: .leading, spacing: 8) {
                    Text("# Finder Plus v1.3 Launch").foregroundStyle(Theme.accent).fontWeight(.bold)
                    Text("Native macOS file manager with tabs, multi-pane layouts, tree view, and local file tools.").foregroundStyle(Color(hex: 0xD8D8E0))
                    Text("## Release Checklist").foregroundStyle(Theme.blue).fontWeight(.semibold).padding(.top, 6)
                    Text("- [x] Add Tree view (`⌘5`) with arrow navigation").foregroundStyle(Color(hex: 0xC8C8D2))
                    Text("- [x] Ship 18 customizable Home widgets").foregroundStyle(Color(hex: 0xC8C8D2))
                    Text("- [x] Render 2x screenshots for product page").foregroundStyle(Color(hex: 0xC8C8D2))
                    Text("- [ ] Publish signed release zip on GitHub").foregroundStyle(Color(hex: 0xC8C8D2))
                    Text("## Verification").foregroundStyle(Theme.blue).fontWeight(.semibold).padding(.top, 6)
                    Text("```sh\n./Scripts/test_core.sh\n./Scripts/test_protection.sh\n./Scripts/test_file_tools.sh\n```")
                        .foregroundStyle(Theme.green)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.04)))
                    Spacer()
                }
                .font(.system(size: 12, design: .monospaced))
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .background(Color(hex: 0x121216))

                Rectangle().fill(Color.white.opacity(0.08)).frame(width: 1)

                // Middle: rendered preview with interactive checkboxes
                VStack(alignment: .leading, spacing: 10) {
                    Text("Finder Plus v1.3 Launch").font(.system(size: 22, weight: .bold)).foregroundStyle(.white)
                    Text("Native macOS file manager with tabs, multi-pane layouts, tree view, and local file tools.")
                        .font(.system(size: 13)).foregroundStyle(Color(hex: 0xC8C8D2))

                    Text("Release Checklist").font(.system(size: 16, weight: .bold)).foregroundStyle(.white).padding(.top, 6)
                    checkRow("Add Tree view (⌘5) with arrow navigation", checked: true)
                    checkRow("Ship 18 customizable Home widgets", checked: true)
                    checkRow("Render 2x screenshots for product page", checked: true)
                    checkRow("Publish signed release zip on GitHub", checked: false)

                    Text("Verification").font(.system(size: 16, weight: .bold)).foregroundStyle(.white).padding(.top, 6)
                    Text("./Scripts/test_core.sh\n./Scripts/test_protection.sh\n./Scripts/test_file_tools.sh")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(Color(hex: 0xD8D8E0))
                        .padding(11).frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color(hex: 0x202026)))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.white.opacity(0.08)))
                    Spacer()
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .topLeading)

                Rectangle().fill(Color.white.opacity(0.08)).frame(width: 1)

                // Right: On This Page outline
                VStack(alignment: .leading, spacing: 10) {
                    Text("ON THIS PAGE").font(.system(size: 9.5, weight: .bold)).foregroundStyle(Color(hex: 0x6E6E7A))
                    Text("Finder Plus v1.3 Launch").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.accent)
                    Text("Release Checklist").font(.system(size: 11.5)).foregroundStyle(Color(hex: 0xC8C8D2)).padding(.leading, 8)
                    Text("Verification").font(.system(size: 11.5)).foregroundStyle(Color(hex: 0xC8C8D2)).padding(.leading, 8)
                    Spacer()
                }
                .padding(16)
                .frame(width: 185, alignment: .topLeading)
                .background(Color(hex: 0x18181D))
            }
        }
    }

    private func checkRow(_ text: String, checked: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: checked ? "checkmark.square.fill" : "square")
                .font(.system(size: 14))
                .foregroundStyle(checked ? Theme.green : Color(hex: 0x6E6E7A))
            Text(text)
                .font(.system(size: 12.5))
                .foregroundStyle(checked ? Color(hex: 0x9A9AA5) : .white)
                .strikethrough(checked)
        }
    }
}

// MARK: - 18. Notch Drop Shelf (⌥Space)

struct DropShelfMock: View {
    let appIcon: NSImage

    var body: some View {
        ZStack(alignment: .top) {
            WindowFrame(active: "Downloads", appIcon: appIcon, folderSearch: "Downloads") {
                BrowserMock()
            }
            .opacity(0.45)

            // Top-center floating Notch Drop Shelf drawer
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    HStack(spacing: 7) {
                        Image(systemName: "tray.and.arrow.down.fill").foregroundStyle(Theme.accent)
                        Text("Drop Shelf").font(.system(size: 13.5, weight: .bold)).foregroundStyle(.white)
                        Text("⌥Space").font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Color(hex: 0x9A9AA5))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.08)))
                    }
                    Spacer()
                    StatusPill(text: "Moved 2 items to Invoices · Undo", color: Theme.green)
                }

                // Pinned Glass Folders row
                VStack(alignment: .leading, spacing: 6) {
                    Text("DROP ON A FOLDER TO MOVE (HOLD ⌥ TO COPY)")
                        .font(.system(size: 9.5, weight: .bold)).foregroundStyle(Color(hex: 0x6E6E7A))
                    HStack(spacing: 12) {
                        shelfFolder("Invoices 2026", Theme.accent, "doc.richtext")
                        shelfFolder("Product Launch", Theme.blue, "rocket")
                        shelfFolder("Design Assets", Theme.pink, "paintbrush")
                        shelfFolder("Backups", Theme.green, "externaldrive")
                    }
                }

                Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

                // Holding tray
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("HOLDING TRAY · 4 ITEMS").font(.system(size: 9.5, weight: .bold)).foregroundStyle(Color(hex: 0x6E6E7A))
                        Spacer()
                        Text("Shared with Sidebar & Home widget").font(.system(size: 10)).foregroundStyle(Color(hex: 0x6E6E7A))
                        Text("Clear").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Theme.accent)
                    }
                    HStack(spacing: 10) {
                        heldTile("Invoice-0923.pdf", "doc.richtext.fill", Theme.red)
                        heldTile("logo-final.png", "photo.fill", Theme.orange)
                        heldTile("Launch-plan.md", "doc.text.fill", Theme.blue)
                        heldTile("Demo-Cut.mov", "film.fill", Theme.teal)
                        Spacer()
                    }
                }
            }
            .padding(18)
            .frame(width: 620)
            .background(RoundedRectangle(cornerRadius: 20).fill(Color(hex: 0x18181F).opacity(0.97)))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Color.white.opacity(0.16), lineWidth: 1.2))
            .shadow(color: .black.opacity(0.65), radius: 32, y: 18)
            .padding(.top, 38)
        }
    }

    private func shelfFolder(_ name: String, _ color: Color, _ symbol: String) -> some View {
        VStack(spacing: 6) {
            GlassFolderIcon(color: color, symbol: symbol, width: 76)
            Text(name).font(.system(size: 11, weight: .medium)).foregroundStyle(.white).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 11).fill(Color.white.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(Color.white.opacity(0.08)))
    }

    private func heldTile(_ name: String, _ symbol: String, _ color: Color) -> some View {
        HStack(spacing: 7) {
            Image(systemName: symbol).font(.system(size: 14)).foregroundStyle(color)
            Text(name).font(.system(size: 11, weight: .medium)).foregroundStyle(.white).lineLimit(1)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 9).fill(Color(hex: 0x24242E)))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.white.opacity(0.09)))
    }
}

// MARK: - 19. Home Customization (18 Widgets & 9 Backdrops)

struct HomeCustomizeMock: View {
    private let backdrops: [(name: String, colors: [Color], selected: Bool)] = [
        ("Aurora", [Color(hex: 0x1A1B3A), Color(hex: 0x5B4FD0)], false),
        ("Sunset", [Color(hex: 0x2A1B4A), Color(hex: 0xB0563F)], true),
        ("Ocean", [Color(hex: 0x0B2A45), Color(hex: 0x176582)], false),
        ("Forest", [Color(hex: 0x16302D), Color(hex: 0x24504A)], false),
        ("Autumn", [Color(hex: 0x3B2230), Color(hex: 0x8A5530)], false),
        ("Cherry Blossom", [Color(hex: 0x3A2747), Color(hex: 0x8F5B78)], false),
        ("Christmas", [Color(hex: 0x0B1B33), Color(hex: 0x1D4250)], false),
    ]

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x2A1B4A), Color(hex: 0x7A3358), Color(hex: 0xB0563F), Color(hex: 0x2B1528)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Color.black.opacity(0.24)

            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Customize Home").font(.system(size: 24, weight: .bold)).foregroundStyle(.white)
                        Text("Choose from 9 procedural backdrops or your own picture, and drag-and-drop 18 widgets.").font(.system(size: 12)).foregroundStyle(.white.opacity(0.8))
                    }
                    Spacer()
                    Text("Done")
                        .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 16).padding(.vertical, 7)
                        .background(Capsule().fill(Theme.accent))
                }

                // Backdrop strip
                VStack(alignment: .leading, spacing: 8) {
                    Text("BACKDROP · 9 BUILT-IN + CUSTOM PHOTO").font(.system(size: 10, weight: .bold)).foregroundStyle(.white.opacity(0.7))
                    HStack(spacing: 10) {
                        ForEach(backdrops, id: \.name) { bg in
                            VStack(spacing: 5) {
                                RoundedRectangle(cornerRadius: 9)
                                    .fill(LinearGradient(colors: bg.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                                    .frame(height: 48)
                                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(bg.selected ? .white : Color.white.opacity(0.2), lineWidth: bg.selected ? 2.5 : 1))
                                Text(bg.name).font(.system(size: 10, weight: bg.selected ? .bold : .medium)).foregroundStyle(.white.opacity(bg.selected ? 1 : 0.78)).lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color.black.opacity(0.38)))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.white.opacity(0.14)))

                // 6-card showcase of the newest widgets
                Text("18 DRAG-AND-DROP WIDGETS").font(.system(size: 10, weight: .bold)).foregroundStyle(.white.opacity(0.7))
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    wCard("TO-DO", "checklist") {
                        todoRow("Ship Finder Plus v1.3", done: true)
                        todoRow("Update product webpage", done: true)
                        todoRow("Review PR #42", done: false)
                    }
                    wCard("COUNTDOWN", "timer") {
                        Text("14").font(.system(size: 34, weight: .bold, design: .rounded)).foregroundStyle(.white)
                        Text("days until Kyoto Trip").font(.system(size: 11.5, weight: .medium)).foregroundStyle(.white.opacity(0.85))
                        Text("April 12, 2026").font(.system(size: 10)).foregroundStyle(.white.opacity(0.6))
                    }
                    wCard("AI USAGE · 7D", "chart.bar.fill") {
                        HStack(alignment: .bottom, spacing: 10) {
                            Text("9.4M").font(.system(size: 28, weight: .bold, design: .rounded)).foregroundStyle(.white)
                            Spacer()
                            HStack(alignment: .bottom, spacing: 3) {
                                ForEach([18, 28, 14, 34, 24, 30, 22] as [CGFloat], id: \.self) { h in
                                    RoundedRectangle(cornerRadius: 2).fill(Theme.accent).frame(width: 7, height: h)
                                }
                            }
                        }
                        Text("Claude 7.1M · Codex 2.3M").font(.system(size: 10)).foregroundStyle(.white.opacity(0.68))
                    }
                    wCard("QUICK NOTE", "note.text") {
                        Text("Remember to export the 4K trailer before Friday’s review and sync Backups drive.")
                            .font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.86)).lineLimit(4)
                    }
                    wCard("LOCAL SERVERS", "dot.radiowaves.left.and.right") {
                        srvMini(":3000", "next dev")
                        srvMini(":5173", "vite")
                        srvMini(":8000", "uvicorn")
                    }
                    wCard("TAGS & DROP SHELF", "tag") {
                        HStack(spacing: 6) {
                            tagChip("Important", Theme.red)
                            tagChip("Work", Theme.blue)
                            tagChip("Design", Theme.accent)
                        }
                        Text("Plus Calendar, Favorites, Weather, World Clock, Photo Frame & Sync")
                            .font(.system(size: 10)).foregroundStyle(.white.opacity(0.65)).padding(.top, 4)
                    }
                }
                Spacer()
            }
            .padding(24)
        }
    }

    private func wCard<C: View>(_ title: String, _ symbol: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Label(title, systemImage: symbol).font(.system(size: 9.5, weight: .bold)).foregroundStyle(.white.opacity(0.65))
                Spacer()
                Image(systemName: "line.3.horizontal").font(.system(size: 10)).foregroundStyle(.white.opacity(0.45))
            }
            content()
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 132, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 13).fill(Color(hex: 0x1E1E26).opacity(0.85)))
        .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(Color.white.opacity(0.14)))
    }

    private func todoRow(_ text: String, done: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle").font(.system(size: 11)).foregroundStyle(done ? Theme.green : .white.opacity(0.45))
            Text(text).font(.system(size: 11)).foregroundStyle(.white.opacity(done ? 0.6 : 0.92)).strikethrough(done).lineLimit(1)
        }
    }

    private func srvMini(_ port: String, _ name: String) -> some View {
        HStack {
            Text(port).font(.system(size: 10, weight: .bold, design: .monospaced)).foregroundStyle(Theme.green)
            Text(name).font(.system(size: 11)).foregroundStyle(.white)
            Spacer()
        }
    }

    private func tagChip(_ name: String, _ color: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(name).font(.system(size: 10, weight: .medium)).foregroundStyle(.white)
        }
        .padding(.horizontal, 7).padding(.vertical, 3)
        .background(Capsule().fill(Color.white.opacity(0.12)))
    }
}

// MARK: - 20. Settings: Window & Tabs

struct SettingsWindowTabsMock: View {
    let appIcon: NSImage

    var body: some View {
        HStack(spacing: 0) {
            // Left sidebar
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 7) {
                    Circle().fill(Color(hex: 0xFF5F57)).frame(width: 11, height: 11)
                    Circle().fill(Color(hex: 0xFEBC2E)).frame(width: 11, height: 11)
                    Circle().fill(Color(hex: 0x28C840)).frame(width: 11, height: 11)
                    Spacer()
                }
                .padding(.bottom, 10)

                HStack(spacing: 9) {
                    Image(nsImage: appIcon)
                        .resizable()
                        .frame(width: 30, height: 30)
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Finder Plus").font(.system(size: 13.5, weight: .bold)).foregroundStyle(.white)
                        Text("Settings").font(.system(size: 10.5)).foregroundStyle(Color(hex: 0x9A9AA5))
                    }
                }
                .padding(.bottom, 12)

                navRow("General", symbol: "gearshape.fill", tint: Theme.accent, active: false)
                navRow("Appearance", symbol: "paintbrush.fill", tint: Theme.pink, active: false)
                navRow("Window & Tabs", symbol: "macwindow", tint: Theme.blue, active: true)
                navRow("Protection", symbol: "lock.shield.fill", tint: Theme.green, active: false)
                navRow("Shortcuts", symbol: "keyboard.fill", tint: Theme.orange, active: false)
                navRow("Support", symbol: "heart.fill", tint: Theme.red, active: false)

                Spacer()
                Text("v1.3 · macOS").font(.system(size: 10.5)).foregroundStyle(Color(hex: 0x6E6E7A))
            }
            .padding(16)
            .frame(width: 205)
            .background(Color(hex: 0x1C1C21))

            Rectangle().fill(Color.white.opacity(0.08)).frame(width: 1)

            // Right pane
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Window & Tabs").font(.system(size: 20, weight: .bold)).foregroundStyle(.white)
                    Text("Startup behavior, quick preview mode, sidebar Drop Shelf, and tab bar layout.").font(.system(size: 12)).foregroundStyle(Color(hex: 0x9A9AA5))
                }

                // Startup & Behavior
                VStack(spacing: 0) {
                    toggleRow("Open last folder on launch", detail: "Reopen your previous location instead of Home", on: true)
                    Divider().overlay(Color.white.opacity(0.07))
                    toggleRow("Restore open tabs", detail: "Keep pinned and open tabs across launches", on: true)
                    Divider().overlay(Color.white.opacity(0.07))
                    toggleRow("Show Inspector by default", detail: "Display folder breakdown and file metadata on the right", on: true)
                    Divider().overlay(Color.white.opacity(0.07))
                    segRow("Quick Preview (Space)", detail: "Choose built-in Peek or native macOS Quick Look", options: ["Peek", "Quick Look"], selected: 0)
                }
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0x202026)))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.08)))

                // Sidebar
                VStack(spacing: 0) {
                    toggleRow("Drop Shelf in sidebar", detail: "Show an area at the top of the sidebar that holds files you drop on it", on: true)
                }
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0x202026)))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.08)))

                // Tabs
                VStack(spacing: 0) {
                    segRow("Tab bar position", detail: "Show open tabs in the top bar or inside the sidebar", options: ["Top Tab Bar", "In Sidebar"], selected: 0)
                    Divider().overlay(Color.white.opacity(0.07))
                    segRow("Tab style", detail: "Finder tabs share the full width of the top bar", options: ["Liquid Glass", "Finder"], selected: 0)
                }
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0x202026)))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.08)))

                Spacer()
            }
            .padding(22)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color(hex: 0x141417))
        }
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
    }

    private func navRow(_ title: String, symbol: String, tint: Color, active: Bool) -> some View {
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 6).fill(active ? Color.white.opacity(0.22) : tint.opacity(0.18)).frame(width: 22, height: 22)
                Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(active ? .white : tint)
            }
            Text(title).font(.system(size: 12.5, weight: active ? .semibold : .regular)).foregroundStyle(active ? .white : Color(hex: 0xD8D8E0))
            Spacer()
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(active ? Theme.accent : Color.clear))
    }

    private func toggleRow(_ title: String, detail: String, on: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                Text(detail).font(.system(size: 11)).foregroundStyle(Color(hex: 0x9A9AA5))
            }
            Spacer()
            Capsule().fill(on ? Theme.accent : Color.white.opacity(0.16)).frame(width: 34, height: 19)
                .overlay(Circle().fill(.white).frame(width: 15, height: 15).offset(x: on ? 7 : -7))
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
    }

    private func segRow(_ title: String, detail: String, options: [String], selected: Int) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                Text(detail).font(.system(size: 11)).foregroundStyle(Color(hex: 0x9A9AA5))
            }
            Spacer()
            HStack(spacing: 2) {
                ForEach(Array(options.enumerated()), id: \.offset) { idx, opt in
                    Text(opt).padding(.horizontal, 9).padding(.vertical, 4)
                        .foregroundStyle(idx == selected ? .white : Color(hex: 0x9A9AA5))
                        .background(RoundedRectangle(cornerRadius: 6).fill(idx == selected ? Theme.accent : Color.clear))
                }
            }
            .font(.system(size: 11, weight: .medium)).padding(2)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.06)))
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
    }
}
