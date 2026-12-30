# Finder Plus Roadmap

What to build next, in priority order. The baseline is v1.6; see the [README](README.md) for what already ships.

This is a proposal, not a commitment: version numbers show order, not dates, and what a release left open stays listed under its theme. Items marked **Gap** describe current behaviour found in the source code.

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
| **1.5** | Everyday gaps and power tools | Transfer queue, saved searches, archive browsing, faster selection and navigation |
| **1.6** | Distribution and polish | Signed releases, updates, full translation, accessibility |
| **1.7** | Media and documents | PDF tools, richer previews, photo review and metadata, Memories, video and audio |
| **2.0** | Automation and sync | Folder rules, two-way folder sync, Shortcuts support |
| **2.1** | Storage, security and developer tools | Drive care, app uninstaller, vault upgrades, project tools |
| **Later** | Exploration | On-device intelligence, remote protocols, extensions |

## 1.5: Everyday gaps and power tools

### Everyday expectations

- [ ] **Full Disk Access from a locked folder** (S). A folder that cannot be read now says why, but offers no link to the relevant permission.
- [ ] **Say when a folder search stops early** (S). **Gap:** a search inside a folder silently stops after visiting 50,000 items.
- [ ] **Reopen closed tab** (S). `⇧⌘T` brings back the last closed tab with its folder, panes and view.
- [ ] **Check free space first** (S). Warn before a transfer starts if the destination is too small.
- [ ] **Open folders from other apps** (S). **Gap:** the app only registers for `.finderlock` files, so folders cannot be opened with Finder Plus or dropped on its Dock icon.
- [ ] **Default file manager** (M). Optionally let **Show in Finder** in other apps open Finder Plus, with one click to switch back. It relies on an undocumented macOS setting, so recheck it with each macOS release.
- [ ] **Restore every window** (M). **Gap:** all windows save their tabs to one shared list, so the last one changed replaces the others.
- [ ] **Extra care for chosen folders** (S). Mark important folders so that moving, renaming or deleting anything in them asks first.

### File actions and transfers

- [ ] **More batch rename rules** (S). Dates in names, letter case and regular expressions.
- [ ] **Transfer queue** (L). Pause, resume, retry and per-file errors. **Gap:** simultaneous transfers share one progress banner and overwrite each other's status.
- [ ] **Per-file conflict choices** (M). Compare size, date and preview, then decide one by one or apply to all.
- [ ] **Verified copy** (M). Optionally compare checksums after copying, for camera cards, backups and network drives.
- [ ] **Paste as new file** (S). Turn a copied image or text into a file in the current folder.
- [ ] **More copy path formats** (S). **Copy Path** gives the full path only. Add the name, a `~` path, a shell-escaped path, a `file://` link and a Markdown link.
- [ ] **Split and join files** (S). Split a large file into parts, then join and verify them.
- [ ] **Folder templates** (S). Save a folder structure and create it again with a new project name.
- [ ] **Clean up folder structure** (M). Flatten nested folders, or remove empty ones, with a preview and Undo.
- [ ] **Operation history** (M). List recent moves, copies, renames and deletions with their source, destination and Undo state.
- [ ] **Copy To and Move To** (S). Pick a recent, favourite or typed destination from the context menu. Today the menu only offers other open panes.
- [ ] **Undo for permissions and locks** (S). **Gap:** changes made in Get Info cannot be undone, even when they apply to a whole folder.
- [ ] **Browse inside archives** (M). Open a ZIP or TAR like a folder and extract only the files you need. **Gap:** the contents can be listed, but extracting always unpacks everything.
- [ ] **Checksum lists** (S). Save SHA-256 checksums for a folder, then check it against the list later or on another computer.
- [ ] **Names that work everywhere** (S). Find names that Windows or some network drives reject, and fix them through the Batch Rename preview.
- [ ] **Symbolic links** (S). Create links, show where they lead and find broken ones. **Make Alias** creates Finder aliases only.
- [ ] **Export a folder listing** (S). Save names, sizes, dates and tags as CSV, Markdown or plain text.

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
- [ ] **Breadcrumb menus and drops** (S). Choose a neighbouring folder from the path bar, or drop files on any folder in it.
- [ ] **What changed since last time** (S). Mark items added or modified since you last opened a folder.
- [ ] **Collapsible groups** (S). Fold groups in any grouped view and remember which are closed.
- [ ] **Tag from the keyboard** (S). Add or remove favourite tags with shortcuts that do not clash with `⌃1`–`⌃9` for workspaces.
- [ ] **Folder colours and symbols** (S). Give a folder its own colour, symbol or emoji, shown in Finder too.

## 1.6: Distribution and polish

### Release and quality

- [ ] **Signed and notarized downloads** (M). **Gap:** builds are ad-hoc signed and must be compiled locally. Requires an Apple Developer account.
- [ ] **Universal binary** (S). **Gap:** `build.sh` targets only the building Mac's architecture.
- [ ] **Update checks** (M). Opt-in, with signed updates and release notes.
- [ ] **Continuous integration** (S). GitHub builds the app on every push to `main` and runs all suites for every tag. Run them on each pull request too.
- [ ] **Wider test coverage** (M). Add cases for drives that disconnect during a transfer, and close the scrolling and resizing findings left open in the [UX results](Tests/Plans/results/ux-2026-12-28.md).
- [ ] **Project housekeeping** (S). Add a license, changelog and contribution guide. Releases are tagged up to 1.4, but an old commit is labelled v1.9.

