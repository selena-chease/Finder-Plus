# Copy, cut and paste

How files and folders are copied and moved in Finder Plus, as it is built now: every way to start it, and when the original is kept.

Two words are used throughout:

- **Original:** the item you copied, cut or dragged, in the place it was.
- **Existing item:** an item in the destination that already has the same name.

## 1. When is the original kept?

**A copy keeps the original. A move takes it away from its old place, but only once it is complete in the new one.**

| Method | Result | Original kept? |
| --- | --- | --- |
| Copy, then Paste | Copy | **Yes** |
| Cut, without Paste | Nothing yet | **Yes** |
| Cut, then Paste in Finder Plus | Move | No |
| Cut, then Paste in the folder the item is already in | Nothing | **Yes** |
| Cut in Finder Plus, then Paste in Finder or another app | Copy | **Yes** |
| Drag to a folder on the same drive | Move | No |
| Drag to a folder on another drive | Copy | **Yes** |
| Drag with **⌥** held | Copy | **Yes** |
| Drag with **⌘** held | Move, also to another drive | No |
| Copy to Other Pane (**F5**) | Copy | **Yes** |
| Move to Other Pane (**F6**) | Move, also to another drive | No |
| Duplicate (**⇧⌘D**) | Copy beside the original | **Yes** |
| Drop on Trash in the sidebar | Moved to the Trash | No, but it can be put back |
| Drop on a tag, Favorites, a workspace, a photo collection or the Drop Shelf | Only a tag or a link is added | **Yes** |
| Drop on the open vault | A copy is imported | **Yes** |

Whatever the method, the original is also kept when:

