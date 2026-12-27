# Finder Plus Roadmap

What to build next, in priority order. The baseline is v1.3; see the [README](README.md) for what already ships.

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
| **1.4** | Power tools | Transfer queue, saved searches, faster selection and navigation |
| **1.5** | Distribution and polish | Signed releases, updates, full translation, accessibility |
| **1.6** | Media and documents | PDF tools, richer previews, photo metadata, video and audio |
| **2.0** | Automation and sync | Folder rules, folder compare, Shortcuts support |
| **2.1** | Storage, security and developer tools | Drive care, app uninstaller, vault upgrades, project tools |
| **Later** | Exploration | On-device intelligence, remote protocols, extensions |

## 1.3: Trustworthy basics

### File operation safety

- [x] **Keep Undo after an interrupted move** (S). Items already moved or copied stay undoable when a transfer is cancelled or fails partway.
- [x] **Make Replace undoable** (S). Undo returns the replaced file from Trash.
- [x] **Undo for copy** (S). Undo sends the new copies to Trash.
- [ ] **Undo for rename, new folder, compress and extract** (M). **Gap:** these are not recorded for Undo.
- [ ] **Multi-step Undo and Redo** (M). **Gap:** only the most recent recorded action is kept.
- [x] **Keep cut items until the move succeeds** (S). Dismissing the conflict prompt no longer loses the cut items.
- [ ] **Byte-level progress** (M). **Gap:** progress counts top-level items, so one large file or folder shows no movement and cannot be cancelled midway.

### Everyday expectations

- [ ] **Shared clipboard with Finder** (S). **Gap:** copied files stay inside a Finder Plus window and cannot be pasted into other apps, or from them.
- [ ] **Standard `⌘C` / `⌘X` / `⌘V` for files** (M). **Gap:** file commands use `⇧⌘C`, `⇧⌘X` and `⇧⌘V`. Text fields must keep their normal behaviour.
- [ ] **Keyboard navigation** (M). **Gap:** the browser views have no arrow-key handler. Add arrows, `⇧` to extend the selection, type-to-select, and Home/End.
- [ ] **Explain unreadable folders** (S). **Gap:** a folder that cannot be read looks empty. Show the reason and a link to the relevant permission.
- [ ] **Say when search results are incomplete** (S). **Gap:** folder search silently stops after 50,000 items or 300 matches, and Spotlight results stop at 500.
- [ ] **Find screenshots in any language** (S). **Gap:** the filter only matches names starting with "Screenshot".
- [ ] **Trash actions** (M). Add Put Back and a confirmed Empty Trash.
- [ ] **Merge folders** (M). **Gap:** when a folder name already exists, the choices are Keep Both, Replace or Skip. Add Merge, which combines the contents and asks only about files that clash.
- [ ] **Reopen closed tab** (S). `⇧⌘T` brings back the last closed tab with its folder, panes and view.
- [ ] **Check free space first** (S). Warn before a transfer starts if the destination is too small.
- [ ] **Open folders from other apps** (S). **Gap:** the app only registers for `.finderlock` files, so folders cannot be opened with Finder Plus or dropped on its Dock icon.

## 1.4: Power tools

### File actions and transfers

- [x] **Batch rename** (M). Numbering or find and replace, with live preview, conflict checks and one-step Undo.
- [ ] **More batch rename rules** (S). Dates in names, letter case and regular expressions.
- [ ] **Transfer queue** (L). Pause, resume, retry and per-file errors. **Gap:** simultaneous transfers share one progress banner and overwrite each other's status.
- [ ] **Per-file conflict choices** (M). Compare size, date and preview, then decide one by one or apply to all.
- [ ] **Get Info panel** (M). Permissions, dates, tags, default app, checksum and combined size for multiple items.
- [ ] **More file actions** (S). Duplicate, Make Alias, New File, New Folder with Selection.
- [ ] **More archive formats** (M). Extract TAR, GZ and 7z, browse archives before extracting, and combine a selection into one ZIP. **Gap:** only ZIP is supported, with one archive per item.
- [ ] **Verified copy** (M). Optionally compare checksums after copying, for camera cards, backups and network drives.
- [ ] **Paste as new file** (S). Turn a copied image or text into a file in the current folder.
- [ ] **Copy path formats** (S). Copy the name, a `~` path, a shell-escaped path, a `file://` link or a Markdown link.
- [ ] **Locked files and permissions** (M). Lock or unlock items and edit permissions, with a preview before applying to a folder's contents.
- [ ] **Split and join files** (S). Split a large file into parts, then join and verify them.
- [ ] **Folder templates** (S). Save a folder structure and create it again with a new project name.
- [ ] **Clean up folder structure** (M). Flatten nested folders, or remove empty ones, with a preview and Undo.
- [ ] **Operation history** (M). List recent moves, copies, renames and deletions with their source, destination and Undo state.

