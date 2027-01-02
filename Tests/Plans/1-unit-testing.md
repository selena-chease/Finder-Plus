# Layer 1: Unit testing plan

**Status:** implemented on 28 December 2026. Run it with `./Scripts/test_unit.sh`; see the [results](results/unit-2026-12-28.md). Sections 3 and 7 describe how it was set up.

**Goal:** prove the app's logic with code-based tests that need no window, no clicks and no network.
**Executor:** an AI coding agent with a shell and file editing.
**Baseline:** commit `cf3e35c`, macOS 14+, Swift 5 language mode. If `git log -1` shows a later commit, recheck line numbers and expectations against the source first.
**Next layers:** [2-integration-testing.md](2-integration-testing.md), [3-ux-testing.md](3-ux-testing.md)

**Additional basic coverage (29 December 2026):** [4-basic-functionality-testing.md](4-basic-functionality-testing.md).

## 1. Rules for the executing agent

1. **Test, don't fix.** Edit only `Tests/` and `Scripts/`. Never change `Sources/` to make a test pass. Report the bug instead.
2. **Never weaken an expectation** to turn a test green. If you believe an expected value is wrong, record it as `PLAN-ISSUE` with evidence.
3. **Always isolate the home folder.** Run every test binary with `CFFIXED_USER_HOME` set to a temporary folder. Without it, `AppStore` reads and overwrites the user's real settings.
4. **Trash is not isolated.** `FileManager.trashItem` uses the real `~/.Trash` even with a redirected home. Pass a fake `moveToTrash` closure wherever the API accepts one. Where it doesn't (`WindowState`, `ShelfController`), name files `qa-…` and undo the action in the same test.
5. **Don't touch** the user's running copy of Finder Plus, the Keychain (`KeychainHelper`), `/Applications`, or other worktrees under `.claude/worktrees/`.
6. **The clipboard is shared with the whole Mac.** `WindowState.copyToClipboard`, `cutSelection` and `paste` use the user's real clipboard, so leave them to Layer 2. Test `FileClipboard` only with a private `NSPasteboard(name:)`.
7. **Permanent deletion:** call `FileOps.deleteForever` and `trashContents` only with folders you created. Never pass the result of `SearchModel.trashFolders`, and never call `WindowState.emptyTrash`.
8. **No network.** Don't call `WeatherService.fetch`, `WeatherService.searchCities` or `NetworkMount.mount`.
9. Don't commit or push unless the user asks.

## 2. How tests work in this project

