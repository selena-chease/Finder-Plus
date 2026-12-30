<p align="center">
  <img src="Screenshots/app-icon.png" width="128" height="128" alt="Finder Plus Icon">
</p>

<h1 align="center">Finder Plus <sup style="font-size: 0.5em">v1.5</sup></h1>

<p align="center">
  A native macOS file manager built with SwiftUI — combining the familiarity of macOS Finder with tabs, multi-pane layouts, workspaces, Memories & Private Vault collections, one-click folder sync, batch file tools, smart cleanup, Space Lens, package inventory, AI agent tracking, iPhone photo import, password-protected archives, and a Drop Shelf.
</p>

<p align="center">
  <a href="https://buymeacoffee.com/waikiki.com">☕ Support this project on Buy Me a Coffee</a>
</p>

## Screenshots

These images are illustrations with sample data, so details can differ from the current version.

### Home Dashboard
Launch directly into a focused search bar (`⌘K`) with 9 procedural backdrops (or your own picture), quick-filter chips (including **Trashed**), 18 drag-and-drop reorderable widgets (among them Today, live Weather, Disk Space, World Clock, Downloads Inbox, one-click **Synchronization**, **Quick Note**, **Mac Status**, **Calendar**, **To-Do**, and **AI Usage**), and recent items.

![Finder Plus Home Dashboard](Screenshots/home.png)

### Glass Folders, Tabs & Folder Inspector
Browse folders with a centered titlebar location, flush-left sidebar toggle, actions grouped next to folder-scoped search, clickable bottom-bar path breadcrumbs (displaying drive names and friendly cloud labels like `iCloud Drive`), folder notes, and the right-hand inspector, which shows what takes the space in a folder and lists the details and tags of a selected item.

![Finder Plus Folder Browser and Inspector](Screenshots/browser.png)

### Dual Pane & Multi-Pane Layouts
Split any window into 2, 3, or 4 panes (`⌘D`), choose what new panes open with, copy with `F5` or move with `F6`, swap panes (`⌘U`), save reusable folder layouts, and resolve name conflicts cleanly.

![Finder Plus Dual Pane](Screenshots/dual-pane.png)

### Free Up Space (Smart Clean)
Visualize startup disk usage and reclaim gigabytes across 9 categorized suggestions — developer caches, full-file SHA-256 duplicates (review and revalidation required), redundant installers, Mail attachments, big files, unused apps, and old downloads. Items go to the Trash with Undo; only emptying the Trash itself is permanent, and the app says so first.

![Finder Plus Smart Clean](Screenshots/smart-clean.png)

### Space Lens (Bubbles & Sunburst)
Explore disk usage with a glass-bubble map where bubble area reflects folder and file size, or switch to the concentric multi-level **Sunburst** chart to inspect nested folder hierarchies at once. Drill into folders, inspect the size-sorted list, and remove selected items to Trash with Undo.

![Finder Plus Space Lens](Screenshots/space-lens.png)

![Finder Plus Space Lens Sunburst](Screenshots/space-lens-sunburst.png)

### One-Click Synchronization
Save named one-way folder syncs powered by macOS's built-in `rsync -a` with skip patterns (`.git` by default), contents-only mode, keep-newer-in-target protection, and optional copying of Finder tags. Run any sync with one click from Tools or the Home widget.

![Finder Plus Synchronization](Screenshots/sync.png)

### Memories Collections
Gather photos, videos, and personal files from trips or events into a visual timeline with a hero cover banner, place and story notes, month grouping, and quick filters — while keeping every original file untouched on disk.

![Finder Plus Memories Collections](Screenshots/memories.png)

### Batch Rename, Convert Images & Reduce File Size
Rename entire selections with live previews and Live Photo pair numbering, convert HEIC/RAW/TIFF/WebP images to JPG/PNG/HEIC while preserving metadata, and shrink photos or embedded PDF images locally on your Mac with Trash-first Undo.

![Finder Plus File Tools](Screenshots/file-tools.png)

### All Tags Overview
Browse and filter every native Finder tag on your Mac in one grid, create new tags, jump straight to tagged files, and toggle which tags appear in the sidebar.

