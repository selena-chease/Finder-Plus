# Changes

## iPhone Access, 2 January 2027

- Browse the files of your Mac on your iPhone, in Safari or as an app on its Home Screen. Turn it on in **Settings → iPhone Access**, which also leads you through the setup. It is off by default and needs the master password.
- Pictures, movies, music, PDFs, Word, Excel, PowerPoint, OpenDocument and RTF documents, CSV tables, Markdown, source code and the contents of archives open on the iPhone. Of Pages, Numbers and Keynote documents you see the first page.
- It looks much like the Files app and has the folder and file icons of your Mac. Hold a file or folder to see what you can do with it.
- **Copy** puts a picture or text on the clipboard of the iPhone, **Copy to iPhone Files** saves a file on the iPhone, and **Share…** gives it to another app.
- **Open on Mac** opens a document on the Mac, **Open on Mac with…** does so in the app you choose, and **Show in Finder Plus on Mac** shows it in a new tab.
- On the Home Screen it has the icon you chose for Finder Plus on the Mac.
- **Tools → Sharing** sets which drives and folders the iPhone can see. Until you change something there, everything in the sidebar is shared, other than the startup disk as a whole.
- It opens quickly: the whole web app arrives in one piece, the password page doesn't wait for the Mac, and a drive or server that doesn't answer doesn't hold up the rest. While iPhone Access is on, macOS no longer slows down Finder Plus in the background.
- It only reads: nothing can be changed, moved or deleted from the iPhone. Hidden files and the Library are not shown.
- The iPhone and the Mac talk to each other directly and encrypted, in the same network. An iPhone is locked after 30 minutes without use, and **Lock All** locks every iPhone at once.

## Git menu, 1 January 2027

- The new **Git** menu in the menu bar works with the repository of the open folder: **Commit…**, **Push** and **Pull**. Its first line shows the repository and the branch; outside a repository the commands are dimmed.
- **Commit…** lists the changed files and already has a message, such as "Update 3 files". Press **Return** to keep it, or type your own. **Commit and Push** does both.
- If a pull can't combine your commits with those on the server, everything stays as it was, and the app names the files.
- The app asks once for each repository before it uses Git there.

## Version 2.0, 1 January 2027

Faster folders:

- A folder you have already opened shows its items at once when you go back to it, switch to it or open it in a new tab. The app reads the folder again in the background and adds what has changed.
- Large folders open about twice as fast the first time: 10,000 items took about 0.5 seconds and now take about 0.2. Sorting 10,000 items takes about a seventh of the time it did.
- While a folder is being read, the status bar says **Loading…** instead of "0 items".

New look, based on Apple's Liquid Glass:

- On macOS 26 and later, the button groups of the toolbar, the search field, the selected tab, short messages and Peek are made of glass. On macOS 15 they have the same shape in a plain color.
- A little of the desktop shines through the toolbar, the sidebar, the tab bar and the status bar. Your files stay on a plain background, so names and pictures are as easy to read as before.
- With **Reduce transparency** or **Increase contrast** turned on in System Settings, these bars have a solid color.

Smoother switching:

- The contents of a folder slide in a little from the right when you go deeper or forward, and from the left when you go back. Tabs do the same in the direction of the tab you choose. Views and pages fade in.
- The mark of the selected tab and of the selected view slides to its new place.
- None of this makes you wait: you can click and type right away. With **Reduce motion** turned on, nothing slides or fades in when you switch.

## Tags in the context menu, 2 January 2027

- The dots are larger and closer together, so the row has the first ten tags instead of seven.
- The name of the tag under the pointer is shown below the dots.
- New submenu: **All Tags** lists every tag by name, also those hidden from the sidebar, and can remove all tags of the selected items.

## System color, 2 January 2027

- **Settings → Appearance → Accent color** starts with the system color, which follows the accent color chosen in **System Settings**. It is the default for new installations and after a reset. A color you already use stays.

## Drop Area page, 1 January 2027

