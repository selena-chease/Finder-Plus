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
            render(WindowFrame(active: "Downloads", appIcon: appIcon, folderSearch: "Downloads") { BrowserMock() }, to: outDir.appendingPathComponent("browser.png"))
            render(WindowFrame(active: "Downloads", appIcon: appIcon, folderSearch: "Downloads") { DualPaneMock() }, to: outDir.appendingPathComponent("dual-pane.png"))
            render(WindowFrame(active: "Free Up Space", appIcon: appIcon) { SmartCleanMock() }, to: outDir.appendingPathComponent("smart-clean.png"))
            render(WindowFrame(active: "Space Lens", appIcon: appIcon) { SpaceLensMock() }, to: outDir.appendingPathComponent("space-lens.png"))
            render(WindowFrame(active: "Installed", appIcon: appIcon) { PackagesMock() }, to: outDir.appendingPathComponent("packages.png"))
            render(WindowFrame(active: "AI Agents", appIcon: appIcon) { AIAgentsMock() }, to: outDir.appendingPathComponent("ai-agents.png"))
            render(SettingsMock(appIcon: appIcon), to: outDir.appendingPathComponent("settings.png"), size: CGSize(width: 900, height: 620))

            print("Rendered 8 screenshots to \(outDir.path)")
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

            VStack(alignment: .leading, spacing: 2) {
                row("Home", symbol: "house", color: nil)

                section("WORKSPACES")
                row("Product Launch", symbol: "folder.fill", color: Theme.accent)
                row("Taxes 2026", symbol: "folder.fill", color: Theme.green)
                row("Japan Trip", symbol: "folder.fill", color: Theme.pink)

                section("BOOKMARKS")
                row("All Bookmarks", symbol: "bookmark", color: nil, badge: "18")
                row("Favourites", symbol: "star", color: nil, badge: "5")

                section("FAVORITES")
                row("Desktop", symbol: "menubar.dock.rectangle", color: nil)
                row("Documents", symbol: "doc", color: nil)
                row("Downloads", symbol: "arrow.down.circle", color: nil)

                section("TOOLS")
                row("Free Up Space", symbol: "sparkles", color: nil, badge: "24.6 GB", badgeColor: Theme.green)
                row("Space Lens", symbol: "circle.hexagongrid", color: nil)
                row("Installed", symbol: "shippingbox", color: nil, badge: "48")
                row("AI Agents", symbol: "cpu", color: nil)
                row("About This Mac", symbol: "desktopcomputer", color: nil)

                section("LOCATIONS")
                row("iCloud Drive", symbol: "cloud", color: nil)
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
            .padding(.top, 9)
            .padding(.bottom, 2)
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
        .padding(.vertical, 5)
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
                            widget("DOWNLOADS INBOX", "arrow.down.circle") {
                                Text("14").font(.system(size: 32, weight: .bold, design: .rounded)).foregroundStyle(.white)
                                Text("new this week").font(.system(size: 11)).foregroundStyle(.white.opacity(0.7))
                                Text("Tidy Downloads ›").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Theme.accent).padding(.top, 2)
                            }
                            widget("PINNED FOLDER", "pin") {
                                HStack(spacing: 6) {
                                    Image(systemName: "folder.fill").foregroundStyle(Theme.accent)
                                    Text("Product Launch").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                                }
                                Text("Launch plan.md").font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.7))
                                Text("Brand Assets").font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.7))
                                Text("Pricing.xlsx").font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.7))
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

                navRow("General", symbol: "gearshape.fill", active: true)
                navRow("Window & Tabs", symbol: "macwindow", active: false)
                navRow("App Icon", symbol: "app.badge.fill", active: false)
                navRow("Protection", symbol: "lock.shield.fill", active: false)
                navRow("Shortcuts", symbol: "keyboard", active: false)

                Spacer()
                Text("v1.3 · macOS")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color(hex: 0x6E6E7A))
            }
            .padding(16)
            .frame(width: 205)
            .background(Color(hex: 0x1C1C21))

            Rectangle().fill(Color.white.opacity(0.08)).frame(width: 1)

            // Right detail pane
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("General").font(.system(size: 20, weight: .bold)).foregroundStyle(.white)
                    Text("Language, appearance, accent color, and live app icon variants.").font(.system(size: 12)).foregroundStyle(Color(hex: 0x9A9AA5))
                }

                // Language & Appearance card
                VStack(spacing: 0) {
                    settingRow("Language", detail: "10 languages + System Default") {
                        HStack(spacing: 6) {
                            Text("🇺🇸 English").font(.system(size: 12, weight: .medium)).foregroundStyle(.white)
                            Image(systemName: "chevron.up.chevron.down").font(.system(size: 9)).foregroundStyle(Color(hex: 0x9A9AA5))
                        }
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.08)))
                    }
                    Divider().overlay(Color.white.opacity(0.07))
                    settingRow("Appearance", detail: "Follow macOS or pin Dark / Light") {
                        HStack(spacing: 2) {
                            Text("System").padding(.horizontal, 9).padding(.vertical, 4).foregroundStyle(Color(hex: 0x9A9AA5))
                            Text("Dark").padding(.horizontal, 9).padding(.vertical, 4).foregroundStyle(.white).background(RoundedRectangle(cornerRadius: 6).fill(Theme.accent))
                            Text("Light").padding(.horizontal, 9).padding(.vertical, 4).foregroundStyle(Color(hex: 0x9A9AA5))
                        }
                        .font(.system(size: 11, weight: .medium))
                        .padding(2)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.06)))
                    }
                    Divider().overlay(Color.white.opacity(0.07))
                    settingRow("Accent Color", detail: "Applied to selection, folders, and active controls") {
                        HStack(spacing: 7) {
                            ForEach([Theme.accent, Theme.blue, Theme.green, Theme.orange, Theme.pink, Theme.teal], id: \.self) { c in
                                Circle().fill(c).frame(width: 16, height: 16)
                                    .overlay(Circle().strokeBorder(.white, lineWidth: c == Theme.accent ? 2 : 0))
                            }
                        }
                    }
                }
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0x202026)))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.08)))

                // App Icon gallery card
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("APP ICON").font(.system(size: 10.5, weight: .bold)).foregroundStyle(Color(hex: 0x9A9AA5))
                        Spacer()
                        Text("5 live variants").font(.system(size: 11)).foregroundStyle(Color(hex: 0x6E6E7A))
                    }
                    HStack(spacing: 12) {
                        iconCard("Finder Plus", [Color(hex: 0x2D8CFF), Color(hex: 0x1A56DB)], symbol: "plus", selected: true)
                        iconCard("Glass Folder", [Color(hex: 0x7C5CFF), Color(hex: 0x4F3CC9)], symbol: "folder.fill", selected: false)
                        iconCard("Midnight", [Color(hex: 0x1E2235), Color(hex: 0x0F111A)], symbol: "moon.stars.fill", selected: false)
                        iconCard("Sunset", [Color(hex: 0xFF7A59), Color(hex: 0xD6336C)], symbol: "sun.horizon.fill", selected: false)
                        iconCard("Emerald", [Color(hex: 0x10B981), Color(hex: 0x047857)], symbol: "leaf.fill", selected: false)
                    }
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0x202026)))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.08)))

                Spacer()
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color(hex: 0x141417))
        }
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
    }

    private func navRow(_ title: String, symbol: String, active: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 12)).foregroundStyle(active ? .white : Theme.accent).frame(width: 18)
            Text(title).font(.system(size: 12.5, weight: active ? .semibold : .regular)).foregroundStyle(active ? .white : Color(hex: 0xD8D8E0))
            Spacer()
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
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

    private func iconCard(_ title: String, _ colors: [Color], symbol: String, selected: Bool) -> some View {
        VStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 14)
                .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 60, height: 60)
                .overlay(Image(systemName: symbol).font(.system(size: 24, weight: .semibold)).foregroundStyle(.white.opacity(0.92)))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(selected ? .white : Color.white.opacity(0.15), lineWidth: selected ? 2 : 1))
            Text(title).font(.system(size: 11, weight: selected ? .semibold : .regular)).foregroundStyle(selected ? .white : Color(hex: 0x9A9AA5))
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