![Finder Plus All Tags](Screenshots/all-tags.png)

### Installed Packages
Inspect Homebrew (formulae & casks with reverse-dependency badges), npm, pip, Cargo, and Go in one unified list with cache tidy-up chips and copyable cleanup commands (never run automatically).

![Finder Plus Installed Packages](Screenshots/packages.png)

### AI Agents
Track local token usage across Claude Code and Codex, monitor and stop listening localhost dev servers, and inspect agent-configured projects (`CLAUDE.md`, `AGENTS.md`, MCP configs).

![Finder Plus AI Agents](Screenshots/ai-agents.png)

### Settings & Customization
Configure 10 languages (plus System Default), Light/Dark/System appearance, preset or custom accent color, **Liquid Glass** vs **Traditional Finder** folder icons, 7-step icon density, item card backgrounds, 7 live App Icon variants, Window & Tabs preferences (including what new tabs and panes show, Sidebar Drop Shelf and Quick Preview mode), Features you can hide, AES-256-GCM Password Protection, Shortcuts, and Support in a 7-section Settings window.

![Finder Plus Settings](Screenshots/settings.png)

## Requirements

- macOS 14+
- Xcode Command Line Tools (`swiftc`, `iconutil`, `codesign`) — no Xcode project needed

## Build & Run

```sh
./build.sh
open "Finder Plus.app"
```

`build.sh` compiles all Swift sources in `Sources/` with `swiftc -O` (Swift 5 language mode), generates `AppIcon.icns` from `Scripts/make_icon.swift`, bundles `Resources/Info.plist`, strips extended attributes and ad-hoc signs the app in a clean staging directory, then copies `Finder Plus.app` into the project root.

The app is signed locally (ad-hoc) with hardened runtime enabled and is not sandboxed so it can browse folders, mount network shares, inspect local dev tools/logs, and open Terminal/editors. macOS may ask for location-specific access when protected folders are opened or shown, because every folder's item count and size are read. For broader file browsing, optionally add Finder Plus to **System Settings → Privacy & Security → Full Disk Access**, then quit and relaunch. This generally replaces separate Files & Folders grants, but does not confer administrator privileges, bypass filesystem permissions, or grant local-network/device access. Network discovery starts only when you choose **Discover Nearby Servers** in the connection dialog; cleanup/package scans run when their tools are opened instead of at startup. Enabled Home widgets may still access their configured folders.

Run the password-protection regression tests (password changes, backup/restore, archive round trips, and tamper rejection) with `./Scripts/test_protection.sh`.

Run the core regression tests for workspace and theme persistence, sidebar ordering, native Finder tag grouping/colors, tab switching and closing, preview loading, bookmarks, and search cancellation with `./Scripts/test_core.sh`.

Run the batch rename, image conversion and file size tests with `./Scripts/test_file_tools.sh`.

Run the clipboard, merge, Undo/Redo, Trash, archive, lock and permission tests with `./Scripts/test_file_operations.sh`.

Run the everyday browsing tests (sorting, file kinds, folder listings and refreshes, folder sizes, location names, icon sizes, Markdown blocks, memories and the translation files) with `./Scripts/test_browsing.sh`.

Run the unit tests (file operations, saved settings and window state, scanners and formatting, window actions and search) with `./Scripts/test_unit.sh`, or one suite with `./Scripts/test_unit.sh Operations`, `State`, `Tools` or `Feature`. A line starting with `KNOWN` is a confirmed bug that is still open.

Run all of the above with `./Scripts/test_all.sh`.

## Password protection

1. Open **Settings → Protection** and set a master password. A long, unique password is recommended. Back up the encrypted recovery record and keep that backup separately from the protected items. There is no password reset.
2. Select files or folders in the browser, then choose **Password Protect…** from the context menu (or Protect Selection from File). Finder Plus creates authenticated AES-256-GCM encrypted `.finderlock` archives using CryptoKit. Folder contents, including hidden files and native tar-supported metadata, are streamed directly from the source; archive names and sizes remain visible.
3. By default, the original is unchanged. Choose the optional, separately confirmed **Move originals to Trash** action to remove originals from their original locations after successful encryption and verification. Trash, backups, other copies, linked targets and restored plaintext are not protected by this feature; this is not secure erasure.
4. Open a protected item to enter the master password and restore a plaintext copy to a chosen folder. Existing files are never overwritten, and the original encrypted archive stays intact. Protect an edited copy again to save a new locked version.
5. Change the password in Settings. Changing it rewraps the same random master key rather than re-encrypting each archive. Back up the updated recovery record; older recovery records still work with the password they were created with, so revoke or remove stale backups as appropriate.