- New page: **Drop Area**, under **Tools** in the sidebar. It opens in a tab and shows the files held on the **Drop Shelf** in a list with room for many. Drop files anywhere on the page or choose them, then drag them where you need them, or copy them all at once.
- Files dropped on **Drop Area** in the sidebar are held too. The row shows how many there are.
- A held file that was moved or deleted in the meantime is dimmed and marked **No longer there**.

## New windows, tabs and panes in Settings, 1 January 2027

- **New windows show**, **New tabs show** and **New panes show** are now below each other in a section of their own, **Settings → Window & Tabs → New windows, tabs & panes**. Until now they were in three different sections.

## Selecting, dragging and the title bar, 1 January 2027

- Files dragged across the sidebar only mark the row they are over. Until now a row they had passed could stay marked, open its folder later, and open it again whenever the sidebar was shown.
- **⇧**-click also makes a selected range shorter, in icons, list, columns and gallery, as it already did in the tree. What was added with **⌘** stays selected.
- A double click on the title bar fills the screen, or does what is chosen under **System Settings → Desktop & Dock**.
- **View → Show Preview** is dimmed on Home and in the tools, where there is no inspector.
- The small buttons for removing a tag, for the month in the calendar widget and for opening a folder in the tree are easier to hit. The calendar's have a tooltip.
- A file that another app adds to a folder just as you open it always shows. Until now it could stay missing until the folder changed again.

## Pages and search in tabs, 1 January 2027

- Every page except **Home** now opens in a tab: Free Up Space, Space Lens, Synchronization, History, AirDrop, workspaces, collections, All Tags, Markdown files and the rest. The tab bar stays in place, and the tab shows the name and icon of the page.
- A search is in a tab too, named after what you are looking for. Switch to another tab and back, and the search is still there, with its scope and filter.
- A page or a search opens in the selected tab, like a folder. **Back** returns to what was there before. Cards on Home open a page in a tab of its own.
- Tabs with a page can be pinned, colored, renamed, duplicated and reordered like any other, and they are restored the next time the app starts. Searches are not saved: such a tab opens with its folder.

## AirDrop page, 1 January 2027

- AirDrop has a page of its own. Drop files on it or choose them, from as many folders as you like, then click **Send…**; macOS asks for the device. Below are the files you received with AirDrop. Open it with **Go → AirDrop** (**⇧⌘R**, as in Finder), or with the AirDrop button in the header while nothing is selected.
- **Settings → Window & Tabs → AirDrop** chooses between **Custom**, the new page, and **Built-in**, Finder's AirDrop window, which opened until now. Custom is the default.
- With files selected, the AirDrop button still sends them right away.
- AirDrop is in the sidebar too, under **Locations**. Click it to open AirDrop, or drop files on it to put them on the page. **Settings → Features → AirDrop** shows or hides it.

## Right-clicking an item, 1 January 2027

- A right-click changes the selection as it does in Finder. In **Icons** and **Gallery**, and on the drives of the Computer page, it selects the item. Until now the item was not marked, and other files could stay selected.
- In **List** and **Columns** the selection stays as it is, and the item you right-clicked gets an outline while its menu is open, as it already did in **Tree**.
- The search results do the same: cards are selected, rows get an outline.

## History, 1 January 2027

- New page: **History** lists the last 50 file operations of the window, newest first, with the time and the files. Open it with **Edit → Show History**, **⌥⌘Z** or from **Tools** in the sidebar.
- Click an operation to see each file: where it was, where it went, and whether it is still there. **Show in Folder** takes you to it.
- **Undo** and **Redo** work up to any operation in the list. Undoing an older one also undoes everything after it, and the button says how many steps that is. If one of them can't be undone, it stops there and says why.
- Undone operations stay in the list, marked **Undone**, until you do something new.

## Filter in the search field, 1 January 2027

