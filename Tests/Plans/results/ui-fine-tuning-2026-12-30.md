# UI fine-tuning: 30 December 2026, branch `ui-fine-tuning`

Based on `main` at `51fce32`. macOS 27.2, built-in display.

Small refinements to how the app answers the pointer, moves and names things, following Finder and the macOS guidelines. The look, the colors, the layout and the available settings are the same. Accessibility was left out of scope.

- **Suites on the final code:** 483 checks in six suites, 0 failures. Two are new: SH-04 and RN-05. After merging with version 1.6: 507 checks, 0 failures. Files held over a tab open it, and a dragged tab shows its line; TS-02 now drags as the app does, and TS-03 is new.
- **Also checked:** in the running test copy (**app**), in the real window drawn off-screen (**frames**), or by a unit test (**test**). Changes marked **not checked** are built, but nobody has seen them work yet.
- **Hover:** a pointer can't be simulated in the background. How each effect looks was checked in a build with all of them switched on (**look**); that they come and go with the pointer was not.

## Bugs found on the way

| # | Before | After | File | Checked |
|---|---|---|---|---|
| 1 | The sidebar's edge moved only about half as far as the pointer: 33 pt for 59 pt. It measured the drag in its own coordinates while moving itself. | It stays under the pointer: 24 pt for 24 pt. | `FilesApp.swift` | app |
| 2 | Return moved files to the Trash in Space Lens's review. | Return no longer does; the button has to be clicked. | `SpaceLensView.swift` | not checked |
| 3 | The free space at the bottom of the sidebar was read once and then stayed. | It is read again after copying, when drives come and go, and on returning to the app. | `SidebarView.swift` | app, for a drive |
| 4 | New Folder proposed “untitled folder” even when it was taken, which then failed. | It proposes the next free name, as Finder does. | `BrowserView.swift` | test SH-04 |

## Pointer and hover

| # | Change | File | Checked |
|---|---|---|---|
| 5 | Header menus light up like the buttons beside them. Dimmed header buttons no longer do. | `BrowserView.swift` | look |
| 6 | Tabs and their close buttons, in the bar and in the sidebar, answer the pointer ([picture](ui-fine-tuning-evidence/06-tab-hover.jpg)). | `BrowserView.swift`, `SidebarView.swift` | look |
| 7 | Chips, pill buttons and section tabs, the buttons between two panes, and the footer and gear of the sidebar light up. | `Theme.swift`, `BrowserView.swift`, `SidebarView.swift` | look, in part |
| 8 | Cards on Home (recent, drives, workspaces, tags) answer like the widgets always did. So do the quick searches and Backdrop. | `HomeView.swift` | look, except workspaces and recent |
| 9 | Folders in the path bar light up and are easier to hit. The bar is as high as before. | `BrowserView.swift` | look |
| 10 | Suggestions in Go to Folder light up. | `FilesApp.swift` | not checked |
| 11 | The pointer shows that the sidebar's edge can be dragged. | `Interaction.swift` | not checked |
| 12 | Small buttons are easier to hit and have a tooltip: Peek's Close, Previous and Next, a widget's Remove, the clock's cities, the check marks in Smart Clean and Space Lens. Favorite and Delete in a collection and Close on the Drop Shelf got a tooltip. | `PeekView.swift`, `HomeView.swift`, `SmartCleanView.swift`, `SpaceLensView.swift`, `CollectionsVault.swift`, `DropShelf.swift` | not checked |

## Dragging and dropping

| # | Change | File | Checked |
|---|---|---|---|
| 13 | What would take the files held over it is marked: folders in icons ([picture](ui-fine-tuning-evidence/13-drop-folder.jpg)), list ([picture](ui-fine-tuning-evidence/13-drop-list.jpg)) and tree, and the pane itself with an outline. | `Interaction.swift`, `BrowserView.swift`, `FileActions.swift` | frames |
| 14 | The same on the tag page, the Drop Shelf, workspaces and the folders of a sync. | `TagsView.swift`, `DropShelf.swift`, `WorkspaceView.swift`, `HomeView.swift`, `SyncView.swift` | not checked |
| 15 | A line shows where a dragged tab goes, before or after another one ([picture](ui-fine-tuning-evidence/15-tab-line.jpg)). Before, nothing showed where it would land. | `BrowserView.swift`, `WindowState.swift` | frames, all three tab styles |