### Search, views and keyboard

- [ ] **Search filters and saved searches** (M). Combine kind, date, size, tag and location, then pin the search to the sidebar as a smart folder.
- [ ] **Per-folder view settings** (S). Remember view, sorting, grouping and icon size.
- [ ] **Custom list columns** (M). Choose, resize and reorder columns.
- [ ] **Command palette** (M). Run any action, open a workspace or change a setting from the keyboard.
- [ ] **Customizable shortcuts** (M). Include conflict detection and a Finder-compatible preset.
- [ ] **Change the Drop Shelf shortcut** (S). **Gap:** `⌥Space` is fixed and claimed system-wide, so it can clash with other launchers. Let it be changed or turned off.
- [ ] **Keep Drop Shelf items** (S). **Gap:** the Holding tray is emptied when the app quits.
- [ ] **Select by pattern** (S). Select by extension, wildcard, date or size, and invert the selection.
- [ ] **Quick filter bar** (S). Type to narrow the current folder in place, without starting a search.
- [ ] **Frequent folders** (M). Jump to often-used folders by typing part of a name, ranked locally by use.
- [ ] **Navigation history menu** (S). Hold Back or Forward to choose from recent folders.
- [ ] **Spring-loaded folders** (S). Hover over a folder, tab or sidebar item while dragging to open it.
- [ ] **Flat view** (M). Show files from all subfolders in one sortable list.
- [ ] **Folder sizes in List view** (S). Show and sort by calculated size, only when turned on.
- [ ] **Regular expression and exclusion search** (M). Support `-word`, exact phrases and patterns, and keep recent searches locally.
- [ ] **Linked panes** (S). Navigate or scroll two panes together when comparing similar folders.
- [ ] **Move tabs between panes and windows** (M). Drag a tab to another pane or out into a new window.

## 1.5: Distribution and polish

### Release and quality

- [ ] **Signed and notarized downloads** (M). **Gap:** builds are ad-hoc signed and must be compiled locally. Requires an Apple Developer account.
- [ ] **Universal binary** (S). **Gap:** `build.sh` targets only the building Mac's architecture.
- [ ] **Update checks** (M). Opt-in, with signed updates and release notes.
- [ ] **Continuous integration** (S). Build and run all three regression suites on every pull request.
- [ ] **Wider test coverage** (M). Prioritise interrupted transfers, conflicts, Undo, full disks and disconnected drives.
- [ ] **Project housekeeping** (S). Add a license, changelog and contribution guide, and align version labels: the commit history mentions v1.9 while the app reports 1.3.0.

### Experience

- [ ] **Complete localization** (M). All 10 languages now cover most of the interface. Find the labels that are still English only, have native speakers review the wording, and add a check that fails when a language is missing a string.
- [ ] **Accessibility pass** (M). VoiceOver labels, full keyboard access, contrast, and consistent Reduce Motion and Reduce Transparency support.
- [ ] **Large-folder performance** (L). Set targets for folders with 10,000 and 100,000 items, then profile loading, scrolling and memory.
- [ ] **Incremental refresh** (M). **Gap:** any change re-reads the whole folder. Update only what changed, including in expanded columns.
- [ ] **Durable notes and bookmarks** (M). **Gap:** folder notes are stored by path, so moving or renaming a folder outside Finder Plus disconnects them.
- [ ] **First-run guide** (S). Explain optional permissions and offer Finder-like or multi-pane starting layouts.
- [ ] **Settings backup** (S). Export and import preferences, workspaces, layouts and bookmarks.
- [ ] **Quiet mode for heavy work** (S). Pause thumbnails, size calculation and scans on battery or when the Mac is hot.
- [ ] **Slow and offline drives** (M). Keep the window responsive when a network drive stalls, then reconnect or explain what failed.
- [ ] **Colour-blind-friendly tags and charts** (S). Add shapes or labels wherever colour alone carries meaning.
- [ ] **Text size** (S). Scale interface text separately from icon size.
- [ ] **In-app help** (S). A searchable shortcut sheet and a short "What's New" after updates.
- [ ] **Local diagnostics report** (S). Create a readable report to attach to a bug, with paths and names removed. Nothing is sent automatically.

