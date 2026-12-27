# Finder Plus Roadmap

What to build next, in priority order. The baseline is v1.2; see the [README](README.md) for what already ships.

This is a proposal, not a commitment: version numbers show order, not dates. Items marked **Gap** describe current behaviour found in the source code.

**Effort:** S = small, contained change · M = several files or new UI · L = new subsystem

## Principles

Every item should keep the promises the app already makes:

- **Reversible first.** Use Trash rather than permanent deletion, and offer Undo wherever possible.
- **Local and private.** No accounts or telemetry. Network access happens only for features the user turns on.
- **Ask before scanning.** Permission prompts and heavy scans wait until a feature is opened.
- **Native and light.** Prefer Apple frameworks to third-party dependencies.

## At a glance

| Release | Theme | Main outcome |
| --- | --- | --- |
| **1.3** | Trustworthy basics | Undo, clipboard and keyboard work as Finder users expect |
| **1.4** | Power tools | Batch rename, transfer queue, saved searches |
| **1.5** | Distribution and polish | Signed releases, updates, full translation, accessibility |
| **2.0** | Automation and sync | Folder rules, folder compare, Shortcuts support |
| **Later** | Exploration | On-device intelligence, remote protocols, extensions |

## 1.3: Trustworthy basics

### File operation safety

- [ ] **Keep Undo after an interrupted move** (S). **Gap:** if a move is cancelled or fails partway, the items already moved are not recorded, so Undo cannot return them.
- [ ] **Make Replace undoable** (S). **Gap:** the replaced file goes to Trash, but Undo does not put it back.
- [ ] **Undo for copy, rename, new folder, compress and extract** (M). **Gap:** these are not recorded for Undo.
- [ ] **Multi-step Undo and Redo** (M). **Gap:** only the most recent recorded action is kept.
- [ ] **Keep cut items until the move succeeds** (S). **Gap:** the clipboard is cleared as soon as Paste starts, even if the conflict prompt is then dismissed.
- [ ] **Byte-level progress** (M). **Gap:** progress counts top-level items, so one large file or folder shows no movement and cannot be cancelled midway.

### Everyday expectations

- [ ] **Shared clipboard with Finder** (S). **Gap:** copied files stay inside a Finder Plus window and cannot be pasted into other apps, or from them.
- [ ] **Standard `⌘C` / `⌘X` / `⌘V` for files** (M). **Gap:** file commands use `⇧⌘C`, `⇧⌘X` and `⇧⌘V`. Text fields must keep their normal behaviour.
- [ ] **Keyboard navigation** (M). **Gap:** the browser views have no arrow-key handler. Add arrows, `⇧` to extend the selection, type-to-select, and Home/End.
- [ ] **Explain unreadable folders** (S). **Gap:** a folder that cannot be read looks empty. Show the reason and a link to the relevant permission.
- [ ] **Say when search results are incomplete** (S). **Gap:** folder search silently stops after 5,000 items or 300 matches, and Spotlight results stop at 500.
- [ ] **Find screenshots in any language** (S). **Gap:** the filter only matches names starting with "Screenshot".
- [ ] **Trash actions** (M). Add Put Back and a confirmed Empty Trash.

## 1.4: Power tools

- [ ] **Batch rename** (M). Find and replace, numbering, dates, letter case and regular expressions, with live preview, conflict checks and one-step Undo.
- [ ] **Transfer queue** (L). Pause, resume, retry and per-file errors. **Gap:** simultaneous transfers share one progress banner and overwrite each other's status.
- [ ] **Per-file conflict choices** (M). Compare size, date and preview, then decide one by one or apply to all.
- [ ] **Search filters and saved searches** (M). Combine kind, date, size, tag and location, then pin the search to the sidebar as a smart folder.
- [ ] **Get Info panel** (M). Permissions, dates, tags, default app, checksum and combined size for multiple items.
- [ ] **More file actions** (S). Duplicate, Make Alias, New File, New Folder with Selection.
- [ ] **More archive formats** (M). Extract TAR, GZ and 7z, browse archives before extracting, and combine a selection into one ZIP. **Gap:** only ZIP is supported, with one archive per item.
- [ ] **Per-folder view settings** (S). Remember view, sorting, grouping and icon size.
- [ ] **Custom list columns** (M). Choose, resize and reorder columns.
- [ ] **Command palette** (M). Run any action, open a workspace or change a setting from the keyboard.
- [ ] **Customizable shortcuts** (M). Include conflict detection and a Finder-compatible preset.

