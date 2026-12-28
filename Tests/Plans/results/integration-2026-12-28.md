# Integration results: 28 December 2026, commit `fcf9bf4`, fixes up to `29ebfd1`

**Verdict: PASS after fixes.** The original build FAILED: it crashed in US-03, a P0 story.

- **Steps:** 136 pass, 3 blocked, 1 not tested. 12 of the passing steps failed at first and passed after a fix.
- **Bugs:** 28 found and fixed, one commit each, on branch `integration-fixes`. It is neither pushed nor merged.
- **Suites after the last fix:** four unit suites and five regression suites, 0 failures.
- **Builds:** US-01 and US-02 ran on the original build (`8be88c2`). After the second crash the plan says to stop; because the complete run was asked for, the rest ran on a patched copy, rebuilt after each fix.
- **Test-only change:** the test copy set `TMPDIR` for archive tools, because the sandbox blocks `/tmp`. It is not in the repository.

| Story | Priority | Pass | Of these, failed at first | Blocked | Not tested |
|---|---|---|---|---|---|
| US-01 Browse folders | P0 | 6 | 1 |  |  |
| US-02 Views, sorting and grouping | P1 | 5 |  |  |  |
| US-03 Create, rename, delete, undo | P0 | 10 | 3 |  |  |
| US-04 Move and copy between panes | P0 | 10 |  |  |  |
| US-05 Cut, copy, paste, drag | P0 | 7 |  | 1 |  |
| US-06 Tabs and session restore | P1 | 5 |  |  |  |
| US-07 Search | P0 | 7 | 1 |  |  |
| US-08 Preview and Markdown | P1 | 6 |  |  |  |
| US-09 Batch tools | P0 | 7 |  |  |  |
| US-10 Password protection | P0 | 6 |  |  |  |
| US-11 Collections and vault | P1 | 5 |  |  |  |
| US-12 Smart Downloads | P0 | 3 | 1 |  |  |
| US-13 Smart Clean | P0 | 5 |  |  |  |
| US-14 Space Lens | P1 | 4 | 1 |  |  |
| US-15 Synchronization | P0 | 5 |  |  |  |
| US-16 Home, shelf, notes, workspaces | P1 | 5 | 2 |  |  |
| US-17 Settings and languages | P1 | 3 |  |  |  |
| US-18 Developer features | P2 | 4 |  | 1 |  |
| US-19 Failure handling | P0 | 5 | 1 |  |  |
| US-20 Hardware and accounts | P2 | 1 |  | 1 | 1 |
| US-21 Merge folders | P0 | 7 |  |  |  |
| US-22 Folder set operations | P1 | 5 | 1 |  |  |
| US-23 Trash | P0 | 5 |  |  |  |
| US-24 Get Info | P1 | 6 | 1 |  |  |
| US-25 Duplicate, alias, new files | P1 | 4 |  |  |  |

US-20 has no numbered steps; its three pages are counted.

## Failures, most severe first

All are fixed. "Verified" names the unit test, or "app" where the fix could only be checked in the running app.