## 1.6: Media and documents

These extend the existing image conversion, size reduction and Peek tools. Editing tools create new files and leave the originals unchanged; organizing photos moves them, with a preview and Undo.

### Previews

- [ ] **Code preview** (M). Syntax colours, line numbers and find, for source code, JSON, YAML and logs.
- [ ] **Table preview** (M). Show CSV and TSV files as sortable columns.
- [ ] **Find inside previews** (S). `⌘F` for PDFs, text and Markdown.
- [ ] **Compare files side by side** (M). Text differences, and synchronised zoom for two images.
- [ ] **Slideshow** (S). Play the selected or current folder's pictures full screen.

### PDFs

- [ ] **Merge, split and reorder** (M). Combine PDFs and images, extract pages, rotate and delete pages.
- [ ] **Make scans searchable** (M). Add a text layer using on-device recognition.
- [ ] **PDF password** (S). Add or remove an open password when the current one is known.
- [ ] **PDF to images** (S). Export chosen pages as JPG or PNG.

### Photos, video and audio

- [ ] **Photo details** (S). Show camera, lens, exposure and date taken, with the location on a map only when asked, since maps need the network.
- [ ] **Remove private metadata** (S). Strip location and camera details from copies before sharing.
- [ ] **Resize, rotate and crop** (M). Work on one image or a batch, with presets.
- [ ] **Watermarks** (S). Add text or a logo to a batch, with live preview.
- [ ] **Correct photo dates** (M). Shift date taken for a wrong camera clock, with a preview.
- [ ] **Organize photos by date** (M). Sort into year and month folders, keeping Live Photo and RAW + JPEG pairs together.
- [ ] **Convert and trim video** (M). Reduce size, change format, trim or extract the audio using Apple's encoders.
- [ ] **Audio tags** (M). View and edit title, artist, album and artwork.

## 2.0: Automation and sync

### Automation

- [ ] **Folder rules** (L). Move, tag, rename or archive files as they arrive, building on Smart Downloads. Include a dry run, activity log and Undo.
- [ ] **Shortcuts and Spotlight actions** (M). Expose search, tidy, protect, compress and open workspace through App Intents.
- [ ] **Command-line tool** (S). Open folders, layouts and workspaces from Terminal.
- [ ] **Services and Quick Actions** (M). Offer convert, compress, protect and rename from other apps' menus.
- [ ] **Saved action chains** (L). Run several steps on a selection, such as convert, resize, rename, then move. Preview every result first.
- [ ] **Custom script actions** (M). Add your own scripts to the context menu. They run only when chosen, with the command shown before first use.
- [ ] **Menu bar item** (M). Quick access to the Drop Shelf, recent folders, running transfers and syncs.
- [ ] **Notifications** (S). Optional alerts when a long transfer, sync or scan finishes or fails.

### Sync and cloud

- [ ] **Folder compare and sync** (L). Show differences between two panes, then copy one way or both ways after a preview.
- [ ] **Cloud file status** (M). Show whether iCloud items are downloaded, with Download Now and Remove Download.
- [ ] **Sync preview** (S). List what Sync Now will add or replace before it runs.
- [ ] **Undo for sync** (M). **Gap:** changed files replace older copies with no way back. Keep replaced versions in a dated folder.
- [ ] **Automatic sync** (M). Run a saved sync on a schedule or when its drive connects, while the app is open. Build Undo for sync first.
- [ ] **Sync history** (S). **Gap:** only the last result is kept. Record past runs with copied files, skipped files and errors.
- [ ] **Verify a backup** (M). Compare a sync's source and target by checksum and report anything missing or damaged.

## 2.1: Storage, security and developer tools

### Storage

- [ ] **Scheduled Smart Clean reports** (M). Notify about reclaimable space, but never delete automatically.
- [ ] **Storage history** (M). Show which folders grew between Space Lens scans.
- [ ] **App uninstaller** (L). Find an app's caches, settings and support files, then review each before moving them to Trash.
- [ ] **Orphaned app data** (M). Show support files left behind by apps that are no longer installed.
- [ ] **Smart Clean exclusions** (S). Never suggest chosen folders, apps or file types.
- [ ] **Compare duplicate folders** (M). Find whole folders with the same contents, not only single files.
- [ ] **Drive details** (M). Show format, health status, encryption and connection speed, and what is preventing an eject.
- [ ] **Offline drive catalogue** (L). Save a file list for a drive, then search it while the drive is disconnected.
- [ ] **Space Lens export** (S). Save a scan as CSV or an image.

