<p align="center">
  <img src="Screenshots/app-icon.png" width="128" height="128" alt="Finder Plus Icon">
</p>

<h1 align="center">Finder Plus <sup style="font-size: 0.5em">v1.3</sup></h1>

<p align="center">
  A native macOS file manager built with SwiftUI — combining the familiarity of macOS Finder with tabs, multi-pane layouts, workspaces, smart cleanup, package inventory, AI agent tracking, iPhone photo import, password-protected archives, and a notch Drop Shelf.
</p>

<p align="center">
  <a href="https://buymeacoffee.com/waikiki.com">☕ Support this project on Buy Me a Coffee</a>
</p>

## Screenshots

### Home Dashboard
Launch directly into a focused search bar (`⌘K`) with an optional backdrop, quick-filter chips, drag-and-drop reorderable widgets (Today, live Weather with city picker, Disk Space, reorderable World Clock, Downloads Inbox, Pinned Folder, Photo Frame — all full-card clickable), recent items, and draggable stickers.

![Finder Plus Home Dashboard](Screenshots/home.png)

### Glass Folders, Tabs & Folder Inspector
Browse folders with a centered titlebar location, flush-left sidebar toggle, actions grouped next to folder-scoped search, clickable bottom-bar path breadcrumbs (displaying drive names and friendly cloud labels like `iCloud Drive`), folder notes, and the right-hand space inspector.

![Finder Plus Folder Browser and Inspector](Screenshots/browser.png)

### Dual Pane & Multi-Pane Layouts
Split any window into 2, 3, or 4 panes (`⌘D`), copy with `F5` or move with `F6`, swap panes (`⌘U`), save reusable folder layouts, and resolve name conflicts cleanly.

![Finder Plus Dual Pane](Screenshots/dual-pane.png)

### Smart Clean
Visualize startup disk usage and reclaim gigabytes across 9 categorized suggestions — developer caches, full-file SHA-256 duplicates (review and revalidation required), redundant installers, Mail attachments, big files, unused apps, and old downloads — all Trash-first with Undo.

![Finder Plus Smart Clean](Screenshots/smart-clean.png)

### Space Lens
Explore disk usage with a glass-bubble map where bubble size reflects folder and file size. Drill into folders, inspect the size-sorted list, and remove selected items to Trash with Undo.

![Finder Plus Space Lens](Screenshots/space-lens.png)

### Installed Packages
Inspect Homebrew (formulae & casks with reverse-dependency badges), npm, pip, Cargo, and Go in one unified list with cache tidy-up chips and copyable cleanup commands (never run automatically).

![Finder Plus Installed Packages](Screenshots/packages.png)

### AI Agents
Track local token usage across Claude Code and Codex, monitor and stop listening localhost dev servers, and inspect agent-configured projects (`CLAUDE.md`, `AGENTS.md`, MCP configs).

![Finder Plus AI Agents](Screenshots/ai-agents.png)

### Settings & Customization
Configure 10 languages (plus System Default), Light/Dark/System appearance, accent color, 5 live App Icon variants, Window & Tabs preferences, and AES-256-GCM Password Protection in a redesigned 2-pane Settings window.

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

The app is signed locally (ad-hoc) with hardened runtime enabled and is not sandboxed so it can browse folders, mount network shares, inspect local dev tools/logs, and open Terminal/editors. macOS may ask for location-specific access when protected folders are opened. For broader file browsing, optionally add Finder Plus to **System Settings → Privacy & Security → Full Disk Access**, then quit and relaunch. This generally replaces separate Files & Folders grants, but does not confer administrator privileges, bypass filesystem permissions, or grant local-network/device access. Network discovery starts only when you choose **Discover Nearby Servers** in the connection dialog; cleanup/package scans run when their tools are opened instead of at startup. Enabled Home widgets may still access their configured folders. Folder cards defer inspecting protected roots, their ancestors and mounted volume roots until requested.

Run the password-protection regression tests (password changes, backup/restore, archive round trips, and tamper rejection) with `./Scripts/test_protection.sh`.

Run the core regression tests for workspace and theme persistence, sidebar ordering, native Finder tag grouping/colors, tab switching and closing, preview loading, bookmarks, and search cancellation with `./Scripts/test_core.sh`.

Run the batch rename, image conversion and file size tests with `./Scripts/test_file_tools.sh`.

## Password protection

