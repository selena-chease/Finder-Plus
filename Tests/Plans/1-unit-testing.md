# Layer 1: Unit testing plan

**Status:** implemented on 28 December 2026. Run it with `./Scripts/test_unit.sh`; see the [results](results/unit-2026-12-28.md). Sections 3 and 7 describe how it was set up.

**Goal:** prove the app's logic with code-based tests that need no window, no clicks and no network.
**Executor:** an AI coding agent with a shell and file editing.
**Baseline:** commit `cf3e35c`, macOS 14+, Swift 5 language mode. If `git log -1` shows a later commit, recheck line numbers and expectations against the source first.
**Next layers:** [2-integration-testing.md](2-integration-testing.md), [3-ux-testing.md](3-ux-testing.md)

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
    swiftc -Onone -parse-as-library -swift-version 5 -target "$(uname -m)-apple-macosx14.0" \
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
- **`UserDefaults` is not isolated** by `CFFIXED_USER_HOME`. Avoid testing `@AppStorage` values here.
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
| AS-16 | Load a store from before the Drives section | Drive order, names and removals move to `drives`; the old Locations order is dropped once | ✓ |
| AS-17 | `locationRows` with and without a phone | Applications, AirDrop, (iCloud Drive), Downloads, Desktop, Pictures, Music, Documents, iPhone if connected, Trash, added folders | ✓ |
| AS-18 | `quickPreview` on the same file three times, then on another twice, with Quick Look chosen | Opens, closes, opens, switches, closes | ✓ |
| AS-19 | Load a store in which only the recents could be folded | They stay folded | ✓ |
| AS-20 | `nearestEnd` for a sidebar row dropped over a group below, above, its own, and with no rows | End, start, `nil`, `nil` | ✓ |
| AS-21 | `reorderSidebar` while some saved rows are away | They keep their place in the saved order | ✓ |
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
| KN-01 | `GridNavigation.target` in two sections of 5 and 4 items, rows of 3 | Up and down keep the column, cross sections and stop on a short row; the ends don't wrap | ✓ |
| KN-02 | `GridNavigation.columns` for widths around a column boundary, and 0 | As many as fit, at least 1 | ✓ |
| KN-03 | Arrows, `⇧` with arrows, First and Last in a list | Selection moves, grows and shrinks from its anchor; the view is asked to scroll there | ✓ |
| KN-04 | Left and right in a list; an arrow after selecting with the mouse | Ignored; continues from the clicked item | ✓ |
| KN-05 | Type-select: a letter, a space inside a name, accents, a pause | Matching name selected; without a match the next name in order; a pause starts over | ✓ |
| KN-06 | Column view: right, last, `⇧` up, typing, left | Goes into the folder and back; the columns stay in step | ✓ |
| KN-07 | `IconHitArea.area` for a file card, a folder in a tall card, an icon wider than the card | The icon and the name without the margins; never outside the card | ✓ |
| BM-01 | Back, forward, then navigate elsewhere | Forward history cleared | ✓ |
| BM-02 | `goUp` from a subfolder, and at `/` | Parent; no change | ✓ |
| BM-03 | Navigate A → B → C quickly, before A loads | Items belong to C only | ✓ |
| VS-01 | Unlock an unencrypted collection, `checkIdle(0)` | Unlocks without a password; never idles out | ✓ |
| VS-02 | Encrypted collection: wrong password, right password, `checkIdle(0)` | Error, unlocked, locked with `entries` empty | ✓ |
| SH-01 | `ShelfController.hold` with the same file in two calls | Held once | ✓ |
| SH-02 | …the same file twice in **one** call | Held once | ✓ (was KD-3) |
| SH-03 | …with an `https` URL | Ignored | ✓ |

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
| FM-01 | `Formatters.size(0)`, `amount(0)` | Empty, `0 …` | ✓ |
| FM-02 | `RelativeDate.string` for nil, now, yesterday | Empty, `Today, HH:mm`, `Yesterday` | ✓ |
| FM-03 | `shortPath` for the home folder and `home/a/b` | `~`, `~/a/b` | ✓ |
| FM-04 | `shortPath` for a sibling: home is `/Users/anna`, path is `/Users/annabel/x` | Full path | ✓ (was KD-5) |
| FN-01 | `FolderNote` with one open and two done items | `todos` 3, `doneCount` 2, chip `Trip plan · 2 of 3` | ✓ |
| FN-02 | `toggling` first, second, out of range | Ticked, unticked, unchanged | ✓ |
| LO-01 | `L10n.s` for 1 and 2 in `en`; 2 in `hu` | `""`, `"s"`, `""` | ✓ |
| LO-02 | Every `AppLanguage`; every key such as `sidebar.trash` that `Sources/` asks for | `resolvedCode` is a known language; no key is shown raw in any language | ✓ |

### 5.4 Already covered, don't duplicate

**File operations:** folder set operations, tree-view selection, the clipboard and cut marker, Duplicate, aliases, New File, New Folder with Selection, folder merge, repeated Undo and Redo, drop rules, Put Back, Empty Trash limits, archive formats and hostile archives, permissions, locks and checksums.

**Other suites:** Sorting, grouping, tree view, Markdown blocks, memories, tags and translation files (Browsing). Collections encryption, sidebar ordering, tab closing, Undo after Replace, quarantine, Git approval, sunburst, sync runs and widgets (Core). Renaming, conversion and compression (File tools). `.finderlock` archives (Protection).

## 6. Bugs found at the baseline, now fixed

All five were fixed on 28 December 2026, and their tests are normal checks. The locations are from before the fix.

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