- The search field can filter the open folder instead of searching. **⌘K** or the button at the start of the field switches to the filter, **⌘F** or the same button back to search, and the text you typed comes along. Search stays the default.
- The filter leaves the items with the text in their name, in the folder's own view and order. Neither capitalization nor accents matter. The status bar says how many are left.
- **Return** or **↓** goes to the files, and **Esc** shows all of them again. Opening another folder ends the filter.
- **⌘K** no longer opens search; that is **⌘F** now.

## Search, 1 January 2027

- **Show in Folder** in the search results selects the file or folder and scrolls to it, in every view. Until now a long folder stayed at the top, and often nothing was selected.
- The same goes for showing an item in its folder from Space Lens, the favorites in the sidebar, workspaces, Memories and password protection.
- A file or folder in the search results can be copied: with **Copy** in its context menu, or with **⌘C** once it is selected, also while the keyboard is in the search field. Text selected in the field is still copied as text.

## The Finder Plus menu, 1 January 2027

- **Empty Trash…** moved from the **File** menu to the **Finder Plus** menu, where Finder has it. **Free Up Space** is next to it, and still in **Go** too.

## Add to, 1 January 2027

- **Rename** is between **Cut** and **Duplicate** in the context menus of files and folders, also for several items.
- New Quick Action for pictures: **Rotate Right**.
- **Quick Actions** is right above **Add to** in all three context menus. In the empty space it is for the folder you are in.
- **Copy Path** comes right after **Show Info** in all three context menus. In the empty space it copies the path of the folder you are in.
- The context menus of files, folders and the empty space have the same submenu, **Add to**, with **Collections**, **Workspace**, **Favorites** and **Pinned**. A tick shows what is there already; choosing it again removes it. Only folders can be pinned to Home.

## The context menu of files, 1 January 2027

- The context menu of a file is in a new order, in the same groups as that of a folder, with **Make Alias**, **Share** and the row of tags. New submenu: **Convert**, with **Convert Images…** and **Reduce File Size…**.
- **Advanced Operations** now also holds **Extract**, **Show Archive Contents…**, **Edit Script** and unlocking.

## The context menu of folders, 1 January 2027

- The context menu of a folder is shorter and in a new order, in groups. **Make Alias**, **Paste** (into that folder), **Share**, **Open in Terminal**, **Open in Editor** and **Open in Finder** are now in it directly.
- Tags are a row of colored dots, as in Finder: the first seven of the **All Tags** page. A click adds or removes one. The inspector has all of them.
- New: **Customize Folder…** puts an emoji or a symbol on the folder, which Finder shows too. Needs macOS 26 or later.
- New submenu **File → Selected Folders** with what the context menu no longer has: **Flat Copy**, **Set Operations** and **Tidy This Folder…**.

## The menu of the empty space, 1 January 2027

- The context menu of a folder's empty space is in a new order, in groups. New in it are **View**, **Sorting**, **Grouping** and **Panels**, with the choices of the toolbar, and **Open in Finder**, which opens the folder in Finder.
- **View → Layout** in the menu bar has **Save Current Layout…** and **Saved Layouts** too.

## Open in, 1 January 2027

- The context menu of a folder has a new submenu, **Open in**, with **New Window**, **New Tab** and **New Panel**. It replaces **Open in New Tab** and **Open in New Panel**. **New Window** opens the folder in a window of its own.

## Arrow keys in Peek and Quick Look, 31 December 2026

- **↑** and **↓** work in Peek and Quick Look too. They go to the previous and the next file, and in **Icons** a row up or down. In a text or PDF you clicked in Peek they still scroll.
- In **Columns** the arrow keys did nothing in the preview of a file in a deeper column. They now move through that column.
- While Quick Look is open it shows the file you select in the window, with the keyboard or a click. Until now it stayed on the first one.

## Schedules and filters for synchronization, 31 December 2026

- A sync can run by itself **daily**, **weekly** or **monthly**, at the time you choose, while Finder Plus is open. A missed one runs at the next start, or as soon as its drive is connected. Its card says when it runs next.
- A sync can copy only some of the files: by **name** (a regular expression), **tags**, the time they were **modified** and their **size**. A file has to meet every filter that is set. A tagged folder counts with everything in it, and a package such as an app is judged and copied as one file.
- **Filters**, **Options** and **Schedule** in the popup of a sync are closed at first and open with a click. Closed, they say what is set in them. **Skip** is now among the filters.
- A sync says so when no file matches its filters. When a tag is renamed in Finder Plus, the filters follow.

