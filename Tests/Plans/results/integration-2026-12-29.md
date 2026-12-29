# Integration results: 29 December 2026, commit `bdac845`

**Verdict: PASS for what was run.** Only US-26 and US-27 were run by hand, to check the features the documentation was updated for. This was not a complete Layer 2 run, and US-01 to US-25 were not repeated.

- **Steps:** 8 pass, 3 pass in part, of 11. No failures.
- **Suites:** `./Scripts/test_all.sh` ended with "All suites passed": 374 checks pass, 0 fail.
- **Test copy:** built from `bdac845`, bundle id `com.kristof.finderplus.uitest`, own home folder, in Hungarian. The user's own settings file had the same checksum before and after.
- **How it was driven:** in the background, so the test copy never had the keyboard focus of the Mac. The menu bar then gets no window state, which is why the menu checks below are open.

| Step | Result | What was seen |
|---|---|---|
| US-26.1 | in part | Opened from the sidebar: startup disk with capacity and free space, tab and sidebar row named after the Mac. `⇧⌘C` was not tried |
| US-26.2 | pass | Capacity and Free, no Size |
| US-26.3 | in part | Enclosing Folder returns to the computer page. That it is off there was not looked at (unit PG-11 covers it) |
| US-26.4 | pass | A new tab opens the computer page; set back, a new tab in `Alpha` shows `Alpha` |
| US-26.5 | pass | All four choices, from `QA`, `Alpha` and `Alpha/Nested` |
| US-26.6 | pass | Copy to Other Pane is off |
| US-26.7 | pass | The computer page is back in the split pane and in its own tab |
| US-27.1 | pass | 64,633 bytes, dates, 800 × 506, owner, permissions |
| US-27.2 | pass | Tag written, then an empty tag list on disk |
| US-27.3 | pass | Folders and files listed; a click opens Peek |
| US-27.4 | in part | Workspaces and Collections leave the sidebar, the star the toolbar and the Network tile the computer page; Workspaces, Collections and the star were seen to return. Open: the menu items, the Favorites and Network rows in the sidebar, and that saved items are kept (there were none) |

Also seen: the arrow keys and `⌘↓` work on the computer page, and Settings has seven sections.

## Not tested

- The File and Go menus with a feature turned off. The code hides New Workspace…, Add Selection to Favorites and Connect to Server….
- `⇧⌘C`, and on the computer page `Space`, `⌘Y` and typing a name.
- Removable and network volumes, and Eject: none was connected.
- Tag pages with the keyboard: only the unit checks TV-01 to TV-05.
- Languages other than Hungarian.

## Correction made

A folder has no exact size under Information, only a file does. README and the Hungarian guide said both do.