| Story | What went wrong | Severity | Fix | Verified |
|---|---|---|---|---|
| US-03.1, 03.2 | Confirming New Folder or another file dialog crashed the app, twice | broken | `eda2cf6` | SH-01…03 |
| US-13 | Return in Smart Clean emptied the Trash for good; it was the default button | data loss | `66272b1` | app |
| US-16.5 | One click deleted a workspace and its notes, with no question and no Undo | data loss | `77a4495` | PG-08 |
| US-16.4 | A folder's note was lost when a folder under `/tmp` or `/var` was renamed | data loss | `6079377` | AS-22 |
| US-03 | Menus and shortcuts silently did nothing when nothing had the keyboard | broken | `3402859` | app |
| US-03.5 | ⌘⌫ never moved files to the Trash | broken | `61f8c4a` | KN-21 |
| US-03 | Renaming under an icon typed into the search field instead | broken | `e44170a` | RN-01…04 |
| US-16.4 | File list ignored the keyboard when clicked after the search field | broken | `ce246b0` | app |
| US-16.4 | No button to add a folder note | broken | `eba136b` | app |
| US-16.2 | Quick Note on Home did not take typing | broken | `717fec9` | app |
| US-12.3 | ⌘Z did not undo a Tidy sort | broken | `57b840d` | TD-01…03 |
| US-12.3 | Tidy page did not list the files again after Undo | wrong | `ee8a0db` | app; uses WS-16 |
| US-14.4 | Space Lens left out what Undo had put back; Smart Clean ignored ⌘Z | wrong | `c7abd80` | WS-16 |
| US-08 | Back from a page skipped the folder it was opened from | wrong | `92a338f` | PG-07 |
| US-02 | "Zero KB available" on disks other than the startup disk | wrong | `2f5ed1f` | DS-01, DS-02 |
| US-13 | Smart Clean said everything was tidy while categories were left | wrong | `9982a67` | app |
| US-19.1 | A folder without permission, or gone, looked empty | wrong | `5c6490b` | OB-01…03 |
| US-24.3 | A locked item was reported as a permission problem of the folder | wrong | `434dc6b` | FO-36 |
| US-22.3 | Set Operations named the two folders in random order | wrong | `972e681` | MO-01 |
| US-07.7 | Search stopped at 300 results without saying so | wrong | `8614c3d` | SE-07 |
| US-18.4 | AI Agents counted 21 servers but listed only 8 | wrong | `3c1f6e0` | app |
| US-17 | ⌥⌘S did not hide the sidebar | broken | `fa77e03` | SB-01 |
| US-10 | ⌘W did not close Settings | broken | `33f665f` | app |
| US-01.5 | Return did not close error messages | wrong | `71cea1b` | app |
| US-01 | Two File and two View menus | wrong | `93dea74` | app |
| US-01.4 | Path bar cut off the current folder in a long path | cosmetic | `0b7eb7d` | app |
| US-14.2 | Folder names in the Space Lens path were all cut to "…" | cosmetic | `5753cbb` | app |
| US-11 | A record's type and expiry were always in English | cosmetic | `29ebfd1` | not checked in the app |

## Incident: the test touched the real Mac

At 14:22:55, during US-16.4, a rename sheet did not open (the keyboard bug fixed in `ce246b0`). The typed ⌘A and ⌘O then opened every file in the test folder. The sandbox stops the test app from writing outside, but not the programs it opens:

- **Archive Utility** unpacked `qa-bundle.tar.gz` into the real `~/Downloads/Alpha`: test files only, identical to the fixture.
- **Terminal** opened. The test script did not run: its launcher deletes itself first and was still there, and the script's output file does not exist.

Afterwards the launcher was removed and the sandbox was tightened (`deny lsopen`), so the test app could no longer open other programs. For the next run, put that rule in from the start.

## Known gaps confirmed

- Search also stops after visiting 50,000 items, without saying so.
- The menu bar changes language only after a relaunch; Settings says "immediately".

## Seen, not changed

- ⌘A, ⌘O runs every selected script without asking, unless it is quarantined. "Run scripts when opened" is on by default.
- List headers do not sort. "1 items" is shown for one item.
- Extract always adds a folder around the contents.
- Empty kind folders stay after undoing a sort.
- Restored duplicates are named "x (2).txt" in one place and "x 2.txt" in another.
- The View menu has no ⌥⌘S hint, and says "Show Sidebar" while Settings is in front.
- A folder on a disk that was ejected showed "Empty Folder". Not tried again after `5c6490b`.

## Blocked and not tested, with reasons

- **US-05.4, and ⌘-drag in US-05.8:** simulated drags do not carry ⌥ or ⌘. Copying in US-05.8 passes.
- **US-18.2** (run a script in Terminal): Terminal writes outside the sandbox.
- **US-20 Bonjour:** needs a macOS permission that only the user may give. The empty SMB form opens and keeps Connect disabled.
- **US-20 iPhone page:** not opened; no iPhone was connected.
- **Going Back with ⌘[:** cannot be typed on the Hungarian keyboard layout. Back works from the menu.
- **Custom accent through the colour picker:** a preset colour was used instead.
- **US-11.3** used the default 30 seconds, not 10. The limit and four other preferences could not be saved in the sandbox, so changing them is untested.

## Left behind on the Mac

- `Alpha`, from the incident: moved from `~/Downloads` to the Trash afterwards, at the user's request.
- A Terminal window opened by the incident, and entries in the system's lists of recent items.
- Crash reports in `~/Library/Logs/DiagnosticReports`: `Finder Plus` at 12:58, 13:01 (the bug above) and 14:14 (the test copy was rebuilt while running), `Feature` at 13:31 and `slbin` at 14:23 (a small test program).
- Temporary files in `/private/var/folders`. The clipboard was overwritten several times.
- The `State` unit suite puts `qa-unit.txt` in the real Trash for a moment and takes it back. The Trash cannot be listed from here to confirm that it is gone.

The real app's `store.json` is unchanged (same checksum). Its preference file changed at 13:00:05. No test step matches that time and it holds no test paths, but the cause is unknown.