## Drop Shelf comes out of the notch, 31 December 2026

- On a Mac with a notch the **Drop Shelf** grows out of the notch when it opens and goes back into it when it closes. With **Reduce Motion** on, and on screens without a notch, it appears at once as before.
- New switch: **Settings → Features → Open Drop Shelf at the notch**. The shelf opens when you move the mouse or drag files to the notch, and closes when the mouse leaves it. Off by default.
- The shelf is only as high as what is in it, without the empty space at the bottom.

## What a new window shows, 31 December 2026

- New setting: **Settings → Window & Tabs → New windows show**. A new window can open with Home, the Computer drives page, Desktop, Documents, Downloads or a folder you choose. Home stays the default.
- Restored tabs keep their folders: the page opens in a tab of its own beside them, or in the one that shows it already.
- **Open last folder on launch** comes first when it is on, and now applies only to the first window after the app starts. Further windows open with the page chosen here.

## The size of the window is remembered, 31 December 2026

- A new window opens at the size of the window used last, also after the app is restarted. Until now **New Window** always used the original size, and the next start then used that one too. Full screen doesn't count as a size.

## Cards in every list, 31 December 2026

- **List** shows each item on a card of its own, in folders, on the Computer page and on tag pages. Search results and the list of **All Tags** have the same cards.
- The line under the name says what matters there: the number of items and size of a folder, the kind of a file with the dimensions of a picture, the length of a recording or the version of an app, and the space on a drive. On tag pages and in search results it is the folder the item is in, with **Show**, which opens that folder.
- List has no columns any more. Sort it from the bar at the top; **Tree** keeps its columns.

## Panes and the inspector on tag pages, 31 December 2026

- The bar at the top has the **pane layout** and the **inspector** on tag pages too, as do **⌘D** and **⇧⌘P**.
- In a split tab a tag takes the active pane, as the Computer page does, and the folders stay beside it. Files can be copied or moved from the tag to the next pane with **F5** and **F6**. A tab shows one tag at a time.
- Swap Panes, saved layouts and restored tabs keep the tag in its pane.
- **Open in New Panel** on a tag page opens the folder beside the tag instead of in its place.

## Less work at startup and in folders, 31 December 2026

- New switch: **Settings → Appearance → Folder sizes**. When off, folders show only how many items they have, and nothing is looked through for its size: not in the lists and icons, the inspector or the total of a workspace. Get Info and Space Lens still measure. On by default.
- New switch: **Settings → Features → iPhone**. When off, the app doesn't look for a connected iPhone. On by default.
- Folder sizes are no longer measured for a folder you have left, so those of the folder you open don't wait behind them.
- A chosen app icon is drawn once at startup instead of four times, and written to the app only when it isn't there yet.
- The shared folders of a connected server are read when its row in the sidebar is opened, not at startup.
- Finder's tag list is read once at startup instead of twice, and items are sorted into dates only while grouped by Date Created.

## Larger list, and previews in Columns, 31 December 2026

- **List** has higher rows with a thumbnail of each file, in folders, on the Computer page and on tag pages. **Tree** keeps its low rows.
- **Columns** shows a preview of the selected file on the right. With the inspector open the file is previewed there only.
- The columns can be made wider or narrower by dragging the line after them, from 140 to 600 points. The app remembers the widths; a double-click restores the usual one.
- In List and Tree, the rows start at the edge, without the line that stood before the first column while sorted by name.
- Tag dots are about 20% larger in Icons, List and Tree.
- Fixed: the app could quit when the view was changed while the columns of List or Tree were still moving.

## Wider tabs, 31 December 2026

- With many tabs open, **Finder** and **Legacy** tabs shrink to 120 points instead of 96 before they start to scroll, so more of each title fits.