### Experience

- [ ] **Complete localization** (M). The menu bar changes language only after a relaunch, although Settings says the change is immediate. Have native speakers review the wording.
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

## 1.7: Media and documents

These extend the existing image conversion, size reduction and Peek tools. Editing tools create new files and leave the originals unchanged; organizing photos moves them, with a preview and Undo.

### Previews

- [ ] **Code preview** (M). Syntax colours, line numbers and find, for source code, JSON, YAML and logs.
- [ ] **Table preview** (M). Show CSV and TSV files as sortable columns.
- [ ] **Find inside previews** (S). `⌘F` for PDF and text previews. The Markdown editor already has a find bar.
- [ ] **Compare files side by side** (M). Text differences, and synchronised zoom for two images.
- [ ] **Slideshow** (S). Play the selected or current folder's pictures full screen.
- [ ] **Print** (S). Print selected pictures, PDFs and text files without opening another app.

### PDFs

- [ ] **Merge, split and reorder** (M). Combine PDFs and images, extract pages, rotate and delete pages.
- [ ] **Make scans searchable** (M). Add a text layer using on-device recognition.
- [ ] **PDF password** (S). Add or remove an open password when the current one is known.
- [ ] **PDF to images** (S). Export chosen pages as JPG or PNG.
- [ ] **Fill in and sign** (M). Complete PDF forms and place a signature, saving the result as a new file.

### Photos, video and audio

- [ ] **Photo details** (S). Previews show dimensions. Add camera, lens, exposure and date taken, with the location on a map only when asked, since maps need the network.
- [ ] **Remove private metadata** (S). Strip location and camera details from copies before sharing.
- [ ] **Resize, rotate and crop** (M). Work on one image or a batch, with presets.
- [ ] **Watermarks** (S). Add text or a logo to a batch, with live preview.
- [ ] **Correct photo dates** (M). Shift date taken for a wrong camera clock, with a preview.
- [ ] **Organize photos by date** (M). Sort into year and month folders, keeping Live Photo and RAW + JPEG pairs together.
- [ ] **Convert and trim video** (M). Reduce size, change format, trim or extract the audio using Apple's encoders.
- [ ] **Audio tags** (M). View and edit title, artist, album and artwork.
- [ ] **Review and rate photos** (M). Go through a shoot full screen, rate or reject with single keys, then filter, move or export the picks.
- [ ] **Contact sheet** (S). Make a PDF of thumbnails with file names from a selection.
- [ ] **Import from cameras and memory cards** (M). Offer the iPhone import screen for other cameras and SD cards, including the **Not on Mac yet** filter.

### Memories

- [ ] **Date taken in Memories** (S). **Gap:** the timeline uses file dates, so edited or downloaded photos can land in the wrong month. Read the date taken first.
- [ ] **Share a memory** (M). Export it as a PDF album, a video or a folder of copies, with its cover, story and notes.
- [ ] **Suggested memories** (M). Propose a collection when a chosen folder holds many photos from the same few days.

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
- [ ] **File reminders** (S). Ask to be reminded about a file or folder on a date, such as a contract or an unfinished download.
- [ ] **Suggested rules** (M). When you keep filing similar items in the same place, offer to turn that into a folder rule. Learned and stored only on this Mac.

### Sync and cloud

- [ ] **Two-way folder sync** (M). Compare Folders already marks and selects what differs between two panes. Add a preview that copies both ways in one step.
- [ ] **Cloud file status** (M). Show whether iCloud items are downloaded, with Download Now and Remove Download.
- [ ] **Sync preview** (S). List what Sync Now will add or replace before it runs.
- [ ] **Undo for sync** (M). **Gap:** changed files replace older copies with no way back. Keep replaced versions in a dated folder.
- [ ] **Automatic sync** (M). Run a saved sync on a schedule or when its drive connects, while the app is open. Build Undo for sync first.
- [ ] **Sync history** (S). **Gap:** only the last result is kept. Record past runs with copied files, skipped files and errors.
- [ ] **Verify a backup** (M). Compare a sync's source and target by checksum and report anything missing or damaged.
- [ ] **Mirror mode** (M). Optionally remove files from the target that are gone from the source, moving them to the dated folder first. Build Undo for sync first.
- [ ] **Sync skip patterns from `.gitignore`** (S). Reuse a project's own ignore rules instead of typing them again.
- [ ] **Sync speed limit** (S). Keep a network usable while a large sync runs.
- [ ] **Conflicted copies** (M). Find duplicates that cloud services leave behind after a conflict, compare each pair and keep the right one.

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
- [ ] **Colour Space Lens by age or kind** (S). Show at a glance what is old, or what is video, code or archives.
- [ ] **Move old files to another drive** (M). Find large files unused for a chosen time, copy and verify them on an external drive, then leave an alias behind.
- [ ] **Trash details** (S). Show where each item came from and when it was deleted, and filter the Trash by age or drive.