- you choose **Cancel** in the question about an existing name, or **Skip Existing** for that item
- the transfer fails or is cancelled before that item is finished
- the item may not be moved (see [Items that can't be moved](#items-that-cant-be-moved))

## 2. Keyboard shortcuts

| Shortcut | Command | Acts on | Destination |
| --- | --- | --- | --- |
| **⌘C** | Copy | the selection | the clipboard |
| **⌘X** | Cut | the selection | the clipboard |
| **⌘V** | Paste | the files on the clipboard | the folder of the active pane |
| **F5** | Copy to Other Pane | the selection | the folder of the next pane |
| **F6** | Move to Other Pane | the selection | the folder of the next pane |
| **⇧⌘D** | Duplicate | the selection | the same folder |
| **⌘Z** / **⇧⌘Z** | Undo / Redo | the last operation of the window | |

- While you type in a text field, **⌘C**, **⌘X** and **⌘V** act on the text, not on files.
- In search, **⌘C** copies the selected result. If text is selected in the search field, it copies that text. Results can't be cut.
- **⌘V** always goes to the folder that is open, even if a subfolder is selected in it. To paste into a subfolder, use its context menu.
- **⌘V** does nothing on pages that are not folders, such as Home, the Computer page or the page of a tag.
- There is no **⌥⌘V** (Finder's “Move Item Here”). Use **⌘X** and **⌘V**, or **F6**.

## 3. Menu bar

- **Edit:** Cut, Copy, Paste
- **File:** Duplicate, Copy to Other Pane, Move to Other Pane
- **File → Selected Folders:** Flat Copy and Set Operations. They put their result on the clipboard as a copy, so pasting it never removes the originals.

## 4. Context menus

| Right-click on | Copy | Cut | Paste | Duplicate |
| --- | --- | --- | --- | --- |
| A file | Yes | Yes | – | Yes |
| One folder | Yes | Yes | Into that folder | Yes |
| Several folders | Yes | Yes | Dimmed | Yes |
| The empty space of a folder | – | – | Into the open folder | – |
| The empty space of a column | – | – | Into the folder of that column | – |
| A search result | Yes | – | – | – |
| A file on the Drop Shelf in the sidebar | Yes | – | – | – |
| A drive | – | – | – | – |

- If you right-click an item that is part of the selection, the command applies to the whole selection. Otherwise it applies only to that item.
- Duplicate is not there for items in the Trash.
- **Copy Path** copies the path as text, not the file. It replaces what was on the clipboard, including files you cut.

## 5. Buttons

- **Copy to “…”** and **Move to “…”** are in the bar shown when a tab has more than one pane. They do the same as **F5** and **F6**.
- On the **Drop Shelf in the sidebar**, a click on a file copies it to the clipboard, and a click beside the files copies all of them.

With three or four panes, “the other pane” is the next one. While two panes are compared, each is the other pane of the other. The commands are not available if the other pane shows the Computer page or a tag.

## 6. Dragging

### Copy or move?

The keys count at the moment you **let go**, not when you start to drag. The first rule that applies decides:

1. **⌥** is held: copy. This also wins if **⌘** is held too.
2. **⌘** is held: move.
3. At least one of the items is on another drive than the destination: **all** of them are copied.
4. Otherwise: move.

The same rules apply to files dragged in from Finder or another app.

### Where you can drop

| Drop on | What happens? | Original kept? |
| --- | --- | --- |
| A folder, in any view | Into that folder | By the rules above |
| A file, or the empty space of a pane | Into the folder of the pane | By the rules above |
| The empty space of a deeper column | Into the folder of that column | By the rules above |
| Another pane | Into the folder of that pane | By the rules above |
| A drive on the Computer page | Into the drive. The startup disk and read-only drives only open | By the rules above |
| A folder in Locations in the sidebar | Into that folder | By the rules above |
| A folder pinned to the Drop Shelf | Into that folder | By the rules above |
| Trash in the sidebar | To the Trash | No, but it can be put back |
| A drive in the sidebar | It only opens | **Yes** |
| A tab | The tab only opens | **Yes** |
| Favorites | Becomes a favorite | **Yes** |
| A tag, or the page of a tag | Gets the tag | **Yes** |
| A workspace or a photo collection | Is added as a link | **Yes** |
| The holding area of the Drop Shelf | Is remembered | **Yes** |
| The open vault | A copy is stored in the vault | **Yes** |
| The source or target field of a sync | Only chooses that folder | **Yes** |

- Hold the files over a folder, a drive or a tab for a moment to open it, and drop them further inside.
- Dragging a selected item takes the whole selection along. A drive can't be dragged.
- Dropping items into the folder they are already in does nothing, **also with ⌥**. To get a second copy there, use Duplicate, or Copy and Paste. The one exception is a folder pinned to the Drop Shelf: with **⌥** it does make a numbered copy.
- If one of the dragged folders is itself the destination, or contains it, nothing is moved or copied at all.

### Dragging out of Finder Plus

The other app gets the original file and decides what to do with it. Finder follows its own rules: it usually moves within a drive and copies to another. Most other apps, such as a mail program, only read the file.

A file dragged from the Drop Shelf is the original too. Dropping it on a folder of the same drive moves it.

## 7. How the clipboard works

- It is the clipboard of macOS, shared with Finder, other apps and all windows of Finder Plus. Files copied in Finder can be pasted here, and the other way round.
- It holds **references to the originals**, not their contents. If an original is changed before Paste, the changed version is pasted. If it was deleted, moved or renamed in the meantime, Paste fails with an error.
- **Cut is a mark only Finder Plus understands.** Cutting does not touch or hide the file. Other apps ignore the mark and make a copy.
- Copying or cutting anything else, in any app, replaces the clipboard. Files that were cut but not pasted then simply stay where they are.
- Paste only takes files. Text or a picture on the clipboard does not become a file.

How often can it be pasted?

| On the clipboard | After Paste |
| --- | --- |
| Copied files | They stay there and can be pasted again |
| Cut files, at least one of which was moved | The clipboard is emptied, **also if other files were skipped or failed**. Those keep their original, but have to be cut again |
| Cut files, none of which was moved | They stay there and can still be pasted |

## 8. If the name is already taken

Before anything is copied or moved, the app looks for items with the same name in the destination and asks once for all of them:

| Choice | Original, when copying | Original, when moving | Existing item |
| --- | --- | --- | --- |
| **Cancel** | Kept | Kept; cut files stay on the clipboard | Kept |
| **Skip Existing** | Kept | Kept for the skipped items; the others are moved | Kept |
| **Keep Both** (Return) | Kept | Moved, under a new name such as “Report 2.pdf” | Kept, unchanged |
| **Replace** | Kept | Moved | **Goes to the Trash** |
| **Merge** | Kept | See below | Kept; only what clashes inside is asked about |

**Merge** is offered only when two folders have the same name. An app or another package counts as a file here. The contents are combined, and if files inside clash, the app asks a second time. When moving:

- a source folder that is empty afterwards goes to the Trash
- a source folder that still holds skipped items stays, with those items in it

**No question is asked** in these cases, and nothing is overwritten:

- **Copy and Paste in the same folder**, or **F5** while both panes show the same folder: the copy gets a number, “Report 2.pdf”.
- **Duplicate:** the copy is called “Report copy.pdf”, then “Report copy 2.pdf”. The word follows the language of the app.
- **A folder pinned to the Drop Shelf:** always as with Keep Both.

Replace never deletes directly: the existing item can be recovered from the Trash or with Undo. If it can't be moved to the Trash, for example on a server without one, nothing is replaced. An item can't replace a folder that contains it.

## 9. When a move removes the original

- **Within a drive** the item is not copied. It only gets a new place, so this is immediate and there is never a second version.
- **To another drive** the item is first copied completely. The original is removed only after that, and **it does not go to the Trash**.
  - Before copying, the app checks that the original can be removed. If not, it stops right away.
  - Only what was copied is removed. A file added to the folder in the meantime stays, and so does its folder.
  - If removing fails after the copy is finished, for example because the drive was disconnected, the finished copy stays and so does whatever was not removed yet.

Several items are handled one after the other, each by these rules.

### Cancelled or failed

| Item | Original, when copying | Original, when moving | In the destination |
| --- | --- | --- | --- |
| Already finished | Kept | Moved | Stays; Undo is available |
| In progress | Kept | Kept | The partial copy is removed |
| Not started yet | Kept | Kept | Nothing |

If an existing item was already being replaced, it is put back from the Trash.

### Items that can't be moved

These keep their original. The app shows an error, except where noted:

- a **locked** item, until you unlock it in Get Info; for a move to another drive this includes anything locked inside a folder
- an item you have no permission to remove, such as one on a **read-only drive**
- the **folder of an app in iCloud Drive**, because the app would no longer find its documents
- a folder moved **into itself** or into one of its subfolders; it can't be copied there either
- an app that belongs to macOS, moved to Applications, where it is already shown; nothing happens, without an error

Except for the folder into itself, they can all be **copied** if you can read them.

## 10. Undo

| Undoing | Original | Copy or moved item | Replaced item |
| --- | --- | --- | --- |
| A copy | Not touched | Goes to the Trash | Comes back from the Trash |
| A move | Comes back to its old place | – | Comes back from the Trash |

- Each window remembers its last 50 operations. **⇧⌘Z** does an undone one again.
- A replaced item can come back only while it is still in the Trash.
- Drops on a folder pinned to the Drop Shelf are undone with **Undo** on the shelf, which remembers only the last one.

## 11. What a copy contains

- A copy keeps the dates, permissions, Finder tags and other attributes of the original. A copy of a locked item is locked too.
- A link or an alias is copied as such, not the item it leads to.
- On the same APFS drive a copied file takes up no extra space at first. It is still independent: changing one does not change the other.
- A folder note goes along when the folder is **moved**. A copy has no note.

## 12. Where this is in the code

| Part | File |
| --- | --- |
| Clipboard, cut mark, Edit commands, dragging out | `Sources/FileActions.swift` |
| Paste, drop, conflicts, progress, Undo | `Sources/WindowState.swift` |
| Copy or move for a drop, names, Replace, Merge | `Sources/FileOperations.swift` |
| Copying the data, moving between drives | `Sources/FileCopier.swift` |
| Drop targets, opening while dragging | `Sources/Interaction.swift` |
| Context menus, pane buttons, conflict question | `Sources/BrowserView.swift` |
| Menu bar and shortcuts | `Sources/FilesApp.swift` |
| Sidebar drops | `Sources/SidebarView.swift` |
| Drop Shelf | `Sources/DropShelf.swift` |
