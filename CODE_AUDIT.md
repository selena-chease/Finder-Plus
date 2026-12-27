# Unused, legacy and placeholder code

Audit of commit `1652312` on 27 December 2026. Line numbers refer to that commit.

> **Update, 27 December 2026:** everything in sections 1 and 2 has been removed, including the Web Bookmarks screen. The old bookmark data and its migration were kept. Sections 3 and 4 are still open.

## Summary

- **One whole feature is unreachable:** the Web Bookmarks screen, about 540 lines. Nothing in the app opens it.
- **The rest of the dead code is small:** one unused sheet, a handful of helpers and 11 unused text labels.
- **No fake features were found.** The advertised tools checked here run real code, and no visible button does nothing.
- **Two things could mislead people:** the README screenshots are drawn mock-ups, and one README claim about Undo is wrong.
- **Most legacy code should stay for now.** It protects data from older versions.

Everything in sections 1 and 2 was deleted together in a scratch copy, apart from two labels noted below. That removed about 690 of 21,464 source lines. The app still built, and the core and protection tests passed.

## 1. Unreachable features

### Web Bookmarks screen: decide whether to delete or reconnect

| | |
| --- | --- |
| **Where** | All of `Sources/WebBookmarksView.swift` (541 lines) |
| **Why it is dead** | Its two routes, `webBookmarks` and `webBookmarksFavourites` (`WindowState.swift:8-9`), are handled but never selected. Their sidebar links were removed in commit `9521f2a` (v1.4). |
| **Replaced by** | Webpages saved in Workspaces. Old bookmarks are copied to a "Saved webpages" workspace. |
| **Lost if deleted** | Fetching page titles and cover images, the masonry and headline layouts, and collections. Workspaces do not have the title and cover fetching. |
| **Also remove** | The two routes, their cases in `FilesApp.swift` and `BrowserView.swift`, and `bookmarkCoversDir` (`AppStore.swift:249`) |

**Keep** `WebBookmark` and the stored `webBookmarks` list even if the screen goes. The migration from older versions reads them.

**Recommendation:** delete the screen. If fetching titles and covers is worth having, move that part to Workspaces first.

### Markdown editor sheet: safe to delete

`MarkdownEditorSheet` (`MarkdownView.swift:495`) is only shown by `BrowserSheet.markdown` (`WindowState.swift:134`), which is never set. Markdown files open as a full page instead, and that page is in use.

## 2. Unused code: safe to delete

### Functions and properties

| Item | Location | Note |
| --- | --- | --- |
| `moveFavorite` | `AppStore.swift:541` | Replaced by drag-to-reorder |
| `reveal` | `BrowserModel.swift:254` | Never called |
| `invalidate` | `FolderStats.swift:47` | Never called. Check first whether a refresh was meant to use it. |
| `focusedSecondary` | `WindowState.swift:261` | Left over from the two-pane version |
| `secondary` | `WindowState.swift:266` | Left over from the two-pane version |
| `extraPanes` | `WindowState.swift:242` | Only the window's shortcut is unused. `TabModel.extraPanes` is in use. |
| `draggedTabID` | `WindowState.swift:217` | Set in `BrowserView.swift:568` but never read |
| `selection`, `accentDeep` | `Theme.swift:61`, `:54` | `accentDeep` is used only by `selection` |

### Unused view dependencies

- `window` in `PathBarView` (`BrowserView.swift:704`)
- `window` and `store` in `PreviewPane` (`PreviewPane.swift:13-14`)
- `store` in `PreviewContent` (`PreviewPane.swift:41`)
- `reduceMotion` in `DetailView` (`FilesApp.swift:179`)

Removing the `window` and `store` entries also avoids unnecessary redraws, because these views currently refresh whenever that shared state changes.

### Imports

- `CoreServices` in `PreviewPane.swift` and `PeekView.swift`
- `AVKit` in `PeekView.swift`

### Text labels

Each label exists in 10 languages, so these 11 keys account for 110 translated strings.

- **Unused now:** `browser.filter`, `home.onThisMac`, `settings.chooseAppIcon`, `settings.inToolbar`, `settings.underToolbar`, `sidebar.connectServer`
- **Unused since the icon-size slider:** `settings.small`, `settings.medium`, `settings.large`
- **Unused once Web Bookmarks goes:** `sidebar.allBookmarks`, `sidebar.favourites` (not part of the trial deletion)

## 3. Legacy code

| Code | Purpose | Recommendation |
| --- | --- | --- |
| Copy of `Files/store.json` (`AppStore.swift:241`) | Moves settings from the app's former folder | Keep until no one upgrades from it |
| Web bookmark migration (`AppStore.swift:316`) | Copies old bookmarks into a workspace | Keep |
| `migrateLegacyPaneLayout` (`AppStore.swift:165`) | Converts the old shared pane layout | Keep |
| Password removal from server addresses (`AppStore.swift:50-90`) | Strips passwords once saved in URLs | **Keep:** security |
| Older SMB Keychain lookup (`NetworkConnect.swift:155`) | Finds passwords saved by older versions | Keep |
| `sidebarFavoriteOrder` (`AppStore.swift:217`) | Older sidebar order. Only the unused `moveFavorite` can still change it. | Convert once to `sidebarGroupOrders`, then remove |

These migrations have no end date. A practical rule is to name the oldest version you support, then remove anything older in a major release such as 2.0.

## 4. Placeholders and misleading content

| Finding | Detail | Suggested fix |
| --- | --- | --- |
| **README screenshots are mock-ups** | Eight images come from hand-written views with sample data in `Scripts/render_screenshots.swift` (1,473 lines), not from the app. The README does not say so, and they can drift from the real interface. | Use real captures and delete the script, or label them as illustrations |
| **Wrong Undo claim** | The README says all nine Smart Clean categories are "Trash-first with Undo". Emptying the Trash category is permanent. The app itself warns about this correctly. | Correct the README |
| **Fixed version text** | Settings always shows `v1.2 · macOS` (`SettingsView.swift:125`). | Read the version from the app bundle |
| **Partial translation** | Roughly 400 interface strings are written directly in English, so other languages show a mix. | Already on the roadmap |

### Checked and implemented

These run real system calls or scans. They were checked by reading the code, not by using each feature:

- Installed Packages, AI Agents and server stop
- About This Mac, including security and battery status
- Smart Clean and Space Lens
- iPhone import, network connection and weather

Network connection is labelled "Beta" in the app, but it does mount servers.

## 5. Looks unused, but keep

- **Empty iPhone callbacks** (`IPhone.swift:167-171`): Apple's camera interface requires them.
- **`ProtectedArchive.verify`** (`ProtectedArchive.swift:242`): only tests call it, and it guards the encryption format.
- **`catalog` in `NativeTagDots`** (`TagsView.swift:941`): never read directly, but it redraws tag dots when colors change.
- **`browser.date` and `browser.none`**: their names are assembled while the app runs, so a text search misses them.
- **Empty `Button("Cancel") {}` actions**: normal for dialogs, which close themselves.

## Suggested order

- [x] Delete the unused code in section 2 and the Markdown sheet.
- [x] Delete the Web Bookmarks screen.
- [ ] Correct the README's Undo claim, and replace or label the screenshots.
- [ ] Read the version from the app bundle.
- [ ] Set a minimum supported version for the migrations.

## How this was checked

- The Swift compiler listed every reference, which was compared with every declaration. Text searches covered labels, routes, empty actions and placeholder wording.
- Each candidate was read in context, then removed in the scratch build described above.
- **Limits:** this does not find code that is reachable but rarely used, unused function parameters, or branches that can never run. The app was not opened.