### Security and vault

- [ ] **Touch ID unlock** (M). An optional shortcut for protected items and collections, with the master password still required for recovery.
- [ ] **Password generator** (S). Create strong passwords and passphrases when adding a login.
- [ ] **One-time codes** (M). Store two-factor secrets and show the current code in encrypted collections only.
- [ ] **Expiry reminders** (S). Collections can filter for expiring documents and cards. Add optional notifications that show no private details.
- [ ] **Import logins** (M). Read CSV exports from other password managers, then offer to move the unencrypted file to Trash.
- [ ] **Edit protected files in place** (L). Open, edit and lock again without managing a separate copy. Needs a clear design for temporary plaintext.
- [ ] **Download details** (S). Show where a file came from, its quarantine state and whether an app is signed and notarized.
- [ ] **Password check** (S). Point out weak, reused and old passwords in encrypted collections, entirely offline.
- [ ] **Recovery backup reminder** (S). Say when the recovery record has never been backed up, or has changed since the last backup. Losing it makes protected files unrecoverable.
- [ ] **Exposed secrets check** (M). On request, look for private keys, `.env` files and exported passwords in Downloads, cloud and shared folders, then offer to protect them.

### Developer tools

- [ ] **Git in the browser** (M). Add file status badges and a diff preview, asking per folder before Git runs.
- [ ] **Outdated packages** (M). Show available updates on request, with copyable commands. Finder Plus still never runs them.
- [ ] **Restore a package list** (S). Turn a saved list into install commands for a new Mac.
- [ ] **Project clean-up** (M). Find `node_modules`, `.build` and similar folders in old projects, with size and last use.
- [ ] **Project actions** (M). List scripts from `package.json`, Makefiles and similar, and open the chosen one in the terminal.
- [ ] **AI usage by project** (M). **Gap:** the chart shows totals per tool only. Add projects, models and CSV export.
- [ ] **Disk image and archive creation** (S). Make a DMG or TAR.GZ from a folder, leaving out patterns such as `.git`.
- [ ] **Find past AI sessions** (M). Search Claude Code and Codex sessions by project, date and text, then resume one in the terminal. Read-only and local.
- [ ] **Files changed by an AI agent** (M). List what a session created or edited in a project, with previews and a link to each file.
- [ ] **Git worktrees** (S). Show a project's worktrees and branches together, and flag ones that look finished.

### Home, workspaces and iPhone

- [ ] **More Home widgets** (M). Calendar events, reminders, transfer status, favourite workspace and folder growth. Calendar access is requested only when its widget is added.
- [ ] **Home profiles** (S). Switch between widget sets, such as Work and Personal.
- [ ] **Workspace tasks and due dates** (M). Add checklists that link to files in the workspace.
- [ ] **Workspace export** (S). Save a workspace's files, notes and links as a folder or ZIP to share.
- [ ] **Web page titles and covers** (S). Fetch them for links saved in workspaces, only when asked.
- [ ] **iPhone import options** (M). Import everything new in one step, and sort it into date folders.
- [ ] **Missing workspace files** (S). **Gap:** a workspace silently leaves out files that were moved, deleted or are on a disconnected drive. Show them, with Locate and Remove.
- [ ] **Workspace templates** (S). Start a new workspace with a saved set of folders, notes and links.
- [ ] **Workspace activity** (M). Show what was recently added or changed across a workspace's folders.
- [ ] **Widget sizes** (M). Offer small, medium and large versions of Home widgets.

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
- **Access for local AI agents** to search, tags and workspaces through a local MCP server, off by default, limited to chosen folders and read-only at first.
- **Describe an action**, such as “resize these and zip them for email”, and review the proposed steps before anything runs.
- **Password AutoFill** in Safari and other apps from encrypted collections. Needs signed releases first.
- **Nested tags**, such as Client › Invoices, that stay compatible with Finder's flat tags.
- **Related files** that suggests items often opened or filed together, worked out only on this Mac.
- **Project time view** built from file changes in a workspace, for people who bill by project.

## Not planned

- Automatic permanent deletion
- Running package cleanup commands without the user
- Password recovery that bypasses the master password
- Uploading file contents or names for analysis
- A Finder Plus account or hosted cloud storage

## Suggested next three

1. Open folders from other apps
2. Check free space first
3. Reopen closed tab

All three are small and close everyday differences from Finder.

## Good small wins

Each is an S item with visible everyday value, useful between larger pieces of work:

- Quick filter bar
- Keep Drop Shelf items
- Change the Drop Shelf shortcut
- Copy path formats
- Sync preview
- Remove private metadata
- Copy To and Move To
- Missing workspace files
- Date taken in Memories
- Recovery backup reminder

## Keeping this current

- Remove an item when it ships, and record it in the changelog once one exists.
- Before starting an M or L item, open an issue covering scope, failure cases and tests.
- Changes that touch user files need regression tests for cancellation, conflicts and Undo.
