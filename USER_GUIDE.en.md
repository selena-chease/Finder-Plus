# Finder Plus – Detailed User Guide

January 1, 2027 · Finder Plus 2.0

For a short introduction, see the [README](README.md). This guide is also available [in Hungarian](USER_GUIDE.hu.md).

- [Introduction](#introduction)
- [The interface](#the-interface)
- [Home and widgets](#home-and-widgets)
- [Search and quick filters](#search-and-quick-filters)
- [Intersection, union and difference of folders](#intersection-union-and-difference-of-folders)
- [File operations](#file-operations)
- [Free Up Space: what it deletes and what it doesn't](#free-up-space-what-it-deletes-and-what-it-doesnt)
- [Space Lens: what takes the space?](#space-lens-what-takes-the-space)
- [Tidying folders](#tidying-folders)
- [Synchronization](#synchronization)
- [Tags](#tags)
- [Workspaces](#workspaces)
- [Collections](#collections)
- [Password protection](#password-protection)
- [iPhone, network and Drop Shelf](#iphone-network-and-drop-shelf)
- [Previews and sharing](#previews-and-sharing)
- [Developer tools](#developer-tools)
- [Settings and data](#settings-and-data)
- [Keyboard shortcuts](#keyboard-shortcuts)
- [Troubleshooting and frequently asked questions](#troubleshooting-and-frequently-asked-questions)
- [Tests](#tests)

## Introduction

Finder Plus is a native macOS file manager. It shows the same files as Finder and adds tabs, multiple panes, set operations on folders, storage cleanup and encryption. Your files stay where they are; the app does not build a library of its own from them.

This guide is based on the source code of version 2.0. For each feature it explains how to use it and how the app makes its decisions.

### Installation

You need macOS 15 or later. You can build the app from source with one command, which requires the Xcode command line tools but not a full Xcode project.

```bash
./build.sh
```

The finished `Finder Plus.app` is placed in the project folder. The app is signed locally (ad hoc) with the hardened runtime, and it does not run in a sandbox, because otherwise it could not reach your folders, network drives and Terminal.

### Permissions

The app starts without any permissions, but macOS asks about protected folders. It can ask as soon as they appear on screen, because the app reads the item count and size of every folder. To avoid this, give the app **Full Disk Access**: System Settings → Privacy & Security → Full Disk Access, then restart the app.

| Feature | Does it need Full Disk Access? |
| --- | --- |
| Browsing, copying, searching by name | No, macOS asks for individual folders at most |
| Opening, searching and emptying the Trash, putting items back | Yes |
| The Trash category in Free Up Space | Yes |
| Mail attachments in Free Up Space | Yes, the Mail folder is protected |

Full Disk Access generally replaces the separate permissions for individual folders. It does not give the app administrator rights, does not bypass file permissions, and does not cover access to the local network or to devices.

The cleanup and package scans run when you open their tools, not at startup. The widgets that are turned on on Home can read their folders at any time.

### What goes out to the internet?

File management, search, image conversion and encryption run entirely on your Mac. The app uses the network in these cases:

- The Weather widget sends the coordinates of the city you chose to the Open-Meteo service. It does not look up your location.
- Discovering and mounting network servers starts only when you ask for it.
- [Sync between your Macs](#sync-between-your-macs) is off by default. When it is on, the app writes a single file to your iCloud Drive, which macOS uploads.
- Remote images in Markdown documents are blocked until you load them one by one.
- **Push** and **Pull** in the [Git menu](#git) connect to the server of the repository, only when you choose them.
- [iPhone Access](#iphone-access) is off by default. When it is on, your iPhone connects to the Mac directly in your own network; nothing goes through the internet, and the app answers only to devices with a private network address.

## The interface

The window has four parts: the sidebar on the left, the tabs and actions at the top, the contents of the folder in the middle, and an optional inspector on the right. The bar at the bottom shows the path, the number of items, the size of the selection and the free space.

### Sidebar

The sidebar groups are Home, Locations, Drives, Workspaces, Collections, Favorites, Tags, Network and Tools. **⌥⌘S** hides the sidebar or brings it back.

- Drag rows to reorder them within a group.
- A file dropped on a row of **Locations** goes into that folder, and a file dropped on the Trash goes to the Trash.
- A file or folder dropped anywhere in **Favorites** always becomes a new favorite where the line shows. The original stays where it is and does not go into the folder under the pointer.
- Drag the edge of the sidebar to set its width, which the app remembers. Double-click the edge to return to the original width.
- Drives that can be ejected have an eject button at the end of their row.
- AirDrop is next to the **Share** button in the header and in the **File** menu. It sends the selected files; with nothing selected, it opens the [AirDrop page](#airdrop), or Finder's AirDrop window if you chose that in Settings.
- **AirDrop** under **Locations** opens the same. Files dropped on it wait on the AirDrop page until you send them; with Finder's window chosen, the macOS window for sending opens at once. Hide the row in **Settings → Features**, or with **Remove from Sidebar** in its context menu.
- The first row of the Drives group is the name of your Mac. It opens the [Computer page](#the-computer-page).
- Your iPhone appears under Locations only while it is connected.
- Right-click a row to rename or remove it. Renaming changes only the label in the sidebar, not the folder.
- To give a row of **Locations** or **Drives** another icon, right-click it, choose **Change Icon…** and pick one from the list of more than 250. The row changes at once, so you can try several. **Default** at the top brings the original icon back.
- To bring back built-in rows you removed, right-click the group header and choose **Show Removed Items**.
- **Settings → Window & Tabs** can put the [Drop Shelf](#drop-shelf) at the top of the sidebar and move the open tabs into the sidebar.
- The Workspaces, Collections, Favorites and Network groups can be hidden completely in **Settings → Features**. Saved items are kept, and connected servers stay connected.

### Header and status bar

The header shows the name of the current location in the middle, with the buttons for the sidebar and for going back and forward on the left. On the right are the actions for the folder, such as sharing, AirDrop, a new folder, tidying, Terminal, the editor, favorites, hidden files and refresh, next to the search field. As the window gets narrower, labels turn into icons and related buttons move into menus; at the narrowest the search field gets shorter as well.

A new window opens at the size of the one you used last, also after a restart. The window can be made as narrow as 720 points, so it fits on half of a MacBook screen. The pages follow: in a narrow window Installed lists each package on two lines, Space Lens shows the chart above the list, AI Agents puts the usage above the local servers, and buttons beside a page title move below it. Any page that still needs more room than is left beside the sidebar scrolls sideways; hiding the sidebar (**⌥⌘S**) gives it more.

The status bar at the bottom shows the path on the left; click any part of it to go there. Cloud folders appear under their usual names, such as iCloud Drive or Google Drive, and the startup disk under its own name instead of `/`. On the right are the number of items, the size of the selection and the free space on the disk. While a folder is being read, **Loading…** stands in place of the number.

### Look and motion

On macOS 26 and later, the button groups of the header, the search field, the selected tab, short messages and Peek are made of Apple's Liquid Glass. On macOS 15 they have the same shape in a plain color. A little of the desktop shines through the header, the sidebar, the tab bar and the status bar. Files are always on a plain background.

The contents of a folder slide in a little from the right when you go deeper or forward, and from the left when you go back. Tabs slide in from the side of the tab you choose, and views and pages fade in. You can click and type meanwhile.

The app follows the settings of macOS under **System Settings → Accessibility**: with **Reduce transparency** or **Increase contrast** these bars have a solid color, and with **Reduce motion** nothing slides or fades in when you switch.

### Folders you have opened before

When you return to a folder, its items appear at once, as they were when the app last read it. The app then reads the folder again and shows what has changed, usually within a fraction of a second. It remembers up to 40 folders, with 40,000 items in all, until you quit. Nothing of this is saved to disk.

### The Computer page

**⇧⌘C**, or the name of your Mac in the sidebar, shows the startup disk, removable volumes and remote volumes on one page, each with its free space. You also get here by going up with **⌘↑** from the top folder of a drive.

- Drives can be shown in all five [views](#views), sorted by name, kind, date and size, and grouped in icon view. The page uses its own view settings, separate from those of folders. Panes and the inspector work as they do for folders.
- In icon view the drives have the same icon size and spacing as files. The slider at the right end of the status bar changes the size here and in folders alike.
- In Tree and Columns you can browse the contents of the drives in place and use the usual actions on the files inside.
- The arrow keys, typing a name, **Space**, **⌘Y**, **⌘↓** and **⌘I** act on the selected drive. The info window of a drive shows its capacity and free space; it does not add up the files.
- From the context menu you can open a drive in a new tab, in Terminal or in the editor, and disconnect it with **Eject**.
- Rename the selected drive with **Return** or with **Rename…** in the context menu. Open tabs and favorites on that drive follow the new name. Remote and read-only volumes can't be renamed, and renaming a drive can't be undone with ⌘Z.
- The **Network** icon opens the window for connecting to a server.
- The page opens inside a tab or pane, like a folder, and is restored together with the tab. You can't copy or move files onto it, so the buttons for tags, sharing and deleting are not shown here.

### Tabs

Each tab has its own folder, view and pane layout. Open a tab with **⌘T** or the **+** button, close it with **⌘W**, and switch with **⌃Tab** and **⌃⇧Tab**. Right-click a tab to pin, duplicate, rename or color it. Drag tabs to reorder them: a line shows where the tab will go. ⌘W does not close a pinned tab. By default, the app restores your tabs the next time it starts.

Whatever you click in the sidebar opens in the selected tab and pane, even if another tab already shows the same thing.

Every page except **Home** is in a tab: folders, the Computer page and tags, and also Free Up Space, Space Lens, workspaces, collections, Markdown files and the other tools. A tool or a workspace fills the whole tab; **Back** returns to the folder or the split panes that were there. Cards on Home open their page in a tab of its own, or go to the tab that already shows it.

[Search results](#search-and-quick-filters) are in the selected tab as well, and the tab is named after the search. Each tab keeps its own search while you work in another one. A search started on Home stays on Home. Pages are restored together with their tabs, but searches are not saved: such a tab opens with its folder.

You can also drag a file or folder to another tab: hold it over the tab for a moment, and when the tab opens, drop it in the folder or on one of its subfolders. If you let go on the tab itself, nothing is moved.

Tabs can be at the top of the window or in the sidebar. Those at the top have three styles: **Liquid Glass**, full-width **Finder** tabs, and **Legacy** tabs as in macOS Sequoia. Choose both under **Settings → Window & Tabs → Tabs**.

By default, a new tab is a copy of the active pane: the same folder in the same view. Under **Settings → Window & Tabs → New windows, tabs & panes** you can choose to have it open with the [Computer page](#the-computer-page) instead.

### Views

| View | Key | What is it good for? |
| --- | --- | --- |
| Icons | ⌘1 | An overview with thumbnails; the only view with grouping |
| List | ⌘2 | A card for each item with a small thumbnail, details, size and date |
| Gallery | ⌘3 | Pictures and documents with a large preview, folders and apps as a single large icon. The preview fills the available space; drag the bar below it to change its height, which the app remembers |
| Columns | ⌘4 | Deeply nested folders. A selected file is previewed on the right, unless the inspector is open. Drag the line after a column to set its width, which the app remembers; double-click it to return to the usual width |
| Tree | ⌘5 | Folders expand in place with → and ←; the app remembers which ones were open |

In icon view, dragging from empty space selects every item the rectangle touches. The icon you drag keeps its size, and several items keep their positions relative to each other. The margin around the icon and name on a card also counts as empty space. With **Traditional Finder** folder icons, the selection looks like Finder's too: a gray plate behind the icon and a colored bar behind the name. **⇧** keeps the previous selection, and **⌘** inverts the items touched. The folder scrolls by itself at the edge of the view.

A right-click, or a click with **⌃** held, works as in Finder:

- **On a selected item:** the menu is for everything that is selected.
- **On another item in Icons or Gallery:** selects that item alone. With **⌘** held, the selection stays as it is.
- **On another item in List, Columns or Tree:** the selection stays as it is. The menu is only for the item you clicked, which has an outline while the menu is open.
- **On empty space:** the selection stays as it is, and the menu is for the folder.

You can also move the selection with the keyboard, and the view follows it:

- **Arrow keys:** move to the neighboring item. Use ↑ and ↓ in List and Tree, and ← and → in Gallery. In Columns, ← and → go to the parent folder and into the subfolder.
- **⇧ + arrow key:** extends or shrinks the selection.
- **⌘-click and ⇧-click:** add an item or a range to the selection, in every view.
- **Home, End:** the first and the last item.
- **Typing:** selects the item whose name starts with the letters you type; accents and capitalization don't matter.
- **⌘↓** opens the selected item, and **⌘↑** goes to the enclosing folder, where the folder you came from is selected. From the top folder of a drive it opens the [Computer page](#the-computer-page); the command is not available there or on Home.

### Sorting and grouping

You can sort by name, kind, date modified, date created, date last opened, date added, size, extension, version, comments and tags. Folders come first, equal items are sorted by name, and numbers are sorted by value (“image 2” comes before “image 10”). Descending order reverses the whole list, so folders move to the end.

In List, the line under the name describes the item: how many items a folder has and its size, the kind of a file with the dimensions of a picture, the length of a recording or the version of an app, and the space on a drive. Dimensions, lengths and versions come from Spotlight, so they are missing where it has no index. Sort with the menu in the bar at the top.

In Tree, columns work as they do in Finder:

- **Sorting:** click a column title; click it again to reverse the order. Dates start with the newest and sizes with the largest.
- **Showing and hiding columns:** right-click the header. You can choose the date modified, created, last opened and added, the size, kind, version, comments and tags. The name is always shown.
- **Column order:** drag a column title to move it.

Your choice is shared by every pane, and the app remembers it. The Computer page has its own columns, and so do tag pages, which also have a column for the location.

Without grouping (**None**), icon view shows folders and files in one list, without separating them. The other views put folders first.

Grouping uses the same properties:

- **Folders and Files:** folders and files separately.
- **Kind:** folders, documents, images and so on, each under its own heading.
- **Name:** by first letter; names that don't start with a letter are under “#”.
- **Date:** by day, with separate groups for Today and Yesterday.
- **Size:** over 1 GB, 100 MB–1 GB, 10–100 MB, 1–10 MB, under 1 MB.
- **Tags:** a file with several tags appears under each of them.

Size always means the space actually used on the disk, so it can differ from the nominal size of a file. The app watches the open folder continuously, and changes appear after about 0.3 seconds. **⇧⌘.** shows hidden files. As in Finder, the Applications folder shows the apps of macOS together with those you installed, and leaves out apps that are not available on this Mac (for example because of your region or language); **⇧⌘.** shows these as well.

iCloud Drive also works as in Finder: it shows the folders of apps such as Pages, Numbers and Shortcuts, and Desktop and Documents if they are kept in iCloud. The folder of an app can't be renamed, moved or deleted, because the app would no longer find its documents.

### Several panes in one window

**⌘D** splits the window into two panes. The Pane layout menu also has stacked, three-pane and four-pane layouts. **Tab** moves to the next pane, and **⌘U** swaps the panes. **F5** copies the selected items to the folder of the next pane, and **F6** moves them there. You can also drag items from one pane to another. Each tab has its own arrangement. Save a layout you use often with **Save Current Layout…** in that menu or under **View → Layout**; this also remembers the folders of the panes.

Choose what the added panes show under **Settings → Window & Tabs → New windows, tabs & panes**:

- **Duplicate of the active pane:** the same folder in the same view.
- **Computer drives page:** the list of drives; a drive you open appears in the same pane. While a pane shows this page, **F5** and **F6** can't copy there.
- **Root folder of the current drive:** the top folder of the drive that holds the active pane's folder.
- **The tab's original pane** (default): the folder you opened the tab with, or the one the pane last showed.

This setting does not change panes that are already visible, and saved layouts open with their own folders.

### Comparing two folders

Open the two folders side by side, then click **Compare** (⌃⌘C) in the bar above the panes. The app compares the active pane with the next one and marks the differences in both:

| Mark | Meaning |
| --- | --- |
| Green plus | Exists only in this folder |
| Blue up arrow | Newer than in the other folder |
| Gray down arrow | Older than in the other folder |
| Orange ≠ | Different: the size differs but the date is the same, or something inside the folder differs |
| Gray question mark | Could not be compared, for example because it can't be read |

Identical items have no mark. The bar below the buttons sums up the differences; the numbers do not count the contents of subfolders separately.

- **Select:** selects, in both panes, the items missing from the other folder, those missing or newer, or all differences. **F5** then copies the selected items of the active pane to the other one. If an item with the same name is already there, the app asks what to do.
- **Show Only Differences:** hides identical items.
- **Include Subfolders:** also compares the contents of subfolders. When it is off, folders that exist in both places get no mark.
- **Compare File Contents:** looks at the full contents instead of the size and date. It is more accurate but slower with large files. Without it, two files count as identical if their sizes match and their dates are no more than 2 seconds apart.

The marks follow the panes: they are updated when you open another folder and when files change. **⌘R** rechecks changes deep inside subfolders. Hidden items are marked in a pane that shows them; hidden files inside subfolders always count. Comparing never copies or deletes anything by itself.

### Inspector

**⇧⌘P** turns it on. Drag its left edge to set its width, which the app remembers; double-click the edge to return to the original width. For a selected file it shows a preview; for a selected folder it shows a two-level tree and the files in the folder. Click a file there to open it in Peek. Both also show:

- **Tags:** type a name to add a tag, and use ✕ to remove one. Existing tags are suggested as you type; accents don't matter.
- **Information:** the dates, the owner and the permissions, plus the exact size for files. Depending on the file type, it also shows the dimensions, camera, duration, page count or author. For items in iCloud it shows whether they are downloaded. Some of this comes from the Spotlight index, so it can be missing on drives that are not indexed.

With nothing selected, it analyzes the current folder:

- **What takes the space:** the five largest among the subfolders and file types. It measures at most 4,000 files in a subfolder, so for very large folders the number is a lower estimate. A size that was not counted to the end is marked with “≥”, here and wherever folder sizes are shown, except in icon view. There a size always has three digits and no sign, such as 1.23 GB or 128 MB.
- **Suggestions, installers:** every DMG, PKG and MPKG file in the folder. Here the app does not check whether the application is installed.
- **Suggestions, old files:** files modified more than 90 days ago. The button only selects them; it does not delete them.
- **Tidy Folder…** (**Tidy Downloads…** in Downloads): opens [tidying](#tidying-folders) for this folder.

On the [Computer page](#the-computer-page) with nothing selected, it shows how full each drive is, along with the chip, memory, battery, uptime, displays and model of the Mac. **About This Mac** opens the page with all the details.

### Folder notes

You can write a note for any folder from the bottom bar. The note stays with the folder when you rename or move it. Lines in the form `- [ ] task` become to-do items and also appear in the To-Do widget on Home.

## Home and widgets

Home (**⇧⌘H**) brings together search, the quick filters, the widgets, the items you opened recently (up to 40), your drives, workspaces and tags. Click the title of a section to collapse it; the app remembers its state. Tags follow the order of the sidebar. Click **Edit** to turn the 18 widgets on and off and to drag them into another order. Calendar, Countdown, To-Do, Favorites, AI Usage and Local Servers are off until you add them. A widget that is turned off does not read its folder.

Drives and recently opened folders open in a new tab. The **Clear** button empties the list of recent items.

Many widgets can be clicked: Today opens Calendar, Weather opens Weather, World Clock opens Clock, and Mac Status opens [About This Mac](#about-this-mac).

| Widget | Where does the data come from? |
| --- | --- |
| Downloads Inbox | Files created or modified in the Downloads folder in the last 7 days |
| Weather | Open-Meteo, for the city you chose; Budapest by default. Refreshed every 15 minutes; in Fahrenheit where your region uses it |
| Photo Frame | The pictures at the top level of the folder you chose, one a day, rotating by the number of the day |
| Disk Space | The free space on the startup disk and the result of the last Free Up Space scan |
| Pinned Folder | The first four items of the first pinned folder |
| Mac Status | Battery, memory and uptime, updated every 10 seconds |
| Synchronization | The first four of your saved syncs; one click starts a sync |
| Quick Note | Your own note, stored in the app |
| To-Do | Open `- [ ]` lines from the Quick Note and the folder notes; clicking one also checks it off in the note |
| AI Usage | The local logs of Claude Code and Codex for the last 7 days |
| Local Servers | Network ports listening on your Mac, every 30 seconds |
| Today, World Clock, Tags, Drop Shelf, Calendar, Countdown, Favorites | The app's own settings and the system clock |

For the backdrop, choose one of nine built-in drawings (Aurora, Meadow, Midnight, Sunset, Ocean, Forest, Autumn, Cherry Blossom and Christmas), use your own picture, or turn it off.

## Search and quick filters

Finder Plus searches in two ways: in the current folder it reads the disk directly, and in every other case it queries the macOS Spotlight index. This is why the two can give different results for the same word.

**⌘F** opens search. The search starts by itself about a quarter of a second after you stop typing. Move between the results with ↑ and ↓. **Return** opens the selected result, **⌥Return** shows it in its folder, selected and scrolled to, **⌘C** copies the file or folder, and **Esc** closes search. If text is selected in the search field, **⌘C** copies that text. **Copy** is in the context menu of the results too.

### Searching the current folder

If you start a search from a folder, the scope is that folder by default (“In …”). The app uses no index here, so it also finds files on drives that Spotlight does not index.

| Question | How it works |
| --- | --- |
| What does it check? | The name of the file or folder; it is enough if the name contains the text you typed. Capitalization doesn't matter. |
| How deep does it go? | Into every subfolder. |
| What does it leave out? | Hidden files, the inside of packages (such as apps) and the Photos library. |
| How far does it go? | It looks at up to 50,000 items and returns up to 300 results. |
| In what order? | Items directly in the folder first, folders before files, then by name. |

With the **File contents** switch it also searches inside text files. It then reads the first 100,000 bytes of each file, and only of these types: txt, md, markdown, swift, py, js, ts, json, xml, yml, yaml, sh, c, h, m, csv, log, toml, html, css. This mode can't see inside PDF and Word files; for those, use the **All files** scope.

### Filtering the open folder

**⌘K** makes the search field filter the open folder instead of searching. The folder keeps its view, order and groups, and only the items with the text in their name stay. Neither capitalization nor accents matter. The status bar shows how many are left, such as “12 of 340 items”.

The button at the start of the field also switches between the two, and so does **⌘F** back to search. The text you typed comes along, so you can look for the same word in the subfolders.

- **Return** or **↓** goes to the files and selects the first one if none is selected.
- **Esc**, or the × in the field, shows all files again. Opening another folder does too.
- Items that the filter hides are deselected, so no command reaches a file you can't see.
- The filter looks only at the open folder. Tree view also looks inside the folders you have expanded, and column view filters the column with the selection.
- With several panes each has its own filter. The field shows that of the active pane; a label in the corner marks another pane that is filtered.

The filter works in folders. On Home, the computer page and the page of a tag, use search.

### Searching the whole Mac

The **All files** scope queries Spotlight and shows the first 500 results. Neither capitalization nor accents matter: “resume” finds a file named “Résumé”. With the **File contents** switch it searches everything whose text Spotlight has indexed, including PDFs and office documents.

Besides files, this mode also looks through the names, notes and links of workspaces, the names and paths of favorites, the names of tags, and your installed applications. Anything Spotlight does not index (for example some external and network drives) does not appear here.

### How do the quick filters work?

The quick filters on Home are preset filters. Without a search term they list everything that meets the condition (up to the limit on results); when you start typing, they narrow down that list.

| Quick filter | Exact condition | What to watch for |
| --- | --- | --- |
| This week | The contents were last modified within the past 7 × 24 hours. | It does not follow the calendar week or look at when the file arrived on your Mac. A file downloaded today but modified long ago can be missing. |
| Screenshots | macOS marked the file as a screenshot, or it is a picture whose name starts with the usual name of a screenshot (such as “Screenshot” or “Screen Shot”). | It also finds a renamed screenshot as long as it has the macOS mark, which can be lost when the file is copied or sent. |
| Large files | The size is over 500 MB (500,000,000 bytes). | The file size recorded by Spotlight counts. |
| PDFs | The type of the file is PDF. | The type is determined by the system, not by the name. |
| Images | The type of the file is an image (JPG, PNG, HEIC, raw formats and so on). | Every format that Spotlight recognizes as an image is included. |
| Videos | The type of the file is a video (MP4, MOV and so on). |  |
| Trashed | Reads the Trash folders directly: your own, the one in iCloud Drive and those of every connected drive. | Spotlight does not index the Trash. Without Full Disk Access the list can be empty. |

macOS does not let you open a document that is in the Trash, so for these the app only shows where the file is.

### Filtering and previewing results

Use the labels above the results to narrow them down by type: Applications, Favorites, Workspaces, Folders, Tags, Documents, Music, Videos, Images, Sources, Other. Each shows its number of results, and the results are listed in the same order. In the header of each type you can choose list, icon or gallery view separately, and the app remembers your choice. When you search contents, the app also shows the text around the match, with the search term in bold. For this it reads the first 200,000 bytes of a text file or the first 30 pages of a PDF, so the excerpt can be missing when the match is near the end of a long document.

### Go to Folder

**⌘L** takes you to a folder you know. If the text starts with `/` or `~`, the app treats it as a path and completes it with **Tab**. Otherwise it searches for folder names with Spotlight and suggests up to 24 folders, with exact matches first.

## Intersection, union and difference of folders

The intersection of two folders contains the files that exist in both at the same relative path, with the same name and with byte-for-byte identical contents. If any of the three conditions is not met, the file is left out.

```mermaid
flowchart LR
    A["Same relative path?"] -->|yes| B["Same name?<br/>(ignoring capitalization)"]
    B -->|yes| C["Contents identical<br/>byte for byte?"]
    C -->|yes| D["Included in the intersection"]
    A -->|no| E["Left out of the intersection"]
    B -->|no| E
    C -->|no| E
```

### How to use it

1. Select at least two folders.
2. Open **File → Selected Folders → Set Operations**, then choose the operation.
3. The result goes to the clipboard. Paste it with **⌘V** wherever you like, including in Finder.

The original folders do not change. If there is no result, the clipboard also stays as it was.

### The operations

| Operation | What does the result contain? | How many folders? |
| --- | --- | --- |
| Intersection | Whatever is identical in every selected folder. The copy comes from the first folder. | 2 or more |
| Union | Everything. Identical files appear once; if files have the same name but different contents, both versions are kept (“name 2.txt”). | 2 or more |
| Difference | Whatever is in the named folder but is missing from the other, or has different contents there. Available in both directions. | Exactly 2 |
| Flat Copy (also under **File → Selected Folders**) | Every file from any depth, on one level and without folders. Clashing names get a number. | 1 or more |

### Example

| File | Folder “A” | Folder “B” | Intersection | Union | Difference: only in “A” |
| --- | --- | --- | --- | --- | --- |
| report.docx | present | identical | yes | once | no |
| pictures/summer.jpg | present | identical | yes, with the “pictures” folder | once | no |
| plan.txt | old version | new version | no | both | yes, the version from “A” |
| invoice.pdf | at the top level | in the “old” subfolder | no | both, each in its own place | yes |
| notes.md | present | missing | no | yes | yes |

### How does it decide that two files are identical?

The app compares the sizes first and reads the contents, in 1 MB pieces, only if they match. This is accurate but can take a while with large files; you can cancel it at any time.

| Property | Does it count? |
| --- | --- |
| Contents | Yes, byte for byte |
| Name and relative path | Yes, but capitalization doesn't matter |
| Date modified, tags, permissions | No |
| Hidden files | Yes, they are included; only `.DS_Store` and `.localized` are left out |
| Applications and other packages | They count as a single file and are identical only if everything inside them matches |
| Symbolic links | Identical if they point to the same place |

It follows that the intersection does not recognize a copy that was renamed or put in another subfolder. To look for that kind of duplicate, use the Duplicates category in Free Up Space, although it checks only three folders.

### Where is the result created?

For items that can be used unchanged, the original itself goes to the clipboard. Folders that match only in part are put together temporarily in `~/Library/Caches/Finder Plus/Set Operations`. Earlier results are deleted after an hour, when you next run an operation, so it is best to paste the result right away.

## File operations

Most file operations can be undone: the app uses the Trash instead of deleting, and it remembers the last 50 operations in each window. The exceptions are listed at the end of this section.

### Copying and moving

**⌘C**, **⌘X** and **⌘V** use the clipboard shared with Finder. Cutting, however, is understood only by Finder Plus: if you paste a cut file in Finder, you get a copy.

| Dragging | Result |
| --- | --- |
| Within the same drive | Move |
| To another drive | Copy |
| While holding ⌥ | Always copy |
| While holding ⌘ | Always move |

**Opening a folder while dragging:** hold the files over a folder or drive for a moment. It blinks twice and opens, so you can go on into its subfolders and drop the files there. This works in every view, on the Computer page, on tag pages and in the sidebar, except in Favorites. In Columns the next column opens, and in Tree the folder expands in place.

- If there is a folder under the pointer in the folder that has just opened, it opens only once you move the pointer.
- You can set the delay, or turn the feature off, in **System Settings → Accessibility → Pointer Control**.
- The startup disk opens, but you can't drop files directly on it.

The app does not let you copy a folder into itself, or let a replacement overwrite the folder that contains the source.

While copying, a banner shows how much is done so far. You can cancel even in the middle of a large file: the half-copied item is removed. If a batch stops partway, you can still undo what was completed.

### If an item with that name already exists

| Choice | What happens? |
| --- | --- |
| Keep Both | The new item gets a number (“name 2”). |
| Replace | The existing item goes to the Trash and the new one takes its place. Can be undone. |
| Skip Existing | Only items without a conflict are transferred. |
| Merge | Folders only. The contents of the two folders are combined, and the app asks separately about conflicts inside them. |

### Creating and renaming

- **New Folder…:** ⇧⌘N. If the usual name is taken, the app suggests the next free one. **New Folder with Selection…:** ⌃⌘N; the folder is created next to the first selected item.
- **New File:** an empty text file that you can name right away.
- **Duplicate:** ⇧⌘D. **Make Alias:** ⌃⌘A; the alias keeps working after the original is moved.
- **Rename:** Return. In icon view you edit the name in place; the other views ask in a separate window. The name is selected without its extension. A name can't contain the characters `/` and `:`.

### Batch rename

Select several items and press **Return**. There are two modes:

- **Name and number:** a base name, a starting number and 1–6 digits. The order can be as shown, by name or by the date taken. The latter comes from the EXIF data of the picture or, if there is none, from the date the file was created.
- **Find and replace:** replaces text within the name and leaves the extension alone. Capitalization matters here.

The preview marks names that are invalid, repeated or already taken. Extensions never change, and the photo and video of a Live Photo get the same number. Existing files are never overwritten, and folder notes move with the renamed folders. A single Undo restores the whole batch.

### Converting images

**Convert Images…** saves to JPG, PNG or HEIC. It reads HEIC, RAW and DNG, JPEG, PNG, TIFF, WebP and the other picture formats macOS knows. The new file is placed next to the original, never overwrites an existing file, and keeps the orientation, the color profile, the date taken and the GPS data. Turning `.jpeg` into `.jpg` copies the picture without compressing it again. In JPG, transparent areas become white. Pictures that already have the right format are skipped.

With **Move originals to Trash** the originals go to the Trash when the new files are ready. This can be undone. Reducing file size has the same option.

### Reducing file size

For pictures, you can choose an upper limit of 100 KB, 250 KB, 500 KB, 1 MB or 2 MB. The app first lowers the JPG quality (from 92% down to 60% at most) and reduces the dimensions only if that is not enough. A picture with transparency stays PNG.

PDFs have no target size: the app compresses only the embedded pictures, so the text can still be selected, and links and forms keep working. The result is saved only if it is at least 5% smaller. Password-protected PDFs are not changed. At the end the app shows the size before and after. Everything runs on your Mac.

### Compressing and extracting

**Compress** creates a ZIP that also keeps the metadata of macOS; several items go into one archive. **Extract** handles ZIP, TAR (gz, bz2, xz, zst), 7z, GZ and BZ2, but not RAR. For `.tar.zst` the `zstd` tool has to be installed, for example with Homebrew. The contents are placed in a new location next to the archive, and existing files are never overwritten. The files from an archive downloaded from the internet get the macOS security mark (quarantine) of the archive. If that fails, nothing is extracted. Symbolic links are not followed. **Show Archive Contents…** lists the files without extracting them.

### Trash

- **⌘⌫** moves items to the Trash and, in the Trash, puts them back.
- Most file servers, and some drives, have no Trash. There the app asks whether to delete the items immediately, which can't be undone.
- Put Back finds the original location from the app's own records or from Finder's data, so it also works for files you deleted in Finder. If the original folder no longer exists, it shows an error.
- **⇧⌘⌫** empties the Trash permanently, including the Trash of connected drives. It asks for confirmation, and there is no undo afterwards.

### Opening with another application

Right-click one or more files, then choose **Open With**. The default application comes first, followed by those that can open all of the selected files; choose any other with **Other…**. Your choice applies only this once, and the default application does not change. The command is not shown for folders, for protected items or in the Trash.

### Opening a folder in a new window, tab or pane

Right-click the folder, then choose **Open in → New Window**, **New Tab** or **New Panel**. If tabs are restored, the new window shows the folder in a tab beside them. The new pane is added next to the existing ones; a tab can hold up to four panes.

### Quick Actions

Right-click a file, then choose **Quick Actions**:

- **Rotate Left** and **Rotate Right:** the rotated picture keeps its name and the original goes to the Trash, so **⌘Z** brings it back. In a TIFF with several pages, every page is rotated. The app does not touch a locked picture.
- **Create PDF:** makes a single PDF from the selected pictures and PDFs, next to the first file. Password-protected PDFs can't be used.
- **Remove Background:** saves the main subject of the picture as a PNG with a transparent background and keeps the original.
- Below these are the Quick Actions you made in Automator, if they can be used with the selected files.

Actions you turned off for Finder in the macOS settings are not shown here either. Finder's Markup for pictures and PDFs, Trim, and actions made in the Shortcuts app are not in the menu.

### Advanced Operations

The **Advanced Operations** submenu in the context menu of files contains New Folder with Selection and password protection. For archives and scripts it also has the commands to extract, edit or run them. Pictures and PDFs are converted or made smaller under **Convert**.

### Add to

The context menus of files, folders and the empty space contain **Add to**: a photo collection, a workspace, **Favorites**, or for folders **Pinned** on Home. A tick shows that the item is there already; choose it again to remove it.

### Folders

The context menu of a folder has a row of colored dots for the first ten tags of the **All Tags** page; a click adds or removes one. The name of the tag under the pointer is shown below the dots, and the **All Tags** submenu has the rest. **Customize Folder…** puts an emoji or a symbol on the folder, which Finder shows too (macOS 26 or later). **Paste** puts the files of the clipboard into the folder.

**File → Selected Folders** contains Flat Copy, Set Operations and tidying the folder. **New Folder with Selection…** and **Protect Selection…** are in the **File** menu as well.

### Get Info

**⌘I** shows the size, the dates, the tags and the application that opens the item, and combines them for several items. Here you can lock an item, change its permissions and calculate the SHA-256 checksum of a file, which you can use to verify that two files are identical or that a download is intact. Only the owner of an item can change its lock and permissions. Before the permissions are applied to the contents of a folder, the app shows how many items will change.

If you prefer Finder's own info window, choose **Finder** under Get Info in **Settings → Window & Tabs**. Finder opens a separate window for each item, so more than 10 items always open in the combined window of Finder Plus.

### Undo

**⌘Z** undoes and **⇧⌘Z** redoes. When you undo a copy, the copy goes to the Trash. After a new operation, the earlier redo steps are lost.

**Edit → Show History** (**⌥⌘Z**), or **History** under **Tools** in the sidebar, lists the last 50 operations of the window, newest first.

- Click an operation to see its files: where each was, where it went, and whether it is still there. The folder button shows the file in its folder.
- The button of an operation undoes it together with everything after it, because later steps can depend on earlier ones. It says how many steps that is, such as **Undo 3 Steps**.
- Undone operations are marked **Undone** and stay in the list until you do something new. Their button redoes them, along with the undone steps before them.
- If a step can't be undone, for example because another file has taken the old name, the app stops there and says why. Nothing is overwritten.

Each window has its own history, and it is gone when the window is closed or the app quits. Files dropped on a folder in the Drop Shelf are not in it; the shelf has its own **Undo**.

These can't be undone:

- emptying the Trash, including from Free Up Space;
- changes to locks and permissions;
- a file overwritten by a synchronization;
- renaming or deleting a tag on every file;
- a record deleted from a collection.

## Free Up Space: what it deletes and what it doesn't

Free Up Space never deletes anything by itself: it makes suggestions in nine categories and moves only the items of the categories you approve to the Trash. There is one exception: the Trash category deletes permanently.

Open it with **⌥⌘K**, under Tools in the sidebar, or with **Finder Plus → Free Up Space**. The scan starts when you open it.

### Steps

1. Look through the categories. The **Inspect** button lists the first 150 items and shows where they are.
2. Select what you want to delete. You can select whole categories, but not individual files.
3. Confirm. Afterwards, **Undo** puts back the items that were moved to the Trash.
4. Empty the Trash. Only then is the space actually freed.

### Safe to clear

These are selected by default, because their contents can be created or downloaded again.

| Category | What exactly does it include? |
| --- | --- |
| Developer caches | The contents of the caches of Xcode (DerivedData, iOS DeviceSupport, simulator caches), npm, Homebrew, pip, Yarn and CocoaPods |
| Installers | DMG, PKG and MPKG files at the top level of Downloads if their name starts with the name of an installed application **or** they are more than 30 days old |
| App caches | The first 80 items of `~/Library/Caches`, without the developer folders listed above |

For installers, the second condition is enough by itself: an installer older than 30 days is included even if the application is not on your Mac. If you need it, move it to another folder first.

The age of a download is counted from the day it arrived in the folder or the day it was last modified, whichever is later. A file you copied there today from a drive or took out of an archive is new, even if its own date is years old.

After the caches are cleared, the first launch of the affected apps or your first build can be slower.

### Your call: look these over

These are not selected in advance, because they can include your own files.

| Category | What exactly does it include? |
| --- | --- |
| Duplicates | Byte-for-byte identical files of at least 1 MB at the top level of Downloads, Desktop and Documents, except for one copy that is kept |
| Trash | The entire contents of your own Trash. **Deleted permanently.** |
| Mail attachments | Local copies of attachments you opened in Mail; the attachments stay in the messages |
| Big files | Files over 500 MB at the top level of Downloads and Desktop |
| Unused apps | Apps in the Applications folder that, according to macOS, have not been opened for more than 180 days. An app without this information is not listed. |
| Old downloads | Files at the top level of Downloads that are more than 90 days old, without installers |

### How does it find duplicates?

The app groups files by size, then calculates a SHA-256 fingerprint from the full contents of files with the same size. The name doesn't matter, only the contents. It keeps the first copy in alphabetical order of the path and suggests the rest for deletion.

Right before deleting, it compares the two files again. If either has changed in the meantime, or if the copy to be kept would have been deleted as well, the file is skipped. Subfolders, hidden files and links are not checked. Files with hard links or with extra data in a resource fork are also left out.

If moving to the Trash stops partway, you can still undo the items that were moved.

### What it doesn't touch

- Documents in subfolders: the categories that look for your own files check only the top level.
- The Pictures, Music and Movies folders and the Photos library.
- The system folders (/System, /Library). Apple caches in your own Library folder, however, can be included in App caches.
- The files of other users.
- A custom downloads folder chosen in Settings; the cleanup always checks `~/Downloads`.

### How accurate are the numbers?

- The sizes of the categories are estimates, because the app measures only a limited number of files in each folder.
- When it is done, the app says how much was freed (the Trash category) and how much was moved to the Trash, and how many items it could not remove.
- The storage bar shows three parts: what the selected categories could free, the rest of the used space, and the free space. The first is based on the estimates above.
- The size of the Trash includes both folders and individual files, but only those in your own Trash, not in the Trash of external drives.

## Space Lens: what takes the space?

Space Lens draws the actual disk usage of a folder, and you can move anything in it to the Trash. It starts from your home folder by default, but you can choose a drive or another folder. The checkbox list next to the drawing is sorted by size, and you can go back, forward and up as in a folder. What was measured is kept while the window is open, so you can leave the page and come back; the **Refresh** button measures again. A file that has several names (hard links) counts once.

- **Bubbles:** the area of a circle is proportional to the size. The 14 largest items are shown separately, and the rest are in the “Other items” bubble.
- **Sunburst chart:** shows several folder levels at once, with up to 16 items per folder.

Click a folder to go into it; click a file to select it. **Review and Remove** first lists the selected items, then moves them to the Trash; this can be undone. The measurement counts hidden files but skips symbolic links and the Photos library (so macOS does not ask for access to your photos), and the total can be smaller than the used space on the disk. The app remembers the result; click the **Refresh** button for up-to-date numbers.

## Tidying folders

**Tidy** (**⌥⌘T**) sorts the loose files of a folder into subfolders by type. It was made for Downloads but works on any folder: select it, then choose **File → Selected Folders → Tidy This Folder…**.

Files are sorted by extension only; the app does not look inside them. The names of the subfolders are the same in every language of the app:

| Subfolder | Extensions |
| --- | --- |
| Images | png, jpg, jpeg, heic, gif, webp, tiff, bmp, svg |
| Videos | mp4, mov, mkv, avi, webm, m4v |
| Audio | mp3, m4a, flac, wav, aac, ogg |
| PDFs | pdf |
| Documents | doc, docx, xls, xlsx, ppt, pptx, pages, numbers, key, csv, txt, md, rtf |
| Archives | zip, tar, gz, tgz, 7z, rar, bz2, xz |
| Installers | dmg, pkg, mpkg |
| Code | swift, py, js, ts, json, html, css, sh, rs, go |
| Other | everything else |

It does not move existing subfolders, hidden files or downloads in progress (.download, .crdownload, .part, .tmp). If the destination already has a file with the same name, the item stays where it is. You see a preview before anything is moved, and you can undo it afterwards.

## Synchronization

Synchronization is one-way: it copies new and changed files from the source folder to the target but never deletes anything from the target. It runs when you start it, or on a [schedule](#scheduled-syncs) of its own.

1. Go to Tools → Synchronization → **New Sync**.
2. Give it a name, then choose the source and the target. **Filters**, **Options** and **Schedule** are closed at first; click one to open it. Closed, it says what is set in it.
3. Save it and click **Sync Now**. You can also start it from the widget on Home.

In the background it runs `rsync -a`, which is built into macOS. A file is copied again if its size or modification time differs from the one in the target. On FAT and exFAT drives, which keep times less exactly, a difference of one second does not count.

If the source has a folder where the target has a file of the same name, the sync stops before it copies anything and names the item: making the folder would delete the file. Rename or move one of the two. A folder in the target that is a link to another place is filled there.

**Filters** decide which files are copied. A file has to meet every filter that is set.

| Filter | Effect |
| --- | --- |
| Skip | Files and folders to leave out: patterns separated by commas, at any depth. The default is `.git`. |
| Name | A [regular expression](https://developer.apple.com/documentation/foundation/nsregularexpression) to be found in the file name; upper and lower case are the same. `\.(jpg\|png)$` copies pictures only, `^2026` names that start with 2026. |
| Modified | Files changed in the last 24 hours, 7 days, 30 days or 12 months. |
| Size | Files up to 10 MB, 100 MB, 1 GB or 4 GB. |
| Tags | Files with at least one of the chosen Finder tags. A tagged folder in the source counts with everything in it. |

Folders without a matching file are not made in the target. A package, such as an app, is judged and copied as one file. A file copied earlier stays in the target when it no longer meets the filters.

**Options** decide how they are copied.

| Option | Effect |
| --- | --- |
| Copy only the contents, not the source folder itself | When on, the files go directly into the target; when off, the source folder is created in the target. |
| Keep files that are newer in the target | Does not overwrite a file that is newer in the target. |
| Also copy Finder tags | Off by default. When on, every copy gets exactly the tags of its original, even if only the tags changed. Tags changed only in the target are lost; the tags of newer files kept in the target do not change. |

A changed file overwrites the old one in the target, and this can't be undone. If you also work in the target, turn on the option to keep newer files. A file deleted from the source stays in the target, so this is good for backups but not for mirroring.

The app does not start a sync if the source is missing, the target drive is not connected, or the target is inside the source.

### Scheduled syncs

Open **Schedule** in the popup of a sync and choose **Daily**, **Weekly** or **Monthly**, with the day and the time. The card of the sync says when it runs next.

- Finder Plus has to be open. A sync missed because the app was closed or the Mac was asleep runs once at the next start or after waking.
- If the source or the target is not available at that time, for example because a drive is not connected, the sync waits and runs when it is back.
- Running a sync by hand after its time counts as that run.
- A monthly sync on day 29, 30 or 31 runs on the last day of shorter months.

A scheduled sync overwrites older copies in the target without asking, as one started by hand does.

## Tags

Finder Plus uses the tags of macOS, so a tag you add in Finder also appears here, and the other way round. The color is an exception: Finder Plus stores it separately, and it does not change in Finder.

- Create a new tag from the **Tags** header in the sidebar or on the **All Tags** page, even without selecting a file. It appears in Finder once you add it to a file or folder.
- Add or remove tags with the row of dots in the context menu or in the inspector. With several files selected, a checkmark means that all of them have the tag, and a dash means that only some do. A tag without a color is a ring. The row has the first ten tags of the **All Tags** page that are not hidden from the sidebar, and shows the name of the one under the pointer. The **All Tags** submenu below it and the inspector have all of them.
- Click a tag in the sidebar to list every file that has it. The tag opens in the selected tab, and **Back** returns to the previous folder; a tag chosen on Home gets its own tab. The app uses the Spotlight index to find the files. The colored circles of all their tags are shown next to the items, except in List and Columns.
- On a tag page you can work with files as you do in a folder. **⌘**, **⇧** or a dragged rectangle selects several items, and clicking empty space clears the selection. Dragging, copying, cutting, renaming, the context menu and the keys (arrow keys, Home, End, **Space**, **⌘A**, **⌘Y**, **⌘↓**) also work the same way. The context menu has two more commands at the end: **Show in Folder** and one that removes the tag. You can paste only into a folder listed there, because the page itself is not a folder.
- A tag page has the same five views as a folder, chosen in the bar at the top or with **⌘1**–**⌘5**; tag pages remember theirs together. In Tree, a tagged file inside an open tagged folder is shown in that folder only. List shows each item on a card with its folder, size and date; **Show** opens that folder. The bar also sorts and groups the items. In Gallery, the bar under the preview shows where the file is.
- The bar has the pane layout and the inspector too. In a split tab a tag takes the active pane and the folders stay beside it, so **F5** and **F6** copy or move files from the tag to the next pane. A tab shows one tag at a time.
- In the **Icons** view, the slider at the right end of the status bar changes the icon size, here and in folders alike.
- To tag files by dragging, drop them on a tag in the sidebar or on its page. They stay where they are. Hold them over the tag in the sidebar for a moment to open its page. Files dropped on a folder listed there go into that folder instead and do not get the tag.
- The **All Tags** page also has the tags that are hidden from the sidebar. Drag tags to reorder them here or on Home; the order is shared with the sidebar. The buttons at the top switch between **Cards**, **Compact** (only the names, for many tags) and **List**. The arrows next to them sort the page by name or color, ascending or descending; the sidebar, Home and the menus keep your own order. You can drag tags only while **Custom Order** is chosen.
- A tag stays in the list even if no file has it, as long as you created it here, gave it a color, put the tags in order or hid it from the sidebar. To remove it from the list, delete it.
- Renaming and deleting a tag affects every file that has it. Deleting removes only the tag; the files are kept.

If some files can't be changed, the tag is kept and the app shows how many items were left out.

## Workspaces

A workspace collects the materials of a project on one page: folders, files, notes and webpages. It stores only links, so nothing moves on the disk. The page has a cover, and tabs that filter its contents by type.

Create a workspace with **⌥⌘N**. Add items by dragging them in or from the Add menu. **⌃1–⌃9** switch between the first nine workspaces. When you remove an item or delete the workspace, the original files are kept. If you move a file in Finder Plus, the link follows it; if you move it elsewhere, the item disappears from the page.

## Collections

There are two types of collection: Memories organizes links to your photos, while private records store the data in the collection itself.

Create a collection with **+** next to Collections in the sidebar. Right-click it to rename it or move it to the Trash. Every collection has its own size limit, backup, search and place in the sidebar.

Drag private records to reorder them in the list, and memories to reorder them within their month.

### Memories

Drag photos, videos and folders into a collection. The files stay where they are. The collection does not follow moved files: one that was renamed or moved is shown as missing and has to be added again. The app groups by month and, for each file, uses the earlier of the dates created and modified, because after copying, often only the modification date still shows when the photo was taken. When you add a folder, the contents of its subfolders are included too, up to 5,000 items in total.

You can also set a cover, a place and a story, and filter by photos, videos and other files. **Play** steps through the items of the current filter.

### Private Vault and private records

The vault stores notes, logins, API keys, passports, ID cards, payment cards and files. Importing, or dropping files into the open vault, makes a copy; the original stays where it is, unencrypted. The master password is the same as for [password protection](#password-protection); if you have none yet, you can set it when you first open the vault.

With **Edit** you can give a record a folder, tags and an expiry date. Pictures, PDFs and small text files can be previewed in the vault, where they are decrypted only in memory. To open other formats, export an unencrypted copy first, and look after that copy yourself.

| Property | How it works |
| --- | --- |
| Encryption | Decided when you create the collection and can't be changed later. The Private Vault is always encrypted. The name and type of a collection are always visible. |
| Size limit | 64 MiB per collection, including attachments |
| Expiring | Everything that has already expired or expires within 30 days |
| Search | Titles, folders, tags and the name of the type (such as “Login”); it does not search passwords and notes |
| Automatic locking | After inactivity (5 minutes by default), when the app is hidden, on sleep, on screen lock and when you leave the page |
| Clipboard | A copied value is cleared after 30 seconds by default, or when the vault locks. Clipboard manager apps can keep a copy. |

Unsaved edits are lost when the vault locks. Switching to another app does not lock it, so you can drag files in. Press **⌃⇧⌘L** to lock it immediately. An unencrypted collection opens without a password. Its hidden fields and its backups are stored in readable form, so don't put passwords in one.

Back up two things: the vault, from its gear menu, and the recovery record, under **Settings → Protection**. On a new Mac, restore the recovery record first and unlock it with the password that belongs to it. Restore a backup into a collection of the same type.

**Restore Missing Items…** adds from a backup only what is missing; it does not overwrite existing records.

## Password protection

Protection makes an encrypted `.finderlock` copy of a file or folder. By default, the original is kept unencrypted, so the protection is complete only if you remove the original as well.

### How to use it

1. Set a long, unique master password in Settings → Protection.
2. Save the recovery record to another device, separately from the protected files.
3. Right-click the file, then choose **Advanced Operations → Password Protect…**.
4. To unlock it, open the `.finderlock` file and enter the password. The app creates an unlocked copy in the folder you choose without overwriting anything, and the encrypted file is kept. If you change the copy, protect it again.

### How does it work?

The app creates a random 256-bit master key and encrypts with it (AES-256-GCM). The password protects only this key: the lock is derived from the password and a random salt with 600,000 rounds of PBKDF2 (HMAC-SHA256). The app does not store the password anywhere.

- When you change the password, protected files don't have to be encrypted again, because the master key stays the same.
- An old recovery record still works with the old password. If the old password has become known to someone, delete the old backup too.
- After encrypting, the app verifies the finished file. Only then does it move the original to the Trash, and only if you asked for that and the file has not changed in the meantime.
- An original moved to the Trash can be read until the Trash is emptied. This is not secure erasure: backups, other copies, the targets of links and unlocked copies are not protected.
- Folders are encrypted together with their hidden files.
- The contents are hidden, but the name and approximate size of the file are visible.

**There is no recovery if you forget the password.** On another Mac or after reinstalling, you need both the recovery record (`Protection/master-key.json`, see [Where is the data stored?](#where-is-the-data-stored)) and the password that belongs to it. Setting a new master password does not open old files.

## iPhone, network and Drop Shelf

### Your iPhone

Connect the phone with a USB cable and unlock it. The app reads the contents of the phone only when you open it. If you never connect one, turn off **Settings → Features → iPhone**, and the app does not look for it. It shows photos and videos by day, and it only copies: nothing changes on the phone. You can copy several items at once and undo the copy. The destination is the Pictures folder by default.

- **Not on Mac yet:** shows what you have not copied with this app. It does not recognize pictures imported into Photos or in another way.
- **Screenshots:** every PNG, plus anything with “screenshot” in its name.
- **Convert HEIC to JPG:** when on, HEIC photos are saved in the destination as JPG, with the date taken and the GPS data. The original HEIC stays on the phone. If a picture can't be converted, it arrives as HEIC and the status line says so. It is off by default, and the app remembers your choice.

### iPhone Access

See the files of your Mac on your iPhone, without a cable and without installing anything from the App Store. It needs a master password (Settings → Protection).

**To set it up, once for each iPhone:**

1. On the Mac, turn on **Settings → iPhone Access → Browse this Mac from an iPhone**. If macOS asks whether Finder Plus may accept incoming connections, allow it.
2. Click **Send Certificate…** and send the certificate to the iPhone with AirDrop. It lets the iPhone recognize your Mac, so that the password and the files travel encrypted.
3. On the iPhone, install it under Settings → General → VPN & Device Management, then turn it on under Settings → General → About → Certificate Trust Settings.
4. Scan the code on the page with the Camera of the iPhone. In Safari, tap Share, then **Add to Home Screen**. From then on, it opens like an app, with the icon that Finder Plus has on the Mac at that time. To change it later, remove the app from the Home Screen and add it again.

**On the iPhone,** enter the master password. You see the favorites, locations and drives of the sidebar, in the same order, or only those you [chose to share](#sharing).

- It looks much like the Files app, with the folder and file icons of your Mac. Tap a title on the first page to fold up its section.
- **⋯** in a folder switches between List and Icons, sorts the folder, and shows it on the Mac. The field at the top filters the folder by name.
- Hold a file or folder to see what you can do with it without opening it: copy it, save it, or open or show it on the Mac.
- Pictures (HEIC too), movies, music, PDFs and text open on the iPhone. Enlarge a picture with two fingers or a double tap, and swipe to the next one.
- Documents open too: Word (as one column that fits the screen), Excel with all its sheets, PowerPoint, RTF, OpenDocument text, CSV tables and formatted Markdown. Links in them don't work on the iPhone. Of ZIP, TAR and 7z archives you see the list of what is inside.
- Of Pages, Numbers, Keynote and e-book files, and of movies the iPhone can't play, you see a picture. Of a text or source code file you see the first 512 KB.
- The bar below an open file has only icons: the arrows lead to the previous and the next file, the others are described here. The same actions are in words under **⋯**, except for Share.
- **Share…** (the square with an arrow) gives a file to another app, up to 200 MB. With a long file, the ring around the button shows how much has arrived; tap again when the button is filled.
- **Copy** (under **⋯**, or when you hold the file) puts a picture or the text of a text, source code, CSV or Markdown file on the clipboard of the iPhone, to paste it in another app. iOS doesn't let web apps copy other files this way; use **Share…** or **Copy to iPhone Files** for these. Large pictures are copied at up to 3000 pixels, and text files up to 512 KB.
- **Copy to iPhone Files** (the folder with an arrow) saves a copy on the iPhone. In Safari, confirm the download; it goes to the Downloads folder of the Files app and can have any size. In the app on the Home Screen, the share menu opens: choose **Save to Files** there, for files up to 200 MB.
- **Open on Mac** (the screen with an arrow) opens a document on the Mac in its usual app. **⋯ → Open on Mac with…** lists the other apps of the Mac that can open it; terminals are left out, as they could run the file. Apps, scripts, archives, disk images and web links can't be opened from the iPhone; for these there is **Show in Finder Plus on Mac** (the screen with a folder), which shows the item in a new tab.

**What is protected, and how:**

- It only reads. Nothing can be changed, moved, renamed or deleted from the iPhone.
- Hidden files, the Library and the data of Finder Plus are not shown. Items protected with a password stay locked.
- An iPhone is locked after 30 minutes without use, and after 12 hours in any case. The padlock on the iPhone locks it at once, and **Lock All** in Settings locks every iPhone. Changing the master password does the same.
- After five wrong passwords you have to wait before the next try, longer each time.
- The certificate belongs to this Mac only, and it is valid only for addresses in local networks. Its key never leaves the Mac. If you stop using iPhone Access, remove the certificate on the iPhone under Settings → General → VPN & Device Management.

The Mac has to be awake, with Finder Plus running, in the same network as the iPhone. Networks for guests, and some at work, don't let devices reach each other.

#### Sharing

**Sharing** under **Tools** in the sidebar sets which drives and folders the iPhone can see. **Settings → iPhone Access → Choose…** opens the same page. Changes apply at once, also on an iPhone that is unlocked at the moment.

- At first, everything in the sidebar is shared, also drives you connect later. The startup disk as a whole is not.
- As soon as you change a switch, only what is turned on is shared. Drives you connect later then stay private until you turn them on. **Share Everything in Sidebar** returns to the first state.
- A shared folder is shared with everything in it. A folder that is in a shared one shows **Included in “…”**, and its switch can't be changed. To share only Documents, for example, turn off your home folder and turn on Documents.
- **Add Folder…** shares a folder that isn't in the sidebar. You can also drop folders on the page. They are listed under **Other Folders**, where **✕** stops sharing them.
- A shared drive stays on the list as **Not connected** while it is away. The app recognizes the drive itself, so another drive with the same name isn't shared in its place. This doesn't work for servers and for the few drives that have no identifier; these are recognized by their name.
- Hidden files, the Library and the data of Finder Plus are never shown, even if you share the whole startup disk.

### Network servers

**⇧⌘K** connects to an SMB, AFP or NFS server, with an address such as `smb://server.local/share`. An address without `smb://` in front is taken as an SMB share. **Discover Nearby Servers** looks for SMB servers advertised on the local network. The password is stored in the macOS Keychain if you ask for it. Don't put a name and password in the address: the app rejects such addresses. If an earlier version saved one, the app removes the password from it, but older backups can still contain it, so it is best to change that password on the server. Removing a saved server also removes its password from the Keychain. Disconnect a server with the **⏏** button in its row. The feature is in beta and can be hidden in **Settings → Features**.

### Drop Shelf

The Drop Shelf is a temporary place for files. **⌥Space** opens it at the top of the screen from any application. On a Mac with a notch it comes out of the notch, and with **Settings → Features → Open Drop Shelf at the notch** on, moving the mouse or dragging files there opens it too; it then closes when the mouse leaves it. It only remembers the files you drop on it, without moving them, and you can drag them on to anywhere. If you drop a file on one of the shelf's pinned folders, the app does move it, or copies it if you hold **⌥**; you can undo this from the shelf.

On the Drop Shelf in the sidebar, click a file to copy it to the clipboard, or click the area next to the files to copy all of them.

**Drop Area** under **Tools** in the sidebar shows the same files on a page of its own, in a tab. Drop files anywhere on the page, choose them with **Choose…**, or drop them on the row in the sidebar, which shows how many files are held. Drag a file from the list to use it, double-click it to open it, or click **Copy All** to copy all of them to the clipboard. **Remove** and **Clear** only take files off the list; the files themselves stay. A file that was moved or deleted in the meantime is marked **No longer there**.

## Previews and sharing

**Space** opens Peek, and **⌘Y** opens the Quick Look of macOS. In both, ← and → move to the previous and the next file, and so do ↑ and ↓; in Icons these move by a row. The selection follows. In Columns you move through the files of the same column. If you select another file in the window while Quick Look is open, it shows that one. In Settings you can choose to have Space open Quick Look as well.

Peek also shows the details of the file. From there you can share it, open it with another application or add it to a workspace.

Only the first 512 KB of a text file is shown. The app displays pictures, PDFs, audio, video and text itself and uses the macOS viewer for everything else.

`.md` files open in a built-in editor with Preview, Edit and Split modes. The editor opens files of up to 8 MB. A checkbox you tick in the preview is saved immediately. **Save** writes edited text to the file, but the app also saves by itself when you leave the page or quit. Saving keeps the file's tags, creation date and permissions. If another app changed the file while you were editing it, Save asks which version to keep; when you leave the page or quit, your edits go into a copy beside the file instead, and nothing is written over. If you don't want to keep the changes, choose **Revert** before leaving. **On This Page** lists the headings; click one to jump to it. Pictures from the internet are blocked until you load them one by one.

**Share** is the standard macOS share menu and passes on the whole selection together. It is in the header, the **File** menu, Peek and the context menus, and it is not available when nothing is selected or open in a preview. The **AirDrop** button next to it sends the same files directly with AirDrop.

### AirDrop

**Go → AirDrop** (**⇧⌘R**) opens the AirDrop page. So do **AirDrop** in the sidebar, and the AirDrop button in the header while nothing is selected.

- **To send:** drop files and folders on the page, or click **Choose…**. They are listed under **Ready to Send**, and you can add more from other folders. **Send…** opens the macOS window where you pick the device. Once they are sent, they leave the list; if you cancel, they stay. The files themselves stay where they are.
- **Received** shows the last 20 items in Downloads that came with AirDrop, the latest first. Double-click one to open it, or show it in its folder.
- **AirDrop Settings** opens System Settings, where you choose who can send files to this Mac.
- **Finder's AirDrop** opens the AirDrop window of Finder, which shows the devices nearby. macOS doesn't give other apps that list, so the page can't show it.

If you prefer Finder's window, choose **Built-in** under AirDrop in **Settings → Window & Tabs**. The button and the menu then open that one.

## Developer tools

### Terminal, editor and scripts

**⌥⇧⌘T** opens the current folder in the terminal app you chose, and **⌥⇧⌘E** opens it in the editor. If a folder is selected, they use that one. **Copy Path** in the context menu copies the path of the selected items, or in the empty space that of the current folder.

Opening a `.sh`, `.bash`, `.zsh` or `.command` file **runs** the script in its own folder, with the interpreter given in its first line (`#!`). If you only want to look at it, choose **Advanced Operations → Edit Script** in the context menu. If scripts should always open in the editor, turn off **Run scripts when opened** in Settings; you can then run them with **Advanced Operations → Run in Terminal** in the context menu. The app asks before running a script downloaded from the internet.

### Git

The **Git** menu in the menu bar works with the repository of the open folder, also when you are in one of its subfolders. Its first line shows the repository and the branch. Outside a repository the commands are dimmed.

- **Commit…** lists the changed files of the whole repository and saves them as a commit. Files that Git ignores are not listed.
- The message is already filled in, such as "Update README.md", "Add 2 files" or "Update 3 files". It is in English, as is usual for commits. Press **Return** to keep it, or type your own; **⌥Return** starts a new line.
- If you staged some changes with another tool, only those are committed, unless you tick **Include changes that are not staged**.
- **Commit and Push** also sends the commit to the server.
- **Push** sends your commits. A branch that isn't on the server yet is added there. The app never overwrites newer commits on the server; it asks you to pull first.
- **Pull** gets the new commits and merges them into your branch, or rebases if Git is set up that way. If both sides changed the same lines, everything stays as it was and the app names the files. Resolve such a conflict in an editor or in Terminal.
- **Cancel** in the message at the bottom stops a push or a pull.

Git can run programs that come with a repository, so the app asks once for each repository before it uses Git there. Allow it only if you trust where the folder came from.

The app uses the Git installed on your Mac, with its settings and sign-in. It can't ask for a password: if the server needs one, sign in once in Terminal. **⌘Z** doesn't undo a commit, a push or a pull.

### Installed packages

**Installed** under Tools shows your Homebrew, npm, pip, Cargo and Go packages in one list. Commands for removing and cleaning up are only copied to the clipboard; the app never runs them.

- **Came with others:** a Homebrew package that another one required.
- **Two of the same:** several versions of the same package are installed.
- **Not run lately:** the folder of the package was modified more than 180 days ago. This is the time of installation or update, not of actual use.
- The app does not measure the size of pip packages; they show 0.
- **Save List…** saves the list to a file.

### AI Agents

This page calculates token usage from the local logs of Claude Code and Codex, and lists the local servers running on your Mac and the projects set up for agents.

- The number of tokens is for information only. Each reply counts once, on the day it was given, even when it is in several logs, as with subagents and resumed sessions.
- The cost is a rough estimate: a flat $4.20 per million tokens, regardless of the model.
- A folder counts as a project if it contains `CLAUDE.md`, `AGENTS.md`, `.mcp.json` or a similar configuration file. The app looks two levels deep in your home folder; you can add others manually.
- Stopping a server asks for confirmation. Before stopping it, the app checks that the same process is still listening on the port.

### About This Mac

Shows the model, chip, memory, macOS version, uptime, battery health, disk, displays and security settings (FileVault, SIP and the firewall) of your Mac. It only reads and changes nothing.

## Settings and data

Settings (**⌘,**) has eight pages: General, Appearance, Window & Tabs, Features, Protection, iPhone Access, Shortcuts and Support.

| Setting | Where? | Note |
| --- | --- | --- |
| Language | General | 10 languages; the window changes immediately, the menu bar after you restart the app |
| Terminal and Editor | General | You can choose only from installed applications. Terminals: Terminal, iTerm, Warp and Ghostty. Editors: Visual Studio Code, Cursor, Zed, Xcode, Sublime Text, Nova, BBEdit, Antigravity, Claude and ChatGPT |
| Run scripts when opened | General | On by default; when off, scripts open in the editor |
| Downloads folder | General | Affects tidying and the widget, but not Free Up Space |
| Sync through iCloud Drive | General | Off by default; see [Sync between your Macs](#sync-between-your-macs) |
| Reset to defaults | General | Also turns sync off. Favorites, tags, network servers, workspaces, collections, notes, syncs and what you chose under [Sharing](#sharing) are kept |
| Theme and accent color | Appearance | A dark or light theme, or one that follows the system; the system color (default), a preset or a custom color |
| Folder icons | Appearance | Liquid Glass (default) or Traditional Finder |
| App icon | Appearance | Seven versions: Finder Plus, Glass Folder, Midnight, Sunset, Emerald, Files Light and Files Dark |
| Window background | Appearance | Default, dark or light, separately for the dark and the light theme |
| Icon size and Space between icons | Appearance | 7 steps each |
| File previews | Appearance | In icon view, filled or as Finder draws them; also under **File Previews** in the View menu |
| Item backgrounds | Appearance | A card with a border behind each item in icon view |
| Info button and type labels | Appearance | In icon view, the “i” button on folders, which opens the inspector, and the type label on files (such as TXT) |
| Folder sizes | Appearance | Measures the folders on screen. When off, only their items are counted, which is faster on slow and network drives; Get Info and Space Lens still measure |
| Restoring tabs and the folder at startup | Window & Tabs |  |
| Show Inspector by default | Window & Tabs |  |
| Quick Preview | Window & Tabs | Whether Space opens Peek or the Quick Look of macOS |
| Get Info | Window & Tabs | In the window of Finder Plus or of Finder |
| AirDrop | Window & Tabs | Custom is the AirDrop page of Finder Plus, Built-in the AirDrop window of Finder |
| Drop Shelf in sidebar | Window & Tabs |  |
| New windows show | Window & Tabs | Home, the Computer drives page, Desktop, Documents, Downloads or a folder you choose. At launch, the last folder comes first if you chose to open it; restored tabs stay beside the page |
| New tabs show | Window & Tabs | A duplicate of the active pane or the Computer drives page |
| New panes show | Window & Tabs | What the added panes show when you split a tab |
| Tab bar position and Tab style | Window & Tabs | At the top or in the sidebar; tabs at the top have a Liquid Glass, Finder or Legacy (macOS Sequoia) style |
| Workspaces, Collections, Favorites, Network | Features | When off, they disappear from the sidebar and the menus; saved items are kept |
| iPhone | Features | Looks for a connected iPhone and shows it in the sidebar |
| AirDrop | Features | Shows AirDrop in the sidebar. When off, it is still in the header and the menus |
| Open Drop Shelf at the notch | Features | On a Mac with a notch: moving the mouse or dragging files to the notch opens the shelf. Off by default |
| Browse this Mac from an iPhone | iPhone Access | Off by default; see [iPhone Access](#iphone-access) |
| Shared drives and folders | iPhone Access | Opens the [Sharing](#sharing) page |

### Sync between your Macs

The switch **Settings → General → Sync through iCloud Drive** keeps your Macs in the same state. You have to turn it on separately on each Mac, and iCloud Drive must be on.

| Shared | Kept separately on each Mac |
| --- | --- |
| Favorites and their order, tag settings (colors, hidden tags, order, tags created or deleted in the app), workspaces with their notes and webpages, saved layouts, pinned folders | Open tabs, recent items, collections, protected items and passwords, the tags on your files |
| Every setting on the Appearance page | Network servers, folder syncs, chosen applications, language, window settings, iPhone Access |
| Home: widgets, Quick Note, countdown, clocks, weather city, built-in backdrop | Your own backdrop picture |

- **Turning it on on the second Mac:** if there are already settings in iCloud, the app asks first. The appearance and Home are taken from there, and the favorites, tags, workspaces and layouts of both Macs are kept. If a tag has a color in both places, the one in iCloud stays. Two different Quick Notes are joined together.
- **Conflicts:** if you change the same setting or workspace on two Macs, the later change is kept. An item deleted on one Mac also disappears from the others.
- **Tags:** renaming or deleting a tag changes only the files of that Mac. On the other Macs the tag leaves the lists, and it appears again once you open a folder there with a file that still has it.
- **Folders:** only the link is shared, not the files. Locations inside your home folder also work with a different user name; others work where the folder exists in the same place.
- **The file:** `Finder Plus Sync.json` in the `Finder Plus` folder of iCloud Drive. It is readable text, so don't write passwords in workspace notes or in the Quick Note. The folder shows the app icon chosen in Settings, like the folders of Apple's apps. If you delete the file while sync is on, the app writes it again; a file it can't read is never overwritten.
- **Requirements:** sync needs only iCloud Drive, not a developer account or a server. The file is protected only by your Apple Account.

### Where is the data stored?

Everything is in the folder `~/Library/Application Support/Finder Plus`.

| File | Contents |
| --- | --- |
| store.json | Settings, workspaces, favorites, folder notes, tag colors, syncs |
| store.before-sync.json | Your settings from before iCloud sync was turned on |
| cloud-sync.json | What this Mac last shared |
| trash-origins.json | The original locations of items moved to the Trash |
| Protection/master-key.json | The encrypted master key, that is, the recovery record |
| Protection/collections.fpvault | The Private Vault |
| Collections/ | The other record collections |
| iPhone Access/authority.json | The certificate that iPhones recognize this Mac by, and its key. Don't give it to anyone. If you delete it, every iPhone has to be set up again |

If store.json is damaged, the app sets it aside as `store.corrupt-…` and starts with the default settings. For a backup, it is best to save the whole folder. Settings from an early version, in `Files/store.json`, are taken over automatically.

## Keyboard shortcuts

The file shortcuts act on the selected items; while you are typing text, ⌘C, ⌘V and ⌘Z apply to the text.

| Action | Keys |
| --- | --- |
| Search | ⌘F |
| Filter the open folder | ⌘K |
| Go to Folder | ⌘L |
| Back, forward, enclosing folder | ⌘\[ , ⌘\] , ⌘↑ |
| Home, Computer page | ⇧⌘H, ⇧⌘C |
| AirDrop | ⇧⌘R |
| New window, new tab | ⌘N, ⌘T |
| New folder, new folder with selection | ⇧⌘N, ⌃⌘N |
| New workspace, switch workspace | ⌥⌘N, ⌃1–⌃9 |
| Move the selection, extend it | arrow keys, ⇧ + arrow key |
| First, last item | Home, End |
| Select an item by name | type the name |
| Open, Peek, Quick Look | ⌘O or ⌘↓, Space, ⌘Y |
| Get Info | ⌘I |
| Rename | Return |
| Duplicate, make alias | ⇧⌘D, ⌃⌘A |
| Move to Trash or put back | ⌘⌫ |
| Empty Trash | ⇧⌘⌫ |
| Undo, redo | ⌘Z, ⇧⌘Z |
| History | ⌥⌘Z |
| Add to Favorites | ⇧⌘L |
| Panes, swap, switch | ⌘D, ⌘U, Tab |
| Copy, move to the other pane | F5, F6 |
| Compare folders | ⌃⌘C |
| Views | ⌘1–⌘5 |
| Sidebar, inspector | ⌥⌘S, ⇧⌘P |
| Hidden files, refresh | ⇧⌘. , ⌘R |
| Tidy, Free Up Space | ⌥⌘T, ⌥⌘K |
| Terminal, editor | ⌥⇧⌘T, ⌥⇧⌘E |
| Connect to Server | ⇧⌘K |
| Drop Shelf, from any application | ⌥Space |
| Lock the vault | ⌃⇧⌘L |
| Settings | ⌘, |

## Troubleshooting and frequently asked questions

Most surprising results are caused by a missing permission, the Spotlight index or an intentional limit.

| Symptom | Cause | Solution |
| --- | --- | --- |
| The Trash is empty, or a file in it can't be found | No Full Disk Access | Grant it in System Settings, then restart the app |
| A file exists, but searching All files doesn't find it | Spotlight has not indexed the location | Open the folder and search in the current folder |
| The Screenshots quick filter doesn't find a picture | The picture was renamed and has also lost its macOS mark | Search for the file name or use the Images quick filter |
| Two files that look identical are not in the intersection | Their names, subfolders or contents differ | Compare their SHA-256 values in the Get Info window |
| The free space did not grow after deleting | The items are in the Trash | Empty the Trash |
| The Trash does not appear in Free Up Space | The app can't read the Trash, or the Trash is empty | Grant Full Disk Access, then restart the app |
| After a sync, a deleted file is still in the target | A sync never deletes from the target | Delete it manually |
| A script ran when it was opened | This is what opening a script does by default | Turn off Run scripts when opened, or use Edit Script |
| The iPhone can't reach the Mac | The Mac is asleep, Finder Plus isn't running, or they are in different networks | Wake the Mac and check the Wi-Fi of both. If the name doesn't work, use the address with numbers under **Settings → iPhone Access** |
| Safari says the connection is not private | The certificate isn't installed on the iPhone, or isn't turned on | Do steps 2 and 3 of [iPhone Access](#iphone-access) |
| A RAR file can't be extracted | The format is not supported | Use a separate extraction tool |

**Can I lose files because of Free Up Space?** Everything except the Trash category can be brought back until you empty the Trash. Before you empty it, check the Installers category, because it is selected in advance.

**What happens if I cancel a large copy halfway?** Items that were copied completely are kept, and you can undo this part too. The app removes the half-copied item from the destination; the original is not touched.

**Can other apps see my notes, workspaces and favorites?** Finder does not show them, because they are in Finder Plus's own file. Tags, however, are shared.

**Will I lose my files if I delete the app?** No, because your files are in their own places. To open the Private Vault and `.finderlock` files, however, you need the app, the recovery record and the password.

## Tests

This section is for developers. Run everything with `./Scripts/test_all.sh`, or one of these:

| Script | What does it test? |
| --- | --- |
| `./Scripts/test_protection.sh` | Password changes, backup and restore, encrypting and unlocking archives, and rejecting tampered ones |
| `./Scripts/test_core.sh` | Saving workspaces and the theme, sidebar order, Finder tag groups and colors, switching and closing tabs, loading previews, bookmarks, and cancelling a search |
| `./Scripts/test_file_tools.sh` | Batch rename, image conversion and file size |
| `./Scripts/test_file_operations.sh` | Clipboard, merging, undo and redo, Trash, archives, locks and permissions |
| `./Scripts/test_browsing.sh` | Sorting, file kinds, folder listings and refreshes, folder sizes, location names, icon sizes, Markdown blocks, memories and the translation files |
| `./Scripts/test_unit.sh` | File operations, saved settings and window state, scanners and formatting, window actions and search, iPhone Access |

`test_unit.sh` can also run a single suite: add `Operations`, `State`, `Tools`, `Feature` or `Phone`. A line starting with `KNOWN` is a confirmed bug that is still open.