1. Open **Settings → Protection** and set a master password. A long, unique password is recommended. Back up the encrypted recovery record and keep that backup separately from the protected items. There is no password reset.
2. Select files or folders in the browser, then choose **Password Protect…** from the context menu (or Protect Selection from File). Finder Plus creates authenticated AES-256-GCM encrypted `.finderlock` archives using CryptoKit. Folder contents, including hidden files and native tar-supported metadata, are streamed directly from the source; archive names and sizes remain visible.
3. By default, the original is unchanged. Choose the optional, separately confirmed **Move originals to Trash** action to remove originals from their original locations after successful encryption and verification. Trash, backups, other copies, linked targets and restored plaintext are not protected by this feature; this is not secure erasure.
4. Open a protected item to enter the master password and restore a plaintext copy to a chosen folder. Existing files are never overwritten, and the original encrypted archive stays intact. Protect an edited copy again to save a new locked version.
5. Change the password in Settings. Changing it rewraps the same random master key rather than re-encrypting each archive. Back up the updated recovery record; older recovery records still work with the password they were created with, so revoke or remove stale backups as appropriate.

The encrypted master recovery record is stored separately at `~/Library/Application Support/Finder Plus/Protection/master-key.json`. Without this record (or a saved backup) and its password, the archives cannot be restored. The record contains a salted PBKDF2-HMAC-SHA256-wrapped key, not the password. Encryption and extraction happen locally.

## Features

