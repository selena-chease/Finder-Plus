<p align="center">
  <img src="Screenshots/app-icon.png" width="128" height="128" alt="Finder Plus icon">
</p>

<h1 align="center">Finder Plus</h1>

<p align="center">A native file manager for macOS with tabs, multiple panes, disk cleanup, batch tools and folder sync.</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-15%2B-1f1f24" alt="macOS 15 or later">
  <img src="https://img.shields.io/badge/Swift-5-f05138" alt="Written in Swift">
  <a href="https://buymeacoffee.com/waikiki.com"><img src="https://img.shields.io/badge/Support-Buy%20Me%20a%20Coffee-ffdd00" alt="Support this project on Buy Me a Coffee"></a>
</p>

<p align="center">
  <a href="https://selena-chease.github.io/Finder-Plus/">Website</a> ·
  <a href="https://github.com/selena-chease/Finder-Plus/releases/latest">Download</a> ·
  <a href="USER_GUIDE.en.md">User guide</a> ·
  <a href="USER_GUIDE.hu.md">Hungarian guide</a> ·
  <a href="ROADMAP.md">Roadmap</a>
</p>

## Overview

Finder Plus keeps the familiarity of Finder and puts the tools you usually need other apps for in the same window. Browse in tabs and up to four panes, see what fills your disk, rename and convert files in batches, and keep folders in sync. It runs alongside Finder and leaves it as it is.

## Features

- **Fast and native:** Liquid Glass controls on macOS 26 and later, folders you have opened before shown at once, and 10,000 items listed in about 0.2 seconds
- **Tabs and panes:** folders, tools, workspaces and searches all open in tabs; pin, color and restore them, and split any window into two, three or four panes
- **Drag and drop:** hold files over a folder, drive or tab until it opens, then drop them there or deeper inside
- **Compare folders:** see what is missing, newer or different between two panes, then copy only that
- **Five views:** icons, list, gallery, columns and a tree whose folders expand in place, with columns you choose and sort by in list and tree
- **Sidebar:** rearrange and rename its rows, and give locations and drives their own icons
- **Finder tags:** see every file with a tag on one page, and drop files on a tag to add it
- **iCloud Drive:** app folders such as Pages, and Desktop and Documents when they are kept in iCloud, listed as in Finder
- **Home:** search, recent files and 18 widgets you can rearrange
- **Smart Clean and Space Lens:** find what takes the space and remove it, Trash first
- **Batch tools:** rename with a live preview, convert images, and shrink photos and PDFs on your Mac
- **Folder sync:** one-way syncs that never delete from the target, with one click or daily, weekly or monthly, with filters by name, tag, date and size
- **Sync between your Macs:** share favorites, tag settings, workspaces, layouts, the appearance and Home through your own iCloud Drive
- **Collections:** photo and trip timelines, and an encrypted Private Vault
- **Password protection:** AES-256-GCM encrypted archives
- **iPhone Access:** browse and view the files of your Mac on your iPhone, read-only and behind your master password, or open them on the Mac
- **Git:** commit with a ready-made message, push and pull from the menu bar
- **Everyday extras:** workspaces, a Drop Shelf, AirDrop, Quick Actions, a Markdown editor, iPhone photo import and network drives
- **Undo and History:** the last 50 file operations in each window, listed with their files, with undo and redo up to any of them

## Screenshots

These images are illustrations with sample data, so details can differ from the current version. More are in the [Screenshots](Screenshots) folder.

### Home

![Home with a search field, widgets and recent files](Screenshots/home.png)

### Browser and inspector

![Folder browser with tabs and the inspector](Screenshots/browser.png)

### Multiple panes

![Two folders side by side](Screenshots/dual-pane.png)

### Compare folders

![Two folders compared side by side, with marks for missing, newer and different items](Screenshots/compare-folders.png)

### Space Lens

![Disk usage as bubbles sized by space](Screenshots/space-lens.png)

### Smart Clean

![Cleanup suggestions grouped by type](Screenshots/smart-clean.png)

### File tools

![Batch rename, image conversion and file size tools](Screenshots/file-tools.png)

### Synchronization

![Saved folder syncs](Screenshots/sync.png)

