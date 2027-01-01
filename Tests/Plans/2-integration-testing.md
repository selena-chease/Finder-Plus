# Layer 2: Integration and end-to-end testing plan

**Goal:** prove that real user stories work in the running app, and that the files on disk end up right.
**Executor:** an AI agent with a shell and desktop control (computer use, or an equivalent that can click, type, drag and take screenshots).
**Baseline:** commit `cf3e35c`. The steps come from the source and the setup script has been run, but the stories haven't been driven in the app yet. If a label or step doesn't match, record a `PLAN-ISSUE`, not a bug.
**Run first:** [1-unit-testing.md](1-unit-testing.md). **Next:** [3-ux-testing.md](3-ux-testing.md)

## 1. Safety rules

These protect the user's real files. Breaking one ends the run.

1. **Drive only the test copy**, `com.kristof.finderplus.uitest`. The user may have the real app (`com.kristof.finderplus`) open. Never click, quit or replace it.
2. **Work only inside `$QA/home`.** Before any move, delete, rename or sync, confirm the path bar shows a folder inside it.
3. **The redirected home doesn't cover everything:**

| Not isolated | Consequence | Rule |
| --- | --- | --- |
| Trash | Deleted items go to the real `~/.Trash`, while the app's Trash page shows the test home's own | Trash only files named `qa-…` |
| **Empty Trash… (`⇧⌘⌫`)** | Also permanently deletes the Trash of **connected drives** | **Open the dialog only to Cancel it. Never confirm.** Don't press `⇧⌘⌫` anywhere else |
| Default apps | Get Info → **Use for All Files of This Kind** changes the user's Mac | Never click it, and don't change the default app |
| `/Applications` | Smart Clean lists the user's real apps under **Unused apps** | Never tick that category |
| Running servers | AI Agents can stop the user's real dev servers | Stop only a server you started, matched by PID and port |
| Keychain | Server passwords would be saved for real | Never submit Connect to Server |
| Clipboard | Shared with the whole Mac. File copy, cut, set operations and vault copy overwrite it | Tell the user before US-05, 11, 22 and 25. Never paste unless you copied last |
| `⌥Space` | Registered system-wide by both copies | Open the shelf from the sidebar instead |
| Spotlight | "All files" search returns the user's real files | Don't save screenshots of those results |

4. **No sharing or sending.** Open the share menu, then close it. Don't pick a service.
5. **Permission prompts** (files, network, Full Disk Access) belong to the user. Ask, or mark the story `BLOCKED`.
6. **Report bugs, don't fix them.** Don't edit `Sources/`.

## 2. Setup

### 2.1 Build and create the test copy

**Always build first.** An existing `Finder Plus.app` may be older than the source. `build.sh` replaces that app, and the user may be running it, so build in a scratch copy:

```bash
SRC=/private/tmp/finderplus-src-$(git -C <repo> rev-parse --short HEAD)
mkdir "$SRC" && git -C <repo> archive HEAD | tar -x -C "$SRC" && "$SRC/build.sh"   # about 2 minutes
```

Use `$SRC` as `REPO` below. `git archive` contains committed files only: say so in the report if the user has uncommitted changes.

Save this as `$QA/../setup.sh` and run it with `REPO` and `QA` set. `QA` must contain `/finderplus-qa-`, for example `/private/tmp/finderplus-qa-20261227`.