- **Adaptive Light & Dark Theme** — Dark, Light, or System appearance and a persistent preset or custom accent color (`Settings › General`), macOS Finder-inspired icon with a Plus badge, segmented storage bars, and a choice of Liquid Glass (default) or traditional Finder folder icons
- **Sidebar** — Animated show/hide (⌥⌘S), resizable width, Home, Locations, Workspaces with inline add button, Favourites including file/folder Bookmarks, native Finder tags, Network and Tools. Consistent icon alignment, persistent drag-to-reorder within each group with a precise before/after insertion line (drop on the section header to insert above its first item), inline add buttons for locations, workspaces, bookmarks, native Finder tags, and servers, and an optional sidebar tab mode
- **Tabs & Persistence** — Browser-style folder tabs with pin, rename, color, close-others, drag reorder, persistence across launches, and two tab bar positions (top tab strip above the action header, or sidebar)
- **Multi-Pane Layouts** — Single, Side by Side (`⌘D`), Stacked, Three Panes, and Four Panes with independent per-tab arrangements, folder paths, focused pane and persisted sessions, saved layouts, `Tab` pane cycling, `⌘U` swap, `F5` copy / `F6` move, drag & drop between panes, conflict prompt (`Keep Both` / `Replace` / `Skip`), and cancellable transfer progress banner
- **Views** — Icons grid (`⌘1`), List (`⌘2`), Gallery (`⌘3`), and Miller Columns (`⌘4`), grouping (`None` / `Kind` / `Date` / `Tags`), sorting, hidden files (`⇧⌘.`), and icon density in Settings
- **Glass Folder Cards & Inspector** — Stable loading placeholders, item counts and background-computed sizes, content-aware symbols, clickable folder info buttons, **Folder at a glance** 2-level expandable tree when selecting a folder, and **Current Folder Inspector** (`What takes the space`, suggestions, and `Tidy Downloads…` CTA)
- **Open in Terminal / Editor** — From the header, the Go menu (`⌥⇧⌘T` for Terminal), or a right-click on a folder or a folder's empty space; follows the selected folder, including deeper columns in column view
- **Action Header & Titlebar** — Centered current location title aligned pixel-exact with the macOS traffic-light buttons, flush-left sidebar toggle and navigation cluster, and folder action buttons (Share, New Folder, New Tab, Tidy, Terminal, Editor, Bookmark, Show Hidden, Refresh) grouped on the right next to the search field; Sort by and Group by sit side by side, and as the window narrows labels become icons and related icons merge into menus
- **Share** — The macOS share menu is available in the header, File menu, Peek and file/folder context menus, including search results, tags, bookmarks, recents and workspace files. It shares the active pane’s selection as one group and uses the services macOS offers for those files. The header Share button is disabled when there is no file selection or open file preview.
- **Batch Rename** — Select several items and press `Return`, or choose **Rename Items…** from the context or File menu. Use a name with numbers (`2026 Karácsony 001.jpeg`) or find and replace, with a live preview, ordering by folder view, name or date taken, and one Undo for the whole batch. Existing files are never overwritten, extensions stay the same, and the photo and video of a Live Photo share a number
- **Convert Images** — Turn HEIC, RAW/DNG, JPEG, PNG, TIFF, WebP and other pictures macOS can read into JPG, PNG or HEIC, keeping orientation, colors, date and location. `.jpeg` to `.jpg` copies the picture without recompressing it. New files go next to the originals, which can optionally be moved to Trash
- **Reduce File Size** — Fit photos under 100 KB, 250 KB, 500 KB, 1 MB or 2 MB, lowering JPG quality before dimensions, and shrink the pictures inside PDFs while keeping text, links and forms. Everything runs on the Mac; nothing is uploaded
- **Bottom Status Bar & Path Breadcrumbs** — Clickable path breadcrumbs on the left (showing startup drive name instead of `/` and friendly cloud names like `iCloud Drive`, `Google Drive`, `OneDrive`, `Pages`, `Numbers`, `Keynote` instead of raw container IDs), folder-note & explicitly approved Git status checks, item count + selection size + available disk space on the right, and `⌘L` Quick Go with Tab path completion and folder-name search (navigation only)
- **Integrated Search & Folder Filter (`⌘K`)** — Defaults to searching/filtering the currently selected folder (`In “<Folder>”`) with instant local scanning alongside `All files`, `This week`, `Large files`, `Screenshots`, and `PDFs`; launches with default focus on the large Home search bar; includes full-text content search with bold match-highlighted snippets, Peek, and reveal
- **Home Dashboard** — Optional backdrop (Aurora, Meadow, Midnight, Sunset, Ocean, Forest, Autumn, Cherry Blossom, Christmas, or your own picture), time-aware greeting + Downloads count, default-focused inline search bar with quick-filter chips (including **Trashed**, which searches the Trash and needs Full Disk Access), **drag-and-drop reorderable & full-card clickable widgets** (Today → Calendar, live **Weather** via Open-Meteo with city selector → Weather, **World Clock** with reorderable cities → Clock, Downloads Inbox, Disk Space, Photo Frame with explicit folder picker, Pinned Folder, one-click **Synchronization**, **Quick Note**, **Mac Status** with battery, memory and uptime → About This Mac, Finder **Tags**, **Drop Shelf** that holds dropped files, and **AI Usage** for the last 7 days → AI Agents, a month **Calendar**, a **Countdown** to a date, **To-Do** items from the Quick Note and folder notes, **Favorites**, and **Local Servers** running from your folders), persistent collapsible horizontal recents, mounted-drive capacity cards, workspace cards, and emoji/custom-image stickers
- **Workspaces** — Cover-banner project pages aggregating local files, folders, editable notes and webpages, with type tabs and drag-and-drop. Create with the sidebar plus or `⌥⌘N`. Previously saved webpage bookmarks migrate into a dedicated Saved webpages workspace
- **Bookmarks** — Favourite local files and folders, accessible under Favourites; add via browser actions, context menu, file picker or drag-and-drop without moving originals
- **Smart Downloads (`⌥⌘T`)** — Previews sorting loose files in Downloads (or any folder) into kind folders while skipping active downloads (`.download`, `.crdownload`, `.part`, `.tmp`) and name conflicts, with Undo
- **Smart Clean (`⌥⌘K`)** — Segmented storage bar and 9 suggestion cards across `Safe to clear` and `Your call`, Trash-first with Undo and file inspection sheet
- **Space Lens (Tools)** — Glass-bubble visualization of what takes the space: bubble area is proportional to size, click a folder bubble to drill in, with an optional **sunburst chart** that shows several folder levels at once, with a size-sorted checkbox list, back/forward/up navigation and breadcrumbs, a scan-location picker (startup disk, Home, Desktop, Documents, Downloads, Applications, mounted drives, any folder), startup-volume usage bar, and **Review and Remove** (Trash-first with Undo). Photos libraries are skipped so macOS never shows a Photos permission prompt
- **Synchronization (Tools)** — Saved one-way folder syncs with a name, source and target. **Sync Now**, or one click in the Home widget, copies new and changed files with the built-in `rsync -a`. Options: skip patterns (`.git` by default), copy only the folder contents, and keep newer files in the target. Nothing is deleted from the target, but changed files replace older copies without Undo. A run is refused when the target drive is not connected or the folders overlap
- **Installed Packages** — Homebrew (formulae, casks, and reverse-dependency `Why it's here` pills), npm, pip, Cargo, and Go with segmented tool bar, cache tidy-up chips, duplicate flags, inline size bars, copyable cleanup commands, and Save List
- **AI Agents** — `Today / Week / Month` stacked token usage chart (Claude Code & Codex logs), listening localhost servers with open/stop (SIGTERM with confirmation), and project cards with git branch, MCP/file counts, active port badges, and `+ Add a Project…`
- **Your iPhone** — On-demand USB browsing via `ImageCaptureCore` (starts only when opened — never triggers Photos permission prompts at launch) with day-grouped photos, videos, and screenshots, `Not on Mac yet` / `Photos` / `Videos` / `Screenshots` / `All` filters, `On Mac` copy tracking, and multi-select copy with Undo
- **Notch Drop Shelf (`⌥Space`)** — Also at the top of the sidebar (`Settings › Window & Tabs`) and as a Home widget. Borderless top-center floating drawer styled under the notch: drop onto pinned glass folders to move (hold `⌥` to copy) with Undo, or keep files in the thumbnail Holding tray
- **About This Mac** — Model, chip, core count, memory, macOS version and build, kernel, model identifier, architecture, uptime, FileVault/SIP/Firewall, equal-height Battery Health and Startup Disk cards, and display resolutions/refresh rates
- **Network (SMB/NAS, Beta)** — On-demand Bonjour `_smb._tcp.` discovery via `Connect to Server…`, discovered servers in the sidebar, and `Connect to Server…` (`⇧⌘K`), NetFS mount, Keychain passwords, and `⏏` disconnect
- **Markdown Viewer & Editor** — Opens `.md` files as a full in-window page with `<` Back navigation, `Edited` badge, `Revert` / `Save`, `Preview / Edit / Split` modes, interactive `- [ ]` checkboxes, and clickable `On This Page` heading outline
- **Peek (`Space`) & Quick Look (`⌘Y`)** — Shared bounded previews for folders, PDFs, audio/video, images, Markdown, text and code, native Quick Look previews for supported office and other formats, plus metadata info panel, `ShareLink`, `Open With`, `Add to Workspace`, and arrow navigation
- **Settings (`⌘,`)** — Redesigned 2-pane Settings window with `General` (10-language switcher + System Default, Appearance, Theme color, Icon density, Terminal/Editor, Downloads folder, Full Disk Access), `Window & Tabs`, `App Icon` (5 live selectable variants: Finder Plus, Glass Folder, Midnight, Sunset, Emerald), `Protection` (AES-256-GCM `.finderlock` master password & recovery backup), and `Shortcuts` reference

