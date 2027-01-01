import SwiftUI
import AppKit

struct GalleryView: View {
    @ObservedObject var browser: BrowserModel
    /// Gives the keyboard to the pane, whose keys move through the items.
    let takeKeyboard: () -> Void
    @EnvironmentObject var window: WindowState

    private var current: FileItem? {
        browser.selectedItems.first ?? browser.items.first
    }

    /// The item can be selected already, while the keyboard is somewhere else.
    private func select(_ item: FileItem) {
        // ⌘ and ⇧ add to the selection, as in the icon and list views.
        browser.click(item, flags: NSApp.currentEvent?.modifierFlags ?? [])
        takeKeyboard()
    }

    /// On the page of a tag: which folder the item is in, and the way there.
    private func placeBar(_ current: FileItem) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(current.name)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    if !current.tags.isEmpty { NativeTagDots(item: current, size: 8) }
                }
                Text([L10n.ui(current.kind), current.isBrowsable ? "" : Formatters.size(current.size), current.url.deletingLastPathComponent().shortPath]
                    .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button("Quick Look") { window.quickLook(current.url, in: browser) }
                .buttonStyle(.bordered)
                .controlSize(.small)
            Button("Show in Folder") { window.showInFolder(current.url, isFolder: current.isBrowsable) }
                .buttonStyle(.bordered)
                .controlSize(.small)
            Button("Open") { window.open([current.url], in: browser) }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Theme.sidebarBG.opacity(0.45))
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                if let current {
                    PreviewContent(item: current, resizable: true)
                        .id(current.url)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Theme.windowBG)
                    if browser.listsTagged {
                        Divider().overlay(Theme.hairline)
                        placeBar(current)
                    }
                } else {
                    Spacer()
                }
            }
            .returnsKeyboard(whenReplaced: current?.url, to: takeKeyboard)
            Divider().overlay(Theme.stroke)
            ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    ForEach(browser.items) { item in
                        let isSelected = browser.selection.contains(item.url)
                        VStack(spacing: 5) {
                            if item.drive != nil {
                                DriveIcon(item: item, size: 50).frame(width: 64)
                            } else if item.isBrowsable {
                                FolderIcon(url: item.url, color: Theme.accent, symbol: "folder.fill", width: 58)
                                    .frame(width: 64, height: 50)
                            } else {
                                FileThumbnail(url: item.url, size: 54, corner: 7)
                            }
                            HStack(spacing: 3) {
                                ComparisonBadge(browser: browser, url: item.url, size: 10)
                                Text(item.name)
                                    .font(.system(size: 10.5, weight: isSelected ? .semibold : .regular))
                                    .foregroundStyle(isSelected ? Theme.text : Theme.secondary)
                                    .lineLimit(1)
                            }
                            .frame(width: 78)
                        }
                        .padding(6)
                        .background(
                            RoundedRectangle(cornerRadius: 9)
                                .fill(isSelected ? Theme.accentSoft : Color.clear)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 9)
                                .strokeBorder(isSelected ? Theme.accent.opacity(0.8) : Color.clear, lineWidth: 1.5)
                        )
                        .fileElement(item, in: browser, selected: isSelected, select: { select(item) }) {
                            window.open([item.url], in: browser)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) { window.open([item.url], in: browser) }
                        .fileDragSource(item, in: browser, look: .gallery(item)) { select(item) }
                        .selectsOnContextClick(item, in: browser) { select(item) }
                        .contextMenu { ItemContextMenu(urls: browser.targets(clicked: item.url), browser: browser) }
                        .takesFiles(into: item, RoundedRectangle(cornerRadius: 9), in: browser, window)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
            }
            .onReveal(in: browser) { proxy.scrollTo($0) }
            }
            .frame(height: 106)
            .background(Theme.sidebarBG.opacity(0.75))
        }
        .background(Theme.windowBG)
    }
}