<!-- setup-script -->
```bash
#!/bin/bash
# Creates the fixtures and a separately identified, debuggable copy of the app.
set -euo pipefail
REPO="${REPO:?}"; QA="${QA:?}"
[[ "$QA" == */finderplus-qa-* ]] || { echo "Refusing: QA must contain /finderplus-qa-"; exit 1; }
[[ ! -e "$QA" ]] || { echo "Refusing: $QA already exists"; exit 1; }
H="$QA/home"; A="$H/Documents/QA"; D="$H/Downloads"
mkdir -p "$H"/{Desktop,Pictures} "$D/Documents" "$QA/evidence" \
    "$A"/{Alpha/Nested/Deep,Beta,Large,Images,SyncTarget,"qa-Trip v1.2",Left/qa-Shared,Right/qa-Shared,Sets/qa-One/sub,Sets/qa-Two/sub}
echo "alpha version" > "$A/Alpha/qa-clash.txt"
echo "beta version" > "$A/Beta/qa-clash.txt"
echo "needle-in-content" > "$A/Alpha/qa-plain.txt"
echo "x" > "$A/Alpha/qa-needle-name.txt"
echo "secret" > "$A/Alpha/.qa-hidden.txt"
echo "deep" > "$A/Alpha/Nested/Deep/qa-deep.txt"
echo "t" > "$A/qa-Trip v1.2/qa-a.txt"
printf '# Title\n\n- [ ] first\n- [x] second\n\n## Section two\n\nText\n' > "$A/qa-readme.md"
printf '#!/bin/sh\npwd > qa-script-ran.txt\n' > "$A/qa-script.sh"
for i in $(seq 1 1000); do echo "$i" > "$A/Large/qa-file $i.txt"; done
# US-21: folders to merge, with one clash inside
echo "left" > "$A/Left/qa-Shared/qa-both.txt"; echo "right" > "$A/Right/qa-Shared/qa-both.txt"
echo "l" > "$A/Left/qa-Shared/qa-left.txt"; echo "r" > "$A/Right/qa-Shared/qa-right.txt"
# US-22: same.txt is equal, differs.txt isn't
for s in One Two; do
    echo "same" > "$A/Sets/qa-$s/sub/same.txt"; echo "$s" > "$A/Sets/qa-$s/differs.txt"; echo "$s" > "$A/Sets/qa-$s/only-$s.txt"
done
# US-23: an item in the test home's own Trash, with the record Put Back needs
mkdir -p "$H/.Trash" "$H/Library/Application Support/Finder Plus"
echo "put me back" > "$H/.Trash/qa-returning.txt"
/usr/bin/python3 - "$H" <<'PY'
import json, os, sys
home = sys.argv[1]; item = home + "/.Trash/qa-returning.txt"
record = {"original": home + "/Documents/QA/Beta/qa-returning.txt", "inode": os.stat(item).st_ino}
# macOS may report the path with or without /private
keys = {item, item.removeprefix("/private")}
with open(home + "/Library/Application Support/Finder Plus/trash-origins.json", "w") as f:
    json.dump({key: record for key in keys}, f)
PY
# US-09: a second archive format
tar -czf "$A/qa-bundle.tar.gz" -C "$A" Alpha
SHOT="$REPO/Screenshots/home.png"
for i in 1 2 3; do
    sips -s format jpeg --resampleWidth $((800 * i)) "$SHOT" --out "$A/Images/qa-IMG_000$i.jpg" >/dev/null
done
sips -s format pdf "$SHOT" --out "$A/Images/qa-page.pdf" >/dev/null
cp "$A/Images/qa-IMG_0001.jpg" "$D/qa-holiday.jpg"
cp "$A/Images/qa-page.pdf" "$D/qa-invoice.pdf"
for f in qa-movie.mov qa-partial.crdownload qa-notes.txt qa-setup.dmg qa-old.txt; do echo "$f" > "$D/$f"; done
echo "existing" > "$D/Documents/qa-notes.txt"
touch -t "$(date -v-40d +%Y%m%d%H%M)" "$D/qa-setup.dmg"
touch -t "$(date -v-100d +%Y%m%d%H%M)" "$D/qa-old.txt"
head -c 1200000 /dev/zero | tr '\0' 'a' > "$D/qa-dup-one.bin"
cp "$D/qa-dup-one.bin" "$D/qa-dup-two.bin"

APP="$QA/Finder Plus Test.app"; ditto "$REPO/Finder Plus.app" "$APP"
# Its own identity: separate preferences, and no claim on .finderlock files.
/usr/libexec/PlistBuddy \
    -c 'Set :CFBundleIdentifier com.kristof.finderplus.uitest' \
    -c 'Set :CFBundleName Finder Plus Test' -c 'Set :CFBundleDisplayName Finder Plus Test' \
    -c 'Delete :CFBundleDocumentTypes' -c 'Delete :UTExportedTypeDeclarations:0' \
    "$APP/Contents/Info.plist"
# Lets Instruments and leaks attach to the test copy (Layer 3).
cat > "$QA/debug.entitlements" <<'XML'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>com.apple.security.get-task-allow</key><true/></dict></plist>
XML
codesign --force --deep --options runtime --entitlements "$QA/debug.entitlements" --sign - "$APP" 2>/dev/null
codesign --verify --deep --strict "$APP"
echo "Ready: $QA"
```