## Wider inspector, and the Mac in it, 31 December 2026

- Drag the left edge of the **inspector** to set its width, from 240 to 560 points. The app remembers it, and a double-click on the edge restores the original width. In a narrow window the files keep their room.
- On the Computer page with nothing selected, the inspector shows the Mac instead of only an icon: how full each drive is, the chip, the memory and how much is in use, the battery, the uptime, the displays and the model, with a button to **About This Mac**.

## Finder Dark icon, 31 December 2026

- The **Finder Dark** app icon has the colors of Finder's own dark icon: a dark left half with a blue eye, a bright blue right half with a black one, and a smile that changes color between them.

## The same views everywhere, 31 December 2026

- Tag pages have the five views of folders and of the Computer page: Icons, List, Tree, Columns and Gallery. They are chosen in the bar at the top, with sorting and grouping beside them, or with ⌘1 to ⌘5. All Tags is unchanged.
- This replaces the switcher and the sort menu on the page itself. The Cards view and the list with large rows are gone; a page that used them opens in Icons or List.
- In Tree, a tagged file inside an open tagged folder is shown in that folder only.
- Gallery keeps the bar with the location and the buttons on tag pages.

## Columns on tag pages, 31 December 2026

- In the **List** of a tag page, a click on a column title sorts by it and another click reverses the order, as in the list of a folder.
- A right-click on the header shows and hides columns, and dragging a title moves it: location, kind, date modified, created, last opened and added, size, version, comments and tags. Tag pages keep a choice of their own.
- The sort menu of a tag page offers the same properties, including the location.
- The view is now the same list as in folders, so dates and folder sizes are written as they are there.
- In List and Tree, the tag dots line up at the end of the name column instead of following each name.

## Free Up Space cards, 30 December 2026

- The cards are at least 332 points wide instead of 250, so “Safe to clear” stays on one line in every language.

## Folder icons as in Finder, 30 December 2026

- With **Traditional Finder** folder icons, a folder that holds something now shows the sheet of paper Finder gives it, and an empty one doesn't. Before, every folder looked empty.
- The folders apps have in iCloud Drive, such as Pages and Numbers, carry the app's icon.
- An icon follows its folder when it is filled or emptied, at the next refresh of the list. Folders with an icon of their own look as before.

## Sizes in icon view, 30 December 2026

- Under an icon, and on the front of a glass folder, the size of a file or folder always has three digits: 1.23 GB, 12.3 GB, 123 GB. Below 1 KB it is the number of bytes.
- The “≥” of a folder that was not counted to the end is no longer shown there. The other views and the preview pane keep it.

## Narrower window, 30 December 2026

- The window can be made 720 points wide instead of 1080, so it fits on half of a MacBook screen.
- At that width the header's search field gets shorter (130 points instead of 190) once the buttons are already in menus.
- The four pages that needed more width keep their arrangement for as long as it fits, and change below that:
  - **Installed** lists a package on two lines, with the tool, the reason and the date under the name. Its filters wrap, and the search field and buttons go below the title. It needs 362 points instead of 829.
  - **Space Lens** shows the chart above the list; the two scroll together between the bars at the top and bottom. 374 points instead of 713.
  - **All Tags** puts the filter and New Tag below the title. 380 points instead of 550.
  - **AI Agents** puts the usage above the local servers. Under 300 points instead of 510.
- The buttons beside the title of Free Up Space, Tidy, Synchronization, Installed and AI Agents go below it when there is no room beside it.
- A page that still needs more width than the window leaves it scrolls sideways. Before, such a page pushed the header and the sidebar out of the window; Installed did so with the sidebar at its widest, and now shows its two-line rows there instead.
- Checked in a test build against the build before: at 1080 and 1400 points wide, and with 779 points for the page, the four pages and the three others with a title are the same pixel for pixel, apart from the free space that changed between the two runs. At 720 points every page from the sidebar, the five folder views, two panes, the inspector and search keep the window's width, also with the sidebar at its widest, and the header fits down to 703 points. With the sidebar, two panes and the inspector all open, each pane is about 100 points wide and cuts off its icons.

