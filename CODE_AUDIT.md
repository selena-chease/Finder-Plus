# Unused, legacy and placeholder code

Open findings from the code audit. They were re-checked against commit `8abf596` on 28 December 2026, and line numbers refer to that commit.

The first audit covered commit `1652312`. Its unreachable Web Bookmarks screen, Markdown editor sheet, unused code and fixed version text are gone, so they are no longer listed. Code added since then has **not** been scanned for unused code.

## 1. Misleading content

| Finding | Detail | Suggested fix |
| --- | --- | --- |
| **README screenshots are mock-ups** | `Scripts/render_screenshots.swift` (2,855 lines) draws them from hand-written views with sample data, not from the app. The README and the website now say so, but the images can still drift from the real interface. | Use real captures and delete the script |

The README's wrong Undo claim about Smart Clean was corrected on 29 December 2026.

Untranslated interface text is tracked in the [roadmap](ROADMAP.md) under Complete localization.

## 2. Unused code

| Item | Location | Note |
| --- | --- | --- |
| `sidebarFavoriteOrder` | `AppStore.swift:267` | Loaded and saved, but nothing reads it to order the sidebar. A custom order saved by an older version is not applied. Convert it once to `sidebarGroupOrders`, or delete it. |

## 3. Legacy code

| Code | Purpose | Recommendation |
| --- | --- | --- |
| Copy of `Files/store.json` (`AppStore.swift:298`) | Moves settings from the app's former folder | Keep until no one upgrades from it |
| Web bookmark migration (`AppStore.swift:325`) | Copies old bookmarks into a workspace | Keep, with `WebBookmark` and the stored `webBookmarks` list, which it reads |
| `migrateLegacyPaneLayout` (`AppStore.swift:183`) | Converts the old shared pane layout | Keep |
| `moveDrivesOutOfLocations` (`AppStore.swift:416`) | Moves saved drive settings to the Drives section | Keep |
| Password removal from server addresses (`AppStore.swift:73-96`) | Strips passwords once saved in URLs | **Keep:** security |
| Older SMB Keychain lookup (`NetworkConnect.swift:158`) | Finds passwords saved by older versions | Keep |

These migrations have no end date. A practical rule is to name the oldest version you support, then remove anything older in a major release such as 2.0.

## 4. Looks unused, but keep

- **Empty iPhone callbacks** (`IPhone.swift:166` and `185-187`): Apple's camera interface requires them.
- **`ProtectedArchive.verify`** (`ProtectedArchive.swift:242`): only tests call it, and it guards the encryption format.
- **`catalog` in `NativeTagDots`** (`TagsView.swift:980`): never read directly, but it redraws tag dots when colors change.
- **`browser.date` and `browser.none`**: their names are assembled while the app runs, so a text search misses them.
- **Empty `Button("Cancel") {}` actions**: normal for dialogs, which close themselves.

## Suggested order

- [ ] Replace the screenshots with real captures.
- [ ] Convert or delete `sidebarFavoriteOrder`.
- [ ] Set a minimum supported version for the migrations.