The encrypted master recovery record is stored separately at `~/Library/Application Support/Finder Plus/Protection/master-key.json`. Without this record (or a saved backup) and its password, the archives cannot be restored. The record contains a salted PBKDF2-HMAC-SHA256-wrapped key, not the password. Encryption and extraction happen locally.

## Customization

Finder Plus lets you tailor both appearance and layout to match how you work:

- **Theme & Appearance (`Settings → Appearance`)** — Switch between **Dark**, **Light**, or **System** appearance, pick a **Window background** for each (`Default`, `Dark` or `Light`), pick a preset or custom **Accent color**, choose **Liquid Glass** (default) or **Traditional Finder** folder icons across the app (selected items are then marked as in Finder, with a gray plate behind the icon and the accent color behind the name), adjust **Icon density** across 7 sizes and the **Space between icons** in 7 steps, show **File previews** filled or as Finder draws them, toggle **Item backgrounds** (cards with borders behind items in icon view), and switch between **7 live App Icon variants** (`Finder Plus`, `Glass Folder`, `Midnight`, `Sunset`, `Emerald`, `Files Light`, `Files Dark`).
- **Home Dashboard** — Choose from **9 procedural vector backdrops** (`Aurora`, `Meadow`, `Midnight`, `Sunset`, `Ocean`, `Forest`, `Autumn`, `Cherry Blossom`, `Christmas`), no backdrop, or your own image. Click **Edit** on Home to enable, disable, or drag-and-drop reorder **18 widgets**: `Today`, `Weather` (with city picker), `Downloads Inbox`, `Disk Space`, `World Clock` (with reorderable cities), `Photo Frame` (with explicit folder picker), `Pinned Folder`, `Synchronization`, `Quick Note`, `Mac Status` (battery/memory ring & uptime), `Tags`, `Drop Shelf`, and the opt-in `AI Usage` (7-day token chart), `Calendar`, `Countdown`, `To-Do`, `Favorites` and `Local Servers`. Toggle the collapsible Recent strip.
- **Sidebar** — Show/hide with `⌥⌘S`, drag to resize width, and drag-to-reorder items within any group with a precise insertion line. Right-click built-in rows in **Locations**, **Tools**, and **Tags** to **Rename…** or **Remove from Sidebar**, and right-click a section header to restore hidden rows (`Show Removed Items`). Enable the **Drop Shelf in sidebar** (`Settings → Window & Tabs`) to keep held files always reachable at the top of the sidebar, or move open tabs into the sidebar.
- **Features (`Settings → Features`)** — Hide **Workspaces**, **Collections**, **Favorites** or **Network** if you don't use them. They disappear from the sidebar and menus, nothing saved is deleted, and connected servers stay connected.
- **Window, Tabs & Tools (`Settings → General` & `Window & Tabs`)** — Switch between **10 languages** plus **System Default** (the window changes at once, the menu bar after a restart), pick your preferred **Terminal** (`Terminal`, `iTerm`, `Warp`, `Ghostty`) and **Code Editor** (`Visual Studio Code`, `Cursor`, `Zed`, `Xcode` and others, including the `Antigravity`, `Claude` and `ChatGPT` apps), set a custom **Downloads** folder, configure startup behavior (`Open last folder on launch`, `Restore tabs`, `Show Inspector by default`), choose **Quick Preview** (`Peek` vs native macOS `Quick Look`), switch **Tab bar position** (`Top` vs `Sidebar`) and **Tab style** (`Liquid Glass`, `Finder` or `Legacy`), choose what **New tabs show** (`Duplicate of the active pane` or `Computer drives page`) and what **New panes show** (`Duplicate of the active pane`, `Computer drives page`, `Root folder of the current drive` or `The tab’s original pane`), pin/rename/color-code tabs, and save reusable **Multi-Pane layouts**.