### Security and vault

- [ ] **Touch ID unlock** (M). An optional shortcut for protected items and collections, with the master password still required for recovery.
- [ ] **Password generator** (S). Create strong passwords and passphrases when adding a login.
- [ ] **One-time codes** (M). Store two-factor secrets and show the current code in encrypted collections only.
- [ ] **Expiry reminders** (S). Optional notifications for documents and cards nearing expiry, without showing private details.
- [ ] **Import logins** (M). Read CSV exports from other password managers, then offer to move the unencrypted file to Trash.
- [ ] **Edit protected files in place** (L). Open, edit and lock again without managing a separate copy. Needs a clear design for temporary plaintext.
- [ ] **Download details** (S). Show where a file came from, its quarantine state and whether an app is signed and notarized.

### Developer tools

- [ ] **Git in the browser** (M). Branch, file status badges and diff preview, keeping the current per-folder approval.
- [ ] **Outdated packages** (M). Show available updates on request, with copyable commands. Finder Plus still never runs them.
- [ ] **Restore a package list** (S). Turn a saved list into install commands for a new Mac.
- [ ] **Project clean-up** (M). Find `node_modules`, `.build` and similar folders in old projects, with size and last use.
- [ ] **Project actions** (M). List scripts from `package.json`, Makefiles and similar, and open the chosen one in the terminal.
- [ ] **AI usage by project** (M). **Gap:** the chart shows totals per tool only. Add projects, models and CSV export.
- [ ] **Disk image and archive creation** (S). Make a DMG or TAR.GZ from a folder, leaving out patterns such as `.git`.

### Home, workspaces and iPhone

- [ ] **More Home widgets** (M). Calendar events, reminders, transfer status, favourite workspace and folder growth. Calendar access is requested only when its widget is added.
- [ ] **Home profiles** (S). Switch between widget sets, such as Work and Personal.
- [ ] **Workspace tasks and due dates** (M). Add checklists that link to files in the workspace.
- [ ] **Workspace export** (S). Save a workspace's files, notes and links as a folder or ZIP to share.
- [ ] **Web page titles and covers** (S). Fetch them for links saved in workspaces, only when asked.
- [ ] **iPhone import options** (M). Import everything new, convert HEIC while copying, and sort into date folders.

## Later: ideas to explore

These need research or evidence of demand first.

- **Search text inside images** using on-device recognition.
- **Similar photo finder** for near-duplicates, with side-by-side review.
- **Natural-language search**, such as "PDFs from last month over 10 MB", processed on device.
- **Suggested names, tags and destinations** that always need approval.
- **SFTP, WebDAV and S3** locations alongside SMB.
- **Workspace sync** between Macs through the user's own iCloud.
- **Larger collections**, beyond the current 64 MiB limit, by encrypting items separately.
- **More AI agents** in the usage view, plus budget alerts.
- **Extensions** for custom actions, previews and Home widgets, with explicit permissions.
- **Ask about a document** using an on-device model, with summaries that link to the source page.
- **People and places in photos**, recognised on device and never uploaded.
- **File version timeline** that brings together Time Machine, local snapshots and app versions.
- **Android phones** over USB, alongside iPhone import.
- **Send to a nearby Mac** running Finder Plus, encrypted and approved on both sides.
- **Secure share package** that a recipient can open without Finder Plus.
- **3D model and font previews** with measurements, sample text and activation.
- **Shared workspaces** through a folder the team already syncs, with no Finder Plus server.
- **Focus-aware layouts** that switch workspace or Home profile with the macOS Focus.

## Not planned

- Automatic permanent deletion
- Running package cleanup commands without the user
- Password recovery that bypasses the master password
- Uploading file contents or names for analysis
- A Finder Plus account or hosted cloud storage

## Suggested next three

1. Explain unreadable folders
2. Shared clipboard with Finder
3. Keyboard navigation

These remove the most visible differences from Finder.

## Good small wins

Each is an S item with visible everyday value, useful between larger pieces of work:

- Reopen closed tab
- Quick filter bar
- Keep Drop Shelf items
- Change the Drop Shelf shortcut
- Copy path formats
- Sync preview
- Remove private metadata

## Keeping this current

- Tick an item when it ships, and move it to the changelog once one exists.
- Before starting an M or L item, open an issue covering scope, failure cases and tests.
- Changes that touch user files need regression tests for cancellation, conflicts and Undo.
