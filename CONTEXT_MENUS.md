# Context menus

The three context menus as they are built now. Edit the lists: move, rename, add or delete lines.

- `---` is a separator line.
- An indented list is a submenu.
- *Text in italics* says when an item is there, or what it does. An item without a note is always there.

## 1. Background (the empty area of a folder)

- *Only in the Trash:* Empty Trash…, followed by a separator
- New Folder
- New File
- ---
- Paste
- ---
- Show Info
- Copy Path *(of the folder you are in)*
- ---
- View
  - Icons
  - List
  - Tree
  - Columns
  - Gallery
- Sorting
  - Name
  - Kind
  - Date Modified
  - Date Created
  - Date Last Opened
  - Date Added
  - Size
  - Extension
  - Version
  - Comments
  - Tags
  - ---
  - Sort Descending *(Sort Ascending when it is descending)*
- Grouping
  - None
  - Folders and Files
  - Name
  - Kind
  - Date Modified
  - Date Created
  - Date Added
  - Size
  - Extension
  - Tags
- Panels
  - Single Pane
  - Side by Side
  - Stacked
  - Three Panes
  - Four Panes
  - ---
  - Swap Panes *(only with two panes)*
- ---
- Open in Terminal
- Open in Editor
- ---
- Quick Actions *(for the folder you are in; not in the Trash)*
  - *your own Automator quick actions that take folders*
- Add to
  - Collections
    - *the photo collections by name, or “No collections”*
  - Workspace
    - *the workspaces by name, or “No workspaces”*
  - Favorites *(ticked when it is there; choosing it again removes it)*
  - Pinned *(pins the folder to Home; ticked when it is there)*
- ---
- Open in Finder *(opens this folder in Finder)*

### Not in the background menu, now in the menu bar: View → Layout

- Save Current Layout…
- Saved Layouts *(only if there are any)*
  - *the saved layouts by name*
  - ---
  - Clear Saved Layouts

## 2. Folder icon (one or more folders)

- Open
- Open in
  - New Window
  - New Tab
  - New Panel *(dimmed when the tab has no room; four panels at most)*
- ---
- Copy
- Cut
- Rename *(Rename … Items… with several items)*
- Duplicate *(not in the Trash)*
- Make Alias *(not in the Trash)*
- Compress
- Paste *(into the clicked folder; dimmed with several folders)*
- Move to Trash *(Put Back in the Trash)*
- ---
- Peek
- Quick Look
- Show Info
- Copy Path
- ---
- Share… *(the macOS share menu)*
- ---
- Tags: a row of colored dots *(the first ten tags, with the name of the one under the pointer; a tag without a color is a ring)*
- All Tags
  - *every tag by name, also those hidden from the sidebar*
  - ---
  - Remove All Tags *(if the items have any)*
- Customize Folder… *(emoji or symbol on the folder; macOS 26 or later)*
- ---
- Open in Terminal
- Open in Editor
- ---
- Quick Actions *(not in the Trash)*
  - *your own Automator quick actions that take folders*
- Add to
  - Collections
    - *the photo collections by name, or “No collections”*
  - Workspace
    - *the workspaces by name, or “No workspaces”*
  - Favorites *(ticked when it is there; choosing it again removes it)*
  - Pinned *(pins the folder to Home; ticked when it is there)*
- ---
- Open in Finder *(opens the folder in Finder)*
- *Only on a tag's page:* Show in Folder, Remove “…” Tag

### Not in the folder menu, now in the menu bar: File → Selected Folders

- Flat Copy (Files Only)
- Set Operations *(two or more folders)*
  - Union
  - Intersection
  - Difference: Only in “first folder” *(exactly two folders)*
  - Difference: Only in “second folder” *(exactly two folders)*
- Tidy This Folder… *(one folder)*

### Not in the folder menu, already in the File menu

- New Folder with Selection…
- Protect Selection…

## 3. File icon (one or more files, or files and folders together)

- Open *(Run in Terminal for scripts, if scripts run when opened)*
- Open With *(not for folders, protected items or in the Trash)*
  - *the default app*
  - ---
  - *the other apps that can open all of the files*
  - ---
  - Other…
- ---
- Copy
- Cut
- Rename *(Rename … Items… with several items)*
- Duplicate *(not in the Trash)*
- Make Alias *(not in the Trash)*
- Compress
- Move to Trash *(Put Back in the Trash)*
- ---
- Peek
- Quick Look
- Show Info
- Copy Path
- ---
- Share… *(the macOS share menu)*
- ---
- Tags: a row of colored dots *(the first ten tags)*
- All Tags *(as for folders)*
- ---
- Advanced Operations
  - Edit Script / Run in Terminal *(scripts only; whichever Open doesn't do)*
  - Extract *(archives only)*
  - Show Archive Contents… *(one archive)*
  - Flat Copy (Files Only) *(if there is a folder among them)*
  - New Folder with Selection… *(not in the Trash)*
  - Password Protect… *(if something is not protected yet)*
  - Unlock Protected Items… *(if something is protected)*
- Convert
  - Convert Images… *(dimmed without a picture)*
  - Reduce File Size… *(dimmed without a picture or PDF)*
- ---
- Quick Actions *(not for protected items or in the Trash)*
  - Rotate Left *(pictures)*
  - Rotate Right *(pictures)*
  - Create PDF *(pictures, or several pictures and PDFs)*
  - Remove Background *(pictures)*
  - ---
  - *your own Automator quick actions*
- Add to
  - Collections
    - *the photo collections by name, or “No collections”*
  - Workspace
    - *the workspaces by name, or “No workspaces”*
  - Favorites *(ticked when it is there; choosing it again removes it)*
  - Pinned *(dimmed; only folders can be pinned)*
- ---
- Open in Finder *(shows the file in Finder)*
- *Only on a tag's page:* Show in Folder, Remove “…” Tag