There is no Xcode project, Swift package or XCTest target. Each suite is a standalone program: all of `Sources/*.swift` except `FilesApp.swift` (which holds the app's `@main`), plus one test file with its own `@main`.

| Existing suite | Script | PASS lines at baseline |
| --- | --- | --- |
| Core | `Scripts/test_core.sh` | 32 |
| Browsing | `Scripts/test_browsing.sh` | 14 |
| File tools | `Scripts/test_file_tools.sh` | 4 |
| File operations | `Scripts/test_file_operations.sh` | 13 |
| Protection | `Scripts/test_protection.sh` | 1 |

All five pass at the baseline. Each of the first four takes about 50 seconds, nearly all of it compiling. Run suites in parallel.

**Consequences**

- `private` members can't be tested directly. Test them through the internal function that calls them.
- Anything in `FilesApp.swift` (Go to Folder completion, menus) belongs to Layer 2.
- Existing suites use `precondition`, so they stop at the first failure. New suites use the `check` helper below, which reports every failure in one run.

## 3. Phase 0: make the test runner trustworthy

### 3.1 Confirm `Scripts/test_all.sh` catches failures

The runner used to report success when a suite crashed. This is fixed since `aae9700`: each suite's exit code decides, and a failing suite prints its last 40 lines. Confirm it still works before trusting any result.

**Prove it:** in a scratch copy of the repository, add `preconditionFailure("canary")` as the first line of `main` in `ProtectionRegressionTests.swift` (the fastest suite). `test_all.sh` must exit non-zero. Delete the copy afterwards.

### 3.2 Isolate the two remaining suites

`test_file_tools.sh` and `test_protection.sh` don't set `CFFIXED_USER_HOME`. Give them the same `mkdir -p "$STAGE/home"` and `CFFIXED_USER_HOME="$STAGE/home"` lines as `test_core.sh`.

### 3.3 Add the runner for new suites

Create `Scripts/test_unit.sh` and make it executable:

```bash
#!/bin/bash
# Runs the unit suites named as arguments, or all of them, in parallel.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
[[ $# -gt 0 ]] || set -- Operations State Tools
sources=()
for source in "$ROOT"/Sources/*.swift; do
    [[ "$(basename "$source")" == "FilesApp.swift" ]] || sources+=("$source")
done
run() {
    mkdir -p "$STAGE/$1-home"
    swiftc -Onone -parse-as-library -swift-version 5 -target "$(uname -m)-apple-macosx15.0" \
        "${sources[@]}" "$ROOT/Tests/UnitSupport.swift" "$ROOT/Tests/$1UnitTests.swift" \
        -o "$STAGE/$1" >"$STAGE/$1.log" 2>&1 || return 1
    CFFIXED_USER_HOME="$STAGE/$1-home" "$STAGE/$1" >"$STAGE/$1.log" 2>&1
}
pids=()
for suite in "$@"; do run "$suite" & pids+=($!); done
failed=0; i=0
for suite in "$@"; do
    if wait "${pids[$i]}"; then echo "== $suite passed"; else echo "== $suite FAILED"; failed=1; fi
    grep -E '^(PASS|FAIL|KNOWN|FIXED|DONE)|error:|Fatal error' "$STAGE/$suite.log"
    i=$((i + 1))
done
exit $failed
```

### 3.4 Add the shared helper

Create `Tests/UnitSupport.swift`:

```swift
import Foundation

/// Reports every failure instead of stopping at the first one.
enum Unit {
    nonisolated(unsafe) static var failures = 0

    static func check(_ id: String, _ condition: @autoclosure () throws -> Bool, _ got: @autoclosure () -> Any = "") {
        if (try? condition()) == true { print("PASS \(id)") }
        else { failures += 1; print("FAIL \(id) got: \(got())") }
    }

    /// A confirmed bug: reported, but it doesn't fail the run. Says so once it is fixed.
    static func known(_ id: String, _ bug: String, _ condition: @autoclosure () throws -> Bool) {
        print((try? condition()) == true ? "FIXED \(id) \(bug): change known() to check()" : "KNOWN \(id) \(bug)")
    }

    static func error(_ body: () throws -> Void) -> Error? {
        do { try body(); return nil } catch { return error }
    }

    /// Waits for work that finishes in the background.
    @MainActor static func settle(_ seconds: Double = 8, _ done: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end { if done() { return true }; try? await Task.sleep(nanoseconds: 20_000_000) }
        return done()
    }

    static func scratch(_ label: String) throws -> URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        // A crash must not swallow the lines printed before it.
        setvbuf(stdout, nil, _IOLBF, 0)
        precondition(ProcessInfo.processInfo.environment["CFFIXED_USER_HOME"] != nil, "Run through Scripts/test_unit.sh")
        let url = home.appendingPathComponent("\(label)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func finish() -> Never {
        print("DONE \(failures) failure(s)")
        exit(failures == 0 ? 0 : 1)
    }
}
```

Every suite starts like this:

```swift
import Foundation

@main struct OperationsUnitTests {
    @MainActor static func main() async throws {
        L10n.setActive(language: "en")
        let root = try Unit.scratch("operations")
        let file = root.appendingPathComponent("r.txt")
        try "x".write(to: file, atomically: true, encoding: .utf8)
        Unit.check("FO-02", FileOps.uniqueDestination(for: file, in: root).lastPathComponent == "r 2.txt")
        // … remaining cases …
        Unit.finish()
    }
}
```

**Phase 0 exit gate:** the canary fails `test_all.sh`; without it, all five existing suites pass.

## 4. Traps to avoid

- **Compare folder URLs by path** (`.standardizedFileURL.path`). `appendingPathComponent` adds a trailing slash to a folder that exists, so equal folders can compare as different URLs.
- **Set the language to `en` first.** Messages follow the Mac's language otherwise.
- **`FileManager.homeDirectoryForCurrentUser` is cached in a static** (`SystemFolderNames`). Set the home through the environment, not mid-test.
- **`UserDefaults` is not isolated** by `CFFIXED_USER_HOME`. macOS keeps it by program name, so `test_unit.sh` gives every run a name of its own and deletes those preferences afterwards; otherwise two runs at once change each other's settings. Avoid testing `@AppStorage` values here.
- **`BrowserModel` starts loading by itself.** Calling `reload()` right after creating one can return with an empty list. Pass `autoLoad: false`, or wait for `items` with `Unit.settle`.
- `WindowState` operations return at once. Wait with `Unit.settle`, not a fixed sleep.

## 5. Test cases

**Key:** ✓ = the expected result was observed by running the test. **KD** = confirmed bug, use `Unit.known`.

### 5.1 `Tests/OperationsUnitTests.swift`: file operations

Source: `Sources/FileOperations.swift`, `FileCopier.swift`, `Archives.swift`, `BatchRename.swift`, `SyncEngine.swift`

| ID | Case | Expected | |
| --- | --- | --- | --- |
| FO-01 | `uniqueDestination` with no clash | Name unchanged | ✓ |
| FO-02 | …`r.txt` exists | `r 2.txt` | ✓ |
| FO-03 | …`r.txt` and `r 2.txt` exist | `r 3.txt` | ✓ |
| FO-04 | …folder `Folder` exists | `Folder 2` | ✓ |
| FO-05 | …folder `Trip v1.2` exists | `Trip v1.2 2` | ✓ (was KD-1) |
| FO-06 | `detectConflicts`: one of two names exists in the target | Only the clashing item | ✓ |
| FO-07 | `detectConflicts` into the item's own folder | Empty | ✓ |
| FO-08 | `rename` and `newFolder` with `""`, `"   "`, `"a/b"`, `"a:b"` | `FileOpsError.invalidName`, nothing changes | ✓ |
| FO-09 | `rename` to an existing name | `destinationExists`, both files intact | ✓ |
| FO-10 | Case-only `rename`: `r 2.txt` → `R 2.TXT` | Succeeds, new spelling on disk | ✓ |
| FO-11 | `rename` and `newFolder` with surrounding spaces | Trimmed | ✓ |
| FO-12 | `newFolder` twice with the same name | Second throws `destinationExists` | ✓ |
| FO-13 | `compress` folder `Data`, then `extract` | `Data.zip`, then `Data 2/Data/…`; Unicode name and content intact | ✓ |
| FO-14 | `compress` folder `Trip v1.2` | `Trip v1.2.zip` | ✓ (was KD-2) |
| FO-15 | `extract` a file that isn't a ZIP | Throws; folder listing unchanged, no `.finderplus-extract-…` left | ✓ |
| FO-16 | `directorySize` of a missing folder / a 10,000-byte file | `0` / at least `10000` | ✓ |
| FO-17 | `ProgressThrottle.shouldEmit`: first, immediate second, then final | `true, false, true` | ✓ |
| FO-18 | `itemCount` for one trashed + one moved / two trashed | `1` / `2` | ✓ |
| FO-19 | `copy` a file into its own folder with `.replace` | Creates `name 2`; original never trashed | ✓ |
| FO-20 | `copy` a folder into its own subfolder | `intoItself`, source intact | ✓ |
| FO-21 | Move 3 items, cancel from `onProgress` on item 2 | `TransferBatchError`, `isCancellation`, journal of 2: progress is reported after the cancel check, so item 2 still finishes. Item 3 stays | ✓ |
| FO-22 | Move two files, delete the second one at its destination, `undo` | No error; the first file returns; the redo list has 1 entry | ✓ |
| FO-23 | Broken symlink: `copy`, `move`, `undo` | Link preserved, target never touched | ✓ |
| FO-24 | `ArchiveFormat.detect`: `a.tar.gz`, `A.ZIP`, `a.gz`, `a.v1.7z`, `.zip`, `a.rar`, `a.tar.bz2` | Base names `a`, `A`, `a`, `a.v1`, none, none, `a`; `.tar.gz` is `tar`, not `gzip` | ✓ |
| FO-25 | `compress` two files both called `x.txt` from different folders | One `Archive.zip` holding `x.txt` and `x 2.txt` | ✓ |
| FO-26 | `duplicate` folder `Trip v1.2` twice in one call | `Trip v1.2 copy`, `Trip v1.2 copy 2` | ✓ |
| FO-27 | `withoutNested` with `/p/a/b`, `/p/a`, `/p/ab` | `/p/a`, `/p/ab` | ✓ |
| FO-28 | Undo a copy, delete the trashed copy, `redo` (use a fake `moveToTrash`) | `RedoBatchError` caused by `noLongerInTrash`; nothing created | ✓ |
| FO-29 | Merge two folders, cancel after the first item | Batch error with a journal; `undo` restores both trees exactly | ✓ |
| FO-30 | Copy a tree with tags, an ACL, links, a locked and a read-only item to another volume (a mounted disk image) | Everything kept; reported bytes start at 0, never go back and end at the full size | ✓ |
| FO-31 | Move folders to another volume; one gets a new file while it is copied; undo the other | The late file stays in the source; undo brings the folder back | ✓ |
| FO-32 | Cancel in the middle of a large file, as a copy and as a move | `FileOpsError.cancelled`; nothing left in the target, source untouched | ✓ |
| FO-33 | Move a locked item, and one in a read-only folder, to another volume | `.fileWriteNoPermission` before anything is copied | ✓ |
| FO-34 | Byte totals for a copy, a merge with a skipped file, and a rename on the same volume | Skipped bytes count as done; a rename reports no bytes | ✓ |
| FO-35 | Copy a file larger than the free space | `.fileWriteOutOfSpace`; no partial file, no hang | ✓ |
| FO-36 | Rename and move a locked file; an unrelated error on an unlocked one | “… is locked”, file stays; the other error is passed on | ✓ |
| BR-01 | 255-byte name, 256-byte name | Valid / `.invalid` | ✓ |
| BR-02 | Find and replace producing a leading dot | `.invalid` | ✓ |
| BR-03 | Numbering from 998 with 3 digits, 4 items | `998, 999, 1000, 1001` | ✓ |
| SY-01 | `SyncJob.arguments`, default options | `-a -i --exclude=.git <source> <target>/` | ✓ |
| SY-02 | …contents only, keep newer, no excludes | `-a -i --update <source>/ <target>/` | ✓ |
| SY-03 | Sync a source with an unreadable file (`chmod 000`) | `SyncError` starting `Some files were not copied:`; the others copied. Restore permissions afterwards | ✓ |
| SY-04 | Sync tagged items with tags off, then on, then again; include an odd name and an excluded file | No tags; then all tags and nothing re-copied; then no change. Quarantine isn't copied | ✓ |
| SY-05 | Remove a tag in the source; tag a newer file in the target and keep newer | Tag removed from the copy; the newer file keeps its own tags | ✓ |
| SY-06 | Contents only, tags on, target folder has its own tag | The target folder keeps its tag; its contents get theirs | ✓ |
| SY-07 | Decode a sync saved before the tag option existed | `copyTags` is off, everything else kept | ✓ |
| SY-12 | Filter by name, with odd names, a broken link, an accented name and skipped folders | Only the matches are copied, no empty folders; nothing the second time | ✓ |
| SY-13 | Filter by tag: a tagged file, a tagged folder, a tag that nothing has | The file and all in the folder; none, and `matched` is 0 | ✓ |
| SY-14 | Filter by size and date, also together with a name | Only files that meet all of them | ✓ |
| SY-15 | A package, by name and size; contents only | Copied whole or not at all | ✓ |
| SY-16 | An expression that is not valid | Refused, nothing copied | ✓ |
| SY-17 | A folder that can't be read; a file that can't be read and doesn't match | Error that names the folder, the rest copied; the file is not mentioned | ✓ |
| SY-18 | A file in the target in place of a folder, with and without a match in that folder | Refused; copied | ✓ |
| SY-19 | Decode a sync saved before filters existed; save and load one with filters | No filters; unchanged | ✓ |
| SY-20 | Many matches, more than one run of rsync takes | All copied; tags too | ✓ |
| SY-21 | Times around a date: daily, weekly, monthly on day 31 in February, over the end of a year, in an hour the clocks leave out | The last one before and the first after | ✓ |
| SY-22 | `isDue` for a new schedule, after its time, after a run, after a year away | No; yes; no; yes | ✓ |
| SY-23 | Decode a sync saved before schedules existed; save and load one with a schedule | None; unchanged | ✓ |

### 5.2 `Tests/StateUnitTests.swift`: settings, window and navigation

Source: `Sources/AppStore.swift`, `WindowState.swift`, `BrowserModel.swift`, `KeyboardNavigation.swift`, `CollectionsVault.swift`, `DropShelf.swift`

| ID | Case | Expected | |
| --- | --- | --- | --- |
| AS-01 | `moveNote(old → new)` with notes on `old`, `old/in`, `older` | First two follow; `older` untouched | ✓ |
| AS-02 | …pins, recents and workspace paths inside `old` | All rebased | ✓ |
| AS-03 | …bookmarks on `old` and `old/in` named `Mine` | First renamed to `new`; `Mine` keeps its name | ✓ |
| AS-04 | `setNote("  hi ")`, then `setNote("  ")` | `hi`, then removed | ✓ |
| AS-05 | `addWorkspaceURL`: https, same https, ftp, unknown workspace | `true, false, false, false` | ✓ |
| AS-06 | `addRecent` 60 times, then an existing one | At most 40, no duplicates, latest first | ✓ |
| AS-07 | `setSidebarLabel` with `"  Tidy "`, then `" "` | `Tidy`, then the default | ✓ |
| AS-08 | Hide a row twice, hide one in another group, restore the first group | Counted once; other group stays hidden | ✓ |
| AS-09 | `nsAppearance` for `light`, `system`, an unknown value | `.aqua`, `nil`, `.darkAqua` | ✓ |
| AS-10 | Change a value, `flushState()`, create a new `AppStore` | Value restored | ✓ |
| AS-11 | `store.json` contains `{broken` | Defaults load; original bytes kept in `store.corrupt-<time>.json` | ✓ |
| AS-12 | `addToCollection([a, a, b])`, then `[a]` | `2`, then `0` | ✓ |
| AS-13 | Encode a `PersistedState` with **every** field set to a non-default value, load through `AppStore`, flush, decode | All fields equal. Guards against a setting missing from `init` or `save` | ✓ |
| AS-14 | Decode a store with only the required keys | Loads with documented defaults | ✓ |
| AS-15 | `resetToDefaults()` on the AS-13 store | Favorites, tags, network, workspaces, collections, notes, syncs and open tabs kept; every other field equals a first start | ✓ |
| AS-17 | `locationRows` with and without a phone | AirDrop, Applications, (iCloud Drive), Downloads, Desktop, Pictures, Music, Documents, iPhone if connected, Trash, added folders | ✓ |
| AS-37 | Hide AirDrop in the sidebar, then show it | Gone; back in its own place | ✓ |
| AS-18 | `quickPreview` on the same file three times, then on another twice, with Quick Look chosen | Opens, closes, opens, switches, closes | ✓ |
| AS-20 | `nearestEnd` for a sidebar row dropped over a group below, above, its own, and with no rows | End, start, `nil`, `nil` | ✓ |
| AS-21 | `reorderSidebar` while some saved rows are away | They keep their place in the saved order | ✓ |
| AS-22 | Rename a folder in `/tmp` that has a note; macOS reports it as `/private/tmp` | The note follows | ✓ |
| AS-23 | Load a store that still has the AirDrop row under Locations | Its place, name and removal are dropped, the rest stays | ✓ |
| AS-24 | Steps of the space between icons, and a stored step out of range | Seven, rising, 14 pt in the middle; the nearest valid step | ✓ |
| AS-25 | Move a photo of a memories collection within its month and to another month; add one later | Moved, unchanged, at the end of its month | ✓ |
| AS-26 | Step to another item in Quick Look and in Peek, with one item selected and with two | The selected item follows and is scrolled to; two selected items stay selected | ✓ |
| AS-27 | Move a folder that is used by a sync, a saved layout, a collection, Downloads, the photo frame and the sidebar | All of them follow, also the icon of the drive and of an added location | ✓ |
| AS-28 | The icons offered for sidebar rows | More than 200, each a symbol macOS knows, none twice | ✓ |
| AS-29 | `setSidebarIcon` with a listed icon, an unknown one, then `nil` | The icon, none, nothing stored | ✓ |
| AS-30 | Tags no file has, with only a color, only a place in the order, only a hidden row; one deleted; start again | Listed, except the deleted one | ✓ |
| AS-31 | Clear that color, show the hidden row again, reset to defaults | The tags stay listed | ✓ |
| AS-32 | Rename an added location that has a name, an icon and a place of its own; its new path was listed before | The row keeps all three, and is listed once | ✓ |
| AS-33 | `applyAppIcon` again with the same icon, then another one chosen | Not drawn again; drawn | ✓ |
| AS-34 | `saveIcon` on an app: the usual icon, others, the same again, after an update removed it, the usual one again | Written only when the app doesn't have it | ✓ |
| AS-35 | Up and down in Peek from a list, and in Quick Look from icons in rows of two | The item before or after; a row up or down; nothing at the edges | ✓ |
| AS-36 | With Quick Look open, select another item in the window, then two, then close it and select again | It shows the other item, stays there, and stays closed | ✓ |
| CS-01 | Change the store with sync off | Nothing in iCloud Drive | ✓ |
| CS-02 | Turn it on | One file with the shared items; paths as `~/…`; no recents or servers | ✓ |
| CS-03 | Turn it on on a second Mac with its own items, note and settings | Settings taken over, items of both kept, both notes joined | ✓ |
| CS-04 | What the second Mac has afterwards | No servers or recents from the first; `store.before-sync.json` written | ✓ |
| CS-05 | Delete on one Mac; then change different things on both at once | Gone on both; both changes arrive; an own backdrop stays on its Mac | ✓ |
| CS-06 | Reorder favorites on one Mac | Same order on the other | ✓ |
| CS-07 | Change only what isn't shared, wait | The file isn't written | ✓ |
| CS-08 | Entries and a choice only a newer version knows | Kept in the file, not used here | ✓ |
| CS-09 | A damaged file, then a readable one | Reported and never overwritten; the changes are sent afterwards | ✓ |
| CS-10 | Delete the file by hand | Written again, nothing lost on either Mac | ✓ |
| CS-11 | A second file made by iCloud (`… 2.json`) | Merged into the first | ✓ |
| CS-12 | Quit right after a change; change with sync off again | Sent; not sent | ✓ |
| CS-13 | Reset to defaults, then turn it on again | Sync off and the file untouched; the layouts come back | ✓ |
| CS-14 | Start again with sync on | On, with the same items | ✓ |
| CS-15 | No iCloud Drive on this Mac | Reported, no folder made | ✓ |
| CS-16 | Merge two documents in both orders, with equal times and deletions | The same result | ✓ |
| CS-17 | Turn it on on two Macs with tag colors, hidden, created and deleted tags and an order | Tags of both kept; the shared color wins; other hidden rows stay on their Mac | ✓ |
| CS-18 | Change different tags on both at once; then a new order | Both changes and the order arrive | ✓ |
| CS-19 | Rename a tag, delete one, use the deleted one again; wait | The other Mac's lists follow; the file isn't written again | ✓ |
| CS-20 | Start with what a version without tag sync had noted | The shared colors are taken over, the Mac's other ones sent | ✓ |
| CS-21 | The folder in iCloud Drive: after turning sync on, with a second Mac, with another app icon, and deleted | It has the app's icon; not written again; the new icon; set again | ✓ |
| WS-01 | `transfer` onto a clash without a resolution | `pendingConflict` set; no file changed | ✓ |
| WS-02 | `transfer` as a move with `.replace` | New content in place, `Moved 1 item to …` | ✓ |
| WS-03 | `undoLast` after WS-02 | Both original files back; `Undid last action (1 item)`; `canRedo` is true | ✓ |
| WS-04 | Two panes, `swapPanes` | Folders exchanged | ✓ |
| WS-05 | `saveCurrentLayout` with a blank name, then `" L "` | Ignored, then saved as `L` with 2 paths | ✓ |
| WS-06 | `applySavedLayout` from a single pane | Layout becomes side by side | ✓ |
| WS-07 | `tidyFolder` | Shows Smart Downloads for that folder | ✓ |
| WS-08 | Move a noted folder, then undo | Note follows both ways | ✓ |
| WS-09 | Apply a saved layout whose second folder was deleted | No crash; the pane stays where it was | ✓ |
| WS-10 | `recordUndo` 55 times | 50 steps kept, the oldest five dropped | ✓ |
| WS-11 | `recordUndo([])` | Ignored; `canUndo` stays false | ✓ |
| WS-12 | `forgetMissingUndoSteps` with trashed items that still exist, are gone, or are mixed | Fully missing steps removed, mixed steps keep what exists, moves untouched | ✓ |
| WS-13 | `isTrash` for the home Trash, a normal folder, and `.Trashes/<own uid>` and `.Trashes/1` on a drive | `true, false, true, false` | ✓ |
| WS-14 | `undoLast` twice without waiting, with two steps recorded | Only the newest is undone; the second call is ignored while the first runs | ✓ |
| WS-15 | `FolderSetMenuItems.names` for two folders both called `S` | Parent added: `q1/S`, `q2/S` | ✓ |
| WS-16 | `replays` after two moves, an undo and a redo | 1 after the undo, 2 after the redo; new actions don't count | ✓ |
| WS-17 | `recordings` with a full history, and a step recorded while `forgetMissingUndoSteps` runs | Goes up with every step although the count stays 50; the new step is kept | ✓ |
| WS-18 | Apply several saved layouts in a row, and open another folder while a layout is being applied | The last layout wins; the opened folder stays | ✓ |
| WS-19 | Three moves, then `undo(steps: 2)` | The newest two are back, in the right order; one status message; `replays` is 1 | ✓ |
| WS-20 | `redo(steps: 9)` with two undone steps | Both done again with the same titles and identities | ✓ |
| WS-21 | `undo(steps: 3)` when the second one's old name is taken | The newest is undone, then it stops with an error; nothing overwritten, the oldest not tried | ✓ |
| WS-22 | The same again after the name is free | All undone | ✓ |
| WS-23 | `undo` with nothing to undo, `redo(steps: 0)` | Ignored | ✓ |
| WS-24 | `HistoryStep.changes` of a batch rename that swaps two names | Two renames; the temporary names don't show | ✓ |
| WS-25 | `HistoryStep.title` without a status message: replace, trash, rename, create | Says what was done; what Replace moved to the Trash isn't counted | ✓ |
| WS-26 | `HistoryStep.changes` of an undone copy and move | The copy is in the Trash, the moved item in its old place | ✓ |
| FC-01 | `FolderComparison.compare` by size and date: equal, 1.5 s apart, newer, older, other size, other case, nested, package, file against folder | Marks of the left side; inside subfolders only differences | ✓ |
| FC-02 | The same, right side | Newer and older turned round; a folder only here is not looked into | ✓ |
| FC-03 | Its summary | Counts of the top level only | ✓ |
| FC-04 | By contents | Another date is still the same, equal size with other bytes is different | ✓ |
| FC-05 | Without subfolders | Folders on both sides stay unmarked; packages are compared | ✓ |
| FC-06 | Hidden files shown in both panes | Hidden file marked; `.DS_Store` never | ✓ |
| FC-07 | `KnownContents` asked twice, then after a change | Read once, and once more after the change | ✓ |
| FC-08 | An unreadable subfolder; a missing folder | `unknown`, not `same`; throws | ✓ |
| FC-09 | A cancelled comparison | `cancelled` | ✓ |
| FC-10 | Compare with a single pane | Not available | ✓ |
| FC-11 | Both panes at the same folder | Asks for two folders | ✓ |
| FC-12 | Marks of the listed items after opening another folder | Every item has its mark | ✓ |
| FC-13 | An item inside a folder only here; an item elsewhere | Only here; none | ✓ |
| FC-14 | Select missing or newer, and all differences | Selected in both panes | ✓ |
| FC-15 | Show only differences | The same items leave the listing and the selection | ✓ |
| FC-16 | Copy what is missing to the other pane | Compared again; nothing missing | ✓ |
| FC-17 | Stop comparing | Marks gone, all items listed | ✓ |
| FC-18 | Third pane compared with the first, then two panes | The comparison ends with its pane | ✓ |
| FC-19 | Hidden items: shown in one pane only, and deep inside a folder | Marked only where they are listed; a folder that differs only in a hidden file is different | ✓ |
| FC-20 | The other pane while two of three panes are compared | Always the compared partner | ✓ |
| FC-21 | Show only differences in the tree, with an item selected inside a folder that disappears | That item is no longer selected; a visible one stays selected | ✓ |
| FC-22 | Compare with a folder that can't be read | The comparison ends and says why | ✓ |
| KN-01 | `GridNavigation.target` in two sections of 5 and 4 items, rows of 3 | Up and down keep the column, cross sections and stop on a short row; the ends don't wrap | ✓ |
| KN-02 | `GridNavigation.columns` for widths around a column boundary, and 0 | As many as fit, at least 1 | ✓ |
| KN-03 | Arrows, `⇧` with arrows, First and Last in a list | Selection moves, grows and shrinks from its anchor; the view is asked to scroll there | ✓ |
| KN-04 | Left and right in a list; an arrow after selecting with the mouse | Ignored; continues from the clicked item | ✓ |
| KN-05 | Type-select: a letter, a space inside a name, accents, a pause | Matching name selected; without a match the next name in order; a pause starts over | ✓ |
| KN-06 | Column view: right, last, `⇧` up, typing, left | Goes into the folder and back; the columns stay in step | ✓ |
| KN-07 | `IconHitArea.area` for a file card, a folder in a tall card, an icon wider than the card | The icon and the name without the margins; never outside the card | ✓ |
| KN-11 | The gallery with nothing selected: right, left, `⇧` right, last | Goes on from the first item, which is the one shown | ✓ |
| KN-10 | Column view: a preview steps from an open folder to a file, and back | The file is selected and the deeper column closes; the folder opens again | ✓ |
| KN-12 | Column view: a preview of a file in a deeper column, and of the folder it is in | Each steps through its own column, and the selection follows | ✓ |
| BM-01 | Back, forward, then navigate elsewhere | Forward history cleared | ✓ |
| BM-02 | `goUp` from a subfolder, and at `/` | Parent; no change | ✓ |
| BM-03 | Navigate A → B → C quickly, before A loads | Items belong to C only | ✓ |
| BM-04 | 1,500 mixed names (accents, numbers, signs, equal values) by every sort key, both ways, with and without folders first | The same order as sorting a few items at a time, and its exact reverse | ✓ |
| BM-05 | A folder of 300 files read at once, one with a tag and one path that is gone | The same items in the same order as one by one; the tag is there | ✓ |
| BM-06 | Back to a folder that changed meanwhile | The old items at once, then the new ones | ✓ |
| BM-07 | `goUp` to a folder opened before | The folder just left is selected at once, and stays so | ✓ |
| BM-08 | `arrival`: into a folder, back up, elsewhere, then a refresh | Forward, back, elsewhere; a refresh moves nothing | ✓ |
| BM-09 | Another folder while a quick filter is on | All its items, and they stay | ✓ |
| BM-10 | Back to a folder after sorting the other way, and after the folder is gone | The new order; empty | ✓ |
| BM-11 | `tabDirection` for a tab before and after the active one | Back, forward | ✓ |
| BM-13 | Back and forward between folders opened before while the search field filters | All items at once, and no filter | ✓ |
| BM-14 | `tabDirection` after opening a page and a search in the same tab, and after going to other tabs | Elsewhere for the first two; the side of the tab | ✓ |
| BM-12 | `WindowChrome.isTranslucent` with Reduce Transparency or Increase Contrast | Only without both | ✓ |
| VS-01 | Unlock an unencrypted collection, `checkIdle(0)` | Unlocks without a password; never idles out | ✓ |
| VS-02 | Encrypted collection: wrong password, right password, `checkIdle(0)` | Error, unlocked, locked with `entries` empty | ✓ |
| SH-01 | `ShelfController.hold` with the same file in two calls | Held once | ✓ |
| SH-02 | …the same file twice in **one** call | Held once | ✓ (was KD-3) |
| SH-03 | …with an `https` URL | Ignored | ✓ |
| SH-04 | `ShelfController.notchSize` for a screen with and without a notch | The gap between the two areas at the top; nil | ✓ |
| SH-05 | `ShelfController.drawerFrame` on a second screen | Centered at its top edge | ✓ |

### 5.3 `Tests/ToolsUnitTests.swift`: scanners, formatting and layout

Source: `Sources/SmartCleanView.swift`, `SpaceLensView.swift`, `AIAgentsView.swift`, `NetworkConnect.swift`, `ScriptRunner.swift`, `Models.swift`, `Theme.swift`, `Localization.swift`

| ID | Case | Expected | |
| --- | --- | --- | --- |
| CL-01 | `findDuplicates`: two equal 1,000,000-byte files, two equal 999,999-byte files | Only the larger pair, `1.bin` kept and `2.bin` spare | ✓ |
| CL-02 | `CleanScanner.scan()` with planted files: `.dmg` aged 31 days, one aged 29 days, download aged 91 days | Old installer in `installers`, 91-day file in `old_downloads`, 29-day installer in neither | ✓ |
| CL-03 | `scan()` results | Every category except `unused_apps` has URLs only inside the test home; `trash` is `.empty`, all others `.trash` | ✓ |
| SL-01 | `BubblePacker.pack` with 0 and 1 radii | `[]`, `[.zero]` | ✓ |
| SL-02 | …with 10 mixed radii | No two circles overlap | ✓ |
| SL-03 | `BubbleLayout.items` with 20 sized entries | 14 bubbles plus `__other__` holding the remaining total | ✓ |
| SL-04 | `BubbleLayout.place` in 600×400 and in a zero size | All circles inside the area; empty | ✓ |
| AG-01 | `formatTokens` 999, 1000, 1,500,000 | `999`, `1.0K`, `1.5M` | ✓ |
| AG-02 | `formatTokens(999_999)` | `1.0M` | ✓ (was KD-4) |
| AG-03 | `usageBuckets(7)` with one valid log line (10 + 5 + 100) and one broken line | 7 buckets, total 115, no crash | ✓ |
| AG-04 | `usageBuckets` for 1 and 30 days | 1 and 10 buckets | ✓ |
| AG-05 | `projects` with a planted `CLAUDE.md`, `AGENTS.md` and `.mcp.json` | Agents Claude and Codex, MCP count 1 | ✓ |
| NE-01 | `NetworkEndpoint` with credentials / http / ` SMB://H/s ` | `nil` / `nil` / accepted as `smb` | ✓ |
| NE-02 | `sanitizedAddress("smb://u:p@h/s?x=1#y")` | `smb://h/s` | ✓ |
| SR-01 | `ScriptRunner.quoted("it's")` | `'it'\''s'` | ✓ |
| SR-02 | `launcherText` for a path containing `$(touch pwned)`, a backtick and a newline; run it with `/bin/zsh` in a scratch folder | Script runs; no `pwned` file created | ✓ |
| SR-03 | `shebang` of `#!/bin/sh; rm x` and `#!python` | `nil` for both | ✓ |
| SR-04 | Turn `store.runScriptsOnOpen` off and on (in `StateUnitTests.swift`) | `ScriptRunner.runsOnOpen` follows | ✓ |
| FM-01 | `Formatters.size(0)`, `amount(0)`, the size of an empty folder, its summary | Empty, `0 …`, empty, item count only | ✓ |
| FM-02 | `RelativeDate.string` for nil, now, yesterday | Empty, `Today, HH:mm`, `Yesterday` | ✓ |
| FM-03 | `shortPath` for the home folder and `home/a/b` | `~`, `~/a/b` | ✓ |
| FM-04 | `shortPath` for a sibling: home is `/Users/anna`, path is `/Users/annabel/x` | Full path | ✓ (was KD-5) |
| FM-05 | `largestFirst` with two items of the same size | Largest first, those two by name | ✓ |
| FM-06 | `Formatters.exact` of 354,123 and 12 bytes | Rounded size and every byte; 12 only once | ✓ |
| FM-07 | `Formatters.short` around the unit and rounding boundaries; `iconSummary` of a folder not counted to the end | Three digits (`1.00 GB` for 999.96 MB); no `≥`, which `summary` keeps | ✓ |
| DS-01 | Free space when macOS gives 0 or nothing for the figure with purgeable space | The plain free space | ✓ |
| DS-02 | Free space of the home folder; of a missing folder | Above 0, at most the total; `nil` | ✓ |
| FN-01 | `FolderNote` with one open and two done items | `todos` holds the three titles, the last two done | ✓ |
| FN-02 | `toggling` first, second, out of range | Ticked, unticked, unchanged | ✓ |
| LO-05 | “%lld items” for 1 and 2 in every language | Singular and plural as the language needs | ✓ |
| LO-06 | Messages about copied, moved and restored items | Verb and noun agree with the number; no stray “s” | ✓ |
| LO-07 | Every entry of the plural tables | The form for “more” equals the plain table | ✓ |
| LO-08 | A text with two counts, for 1 and 2 | Each number has its own form | ✓ |
| LO-09 | Sentences about one item, and “1 of 1” and “1 of 3” | Verb, noun and adjective agree with the number | ✓ |
| LO-10 | A count with a folder name after it | Both filled in; the noun agrees with the number | ✓ |
| LO-11 | The summary of a comparison for 1 and 2 items | Each number has its own form | ✓ |
| LO-12 | Extracted archives in Italian, 1 and 2 | The participle agrees with the number | ✓ |
| LO-01 | `L10n.s` for 1 and 2 in `en`; 2 in `es` | `""`, `"s"`, `""` | ✓ |
| LO-02 | Every `AppLanguage`; every key such as `sidebar.trash` that `Sources/` asks for | `resolvedCode` is a known language; no key is shown raw in any language | ✓ |

### 5.4 `Tests/FeatureUnitTests.swift`: window actions, Space Lens, search, previews and helpers

Source: `Sources/FileActions.swift`, `WindowState.swift`, `AppStore.swift`, `SpaceLensView.swift`, `SearchView.swift`, `CommonFilePreview.swift`, `SyncEngine.swift`, `ProtectedArchive.swift`, `CollectionModel.swift`, `TagsView.swift`, `FinderTagPreferences.swift`, `Utilities.swift`, `AIAgentsView.swift`

No case here sends anything to the Trash.

| ID | Case | Expected | |
| --- | --- | --- | --- |
| WA-01 | Rename a noted file from the window, then undo | New name selected; the note follows both ways | ✓ |
| WA-02 | Rename to a name that is taken | Error shown, nothing to undo, both files intact | ✓ |
| WA-03 | New File twice | `untitled.txt`, `untitled 2.txt`; each selected and its name asked for | ✓ |
| WA-04 | New Folder named `"  Made "` | `Made` created and selected | ✓ |
| WA-05 | Compress two files | `Archive.zip`, `Created 1 archive` | ✓ |
| WA-06 | Extract a good archive and a broken one | Error shown; the finished part can be undone | ✓ |
| WA-07 | Extract a file that is no archive | Nothing happens | ✓ |
| WA-08 | Copy to the other pane, with one pane and with two | Ignored; copied | ✓ |
| PG-01 | Open two Markdown files in a row, then close | Back to the page before the first | ✓ |
| PG-02 | Protect a locked file, a plain file and a web link | Only the plain file is offered | ✓ |
| PG-03 | Open a plain and a locked file together | Asks to unlock the locked one | ✓ |
| PG-04 | Selected files on Home, in a folder, while searching, during Peek | Only in the folder | ✓ |
| PG-05 | Get Info with nothing selected | The folder on screen | ✓ |
| PG-06 | `PeekState.url` with an index out of range | `nil` | ✓ |
| PG-07 | Back from a Markdown file, a tool page, Home and a search; Forward and Enclosing Folder from a page | Back returns to the folder left, then goes through its history; the folder is always on screen | ✓ |
| PG-08 | Delete a workspace with only files, then one with a note | The first goes at once; the second only after confirming; Home is shown; files stay on disk | ✓ |
| PG-09 | Compress, Move to Other Pane, Quick Look and Move to Trash on Home, a tool page, while searching and during Peek, with a file still selected in the folder behind; then in the folder | Nothing happens to the hidden selection; in the folder the commands work again | ✓ |
| PG-10 | `FileCommandState` without a selection, with one, with two panes, on Home | Only commands that would do something are on | ✓ |
| PG-11 | Enclosing Folder on Home, in a folder, in the top folder of every mounted drive, on the computer page; then Back | Off on Home and the computer page; the folder above; the computer page; Back returns to the drive | ✓ |
| PG-12 | The computer page without and with a drive selected, while searching, and after leaving it: Open, Get Info, Quick Look, Favorites, Terminal, sharing | They act on the selected drive, and never on the folder behind the page | ✓ |
| PG-13 | The computer page in a tab: switch away and back, New Tab, open a folder, Back, restore, and from a tag page | The tab keeps the page and its title until a folder is opened in it; New Tab copies it; the page takes the place of the tag in the same tab | ✓ |
| PG-14 | Get Info set to Finder Plus, then to Finder: one item, the folder on screen, 11 items, and when Finder refuses | The app's own sheet; Finder's window; the sheet for more than 10 items and when Finder refuses | ✓ |
| AD-01 | AirDrop with nothing selected: Custom while searching, Built-in, and without a window | The page, with search closed; Finder's window; Finder's window | ✓ |
| AD-02 | AirDrop with a file, and when AirDrop can't take it | macOS's sheet, no page; the page | ✓ |
| AD-03 | Add a link, files twice and a file already listed to the page | The link is refused; each file once | ✓ |
| AD-04 | Send when AirDrop is off, then when it is on | A note; the whole list is handed over and stays until it is sent | ✓ |
| AD-05 | Cancel in the sheet; a failure | No note; a note. The files stay in both cases | ✓ |
| AD-06 | Two files are sent while a third was added | Only the third is left; nothing changes on the disk | ✓ |
| AD-07 | Send when a file is gone | Nothing is sent, the file leaves the list; the next Send works | ✓ |
| AD-09 | Files dropped on AirDrop in the sidebar, with Custom and with Built-in | They wait on the page; macOS's sheet | ✓ |
| GT-01 | The repository of a subfolder, of a folder outside one and of `.git` itself | The nearest folder with `.git` and its branch; none; none | ✓ |
| GT-02 | Commit and push with nothing there, then a first commit | A reason for each; everything but ignored files | ✓ |
| GT-03 | Changed, deleted, renamed and new files with spaces and accents, and a repository inside | Each kind once; the inner repository is left out | ✓ |
| GT-04 | The standard message for one file of each kind, several and none | Add, Delete, Rename or Update, with the name or the number | ✓ |
| GT-05 | Commit only what is staged; commit everything when a hook refuses | The rest stays; what was staged before is staged again | ✓ |
| GT-06 | Cancel while a hook runs | Stops in time, nothing committed, no lock left | ✓ |
| GT-07 | Commit without a name and address; a message starting with `-` and with a `#` line | A reason; the message is kept as typed | ✓ |
| GT-08 | Push and pull without a server, a new branch, nothing to send, one commit | A reason; added; 0; 1 | ✓ |
| GT-09 | Push when the server is newer, then pull with commits on both sides | Refused; merged and sent | ✓ |
| GT-10 | Pull with uncommitted changes, to other files and to the same one | Pulled; refused. The changes stay | ✓ |
| GT-11 | Pull with the same line changed on both sides, with merge and with rebase | The file is named and everything is as before | ✓ |
| GT-12 | Commit and pull during a conflict from elsewhere | Refused, and the merge is left alone | ✓ |
| GT-13 | A worktree, and no branch checked out | Its branch; all three refused | ✓ |
| GT-14 | The window: refuse and allow Git, push, leave the repository | Asked until allowed, then not again; busy while pushing; dimmed outside | ✓ |
| AD-08 | Received files among downloads from a browser, plain files and a received folder | Only those from AirDrop, at most the limit; none for a missing folder | ✓ |
| PG-15 | Click a favorite, a tag and the computer page that another tab already shows, with one and two panes and from Home | It opens in the selected tab and pane; the other tab stays as it was | ✓ |
| SH-01 | Press the default button of the New Folder sheet | The folder is made; no crash | ✓ |
| SH-02 | The same for New Folder with Selection | Both files are inside | ✓ |
| SH-03 | The same for Rename | No crash | ✓ |
| SH-04 | New Folder where “untitled folder” is taken | “untitled folder 2” is proposed and made | ✓ |
| RN-01 | Part of a name selected first: `a.txt`, folder `Trip v1.2`, `.zshrc`, `é.tar.gz` | `a`, all, all, `é.tar` | ✓ |
| RN-02 | Return on a selected icon | The name can be typed at once, without the extension | ✓ |
| RN-03 | Type a name, Return | Renamed on disk | ✓ |
| RN-04 | Type a name, Esc | Unchanged, and typing has ended | ✓ |
| RN-05 | Rename from a menu, in the icon view and in the list | The name is edited in place; the list asks in a sheet | ✓ |
| TD-01 | Rename a file, then sort the folder by kind | Both are in the Undo history; only the second counts as a sort | ✓ |
| TD-02 | Undo once after sorting | The files are back; the rename stays | ✓ |
| TD-03 | Sort when a name was taken after planning | Stops, overwrites nothing, and the finished part can be undone | ✓ |
| SB-01 | `⌥⌘S`, held down, `⌘S`, `⇧⌥⌘S`, `⌥⌘K`, and `⌥⌘S` in another window | Only the first toggles this window's sidebar | ✓ |
| MO-01 | Twelve selected items for a context menu, sorted Z to A; the same for unlisted items | In the order listed; by name | ✓ |
| OB-01 | Why a folder can't be listed: no permission, deleted, empty, readable | no access, missing, nothing, nothing | ✓ |
| OB-02 | Open a folder without permission, then allow it and refresh | The reason, then its files | ✓ |
| OB-03 | Both reasons in every language | Translated | ✓ |
| TB-01 | Restore tabs with an unknown layout and focus indexes 9 and -4 | Single pane; index kept in range | ✓ |
| TB-02 | Restore a tab with only one stored pane folder | The others use the tab's folder | ✓ |
| TB-03 | Restore a session with a relative path and active index 40 | That tab left out; the last one active | ✓ |
| TB-04 | Cycle the focus through three panes, then use fewer | Wraps; stays in range | ✓ |
| TB-05 | Split a tab with each choice of New panes show; add a third pane later; an unknown stored choice | Copy of the active pane with its view; the computer page; top of the drive; the tab's first folder, then what the pane showed last. Panes already shown and the recents stay as they were | ✓ |
| TB-06 | The computer page in one of two panes: focus, commands, copy to it, Swap Panes, open a drive, Up, Back, one pane again, restore, a saved layout | Only that pane is at the page; nothing acts on the folder behind it; it is kept by swapping, restoring and saved layouts | ✓ |
| TB-07 | New Tab with each choice of New tabs show; Open in New Tab; a layout chosen with no tab open | The active pane's folder with its view; the computer page; the folder asked for; a folder | ✓ |
| TB-08 | A new window with each kind of New windows show: Home, the computer page, a folder, a missing folder; beside restored tabs, twice; with the last folder opened on launch | Opens there with nothing to go Back to; Home when missing; restored tabs stay and one tab is added once; the last folder in the first window only | ✓ |
| TB-09 | Open every page but Home, then Home and the folder; read unknown and damaged saved names | One tab with the title and icon of the page; it stays while Home is shown; the folder comes back; unknown names are ignored | ✓ |
| TB-10 | Pages in two tabs: New Tab, switch, Back twice, close both, then open a page with no tab left | New Tab shows the folder; each tab keeps its page; Back goes to the tab the page was in; Home after the last one; a new tab for the page | ✓ |
| TB-11 | A search in a tab: switch away and back, duplicate, close, Home with a search of its own, open a folder; Back from another tab | The tab is named after the search and keeps its term, scope and filters; other tabs and Home are not affected; opening something ends it; Back brings it back | ✓ |
| TB-12 | Markdown files and Tidy in two tabs | Each goes back to its own folder; each tidies its own folder | ✓ |
| TB-13 | Open a page and Tidy from Home twice, then a page from the sidebar | A tab of its own, once; the sidebar uses the selected tab | ✓ |
| TB-14 | Restore tabs with a workspace over two panes, Tidy and a search; turn workspaces off; delete the workspace | Pages and panes come back; the search term is not saved; without the workspace the tab shows its folder | ✓ |
| TB-15 | Two drawn search tabs with different result filters; switch between them, then type | Each keeps its filter; a new term clears only that one | ✓ |
| TS-01 | Files held over a tab, over it only briefly, and from one tab to the next | Opens after the delay; passing over opens nothing; the last tab counts | ✓ |
| TS-02 | A file and a tab dragged over the real tab bar, in its three styles | The file opens the tab and stays where it is; the tab goes behind the one it is dropped on | ✓ |
| TS-03 | Other text dropped on a tab after a tab was dragged | No tab moves | ✓ |
| TS-04 | The list's own mark on the sidebar row under a drag | Off: the rows and the line show the target | ✓ |
| TS-05 | A file dropped on an added location in the real sidebar | It moves into that folder; the favorites stay as they are | ✓ |
| TS-06 | Files dropped on a favorite folder, on the header and below the last favorite | Added there to the favorites; the files stay where they are | ✓ |
| TS-07 | A file dropped on a tag in the real sidebar | Gets the tag and stays where it is; the page doesn't open | ✓ |
| TS-08 | A file held over a tag | Its page opens after the delay | ✓ |
| SL-01 | Files held over a folder in icon view, and over it only briefly | Opens after the delay; passing over opens nothing | ✓ |
| SL-02 | The pointer rests over a folder in what just opened, then moves | Opens only after it moves | ✓ |
| SL-03 | Drop on a folder inside the opened one | The file moves there | ✓ |
| SL-04 | A folder held over itself | Doesn't open | ✓ |
| SL-05 | Files held over a folder in the tree | It expands in place | ✓ |
| SL-06 | Files held over a folder in columns, then dropped below the folders of the next column | Its column opens; the file goes to that column's folder | ✓ |
| SL-07 | Files held over and dropped on the startup disk | Opens it; the drop is refused and the file stays | ✓ |
| SL-08 | Files dropped on a drive that can be written to | They go to the drive | ✓ |
| PL-01 | Add a favorite by two spellings of its path, and a web link | Held once; removed by either spelling | ✓ |
| PL-02 | Add a location: folder, same folder, file, missing, web link | Only the folder, once | ✓ |
| PL-03 | `sidebarItem` for an added location, the Trash, any folder | `.location`, `.trash`, `.folder` | ✓ |
| PL-04 | `downloadsURL` with and without a chosen folder | Chosen folder; `~/Downloads` | ✓ |
| PL-05 | Rename a tag to one that exists | Joined; the existing colour stays, hidden state carries over | ✓ |
| PL-06 | Delete a tag | Colour, place and hidden state removed | ✓ |
| PL-07 | Rename, join and delete a tag that a sync filters by | The filter follows; the deleted tag stays in it | ✓ |
| SM-01 | Measure a Photos library and a link | Skipped; 0 bytes | ✓ |
| SM-02 | Scan a folder | Every item, largest first | ✓ |
| SM-03 | Select all, folders, files, none; toggle one | Skipped items never selected | ✓ |
| SM-04 | Open, back, forward, up, open elsewhere | History as in a browser; opening clears forward | ✓ |
| SM-05 | Up at `/` | No change | ✓ |
| SM-06 | Remove entries | Gone from the list | ✓ |
| SM-07 | Add a file, rescan | Listed | ✓ |
| SM-08 | Remove selected entries in a folder below `/private` | No longer selected | ✓ (was KD-7) |
| SE-01 | Search names in a folder | Folders first, then this folder, then deeper; no hidden files, nothing inside apps | ✓ |
| SE-02 | …with file contents | Text files too, not other formats | ✓ |
| SE-03 | The same through `SearchModel` | Results counted per kind | ✓ |
| SE-04 | Snippet of a content match | The matching line, trimmed | ✓ |
| SE-05 | Snippet without contents search; blank search text | None; results cleared | ✓ |
| SE-06 | Scope title with and without a folder name | `In “Trip”`; `Current folder` | ✓ |
| SE-07 | As many matches as are shown at most, fewer, none | Only the first says that there are more | ✓ |
| SE-08 | Copy in the search results, then after moving to the next one | The selected file or folder is on the clipboard (a private one) | ✓ |
| SE-09 | Copy with the caret in the search field, with text selected in it, in another field, with search closed | The result only in the first case | ✓ |
| SE-10 | Show in Folder for a result at the end of a long folder, in every view: the open folder, another one, and one with a quick filter that hides it; also a folder | It is selected and scrolled to | ✓ |
| FI-01 | ⌘K while searching | The text becomes the filter; search closes | ✓ |
| FI-02 | Filter by a word with accents in some names | Found without regard to case and accents; counted | ✓ |
| FI-03 | ⌘F while filtering | The text is searched for; the folder is whole again | ✓ |
| FI-04 | The button in an empty field, twice | Filter, then search, without a results page | ✓ |
| FI-05 | Filter with a hidden item selected | Only what is shown stays selected | ✓ |
| FI-06 | New Folder the filter would hide | Shown and selected; the filter ends | ✓ |
| FI-07 | Rename an item so that it no longer matches | It leaves the list; the filter stays | ✓ |
| FI-08 | Open another folder, go back | No filter | ✓ |
| FI-09 | ⌘K on Home | Nothing | ✓ |
| FI-10 | Filter with the selection in a deeper column | Only that column is filtered | ✓ |
| FI-11 | Filter hides the folder whose column is open | Its column closes, nothing is selected | ✓ |
| PV-01 | Preview UTF-16 text, also with a stray last byte | Readable | ✓ |
| PV-02 | Preview a binary file named `.txt` | Not shown as text | ✓ |
| PV-03 | Text of exactly 512 KB; longer, cut inside a letter | Whole; cut, with a note | ✓ |
| PV-04 | A missing and a protected file | Unavailable; protected | ✓ |
| PV-05 | Show a picture, save it again, show it again | The new picture | ✓ |
| SY-08 | Run a sync twice at once | Runs once; result saved | ✓ |
| SY-09 | Run a sync whose source is gone | Error saved with the sync | ✓ |
| SY-10 | Cancel a job before it starts | `CancellationError`, nothing copied | ✓ |
| SY-11 | `listedPath` for files, folders, odd bytes, links, short lines | Paths; `nil` for the last two kinds | ✓ |
| SY-24 | Run what is due: one due, one not, one by hand, one with its target away | Only the first runs, once; the last one waits | ✓ |
| SY-25 | The missing target comes back | It runs and no longer waits | ✓ |
| PR-01 | Unlock without a master password; create an empty one | `noMaster`; `emptyPassword` | ✓ |
| PR-02 | Back up the record onto itself | Refused, unchanged; readable by the owner only | ✓ |
| PR-03 | Records with too few or too many rounds, or another version | Refused at once | ✓ |
| PR-04 | Restore an oversized record and a broken one | `invalidRecord`, nothing saved | ✓ |
| VS-03 | `due` for yesterday, 29 days, 31 days, no date | `true, true, false, false` | ✓ |
| VS-04 | Encode and decode collections, with and without a key | Encrypted ones need the key and show no plain text | ✓ |
| TG-01 | Add a tag that is there with another colour | Unchanged | ✓ |
| TG-02 | Rename a tag to one the file has; rename one it lacks | One tag left; `false` | ✓ |
| TG-03 | Remove all tags; decode names with line breaks | None left; only a valid colour number is split off | ✓ |
| TG-04 | Finder's synchronised tag database with old, new and damaged records | Newest usable record, invalid tags left out | ✓ |
| TG-06 | Tag menu for two files: a tag on both, on one, on neither | Check mark, dash, nothing; each with its coloured dot | ✓ |
| TG-07 | Remove All Tags in the menu for files with and without tags | Only there when a file has a tag | ✓ |
| TG-08 | Choose a tag that one file has, then one that both have | Added to both; removed from both | ✓ |
| TG-09 | Tag menu with an own order, then with hidden tags; choose a hidden one | That order; the hidden ones only under Show All, with their check mark; added | ✓ |
| OW-01 | Apps for one file; the default app missing from the list; no app | Default apart, the others by name; still the default; nothing | ✓ |
| OW-02 | Apps for two files: same default, different defaults, no app in common | Only apps that open both; no default; nothing | ✓ |
| OW-03 | Copies of one app in two versions, one of them twice | Told apart by version; each version once | ✓ |
| OW-04 | Open With menu of a text file | Default app first, with its icon; Other… last | ✓ |
| OW-05 | …of a folder, a file and a folder, a protected file, a file in the Trash | No Open With | ✓ |
| OW-06 | Open a file with an app that is gone | Error shown; not in the recents | ✓ |
| OW-07 | Two files of one type, one of them with an app of its own | No common default | ✓ |
| QK-01 | Installed Automator workflows: for any file, folders and pictures, for text, for Safari, of another kind, turned off in both ways, twice by the same name, damaged | Only those that take files in Finder and are on, by name, each once | ✓ |
| QK-02 | Which of them take a text file, a file without extension, a folder, two pictures, a picture and a folder | Those that take every item | ✓ |
| QK-03 | Finder's own actions for a picture, a picture and a PDF, a PDF, a text file, a folder, nothing, and with Rotate turned off for Finder | Rotate Left, Rotate Right, Create PDF and Remove Background where they fit | ✓ |
| QK-04 | Rotate Left and Rotate Right on PNG, JPEG, TIFF and HEIC in all eight orientations, then Undo | A quarter to that side, tag kept; Undo restores the original byte for byte | ✓ |
| QK-05 | Rotate Left on a broken picture, and when the original can't go to the Trash | Reported; nothing changed or left behind | ✓ |
| QK-06 | Create PDF from a picture, from two pictures and a PDF, and with a broken picture | One page; three pages; no PDF | ✓ |
| QK-07 | The Quick Actions menu of a picture and a folder, a protected file, a file in the Trash | There for the first two only | ✓ |
| QK-08 | Run a workflow that starts, and one that doesn't | Gets the files; an error is shown | ✓ |
| QK-09 | Rotate Left on a locked and a read-only picture | The locked one is refused, with nothing left behind; the other keeps its permissions | ✓ |
| QK-10 | Rotate Left and Create PDF with a TIFF of three pages | Every page turned; three pages | ✓ |
| QK-11 | Create PDF with a password-protected PDF | Refused with a reason; no PDF | ✓ |
| QK-12 | Two workflows with similar names, one turned off | Only the one with exactly that name is hidden | ✓ |
| QK-13 | Convert in the context menu of a picture | Convert Images and Reduce File Size | ✓ |
| CC-01 | Right-click in Icons: on an item with nothing selected, inside a selection, outside it with `⌃`-click, `⌘` and `⇧`; a plain click | The item is selected alone; a selection that has it stays, and so does any with `⌘`; a plain click is not taken for one | ✓ |
| CC-02 | The same in Gallery | The same | ✓ |
| CC-03 | Right-click in List, outside and inside a selection of two | The selection stays; the item outside has an outline until the menu closes, the one inside has none | ✓ |
| CC-04 | The same in Columns | The same | ✓ |
| CM-01 | Context menu of a folder, two folders, a file, a folder and a file | Open in with New Window, New Tab and New Panel, for folders only | ✓ |
| CM-02 | Context menu of a file | The commands in their order and groups, with the row of tags; both commands of Convert dimmed for a text | ✓ |
| CM-03 | Advanced Operations of a file, of a folder and a file, of folders | Flat Copy only for the two; no such submenu for folders alone | ✓ |
| CM-04 | Open in > New Panel with one, two and four panes, with new panes set to the computer page | The folder in an added, focused pane; the others stay; off with four | ✓ |
| CM-05 | Open in > New Tab | A new tab at the folder with one pane | ✓ |
| CM-06 | Open in > New Window for two folders, then another new window | Each folder in a window of its own with nothing to go Back to; the other window opens as usual | ✓ |
| CM-07 | Context menu of a folder's empty space | New Folder and New File, Paste, Show Info, the four submenus, Terminal and Editor, Finder, with a line between the groups | ✓ |
| CM-08 | A choice in each of View, Sorting, Grouping and Panels there | Applied and ticked; grouping changes to icons | ✓ |
| CM-09 | Context menu of a folder, and of two | The commands in their order and groups, with the row of tags; Rename 2 Items for two | ✓ |
| CM-10 | A tag in the row that one of two folders has: choose it twice | Added to both, then removed from both; ticked only when all have it; at most ten tags | ✓ |
| CM-16 | The row of dots that is drawn in the menu | The name of the tag under the pointer, and “Tags” elsewhere; choosing a dot adds the tag to all items | ✓ |
| CM-17 | All Tags, with a tag hidden from the sidebar | Lists the hidden tag with its state; the row leaves it out | ✓ |
| CM-18 | The items of the open menu are made again | The row takes its place again | ✓ |
| CM-11 | Paste on a folder, and on two | Copied into the folder; dimmed for two | ✓ |
| CM-12 | Customize Folder with an emoji, a symbol and neither; text with and without emoji | Stored as Finder does and read back; removed; only the last emoji is taken | ✓ |
| CM-13 | File › Selected Folders for one folder, two, a folder and a file, nothing | Tidy for one, Set Operations for two; not there with a file | ✓ |
| CM-14 | Add to in the three menus; Favorites and Pinned for two folders, one of them there already, then again; a workspace | The same four entries, Pinned dimmed for a file; the missing one added and ticked, then taken out; the file in the workspace | ✓ |
| CM-15 | Panels in the menu of the empty space; the saved layouts of the View menu, with none and with one | Only the arrangements and Swap Panes; Save Current Layout, then also the layout by name and Clear | ✓ |
| TV-01 | Arrow keys and End on a tag page, in each of its five views | The selection moves as in a folder view | ✓ |
| TV-02 | Space on a tag page | Peek opens the selected item and can step through the others | ✓ |
| TV-03 | Space with Quick Look chosen in Settings, Space again, then the menu command | Opens, closes, opens | ✓ |
| TV-04 | The Quick Look menu command after leaving the tag page | Off | ✓ |
| TV-05 | Down and Space while the table of the tree has the keyboard | The next item is previewed | ✓ |
| TV-06 | A tag page with a folder and files from two folders, one with two tags | All listed, folders first; every tag of an item is known | ✓ |
| TV-07 | Click, `⇧`-click further and nearer, `⌘`-click on and off, plain click | A range also gets shorter and keeps what `⌘` added; the selection changes as in a folder, and the file commands act on all of it | ✓ |
| TV-08 | `⇧↓`, Esc, a typed letter, Select All, Return | Extends; clears and turns the file commands off; selects by name; selects all; renames all | ✓ |
| TV-09 | Share with several items selected, and during a search | All of them; none | ✓ |
| TV-10 | Rename, Undo, duplicate a tagged and an untagged file | The page follows at once and selects the result; the untagged copy stays out | ✓ |
| TV-11 | Context menu of a file, a folder and two items, on the page and in a folder | The same, with Show in Folder (one item) and Remove Tag added | ✓ |
| TV-12 | Remove Tag on two items | Both leave the page and keep their other tags | ✓ |
| TV-13 | Open in New Panel from a tag page | A second pane beside the tag, in the same tab | ✓ |
| TV-14 | Leave the page | Nothing stays selected | ✓ |
| TV-15 | Rename a folder that holds tagged files | The files inside it stay on the page, in order | ✓ |
| TV-16 | A file dropped on an empty tag page, and beside the items in each view | Gets the tag, is listed at once, stays where it is | ✓ |
| TV-17 | A file dropped on a folder on the page | Moves into the folder, without the tag | ✓ |
| TV-18 | Tag a missing file, one that has the tag, and one without | An error; the last one gets the tag, the other keeps it once | ✓ |
| TV-19 | The All Tags page before a view was chosen, and in each view | Cards at first; each view draws the tags its own way | ✓ |
| TV-20 | Sort tags by custom order, name and color, both ways | Numbers by value; one color together by name; grays after the colors, tags without a color last | ✓ |
| TV-21 | Another icon size while a tag page shows Icons | The icons grow, and the slider in the status bar moves | ✓ |
| TV-22 | Click column titles in the tree of a tag page | Sorts both ways, also by location | ✓ |
| TV-23 | Show and hide columns there | The columns change and their contents are read; the columns of folders stay | ✓ |
| TV-24 | Expand a tagged folder that holds a tagged file, in Tree | The file is listed once, inside the folder; back at the top when it closes | ✓ |
| TV-25 | Arrow keys into a tagged folder, in Columns, then a reload | File commands and previews act on the deeper column; the selection stays | ✓ |
| TV-26 | Choose a view from outside the page; views saved by earlier versions | Remembered; mapped to the nearest view | ✓ |
| TV-27 | The list of a tag page | Cards, not a table | ✓ |
| TGP-01 | A tag in one of two panes: focus, commands, restore | Each pane acts on its own; nothing is copied to the tag or compared with it; it comes back in its pane | ✓ |
| TGP-02 | Swap Panes, another tag, the same tag from the other pane, a folder, Back, the Computer page, Compare, one pane again, a saved layout | The tag takes the active pane only, and a tab has one at a time; the folder comes back where it was | ✓ |
| TGP-03 | Split a tag page on screen, open the inspector, copy to the other pane | Both panes are listed, the selection stays, the file arrives | ✓ |
| DR-01 | Drag pictures of a folder, a picture, a text file and an item out of sight, in Icons, Columns and Gallery | As large as the icon, over their own cell; the last one without a picture | ✓ |
| DR-02 | Place of the icon of a file, a folder and a row | Centred; 0.72 high; at the left edge | ✓ |
| TG-05 | …a file that is no database, and none | Empty; nothing created | ✓ |
| CP-01…03 | Drives of every kind, grouped by kind and by size, sorted by kind | Sections in a fixed order; Network last | ✓ |
| CP-04 | The view, order and grouping of the computer page | Its own, apart from the folder behind it; back in icons it is grouped by kind again; a copied pane takes them over | ✓ |
| CP-05 | File commands with a drive selected, a folder inside it, and both | They never act on a drive, only on what is inside | ✓ |
| CP-06 | Open Network | The window for connecting to a server | ✓ |
| CP-07 | End and Home on the computer page, in each of its five views | The last and the first entry; Quick Look follows | ✓ |
| CP-08 | Rename with a drive, a folder inside it, both, and Network selected; empty names and names with / or : | Offered for one drive that allows it or for one item inside; bad names are refused | ✓ |
| CP-09 | A drive gets another path while a folder on it is open | The tab, its history, the selection, Undo, favorites and saved tabs follow; a drive with a similar name is left alone | ✓ |
| CP-10 | A drive and a file selected together; a file inside a drive | No drive command for the mix; Share and AirDrop get the file | ✓ |
| CP-11 | Check a drive before renaming it: the same one, another at its path, none | Only the same drive is renamed | ✓ |
| CP-12 | The computer page in icon view with other icon sizes | The icons follow the setting for folders, up to the largest size | ✓ |
| LC-01 | Down twice in the list of a folder | Cards, not a table; the second item is selected | ✓ |
| LC-02 | Click Date Modified, Size and Name twice each in the tree; then sort by Kind from the menu | Latest, largest and A first, then the reverse; the arrow follows the menu | ✓ |
| LC-03 | The columns at first, and the menu of the header | Date Modified, Size, Kind; every column offered, Name fixed | ✓ |
| LC-04 | Show Comments and hide Kind in the tree of one pane while another shows a tree | Both change; comments are read only from then on | ✓ |
| LC-05 | The choice after a restart, on the computer page, and after a reset | Kept; apart; back to the first three | ✓ |
| LC-06 | Sort icons by comment | Comments are read for it | ✓ |
| LC-07 | The table of Tree, sorted by name | The first column starts at the edge, with the line before it cut off; the rows are low | ✓ |
| CV-01, 02 | Widths of the columns in Columns: too narrow, untouched, too wide; the room left for the preview | 140 to 600, remembered; the preview fills the rest, at least 300 | ✓ |
| CV-03 | Select nothing, a file, two files, a folder and a file in a deeper column | A preview only for a single file | ✓ |
| GV-01…04 | Height of the gallery's preview: at first, dragged past both ends, dragged to 300, in a pane too short to divide | 70%; both parts stay visible; 300; not divided | ✓ |
| GV-05 | From the tree to the gallery while the table has the keyboard, then right | The next item | ✓ |
| GV-06 | Right twice in the gallery after a click in a Quick Look preview | Both move on, although the preview is gone after the first | ✓ |
| GV-07 | Letter, space and `⌘⌫` in the tag field of the gallery; Escape, then right | The field gets them and the file stays; the next item | ✓ |
| GV-08 | GV-06 on the page of a tag | The same | ✓ |
| IW-01, 02 | Width of the inspector: dragged past both ends; in a narrow, a medium and a wide window | 240 to 560; the files keep 360, the usual width always fits | ✓ |
| IW-03, 04 | The Mac in the inspector: with and without a battery, before its state is read | Battery only where there is one; no empty lines | ✓ |
| UT-01…04 | `Shell.run`: arguments, missing tool, failing tool, one that hangs, 300 KB of output | Passed on as is; `nil`; `nil` or its output; stopped; complete | ✓ |
| UT-05 | `DiskSpace` of a folder and a missing one | Free is at most the total; `nil` | ✓ |
| GI-01 | Git branch, read without Git | `qa/branch` | ✓ |
| GI-02 | `localBranch` when detached, for a `.git` file, without Git | `nil` | ✓ |
| AG-06 | Match a server to a project: same folder, below it, unknown, elsewhere | Port, port, none, none | ✓ |
| AG-07 | …a server in `qa-app-old` for project `qa-app` | None | ✓ (was KD-6) |
| TP-01 | `TransferMeter` with values that go back and past the end | Never does either; silent when the total is 0 | ✓ |
| TP-02 | `fraction` with items, bytes, neither | Items; bytes win; `nil` | ✓ |
| ER-01 | Text of a transfer that stopped after 0, 1 and 2 items | Reason only; `1 item`; `2 items` | ✓ |
| ER-02 | `isCancellation` | Only for a cancelled transfer | ✓ |
| BW-01 | `SegmentedStorageBar.widths` with a tiny segment, one segment, none, and more than fit | A tiny segment stays visible and all fit the bar with their gaps | ✓ |
| CT-01 | `Contrast.readable` for ten colors on every window background | At least 4.5:1; a color that is fine already stays | ✓ |
| CT-02 | `Contrast.text(onFill:)` | White on dark fills, dark text on light ones; at least 3:1 | ✓ |
| RM-01 | `Theme.motion` with and without Reduce Motion | No animation; the animation | ✓ |
| IC-01 | Clickable part of a normal and a tiny icon card | Centred; never a negative height | ✓ |
| KN-20 | Keys to moves | Arrows, Home and End only | ✓ |
| KN-21 | The character the Delete key sends | Counts as Delete, so `⌘⌫` moves to the Trash | ✓ |
| KN-08 | Two files selected in a deeper column; `DirectoryLoader.item` | The browser knows both; one item is read, a missing one is not | ✓ |
| KN-09 | Refresh with two files selected in a deeper column; delete one, refresh; switch to icons | Both stay; the deleted one goes; nothing out of sight stays selected | ✓ |

The browsing suite also asks the compiler for every text in `Sources/` and fails if one of them is missing from a language's tables, so a new text can't ship untranslated.

### 5.5 Already covered, don't duplicate

**File operations:** folder set operations, tree-view selection, the clipboard and cut marker, Duplicate, aliases, New File, New Folder with Selection, folder merge, repeated Undo and Redo, drop rules, Put Back, Empty Trash limits, archive formats and hostile archives, permissions, locks and checksums.

**Other suites:** Sorting, grouping, tree view, Markdown blocks, memories, tags and translation files (Browsing). Collections encryption, sidebar ordering, tab closing, Undo after Replace, quarantine, Git approval, sunburst, sync runs and widgets (Core). Renaming, conversion and compression (File tools). `.finderlock` archives (Protection).

## 6. Bugs found

**Found by the `Feature` suite, now fixed** (28 December 2026):

| ID | Bug | Where | Impact |
| --- | --- | --- | --- |
| KD-6 | A local server in `app-old` is shown under project `app` | `projects`, `AIAgentsView.swift` | Wrong port beside a project |
| KD-7 | Below `/private` (such as `/tmp`), items removed in Space Lens stay selected | `removeEntries`, `SpaceLensView.swift` | Wrong number of selected items |

**Found at the baseline, now fixed.** All five were fixed on 28 December 2026, and their tests are normal checks. The locations are from before the fix.

| ID | Bug | Where | Impact |
| --- | --- | --- | --- |
| KD-1 | Keep Both treats `.2` in `Trip v1.2` as a file extension | `FileOperations.swift:182` | Wrong folder name |
| KD-2 | Compress drops the last part of a dotted folder name | `Archives.swift:81` | Wrong archive name |
| KD-3 | One drop can add the same file to the shelf twice | `DropShelf.swift:74` | Duplicate tile |
| KD-4 | Values just under a million show as `1000.0K` | `AIAgentsView.swift:48` | Odd label |
| KD-5 | Another user's folder can be shown as if it were in your home | `Models.swift:386` | Misleading path |

## 7. Execution order

1. Phase 0, then run the five existing suites and record the baseline.
2. Write `OperationsUnitTests.swift` (data safety comes first), then State, then Tools. Compile and run after each file: `./Scripts/test_unit.sh Operations`.
3. **Mutation check.** For at least one case per source file, break the source in a scratch copy of the repository, confirm the test fails, then delete the copy. Never do this in the working tree.
4. Run everything twice in a row. A case that changes result is flaky: fix the test's waiting logic, don't add retries.
5. Add `Scripts/test_unit.sh` to the end of `test_all.sh` and mention it in the README's test section.

## 8. Exit criteria

- [ ] `test_all.sh` fails when a suite fails (canary proven).
- [ ] Every case above is implemented, or listed as `BLOCKED` with a reason.
- [ ] Zero `FAIL`. `KNOWN` appears only for confirmed bugs that are still open.
- [ ] Two consecutive clean runs.
- [ ] `git status` shows changes only in `Tests/`, `Scripts/` and the README.

If anything in Phase 0 fails, stop. Layers 2 and 3 depend on it.

## 9. Report

Write `Tests/Plans/results/unit-<YYYY-MM-DD>.md`:

```markdown
# Unit results: <date>, commit <hash>
Verdict: PASS | FAIL
Cases: <n> pass, <n> fail, <n> known, <n> blocked · Duration: <s>

## Failures
### <ID> <title>
Expected / Got / Source `file:line` / How to reproduce

## Known bugs still present
## Known bugs now fixed
## Blocked or PLAN-ISSUE
```