## Review of 30 December 2026

The whole app was read for bugs, missing basic functions, usage problems and slow spots, on top of commit `0e6684c`. This lists what was found and changed, what was found and left, and how the result was checked. Nothing here adds a feature of its own: every entry is a fault that was there before.

Entries marked **data** could lose or damage files or settings.

### Files and folders

- **data** Trashing on a drive without a Trash did nothing but show an error, so nothing could be removed from most file servers. As in Finder, the app now asks whether to delete the items at once, and says that this cannot be undone.
- **data** Dropping items onto a folder that was itself among the dragged items moved part of them and then failed. Such a drop is now ignored.
- Put Back stopped at the first item whose original place was unknown. It now puts back the rest and reports the first problem at the end.
- Move to Trash wrote its list of original places once per item, each time in full. Trashing some thousands of items took noticeably longer for it. The list is now written once per batch, and on quitting.
- Undo, Redo, Batch Rename, Smart Clean and the tag commands ran on the main thread and froze the window while they worked. They now run in the background, like copying always did.
- Compress, Extract, Duplicate and Move to Trash showed nothing until they were done. After half a second they now say what is running.
- **data** A downloaded archive that holds read-only items (every copy of a git repository does) could not be unpacked, and the hidden working folder with everything unpacked so far stayed beside the archive. Both are fixed.
- `.tar.zst` archives were offered for Extract and always failed. They are unpacked when the `zstd` tool is installed (for example with Homebrew), which the system's `tar` needs for them.
- New Folder with Selection accepted names with `/` or `:` and empty names. The name is now checked like any other new folder's.
- File › New File made the file inside the selected folder instead of the folder shown.
- A folder renamed or moved inside the app left the other panes and tabs that showed it, or something in it, pointing at a place that no longer existed. They now follow it.
- Folder sizes that were not counted to the end (the counting stops at a number of files) were shown as if exact. They are now shown as "≥ 12 GB", in the folder inspector, the size column and "What takes the space".
- The inspector kept measuring a folder after another one was selected, so quick browsing piled up scans. A scan now ends when its folder is no longer shown.
- "What takes the space" put a folder and a kind of file with the same name into one row.
- Web links dragged from a browser were taken for files and failed with an error.

### Browsing

- The folder watcher stopped for good when a folder was deleted and made again (as build folders are), or when the folder could not be read at first. The pane then never updated by itself. The watcher is now started again.
- Many changes in a row (a download, a build) kept putting the refresh off until they ended. The listing now refreshes once per interval while they go on.
- Listing a folder asked for the tags of every untagged file a second time, and built each file's name the slow way. Large folders open faster: plain files take their name from the path, and tags are read once.
- The File menu looked up the type of every selected file on each change of the selection. The answers are kept per extension.
- Back and Forward, after switching panes or tabs, loaded the other pane's folder into the current one. They now go to the pane or tab that shows that folder.
- A click on a sidebar item that opens a folder recorded two steps in the history.
- ⌘↑ left nothing selected. The folder just left is now selected, as in Finder.
- Space and ⌘↓ with several items selected took an arbitrary one. They now take the first in the order shown.
- ⌘W did nothing when no tab was open. It now closes the window.
- Go to Folder completed names by reading the folder on the main thread, which froze typing on slow drives.
- Column view: ⌘-click and ⇧-click did not select several items, deeper columns ignored the sort order, and after switching tabs a selection in a column that was no longer shown stayed in effect for commands.
- Gallery view ignored ⌘-click and ⇧-click as well.
- Renaming an icon that was scrolled out of view showed no name field. The icon is now scrolled into view. Starting a second rename while one was open dropped the first name typed; it is now saved first.
- The free space in the status bar did not change after copying or trashing in the folder.
- Search in a folder was sensitive to accents while the Spotlight half was not, so "resume" found "Résumé.pdf" only sometimes. Both now ignore accents and case.