![A weekly schedule for a sync](Screenshots/sync-schedule.png)

![Filters by name, date, size and tag](Screenshots/sync-filters.png)

### Settings

![Appearance settings](Screenshots/settings.png)

## Requirements

- macOS 15 or later
- Xcode Command Line Tools, only to build from source (`xcode-select --install`)

## Installation

### Download

1. Download the app from the [latest release](https://github.com/selena-chease/Finder-Plus/releases/latest) and unzip it.
2. Move Finder Plus to your Applications folder and open it.

If macOS blocks the app, open **System Settings → Privacy & Security** and choose **Open Anyway**. Only do this if you trust the download. Packaged releases can be older than the source.

### Build from source

```sh
git clone https://github.com/selena-chease/Finder-Plus.git
cd Finder-Plus
./build.sh
open "Finder Plus.app"
```

## Keyboard shortcuts

| Keys | Action |
| --- | --- |
| `⌘F` | Search |
| `⌘K` | Filter the open folder |
| `Space`, `⌘Y` | Peek, Quick Look |
| `⌘1` to `⌘5` | Icons, list, gallery, columns, tree |
| `⌘D` | Split into two panes |
| `F5`, `F6` | Copy or move to the other pane |
| `⌘U` | Swap panes |
| `⌃⌘C` | Compare the folders in two panes |
| `↩` | Rename, or batch rename several items |
| `⌘Z`, `⇧⌘Z` | Undo, redo |
| `⌥⌘Z` | History |
| `⇧⌘C` | Computer page |
| `⌥⌘K` | Smart Clean |
| `⌥Space` | Drop Shelf |
| `⇧⌘.` | Show hidden files |
| `⌘,` | Settings |

## Privacy and security

- Files are processed on your Mac. Encryption, conversion and compression never upload anything.
- Sync between your Macs is off by default. When on, it keeps one file in your own iCloud Drive; see [Sync between your Macs](USER_GUIDE.en.md#sync-between-your-macs).
- The weather widget uses Open-Meteo, and network drives connect only when you ask.
- Cleanup tools move items to the Trash. Only emptying the Trash is permanent, and the app says so first.
- The app is not sandboxed, so that it can work with your folders. Full Disk Access is optional; see [Permissions](USER_GUIDE.en.md#permissions).
- There is no password reset for protected archives or the Private Vault. Read [Password protection](USER_GUIDE.en.md#password-protection) before you rely on them.

## Development

`build.sh` compiles the sources in `Sources/`, generates the icon, adds `Resources/Info.plist`, signs the app ad-hoc and copies `Finder Plus.app` into the project folder.

Run all tests with:

```sh
./Scripts/test_all.sh
```

The [user guide](USER_GUIDE.en.md#tests) lists the individual test scripts.

The interface is available in 10 languages.

## Documentation

- [User guide](USER_GUIDE.en.md): every feature in detail, how to use the app and how it makes its decisions
- [Felhasználói útmutató](USER_GUIDE.hu.md): the full user guide in Hungarian
- [Roadmap](ROADMAP.md): what comes next
- [Changes](CHANGELOG.md): what the latest review found and fixed

## Pricing and support

Finder Plus costs **$5**, one time. The **Plus bundle** has all five apps for **$15**.

**[Buy or support on Buy Me a Coffee](https://buymeacoffee.com/waikiki.com)**

Found a problem or have an idea? [Open an issue](https://github.com/selena-chease/Finder-Plus/issues).

## More Plus apps

| App | Description |
| --- | --- |
| [Launchpad Plus](https://selena-chease.github.io/Launchpad-Plus/) | A customizable replacement for Launchpad |
| [AirPlay Plus](https://selena-chease.github.io/AirPlay-Plus/) | Streams almost any video to your Apple TV |
| [Clipboard Plus](https://selena-chease.github.io/Clipboard-Plus/) | A clipboard history with search, boards and sync |
| [Finance Plus](https://selena-chease.github.io/Finance-Plus/) | Investments, savings and spending in one place |

## License

Development and testing are free; personal and commercial use needs a purchased license. See [LICENSE.md](LICENSE.md).

---

Finder Plus is an independent project, not affiliated with or endorsed by Apple.