## Advanced File Operations

- **Batch Rename** — Select multiple items and press `Return` (or choose **Rename Items…** from the context or File menu). Choose **Name and number** (custom base name, start index, 1–6 digit padding, ordered by `As shown`, `Name`, or `Date taken`) or **Find and replace**. A live preview highlights invalid, duplicate, or existing-name conflicts before running. Existing files are never overwritten, file extensions are preserved, matching pairs such as a Live Photo's photo and video share the same number, folder notes move with renamed items, and one **Undo** reverses the entire batch.
- **Convert Images** — Convert `HEIC`, `RAW`/`DNG`, `JPEG`, `PNG`, `TIFF`, `WebP`, and other macOS-readable image formats into **JPG**, **PNG**, or **HEIC** while preserving orientation, color profile, capture date, and GPS location. Converting `.jpeg` to `.jpg` copies losslessly without recompression. Output files are saved next to originals, with an optional **Move originals to Trash** checkbox and full Undo support.
- **Reduce File Size** — Fit images under **100 KB**, **250 KB**, **500 KB**, **1 MB**, or **2 MB** (lowering JPEG quality before scaling dimensions), and compress embedded images inside **PDFs** while keeping selectable text, links, and forms intact (password-protected PDFs are safely skipped with a clear message). Runs 100% locally on your Mac with a cancellable progress banner, before → after size summary, optional **Move originals to Trash**, and Undo.
- **Multi-Pane & Clipboard Transfers** — Copy (`F5`) or move (`F6`) selections between 2, 3, or 4 panes, drag-and-drop one or several items between panes or onto pinned Drop Shelf folders, or use **Copy**, **Cut** and **Paste** (`⌘C` / `⌘X` / `⌘V`) on the clipboard shared with Finder and other apps. Drops move within a drive and copy to another one; hold `⌥` to copy or `⌘` to move. Name conflicts prompt for **Keep Both**, **Replace** (moves the displaced item to Trash so Undo restores it), **Skip**, or, for folders, **Merge**, which asks again only about files that clash. Built-in guards prevent copying/moving a folder into itself or replacing a source ancestor. Transfers show a progress banner with the bytes copied so far, can be cancelled in the middle of a large file (the half-copied item is removed), and keep an Undo journal even if a batch stops partway through.
- **Duplicate, Alias & New** — **Duplicate** (`⇧⌘D`), **Make Alias** (`⌃⌘A`), **New Folder with Selection** (`⌃⌘N`) and **New File**.
- **Set Operations on Folders** — Select several folders and use **Set Operations** in the context menu: **Union**, **Intersection**, **Difference** (exactly two folders, either way round) or **Flat Copy** (every file at any depth, without folders; also for a single folder). The result goes to the clipboard, ready to paste here or in Finder. Items match when their relative path and content are the same; union keeps both versions of files that differ (`name 2.txt`). Hidden files are included, and packages such as apps count as one file.
- **Undo & Redo** — Each window remembers its last 50 file operations, including renames, new folders, archives and copies (`⌘Z` / `⇧⌘Z`).
- **Trash** — **Put Back** (`⌘⌫` in the Trash) returns items to where they were, including ones Finder trashed, and **Empty Trash** (`⇧⌘⌫`) deletes permanently after a confirmation. Both need Full Disk Access.
- **Get Info** (`⌘I`) — Combined size, dates, tags, SHA-256 checksum, default app, lock and permissions for one or several items. Applying permissions to a folder's contents shows how many items change first; lock and permission changes are not part of Undo.
- **Archives & Quarantine-Safe Extraction** — **Compress** a selection into one `.zip` archive using macOS `ditto` (preserving resource forks and metadata), list an archive's contents before unpacking, and **Extract** ZIP, TAR (`.tar`, `.tar.gz`, `.tar.bz2`, `.tar.xz`), GZ, BZ2 and 7z files through a private staging directory that propagates `com.apple.quarantine` attributes to extracted items without following symlinks. For sensitive files, create or unlock authenticated AES-256-GCM `.finderlock` archives (see [Password protection](#password-protection)).
- **Run Shell Scripts & Developer Actions** — Opening `.sh`, `.bash`, `.zsh`, or `.command` files runs them directly in your configured Terminal app inside the script's parent directory (respecting executable permissions and `#!` shebangs, and showing a confirmation prompt for quarantined scripts downloaded from the Internet). Turn off **Run scripts when opened** in Settings to open them in your editor instead; **Run in Terminal** and **Edit Script** stay available in the context menu. Use **Open in Terminal** (`⌥⇧⌘T`), **Open in Editor** (`⌥⇧⌘E`), **Copy Path**, **Share** (native macOS Share menu for single or multi-file selections), and **Tidy This Folder…** (Smart Downloads).