### Previews

- Thumbnails asked for while scrolling were never withdrawn, so after a quick scroll through a large folder the visible files waited behind thousands of others. A request is now cancelled when no view waits for it, and a file without a thumbnail is not asked for again each time it scrolls into view.
- The preview and the thumbnail of a file that was written over while shown did not change. They now follow the file's size and date.
- Text files in an encoding other than UTF-8 were shown as garbage. The encoding is now detected.
- Peek: Open opened a folder in Finder instead of in the app, and Show in Folder opened the folder without selecting the file.
- Show in Folder on a tag page did not select the file when its folder was not loaded yet.

### Markdown editor

- **data** Saving replaced the file with a new one: its Finder tags and other attributes, its creation date and, for a link, the link itself were lost. The file now keeps all of them, and its permissions.
- **data** Saving wrote over changes another app had made to the file meanwhile. The editor now asks which version to keep; when the page is left or the app quits, the edits go into a copy beside the file instead.
- **data** Unsaved edits were lost on Quit. They are now saved.
- A file changed by another app while it is open without edits is loaded again when the app comes forward.

### Home, About and Settings

- Choosing System Default as the language kept the previous language until the app was started twice. The app also no longer removes a language override it did not set itself.
- Weather: a failed request showed a spinner for ever, a refresh blanked a good value, and there was no retry. It now keeps the last value, retries with growing pauses, refreshes every 15 minutes and says "Weather unavailable" when it has none. Temperatures are in Fahrenheit where the region uses it.
- A recent file that no longer exists only beeped and moved to the front of the list. The app now says so and removes it, unless its drive is merely not connected.
- A widget dragged and released outside the grid stayed dimmed.
- Widgets this version does not know (from a newer version, through iCloud sync) left blank cells.
- The Pinned Folder widget did not follow changes of the pin.
- The world clock ignored the 24-hour setting of the chosen language and redrew every second.
- The uptime did not count time asleep. It is now measured from the start of the Mac.
- A MacBook was shown with the icon of a desktop Mac when its model name does not contain "Book".
- About This Mac: a plugged-in battery that is not charging was shown as charging, and FileVault as off while its state was not known yet.
- The Workspaces menu ignored the setting that hides workspaces, and the order of the sidebar.
- A saved choice of editor or terminal that is no longer installed left the picker blank and the command failing. The first installed one is used.
- Dragging rows in the sidebar could send the Computer row to the end.
- Restart after granting Full Disk Access sometimes only brought the running app forward. It now waits until the app has quit.

### Smart Clean, Space Lens and the other tools

- **data** Smart Clean stopped at the first item it could not remove and reported the whole run as done. It now goes on, and reports how many items could not be removed.
- Smart Clean said "Freed about …" for items that were only moved to the Trash. It now tells apart what was freed and what was moved. Caches the app cannot delete are no longer listed.
- Smart Clean: a rescan selected again the categories you had deselected, scans started on top of each other and could not be stopped, and the size of unused apps counted only the first twenty of those it removed.
- **data** Old Downloads and Installers went by the date a file was last changed. A file copied from a drive or taken out of an archive today, with an old date of its own, was offered for removal at once. They now go by the later of that date and the date the file arrived in the folder.
- AI usage counted about three times too many tokens: the same reply is logged by subagents and by resumed sessions, and each copy was counted. Replies now count once, on the day they were given. Logs in subfolders and logs larger than 25 MB are included, and the month ends with today.
- Space Lens: leaving the page threw away a scan that takes minutes; the result is now kept while the window is open. A file with several names (hard links) was counted once per name. An item trashed while the scan was still running came back in the list.
- Compare Folders counted the hidden `._name` files that macOS writes on drives without extended attributes, so every folder copied to such a drive looked different.
- Opening Packages on a Mac without the developer tools made macOS ask to install them.
- iPhone: the page grouped the whole library again on every redraw, and days of different years with the same weekday and date were shown as one. Earlier years now show the year.