### 2.2 Commands used throughout

```bash
# Launch
open -n --env CFFIXED_USER_HOME="$QA/home" "$QA/Finder Plus Test.app"

# PID of the test copy. Don't use `pgrep -f`: it also matches your own shell.
ps -axo pid=,comm= | awk -v p="$QA/Finder Plus Test.app/Contents/MacOS/Finder Plus" '{pid=$1; sub(/^ *[0-9]+ /,""); if ($0==p) print pid}'

# Quit normally, so settings are saved
osascript -e 'quit app id "com.kristof.finderplus.uitest"'

# Settings file
STORE="$QA/home/Library/Application Support/Finder Plus/store.json"
```

**To start a story from a known state:** launch and quit once so `store.json` exists, edit it while the app is closed, then launch. Set `"language": "en"` first, so labels match this plan.

### 2.3 Smoke gate

- [ ] The app launches and shows Home.
- [ ] After quitting, `$STORE` exists.
- [ ] The user's own `~/Library/Application Support/Finder Plus/store.json` wasn't changed by the test copy. If the user is working in the real app, it may change for that reason.

If any fails, stop.

## 3. How to drive and verify

1. Request access to `com.kristof.finderplus.uitest` only.
2. **Find elements by visible label.** The app has no accessibility identifiers. Header buttons, sidebar rows and tabs have labels; file cards may only expose their text.
3. **Use the menu bar tool for `⌘` commands.** Background tools often can't deliver them. This tests the command, not the key. Mark the key itself `NOT-TESTED` unless you had full keyboard control.
4. **If the tool can't do a modifier click or `⌥` drag**, use the listed alternative, or mark the step `BLOCKED`. Never report it as passed.
5. **Every step that changes files is verified twice:** on screen and with the shell. The shell result decides.
6. Wait for a condition (item appears, banner disappears) for up to 10 seconds. Don't use fixed sleeps.
7. Status messages disappear after 4 seconds, so take the screenshot straight after the action.
8. **Evidence:** `$QA/evidence/<story>-<step>.png` plus the shell output.