## Features

- **Adaptive Light & Dark Theme** — Dark, Light, or System appearance and a persistent preset or custom accent color (`Settings › Appearance`), macOS Finder-inspired icon, segmented storage bars, and a choice of Liquid Glass (default) or traditional Finder folder icons
- **Sidebar** — Animated show/hide (`⌥⌘S`), resizable width, optional top **Drop Shelf**, Home, Locations (with your iPhone while it is connected), Drives (starting with your Mac's computer page), Workspaces, Collections (Memories & Private Vault), Favourites (including file/folder Bookmarks), native Finder tags + **All Tags** overview, Network, and Tools. Persistent drag-to-reorder within each group, inline add buttons, right-click rename/hide/restore for built-in items, and optional sidebar tab mode
- **Computer Page (`⇧⌘C`)** — Your Mac's name at the top of **Drives** opens a page with the startup disk, removable and remote volumes and their free space. It is also what **Enclosing Folder** (`⌘↑`) opens from the top folder of a drive. Arrow keys, typing a name, `Space`, `⌘Y`, `⌘↓` and `⌘I` work on the drives, and the context menu adds **Open in New Tab**, **Open in Terminal**, **Open in Editor** and **Eject**. The page lives in a tab or a pane as a folder does, and is restored with it
- **Tabs & Persistence** — Browser-style folder tabs in three styles (**Liquid Glass**, full-width **Finder** tabs, or **Legacy** tabs as in macOS Sequoia) with pin, duplicate, rename, color, close-others, drag reorder, persistence across launches, and two tab bar positions (top tab strip above the action header, or sidebar). New tabs copy the active pane, or open the computer page if you prefer
- **Multi-Pane Layouts** — Single, Side by Side (`⌘D`), Stacked, Three Panes, and Four Panes with independent per-tab arrangements, folder paths, focused pane and persisted sessions, saved layouts, `Tab` pane cycling, `⌘U` swap, `F5` copy / `F6` move, drag & drop between panes, conflict prompt (`Keep Both` / `Replace` / `Skip`), a choice of what new panes show (a copy of the active pane, the computer page, the top folder of the current drive, or the tab's original pane), and cancellable transfer progress banner with byte counts
- **Keyboard Navigation** — Move the selection with the arrow keys in every view, extend it with `⇧`, jump with `Home` / `End`, type a name to select it, and open or go up with `⌘↓` / `⌘↑`. On tag pages the arrows, `Home` / `End`, `Space`, `⌘Y` and `⌘↓` work too
- **Views** — Icons grid (`⌘1`), List (`⌘2`), Gallery (`⌘3`, drag the bar under the preview to resize it), Miller Columns (`⌘4`), and Tree (`⌘5`, a list whose folders expand in place with the chevron or `→` / `←`), grouping (none, folders and files, name, kind, date modified / created / added, size, extension, tags), sorting by the same properties, hidden files (`⇧⌘.`), and icon density in Settings
- **Glass Folder Cards & Inspector** — Stable loading placeholders, item counts and background-computed sizes, content-aware symbols, clickable folder info buttons, **Folder at a glance** 2-level expandable tree with the folder's files when selecting a folder, an **Information** list for the selected item (dates, owner, permissions and iCloud state, and for files the exact size, dimensions, camera, duration and more, as far as known), **Tags** you can add by name or remove right there, and **Current Folder Inspector** (`What takes the space`, suggestions, and `Tidy Downloads…` CTA)
- **Open in Terminal / Editor** — From the header, the Go menu (`⌥⇧⌘T` for Terminal), or a right-click on a folder or a folder's empty space; follows the selected folder, including deeper columns in column view
- **Open With** — Right-click one or more files to open them in another app this once: the default app first, then the others that can open all of them, or any app with **Other…**
- **Action Header & Titlebar** — Centered current location title aligned pixel-exact with the macOS traffic-light buttons, flush-left sidebar toggle and navigation cluster, and folder action buttons (Share, New Folder, New Tab, Tidy, Terminal, Editor, Bookmark, Show Hidden, Refresh) grouped on the right next to the search field; Sort by and Group by sit side by side, and as the window narrows labels become icons and related icons merge into menus
- **Share** — The macOS share menu is available in the header, File menu, Peek and file/folder context menus, including search results, tags, bookmarks, recents and workspace files. It shares the active pane’s selection as one group and uses the services macOS offers for those files. The header Share button is disabled when there is no file selection or open file preview.
- **Batch Rename** — Select several items and press `Return`, or choose **Rename Items…** from the context or File menu. Use a name with numbers (`2026 Karácsony 001.jpeg`) or find and replace, with a live preview, ordering by folder view, name or date taken, and one Undo for the whole batch. Existing files are never overwritten, extensions stay the same, and the photo and video of a Live Photo share a number
- **Convert Images** — Turn HEIC, RAW/DNG, JPEG, PNG, TIFF, WebP and other pictures macOS can read into JPG, PNG or HEIC, keeping orientation, colors, date and location. `.jpeg` to `.jpg` copies the picture without recompressing it. New files go next to the originals, which can optionally be moved to Trash
- **Reduce File Size** — Fit photos under 100 KB, 250 KB, 500 KB, 1 MB or 2 MB, lowering JPG quality before dimensions, and shrink the pictures inside PDFs while keeping text, links and forms. Everything runs on the Mac; nothing is uploaded
- **Bottom Status Bar & Path Breadcrumbs** — Clickable path breadcrumbs on the left (showing startup drive name instead of `/` and friendly cloud names like `iCloud Drive`, `Google Drive`, `OneDrive`, `Pages`, `Numbers`, `Keynote` instead of raw container IDs), item count + selection size + available disk space on the right, and `⌘L` Quick Go with Tab path completion and folder-name search (navigation only)
- **Integrated Search & Folder Filter (`⌘F` or `⌘K`)** — Defaults to searching/filtering the currently selected folder (`In “<Folder>”`) with instant local scanning alongside `All files`, `This week`, `Large files`, `Screenshots`, and `PDFs`; launches with default focus on the large Home search bar; includes full-text content search with bold match-highlighted snippets, Peek, and reveal
- **Home Dashboard** — Optional backdrop (Aurora, Meadow, Midnight, Sunset, Ocean, Forest, Autumn, Cherry Blossom, Christmas, or your own picture), time-aware greeting + Downloads count, default-focused inline search bar with quick-filter chips (including **Trashed**, which searches the Trash and needs Full Disk Access), **drag-and-drop reorderable & full-card clickable widgets** (Today → Calendar, live **Weather** via Open-Meteo with city selector → Weather, **World Clock** with reorderable cities → Clock, Downloads Inbox, Disk Space, Photo Frame with explicit folder picker, Pinned Folder, one-click **Synchronization**, **Quick Note**, **Mac Status** with battery, memory and uptime → About This Mac, Finder **Tags**, **Drop Shelf** that holds dropped files, and **AI Usage** for the last 7 days → AI Agents, a month **Calendar**, a **Countdown** to a date, **To-Do** items from the Quick Note and folder notes, **Favorites**, and **Local Servers** running from your folders), horizontal recents with **Clear**, mounted-drive capacity cards, workspace cards, and the sidebar’s Finder tags; every section can be collapsed and stays that way
- **Workspaces** — Cover-banner project pages aggregating local files, folders, editable notes and webpages, with type tabs and drag-and-drop. Create with the sidebar plus or `⌥⌘N`. Previously saved webpage bookmarks migrate into a dedicated Saved webpages workspace
- **Bookmarks** — Favourite local files and folders, accessible under Favourites; add via browser actions, context menu, file picker or drag-and-drop without moving originals
- **Smart Downloads (`⌥⌘T`)** — Previews sorting loose files in Downloads (or any folder) into kind folders while skipping active downloads (`.download`, `.crdownload`, `.part`, `.tmp`) and name conflicts, with Undo
- **Smart Clean (`⌥⌘K`)** — Segmented storage bar and 9 suggestion cards across `Safe to clear` and `Your call`, Trash-first with Undo (except emptying the Trash, which is permanent) and file inspection sheet
- **Space Lens (Tools)** — Glass-bubble visualization of what takes the space: bubble area is proportional to size, click a folder bubble to drill in, with an optional **sunburst chart** that shows several folder levels at once, with a size-sorted checkbox list, back/forward/up navigation and breadcrumbs, a scan-location picker (startup disk, Home, Desktop, Documents, Downloads, Applications, mounted drives, any folder), startup-volume usage bar, and **Review and Remove** (Trash-first with Undo). Photos libraries are skipped so macOS never shows a Photos permission prompt
- **Synchronization (Tools)** — Saved one-way folder syncs with a name, source and target. **Sync Now**, or one click in the Home widget, copies new and changed files with the built-in `rsync -a`. Options: skip patterns (`.git` by default), copy only the folder contents, keep newer files in the target, and also copy Finder tags (off by default; each copy then gets exactly the tags of its original). Nothing is deleted from the target, but changed files replace older copies without Undo. A run is refused when the target drive is not connected or the folders overlap
- **Installed Packages** — Homebrew (formulae, casks, and reverse-dependency `Why it's here` pills), npm, pip, Cargo, and Go with segmented tool bar, cache tidy-up chips, duplicate flags, inline size bars, copyable cleanup commands, and Save List
- **AI Agents** — `Today / Week / Month` stacked token usage chart (Claude Code & Codex logs), listening localhost servers with open/stop (SIGTERM with confirmation), and project cards with git branch, MCP/file counts, active port badges, and `+ Add a Project…`
- **Your iPhone** — On-demand USB browsing via `ImageCaptureCore` (the sidebar only watches for a connected phone; its contents are read when you open it) with day-grouped photos, videos, and screenshots, `Not on Mac yet` / `Photos` / `Videos` / `Screenshots` / `All` filters, `On Mac` copy tracking, and multi-select copy with Undo and optional HEIC to JPG conversion
- **Notch Drop Shelf (`⌥Space`)** — Also at the top of the sidebar (`Settings › Window & Tabs`), where a click copies a file (or, beside the files, all of them), and as a Home widget. Borderless top-center floating drawer styled under the notch: drop onto pinned glass folders to move (hold `⌥` to copy) with Undo, or keep files in the thumbnail Holding tray
- **About This Mac** — Model, chip, core count, memory, macOS version and build, kernel, model identifier, architecture, uptime, FileVault/SIP/Firewall, equal-height Battery Health and Startup Disk cards, and display resolutions/refresh rates
- **Network (SMB/NAS, Beta)** — On-demand Bonjour `_smb._tcp.` discovery via `Connect to Server…`, discovered servers in the sidebar, and `Connect to Server…` (`⇧⌘K`), NetFS mount, Keychain passwords, and `⏏` disconnect. Can be hidden in `Settings › Features`
- **Markdown Viewer & Editor** — Opens `.md` files as a full in-window page with `<` Back navigation, `Edited` badge, `Revert` / `Save`, `Preview / Edit / Split` modes, interactive `- [ ]` checkboxes, and clickable `On This Page` heading outline
- **Peek (`Space`) & Quick Look (`⌘Y`)** — Shared bounded previews for folders, PDFs, audio/video, images, Markdown, text and code, native Quick Look previews for supported office and other formats, plus metadata info panel, `ShareLink`, `Open With`, `Add to Workspace`, and arrow navigation
- **All Tags Overview** — View every Finder tag on your Mac in a searchable grid, create new tags without having to pick files first, open all files with a tag, drag tags into the order you want (shared with the sidebar and Home), and toggle sidebar visibility per tag
- **Memories Collections** — Curate photos, videos, and personal files into a month-grouped timeline with a hero cover banner, place & story notes, media filters (`All` / `Photos` / `Videos` / `Other`), and slideshow/Quick Look playback without moving originals on disk
- **Run Shell Scripts** — Opening `.sh`, `.bash`, `.zsh`, or `.command` files executes them in your configured Terminal app in their own directory (with a warning prompt for quarantined scripts), with **Edit Script** in the context menu; a switch in Settings opens them in the editor instead
- **Settings (`⌘,`)** — 7-section Settings window with `General` (10-language switcher + System Default, Terminal/Editor, running or opening scripts, Downloads folder, Full Disk Access, state file), `Appearance` (Dark/Light/System theme, window background, preset or custom accent color, Liquid Glass vs Traditional Finder folder icons, 7-step icon density and icon spacing, filled or Finder-style file previews, item card backgrounds, and 7 live App Icon variants), `Window & Tabs` (startup behavior, Peek vs Native Quick Look, Sidebar Drop Shelf, tab bar position and style, what new tabs and panes show), `Features` (hide Workspaces, Collections, Favorites or Network), `Protection` (AES-256-GCM `.finderlock` master password & recovery backup), `Shortcuts` reference, and `Support` (GitHub & Buy Me a Coffee links)

State persists to `~/Library/Application Support/Finder Plus/store.json` (automatically migrated from `Files/store.json` if present).

## Collections

Use **+** beside Collections to create a named collection. Encrypted collections share your master password. Unencrypted collections open without a password and their contents and backups are readable, including masked fields. Collection names and storage modes are always visible. Storage mode is fixed at creation. Each collection has its own 64 MiB limit, backup, search and sidebar position. Right-click to rename or move a collection to Trash. New collections use UUID filenames in the Finder Plus Application Support Collections directory. Restore backups into a collection of the same type.

### Original Private Vault

Open Private Vault below Workspaces. Use the existing master password or set it up on first use. Drop regular files into the unlocked vault or use Import. Originals stay where they are. New creates notes, logins, API keys, IDs, passports and payment cards. Use Edit to assign a folder, tags or expiry. Expiring shows overdue items and items due within 30 days. Search covers titles, types, folders and tags. Pictures, PDFs and small UTF-8 files preview in memory. Other formats require explicit unencrypted export.

The encrypted collection is stored separately from store.json in Protection/collections.fpvault. It uses a dedicated key derived from the Finder Plus master key and has a 64 MiB total serialized size limit. Content is decrypted in memory while open. Save edits before locking. Leaving Collections, hiding the app, sleep, screen lock and inactivity lock the vault. Switching apps alone keeps it open for drag and drop. The in-app lock shortcut is Control-Command-Shift-L. Copied fields are cleared after 30 seconds by default or on lock if unchanged. Clipboard managers may retain copies.

Back up both the encrypted vault (gear menu) and master recovery record (Settings → Protection) to new files. On a new Mac, restore the recovery record with its corresponding password before unlocking Collections. Restore Missing Items merges by identifier and leaves existing entries unchanged. There is no password reset. Protect exported plaintext separately.


### Security and privacy behavior

- ZIP extraction stages the output and copies the source quarantine attribute to extracted files and directories without following symlinks. Quarantine propagation errors stop publication.
- Smart Clean duplicates are opt-in, use full data-fork hashes, exclude hard-linked files and nonempty resource forks, and are checked again against the retained file before moving to Trash. Partial Trash operations retain Undo for completed moves.
- Network credentials belong in the dedicated fields. Saved passwords use endpoint-scoped Keychain entries. Legacy URL credentials are stripped from the active store on load. Passwords previously saved in URLs may still exist in backups; change them on the server if applicable.
- Markdown remote images are blocked until the user individually chooses to load them.