### Sync, servers and protected items

- **data** Folder sync deleted a file in the target when the source had a folder of the same name, although a sync is to delete nothing there. Such a sync now stops before copying and names the item.
- Folder sync replaced a folder in the target that is a link to another place with a real folder. It now fills the folder the link leads to (`rsync -K`).
- Folder sync to FAT and exFAT drives copied nearly every file again on each run, because those keep times to two seconds.
- "Files go to" showed the wrong folder when the source is a link.
- **data** iCloud sync: a Mac that joined before iCloud Drive had brought the shared settings file replaced the settings of all other Macs with its own. Its own settings are now given the earliest possible time, so anything already shared wins when it arrives.
- **data** A protected folder with a rule against deleting it (Desktop, Documents, Downloads and the other folders macOS makes in a home folder have one) or without write permission could be protected and then never unlocked. Unlocking now works and puts the permissions back.
- **data** Quitting during Protect or Unlock left a hidden working file beside the item, after an unlock with the decrypted contents in it. Working files of Protect, Unlock, Compress and Extract are now removed on quitting, and those of a run that ended in a crash at the next start.
- A saved server whose share was disconnected elsewhere was shown as connected when a drive with the same name was plugged in, and its Disconnect button ejected that drive.
- A server address typed without `smb://` was refused with a message about credentials. A bare address is now taken as an SMB share, as in Finder.
- Connecting to an address that was already saved added a second row for it.
- Removing a saved server left its password in the Keychain.

### Found and left

| What | Why it was left |
| --- | --- |
| ⌘N opens a window with all saved tabs | With one shared list of tabs, a second window that opened with a single tab would overwrite the saved session on quitting. This belongs to "Restore every window" in the roadmap. |
| Drive names in the sidebar are read on the main thread | The cheaper name can differ from the one the drive shows, and the read happens once per drive. |
| Settings say the language "updates interface text immediately", while the menu bar follows at the next start | The windows do change at once. |
| npm packages are not found when Node is installed with nvm or fnm | Those are set up in the interactive shell only; running one prints what the user's profile prints and is slow. |
| The package list shows at most 200 rows, and "Not run lately" goes by the date of installation | A limit of the page, not a fault in what is shown. |
| Batch Rename reads the date taken of every photo before it shows the preview | Reading it later could number files by the wrong date if Rename is pressed early. |
| Compressing several items copies them first on drives that are not APFS | Only the system's `ditto` is used, which takes one source. |
| Files can't be dragged to the Trash in the Dock | Needs a different kind of drag than the app offers. |
| A tag page lists at most 5,000 items | Deliberate limit. |
| Renaming or deleting a tag misses files Spotlight has not indexed | The files can't be found without it; only the wording could change. |

### How it was checked

- `./build.sh` compiles without warnings, and the built app starts.
- `./Scripts/test_all.sh` passes: all six suites, 605 checks (591 before the review).
- Every new text has a translation in all nine other languages, which the browsing suite checks.
- New checks cover the fixes that can be checked without a window: the sync clash (SY-04, SY-05), archives with read-only items (FO-17), working folders (FO-18), drives without a Trash (FO-19), sizes not counted to the end (FO-16), saving a text (MD-01), cut-off text (PV-01), token counting (AG-06), server addresses (NE-03), Smart Clean dates (CL-02), hard links and trashing during a scan in Space Lens (SM-09, SM-10), `._` files in Compare Folders (FC-03) and unlocking folders with special permissions (protection suite).
- Three faults were reproduced outside the app before they were fixed: the sync deleting a file, the protected folder that could not be unlocked, and `.tar.zst`.
- Not checked by a test, and not tried by hand in the running app, because they need a window, a server, another Mac or a drive of another format: the dialogs, the weather, thumbnails while scrolling, deleting on a drive without a Trash, iCloud sync between two Macs and sync to a FAT drive.

The helpers for working files moved to `Sources/WorkingFiles.swift`, which `Scripts/test_protection.sh` now compiles as well.
