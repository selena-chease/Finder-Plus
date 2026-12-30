# Unused, legacy and placeholder code

Open findings from the code audit. They were re-checked on 30 December 2026, on top of commit `336ddd2`, and line numbers refer to that state.

All of `Sources` was scanned that day with the index the Swift compiler writes, which lists every use of every declaration. What nothing used was removed, so it is no longer listed. Unused translations were removed as well.

## 1. Misleading content

| Finding | Detail | Suggested fix |
| --- | --- | --- |
| **README screenshots are mock-ups** | `Scripts/render_screenshots.swift` (3,015 lines) draws them from hand-written views with sample data, not from the app. The README and the website now say so, but the images can still drift from the real interface. | Use real captures and delete the script |

The README's wrong Undo claim about Smart Clean was corrected on 29 December 2026.

Untranslated interface text is tracked in the [roadmap](ROADMAP.md) under Complete localization.

## 2. Unused code

None known.

## 3. Legacy code

| Code | Purpose | Recommendation |
| --- | --- | --- |
| Password removal from server addresses (`AppStore.swift:56-79`) | Strips passwords once saved in URLs | **Keep:** security |
| `removeAirDropFromLocations` (`AppStore.swift:441`) | Clears the AirDrop row that 1.3 and 1.4 had in the sidebar | Keep until upgrades from 1.4 are no longer supported |

The oldest version whose settings carry over in full is 1.3. The migrations for earlier versions were removed on 30 December 2026: the settings of the former `Files` folder, web bookmarks, the pane layout shared by all tabs, drives under Locations, folded recents, and SMB passwords saved by 1.1 or earlier.

## 4. Looks unused, but keep

- **Empty iPhone callbacks** (`IPhone.swift:166` and `185-189`): Apple's camera interface requires them.
- **`ProtectedArchive.verify`** (`ProtectedArchive.swift:242`): only tests call it, and it guards the encryption format.
- **`catalog` in `NativeTagDots`** (`TagsView.swift:1182`): never read directly, but it redraws tag dots when colors change.
- **`canRedo`** (`WindowState.swift:347`) and **`FileToolStrings.isComplete`** (`FileToolStrings.swift:13`): only tests read them, to check Undo and the translations.
- **Empty `Button("Cancel") {}` actions**: normal for dialogs, which close themselves.

## Suggested order

- [ ] Replace the screenshots with real captures.