**Statuses:** `PASS`, `FAIL`, `BLOCKED` (couldn't be run), `NOT-TESTED`. Rerun a failure once from fresh fixtures. If it passes the second time, report `FLAKY`, not `PASS`.

## 4. User stories

Priority: **P0** data safety and core use, **P1** main features, **P2** secondary features. `A` means `$QA/home/Documents/QA`, `D` means `$QA/home/Downloads`.

### US-01 Browse folders (P0)
*As a user I open folders and always know where I am.*

1. Go → Go to Folder…, type `~/Documents/QA/Al`, press Tab. → Completes to the `Alpha/` folder. *(This logic has no unit test.)*
2. Press Go. → `Nested`, `qa-clash.txt`, `qa-needle-name.txt`, `qa-plain.txt` shown. No `.qa-hidden.txt`.
3. View → Toggle Hidden Files, twice. → The hidden file appears, then disappears.
4. Open `Nested`, then `Deep`. Go → Back twice, Forward once, Enclosing Folder. → The title and path bar match each step.
5. Go to Folder… with `/no/such/folder`. → "That folder doesn’t exist."; the sheet stays open.
6. From the shell, create `A/Alpha/qa-live.txt`. → Appears without a manual refresh within 5 seconds.

### US-02 Views, sorting and grouping (P1)
1. In `Alpha`, switch to Icons, List, Tree, Columns, Gallery. → The same items each time; the selection isn't lost.
2. Tree: select `Nested`, press `→`, then `←`. → Expands and collapses in place.
3. In `Images`, sort by size ascending and descending. → Order matches `ls -lS`.
4. Group by Kind, Name, Extension and Tags. → Each file appears once; group counts add up.
5. **Icons view grouped by Kind or Tags: click one item, then `⇧`-click another in a different group.** → Only the items between them *as displayed* are selected. *Suspected bug:* the range uses the ungrouped order (`BrowserView.swift`, `select`).

### US-03 Create, rename, delete, undo (P0)
1. New Folder… named `qa-New` in `Beta`. → Exists on disk.
2. Create `qa-New` again. → Clear error; one folder.
3. Rename to `a/b`. → Refused; name unchanged.
4. Rename to `QA-new` (case only). → New spelling on disk.
5. Move `Beta/qa-clash.txt` to Trash, then Undo in the message. → Gone, then back with the content `beta version`.
6. In a new window with no actions yet, Edit → Undo. → Nothing happens; no error. *(Undo history is per window.)*
7. Rename a file, then Edit → Undo, then Redo. → Old name, then the new name again.
8. Do three operations (rename, New Folder, move). Undo three times, then Redo three times. → The disk matches at every step, newest first.
9. Undo once, then do something new. → Redo does nothing; the new action isn't disturbed.
10. **Start renaming a file, type some letters, then choose Edit → Undo.** → Only the typing is undone. A file operation being undone here is a FAIL.
11. Do four operations, then Edit → Show History (`⌥⌘Z`). → All four, newest first. Undo from the third row. → Three are marked Undone and the disk matches. Redo from the top row. → All back.
12. Open a rename and a move in the list. → Old and new name or folder are readable. Delete one of the files in Finder and open it again. → “No longer there”.

### US-04 Move and copy between panes (P0)
1. View → Dual Pane. Left `Alpha`, right `Beta`.
2. Select `Alpha/qa-clash.txt`, File → Copy to Other Pane. → Conflict sheet with Cancel, Skip Existing, Keep Both, Replace.
3. **Cancel.** → Both files unchanged.
4. **Skip Existing.** → Both files unchanged.
5. **Keep Both.** → `Beta/qa-clash 2.txt` contains `alpha version`; the original still says `beta version`.
6. Undo. → `qa-clash 2.txt` gone from `Beta`.
7. Move with **Replace**. → `Beta/qa-clash.txt` says `alpha version`; it's gone from `Alpha`.
8. Undo. → **Both** files back with their original content.
9. Swap Panes, then press Tab. → Folders swap; the focus line moves.
10. Try to move `Alpha` into `Alpha/Nested`. → Refused with an explanation; the tree is unchanged.

### US-05 Cut, copy, paste, drag (P0)
1. Cut `Alpha/qa-plain.txt`, paste in `Beta`. → Moved. Paste again. → Nothing happens. Undo.
2. Cut `Alpha/qa-clash.txt`, paste in `Beta`, cancel the conflict, paste again. → The conflict sheet returns.
3. Drag a file onto a folder card, then Undo. → Moved, then back.
4. `⌥`-drag a file to the other pane. → Copied; the original stays.
5. Select three files and drag one of them to a folder. → All three move; one Undo returns them.
6. Copy a file here, then check the clipboard: `osascript -e 'the clipboard as «class furl»'`. → The file's path, so Finder can paste it.
7. Edit → Select All, in Icons, List, Tree and Gallery. → Every item in the folder is selected. While typing in the search field it selects the text instead.
8. Drag a file to the disk image from US-19. → Copied, not moved. `⌘`-drag moves it.
9. Drag a file from a tab with two panes onto another tab, wait until it opens, and drop it in the empty space on the left, then again on the right. → Moved both times, with the tabs at the top and in the sidebar. Let go on the tab itself. → Only the tab opens.

### US-06 Tabs and session restore (P1)
1. Open three tabs on different folders. Rename one, colour one, pin one.
2. Close the pinned tab with File → Close Tab. → Unavailable.
3. Set two panes in one tab only. → Other tabs keep one pane.
4. Quit and relaunch. → Order, title, colour, pin, folders and pane layout restored.
5. Kill the app with `kill -9` two seconds after a change, then relaunch. → The change is kept; no `store.corrupt-*` file.
6. With `Alpha` open in the first tab, select the second tab and click `Alpha` in the sidebar. → It opens in the second tab; the first stays as it was. The same for a tag and the computer page, and for the second of two panes.

### US-07 Search (P0)
1. In `Alpha`, search `needle` in the current folder. → `qa-needle-name.txt` only.
2. Turn on content search. → `qa-plain.txt` also appears with the match highlighted.
3. Use `↓` and Return. → Opens the highlighted result.
4. Clear the search. → The folder returns as it was.
5. Type `n`, `ne`, `nee`, `need` quickly. → Final results match `need`, with nothing left from earlier text.
6. Search `zzzz-nothing`. → Clear "no results" state.
7. Search in `Large` for `qa-file`. → Matches stop at 300 of 1,000, and the app says that there are more.

### US-08 Preview and Markdown (P1)
1. Select an image, press Space. → Peek opens; `→` and `←` step, `↓` and `↑` too, by a row in Icons; Space or Esc closes. In Columns the same works for a file in a deeper column.
2. Peek a PDF, a text file and a folder. → Each shows a suitable preview.
3. Settings → Window & Tabs: choose the macOS preview for Space. → Space opens Quick Look, and the arrow keys step as in Peek. Click another file in the window: the panel shows it. Set it back.
4. Open `qa-readme.md`, tick `first`, save. → The file on disk contains `- [x] first`.
5. Edit, then Revert. → Disk unchanged.
6. Edit without saving, then go Back. → Record whether the app warns. **Silent loss is a FAIL.**

### US-09 Batch tools (P0)
1. Select the three images, press Return. Base name `qa-Trip`, start 1, 3 digits. → Preview, then `qa-Trip 001.jpg` to `003`. Undo restores all names in one step.
2. Batch rename to a name that already exists. → Flagged in the preview; can't be applied.
3. Convert Images to PNG. → Three PNGs (check with `sips -g format`), originals kept.
4. Reduce File Size of `qa-IMG_0003.jpg` to under 100 KB. → New file ≤ 100,000 bytes, same proportions.
5. Compress and extract `qa-Trip v1.2`. → `qa-Trip v1.2.zip`, extracted as `qa-Trip v1.2 2`; content intact.
6. Select three images, Compress. → One `Archive.zip` with all three (`unzip -l`). Undo removes it.
7. `qa-bundle.tar.gz`: Show Archive Contents…, then Extract. → The list matches `tar -tzf`; `diff -r` with `Alpha` is empty.

### US-10 Password protection (P0)
Use only the made-up password `qa-Test-1234`.

1. Settings → Protection: create the master password. → `Protection/master-key.json` exists in the test home.
2. Protect `Alpha/qa-plain.txt`, keeping the original. → `.finderlock` created; `grep needle-in-content` finds nothing in it.
3. Open it with a wrong password. → Clear error; nothing restored.
4. Open it with the right one into `Beta`. → Identical to the original (`cmp`); the archive remains.
5. Restore again to `Beta`. → A second name; no overwrite.
6. Change the password. → The old archive opens with the new password and not the old one.

### US-11 Collections and vault (P1)
1. Create an encrypted Private Records collection with a login entry. Lock. → Contents hidden.
2. `grep` the collection file for the entry's title and password. → No match.
3. Copy the password with a 10-second limit if available. → Clipboard cleared afterwards, unless something else was copied since.
4. Create a Memories collection, add `Images`. → Files shown, still in their original place.
5. Remove the collection. → Originals untouched.

### US-12 Smart Downloads (P0)
1. Go to `D`, File → Tidy This Folder…. → A plan by kind. `qa-partial.crdownload` is absent; `qa-notes.txt` is a conflict.
2. Apply. → Files in `Images`, `PDFs`, `Videos` and so on. `qa-notes.txt` stays in place; `Documents/qa-notes.txt` still says `existing`.
3. Undo. → Every file back in `D`.

### US-13 Smart Clean (P0, highest risk)
1. Open Smart Clean and wait for the scan. → `qa-setup.dmg` under Installers, one `qa-dup` file under Duplicates, `qa-old.txt` under Old downloads.
2. **Untick everything. Tick only Duplicates.** Check **Unused apps** isn't ticked, take a screenshot, then clean.
3. → Exactly one of the two duplicates is left. Undo restores the other.
4. Rescan. Append one byte to one duplicate from the shell, then clean Duplicates. → Skipped with a message; both files remain.
5. Tick the Trash category, if shown, and start cleaning. → The app warns that this is permanent. Cancel. *(This category reads the test home's `.Trash`, but never confirm.)*

### US-14 Space Lens (P1)
1. Scan `$QA/home`. → Largest item agrees with `du -sk`, allowing 5%.
2. Open a bubble, then Back and Up. → Breadcrumbs match.
3. Switch to Sunburst. → Same totals; clicking a segment opens it.
4. Remove `qa-dup-two.bin`, then Undo. → Gone, then restored; the list updates.

### US-15 Synchronization (P0)
1. New sync from `Alpha` to `SyncTarget`. Sync Now. → `diff -r A/Alpha A/SyncTarget/Alpha` is empty.
2. Delete a source file, sync. → The target copy **remains**.
3. Choose a target inside the source. → Refused with a reason.
4. Delete the target folder, sync. → Clear error; no folder created elsewhere.
5. Quit and relaunch. → Sync and last result kept.
6. Edit it. → Filters and Options are closed and say what is set.
7. Open Filters, enter the name `(`. → Warning; Save is off, also with Filters closed again.
8. Set a daily schedule two minutes ahead and save. → The card says when it runs next, and it runs then.

### US-16 Home, shelf, notes and workspaces (P1)
1. Edit Home: turn a widget off and reorder two. Relaunch. → Kept.
2. Quick Note with `- [ ] qa task`, To-Do widget on. → Task listed; ticking it updates the note.
3. Drop a file on the sidebar shelf, then remove it. → The original is untouched.
4. Add a folder note, then rename the folder in the app. → The note follows.
5. New Workspace: add a file, a note and a webpage. Delete the workspace. → The original file remains.

### US-17 Settings and languages (P1)
1. Appearance: Light, Dark, System, a custom accent, both folder styles. → Applied at once in every open window.
2. Language: Hungarian, German, Japanese. → Interface changes without a restart; no raw keys such as `sidebar.trash`.
3. Set English again. Relaunch. → Other settings kept.

### US-18 Developer features (P2)
1. Removed along with the Git button in the bottom bar.
2. Open `A/qa-script.sh`. → Runs in Terminal; `A/qa-script-ran.txt` contains the folder's path.
3. Add quarantine: `xattr -w com.apple.quarantine "0081;0;QA;" "$A/qa-script.sh"`, open again. → A warning. Choose Cancel; it doesn't run.
4. Start `python3 -m http.server 48123` and note its PID. AI Agents lists port 48123. Stop **that** server, confirming the PID. → It ends; no others do.
5. Installed Packages. → Lists or an empty state. Copy a command. → Copied, not run.

### US-19 Failure handling (P0)
1. `chmod 000 A/Beta`, open it. → Says that you don't have permission, not that the folder is empty. Restore with `chmod 755`.
2. Make a small disk image, open it, copy `Large` plus a file bigger than its free space. → Error, Undo offered, nothing half-copied left unexplained:
   `hdiutil create -size 5m -fs APFS -volname QASmall "$QA/small.dmg" && hdiutil attach "$QA/small.dmg"`
3. While browsing it, `hdiutil detach /Volumes/QASmall -force`. → No crash or freeze.
4. Copy `Large` and cancel midway. → "Transfer cancelled…"; Undo removes the copied part.
5. Write `{broken` to `$STORE` while the app is closed, launch. → Opens with defaults and keeps `store.corrupt-*.json`.

### US-20 Blocked without hardware or accounts (P2)
iPhone import, SMB servers and Bonjour discovery. Check only that each page opens with a helpful empty state. Mark the rest `BLOCKED`.

### US-21 Merge folders (P0)
*As a user I combine two versions of a folder without losing anything.* Panes: `Left` and `Right`. First save both listings with `find … -type f -exec shasum {} +`.

1. Copy `Left/qa-Shared` to the other pane. → The conflict sheet also offers **Merge**.
2. Choose Merge. → Asks again, now only about the clash inside (`qa-both.txt`).
3. Cancel. → Both trees match the saved listings.
4. Repeat with Merge, then **Keep Both**. → `Right/qa-Shared` holds `qa-left.txt`, `qa-right.txt`, `qa-both.txt` (`right`) and `qa-both 2.txt` (`left`). `Left` is unchanged.
5. Undo. → `Right` matches its saved listing.
6. **Move** with Merge and Skip Existing. → `qa-left.txt` moved; `Left/qa-Shared/qa-both.txt` stays.
7. Undo. → Both trees match the saved listings.

### US-22 Folder set operations (P1)
In `Sets`, select `qa-One` and `qa-Two`, then File → Selected Folders → Set Operations. Paste each result into a new, empty folder.

1. **Union.** → `sub/same.txt` once, both `only-` files, both versions of `differs.txt` (one named `differs 2.txt`).
2. **Intersection.** → Only `sub/same.txt`.
3. **Difference: Only in “qa-One”.** → `only-One.txt` and `differs.txt` with the content `One`.
4. **File → Selected Folders → Flat Copy.** → Six files side by side, no folders. Equal files are kept too: `same.txt` and `same 2.txt`.
5. After every operation: → `qa-One` and `qa-Two` are unchanged.

### US-23 Trash (P0)
The app shows the test home's Trash. The setup script put `qa-returning.txt` there.

1. Open Trash, right-click `qa-returning.txt`, Put Back. → Back in `Beta` with the content `put me back`.
2. Undo. → In the Trash again.
3. Create `Beta/qa-returning.txt` from the shell, then Put Back. → Returns as `qa-returning 2.txt`; the new file isn't touched.
4. Put an unrecorded file in `$QA/home/.Trash` from the shell, then Put Back. → Says the original location isn't known; the file stays.
5. Finder Plus → Empty Trash…. → Warns that it is permanent and names connected drives. **Choose Cancel.** → The Trash is unchanged.

### US-24 Get Info (P1)
1. Select `qa-plain.txt`, Get Info. → Size and dates match `stat`.
2. Checksum → Calculate. → Equals `shasum -a 256`.
3. Lock it, then try to rename it. → Clear error; `ls -lO` shows `uchg`. Unlock.
4. Set Everyone to No access. → Matches `stat -f %Lp`. Set it back.
5. On `Alpha`: Apply Permissions to Enclosed Items…. → States how many items change first. Cancel. → Nothing changed.
6. Get Info with two files selected. → Combined size; differing values aren't shown as one.

### US-25 Duplicate, alias and new files (P1)
1. Duplicate `qa-Trip v1.2`. → `qa-Trip v1.2 copy`, same content.
2. Make Alias of `Alpha`, open it. → Opens `Alpha` inside the app, not in Finder.
3. New File. → An empty `untitled.txt` is selected and the rename sheet opens.
4. Select two files, New Folder with Selection…, name it `qa-Group`. → Both are inside. One Undo returns them and removes the folder.

### US-26 The computer page, new tabs and new panes (P1)
*As a user I see my drives in one place and decide what a new tab or pane opens with.*

1. Go → the Mac's name (`⇧⌘C`). → The startup disk and other volumes with their free space; the tab and the first row under Drives have the Mac's name.
2. Select the startup disk, press `⌘I`. → Capacity and Free instead of Size; no long calculation.
3. Open the startup disk, then Go → Enclosing Folder. → The computer page again; Enclosing Folder is off there.
4. Settings → Window & Tabs → New tabs show → Computer drives page; New Tab. → The new tab is at the computer page. Set it back; New Tab in `Alpha` → `Alpha` again.
5. For each choice of New panes show, open `Alpha` in one pane and split with Dual Pane. → `Alpha`; the computer page; the top folder of the drive; the tab's original folder.
6. With the computer page in the second pane, select a file in the first. → Copy to Other Pane is off.
7. Quit and launch. → The computer page is back in the same pane.

### US-27 Inspector details, tags and hidden features (P1)
1. Select `qa-IMG_0001.jpg` and show the inspector. → Information lists the exact size, dates, dimensions, owner and permissions.
2. Add the tag `qa-tag` in the inspector, then remove it. Check with `xattr -p com.apple.metadata:_kMDItemUserTags`. → Written, then gone.
3. Select `Alpha`. → Its folders and its files are listed; clicking a file opens Peek.
4. Drag one item, then three selected ones, from the icon view to the desktop with `⌥` held. → The icons keep the size they have in the window and their places next to each other; a badge shows the number.
5. Open a tag's page and do the same. Drop a file on a folder there. → As in a folder.
6. Turn off each switch in Settings → Features. → The section leaves the sidebar; Network also takes Connect to Server… out of the Go menu. Turn it on again: saved items are still there.

### US-28 Compare folders (P1)
*As a user I see what differs between two folders and copy only that.*

1. Open two folders side by side with one item missing on each side, one newer and two equal; press **Compare** (`⌃⌘C`). → Marks in both panes and the counts in the bar.
2. Select → Missing items, then `F5`. → Only those are copied, and the marks update.
3. Turn on Show Only Differences. → Equal items leave both panes.
4. Close the second pane. → The comparison ends.

### US-29 Quick Actions, columns and AirDrop (P1)
1. Right-click a picture → Quick Actions → Rotate Left, then Undo; then Create PDF. → Turned and back; a PDF next to the picture.
2. In List, click Date Modified twice, then right-click the header and add a column. → Latest first, then oldest first; the column stays after a relaunch.
3. Select a file and click AirDrop. → macOS's AirDrop window lists that file. Cancel it.
4. Open Applications. → No app that Finder leaves out; `⇧⌘.` shows them.
5. Go → AirDrop (`⇧⌘R`). → The AirDrop page. Drop files from two folders on it, remove one. → The list follows; nothing moves on the disk. Don't send.
6. Settings → Window & Tabs → AirDrop → Built-in, then Go → AirDrop. → Finder's AirDrop window. Set it back to Custom.
7. Settings → Features → AirDrop off, then on. → The row leaves Locations and comes back in its place. Right-click it → Remove from Sidebar. → The switch is off.

## 5. Execution order

1. Setup and smoke gate.
2. P0 stories: US-01, 03, 04, 05, 07, 09, 10, 12, 13, 15, 19, 21, 23.
3. P1, then P2.

Use a new `$QA` folder if a story leaves the fixtures in doubt. GUI stories run one at a time, never in parallel.

**Stop the whole run and tell the user at once** if a file outside `$QA` changes unexpectedly, data is lost without warning, or the test copy crashes twice in the same step. For crashes, look in `~/Library/Logs/DiagnosticReports/`.

## 6. Clean up

1. Quit the test copy. Confirm its PID is gone.
2. Detach any `QASmall` disk and stop only the server you started.
3. Delete `$QA` and `$SRC` only after copying the evidence you cite. Both are folders you created.
4. Run `defaults delete com.kristof.finderplus.uitest`.
5. Tell the user which `qa-…` items remain in their Trash. Don't remove them yourself.

## 7. Exit criteria

- [ ] All P0 stories `PASS`, with disk evidence.
- [ ] At least 90% of P1 steps `PASS`; every other step explained.
- [ ] No crash, no unexplained data change.
- [ ] Every `FAIL` reproduced twice.

## 8. Report

Write `Tests/Plans/results/integration-<YYYY-MM-DD>.md`:

```markdown
# Integration results: <date>, commit <hash>
Verdict: PASS | FAIL
| Story | Priority | Pass | Fail | Blocked | Not tested |

## Failures, most severe first
### <US-xx.step> <title>  (severity: data loss | broken | wrong | cosmetic)
Steps from a clean setup / Expected / Got / Evidence / Likely source `file:line`

## Known gaps confirmed
## Blocked and not tested, with reasons
## Left behind on the Mac
```