## 1.5: Distribution and polish

### Release and quality

- [ ] **Signed and notarized downloads** (M). **Gap:** builds are ad-hoc signed and must be compiled locally. Requires an Apple Developer account.
- [ ] **Universal binary** (S). **Gap:** `build.sh` targets only the building Mac's architecture.
- [ ] **Update checks** (M). Opt-in, with signed updates and release notes.
- [ ] **Continuous integration** (S). Build and run both regression suites on every pull request.
- [ ] **Wider test coverage** (M). Prioritise interrupted transfers, conflicts, Undo, full disks and disconnected drives.
- [ ] **Project housekeeping** (S). Add a license, changelog and contribution guide, and align version labels: the commit history mentions v1.9 while the app reports 1.2.0.

### Experience

- [ ] **Complete localization** (M). **Gap:** all 10 languages cover the same 141 strings, but many labels, menus and messages are still hard-coded in English.
- [ ] **Accessibility pass** (M). VoiceOver labels, full keyboard access, contrast, and consistent Reduce Motion and Reduce Transparency support.
- [ ] **Large-folder performance** (L). Set targets for folders with 10,000 and 100,000 items, then profile loading, scrolling and memory.
- [ ] **Incremental refresh** (M). **Gap:** any change re-reads the whole folder. Update only what changed, including in expanded columns.
- [ ] **Durable notes and bookmarks** (M). **Gap:** folder notes are stored by path, so moving or renaming a folder outside Finder Plus disconnects them.
- [ ] **First-run guide** (S). Explain optional permissions and offer Finder-like or multi-pane starting layouts.
- [ ] **Settings backup** (S). Export and import preferences, workspaces, layouts and bookmarks.

## 2.0: Automation and sync

- [ ] **Folder rules** (L). Move, tag, rename or archive files as they arrive, building on Smart Downloads. Include a dry run, activity log and Undo.
- [ ] **Folder compare and sync** (L). Show differences between two panes, then copy one way or both ways after a preview.
- [ ] **Shortcuts and Spotlight actions** (M). Expose search, tidy, protect, compress and open workspace through App Intents.
- [ ] **Command-line tool** (S). Open folders, layouts and workspaces from Terminal.
- [ ] **Cloud file status** (M). Show whether iCloud items are downloaded, with Download Now and Remove Download.
- [ ] **Git in the browser** (M). Branch, file status badges and diff preview, keeping the current per-folder approval.
- [ ] **Scheduled Smart Clean reports** (M). Notify about reclaimable space, but never delete automatically.
- [ ] **Storage history** (M). Show which folders grew between Space Lens scans.
- [ ] **Touch ID unlock** (M). An optional shortcut for protected items and collections, with the master password still required for recovery.

## Later: ideas to explore

These need research or evidence of demand first.

- **Search text inside images** using on-device recognition.
- **Similar photo finder** for near-duplicates, with side-by-side review.
- **Natural-language search**, such as "PDFs from last month over 10 MB", processed on device.
- **Suggested names, tags and destinations** that always need approval.
- **SFTP, WebDAV and S3** locations alongside SMB.
- **Workspace sync** between Macs through the user's own iCloud.
- **Larger collections**, beyond the current 64 MiB limit, by encrypting items separately.
- **More AI agents** in the usage view, plus per-project totals and budget alerts.
- **Extensions** for custom actions, previews and Home widgets, with explicit permissions.

## Not planned

- Automatic permanent deletion
- Running package cleanup commands without the user
- Password recovery that bypasses the master password
- Uploading file contents or names for analysis

## Suggested first five

1. Keep Undo after an interrupted move
2. Make Replace undoable
3. Explain unreadable folders
4. Shared clipboard with Finder
5. Keyboard navigation

The first two protect user data, and the other three remove the most visible differences from Finder.

## Keeping this current

- Tick an item when it ships, and move it to the changelog once one exists.
- Before starting an M or L item, open an issue covering scope, failure cases and tests.
- Changes that touch user files need regression tests for cancellation, conflicts and Undo.