## Animation

All of these are off with Reduce Motion.

| # | Change | File | Checked |
|---|---|---|---|
| 16 | The inspector slides in and out in 0.24 s, like the sidebar ([picture](ui-fine-tuning-evidence/16-inspector-closing.jpg)). The files take their final width at once instead of in every frame. | `BrowserView.swift` | frames |
| 17 | Tabs make room when one is opened, closed or moved (0.18 s). | `BrowserView.swift` | frames |
| 18 | The message at the bottom and the progress of a transfer slide in and out (0.2 s). | `FilesApp.swift` | frames, for the message |
| 19 | Peek fades in (0.15 s). Closing it is still immediate, so the keyboard is back in the folder at once. | `FilesApp.swift` | frames |
| 20 | Chevrons turn on Home, in the tree and in Folder at a glance, which also opens smoothly. | `HomeView.swift`, `FileTree.swift`, `PreviewPane.swift` | app, for Home |
| 21 | Widgets move into place when one is added or removed. | `HomeView.swift` | not checked |
| 22 | The spinner of a folder only appears after 0.25 s, so quick ones don't flicker. | `BrowserView.swift` | not checked |

## Ease of use, as in Finder

| # | Change | File | Checked |
|---|---|---|---|
| 23 | The width of the sidebar is remembered. A double-click on its edge restores the usual width. | `FilesApp.swift` | app |
| 24 | Drives that can be taken out have an eject button in the sidebar. | `SidebarView.swift`, `ComputerDrivesView.swift`, `AppStore.swift` | app, with a disk image |
| 25 | The View menu ticks the current view and the current layout. | `FilesApp.swift` | app menu read from inside |
| 26 | “Toggle Hidden Files” is now “Show Hidden Files” or “Hide Hidden Files”, whichever it does. | `FilesApp.swift` | app menu read from inside |
| 27 | Rename in the menus edits the name under the icon, as Return did. The other views ask in a sheet, and only then does the command end in “…”. | `FileActions.swift`, `BrowserModel.swift`, `BrowserView.swift`, `TagsView.swift` | test RN-05; not on the tag page |
| 28 | The sheets for Rename and New Folder open with the name selected, without its extension. | `Interaction.swift`, `BrowserView.swift` | frames |
| 29 | The message with Undo stays while the pointer is over it. | `FilesApp.swift` | not checked; it still goes away after 4 s otherwise |
| 30 | The buttons beside the icon size and spacing sliders dim at the ends. | `BrowserView.swift` | not checked |
| 31 | The menu of a tab ticks its color, and Close Other Tabs is dimmed when there are none. | `BrowserView.swift` | not checked |

No new text needed translating: every label already existed in all ten languages.

## Speed

Scrolling a folder of 1,000 files in steps of 60 pt, optimized builds, the two versions taking turns. Milliseconds per step, median of the medians of four runs:

| View | `main` | This branch |
|---|---|---|
| Icons | 1.43 | 1.53 |
| List | 5.78 | 5.81 |
| Tree | 5.86 | 5.88 |

The runs of one version differ by more than that (icons: 1.33–1.57 and 1.35–1.67), so no difference can be seen.

The first version of change 11 did cost something: the pointer style on the sidebar's edge made every step in icons 0.45 ms longer (1.42 → 1.87). It is now only there while the pointer is over the edge.

Not measured: hitches in a real, tall window (PF-04) and resizing (PF-11), which were above their limits before.

## Left alone

- **Names and shortcuts** decided earlier: the order of `⌘3` and `⌘4`, `⌘D`, and “Free Up Space” beside “Smart Clean”.
- **Paste is not dimmed** when there is nothing to paste. The menu could show an old state, which is worse.