State persists to `~/Library/Application Support/Finder Plus/store.json` (automatically migrated from `Files/store.json` if present).

## Collections

Use **+** beside Collections to create a named collection. Encrypted collections share your master password. Unencrypted collections open without a password and their contents and backups are readable, including masked fields. Collection names and storage modes are always visible. Storage mode is fixed at creation. Each collection has its own 64 MiB limit, backup, search and sidebar position. Right-click to rename or move a collection to Trash. New collections use UUID filenames in the Finder Plus Application Support Collections directory. Restore backups into a collection of the same type.

### Original Private Vault

Open Private Vault below Workspaces. Use the existing master password or set it up on first use. Drop regular files into the unlocked vault or use Import. Originals stay where they are. New creates notes, logins, API keys, IDs, passports and payment cards. Use Edit to assign a folder, tags or expiry. Expiring shows overdue items and items due within 30 days. Search covers titles, types, folders and tags. Pictures, PDFs and small UTF-8 files preview in memory. Other formats require explicit unencrypted export.

The encrypted collection is stored separately from store.json in Protection/collections.fpvault. It uses a dedicated key derived from the Finder Plus master key and has a 64 MiB total serialized size limit. Content is decrypted in memory while open. Save edits before locking. Leaving Collections, hiding the app, sleep, screen lock and inactivity lock the vault. Switching apps alone keeps it open for drag and drop. The in-app lock shortcut is Control-Command-Shift-L. Copied fields are cleared after 30 seconds by default or on lock if unchanged. Clipboard managers may retain copies.

Back up both the encrypted vault (gear menu) and master recovery record (Settings → Protection) to new files. On a new Mac, restore the recovery record with its corresponding password before unlocking Collections. Restore Missing Items merges by identifier and leaves existing entries unchanged. There is no password reset. Protect exported plaintext separately.


### Security and privacy behavior

- Git status runs only after approving a specific check in the active folder. The approval is not saved or inherited by other folders.
- ZIP extraction stages the output and copies the source quarantine attribute to extracted files and directories without following symlinks. Quarantine propagation errors stop publication.
- Smart Clean duplicates are opt-in, use full data-fork hashes, exclude hard-linked files and nonempty resource forks, and are checked again against the retained file before moving to Trash. Partial Trash operations retain Undo for completed moves.
- Network credentials belong in the dedicated fields. Saved passwords use endpoint-scoped Keychain entries. Legacy URL credentials are stripped from the active store on load. Passwords previously saved in URLs may still exist in backups; change them on the server if applicable.
- Markdown remote images are blocked until the user individually chooses to load them.
