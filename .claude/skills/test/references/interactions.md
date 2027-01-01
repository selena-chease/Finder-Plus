# Interaction checklist

`A` is `$QA/home/Documents/QA`, `D` is `$QA/home/Downloads`. **P0** is run in every mode. **FC** marks rows that need full control of the screen.

Run view-dependent rows in **Icons, List, Tree, Columns and Gallery**, and on a tag's page: most past bugs were in one view only. Report per view, for example `PASS (icons, list, tree), FAIL (columns)`.

Sources: [HIG drag and drop](https://developer.apple.com/design/human-interface-guidelines/drag-and-drop), [motion](https://developer.apple.com/design/human-interface-guidelines/motion), [pointing devices](https://developer.apple.com/design/human-interface-guidelines/pointing-devices), [menu bar](https://developer.apple.com/design/human-interface-guidelines/the-menu-bar), [context menus](https://developer.apple.com/design/human-interface-guidelines/context-menus), [undo](https://developer.apple.com/design/human-interface-guidelines/undo-and-redo), [feedback](https://developer.apple.com/design/human-interface-guidelines/feedback), [focus and selection](https://developer.apple.com/design/human-interface-guidelines/focus-and-selection), [Mac shortcuts](https://support.apple.com/en-us/102650), [selecting items](https://support.apple.com/guide/mac-help/select-items-mchlp1378/mac). The pages need JavaScript; their text is at `https://developer.apple.com/tutorials/data/design/human-interface-guidelines/<slug>.json`. Rows marked *own* are this project's expectation, not a rule from Apple.

## Clicks and selection

| ID | P | Do | Must happen |
| --- | --- | --- | --- |
| CL-01 | P0 | Click a file | Selected at once; status bar, inspector and header buttons follow |
| CL-02 | P0 FC | Double-click a folder, then a file | Folder opens in place; the file opens once, not twice |
| CL-03 | P0 | Click empty space; click the gap between name and icon | The selection clears; the gap behaves the same in every row |
| CL-04 | P0 FC | ⌘-click three separate files, ⌘-click one again | Added one by one, then only that one removed |
| CL-05 | P0 FC | Click, then ⇧-click further down, then ⇧-click nearer | Range follows the order on screen, also when grouped, and shrinks again |
| CL-06 | P0 FC | Drag a rectangle from empty space, past the edge; repeat with ⌘ | Live highlight, the view scrolls along, ⌘ adds to the selection |
| CL-07 | P0 | Edit → Select All, then click one of the files | All visible files; then only the clicked one |
| CL-08 | P1 FC | Click the name of a selected file, wait | Record what happens. Finder starts renaming |
| CL-09 | P0 FC | Right-click a file inside, then outside a multi-selection | Inside: acts on all. Outside: acts on the clicked one, and that is visible |
| CL-10 | P1 | Change the view, sorting or grouping with files selected | Selection is kept and stays in sight |
| CL-11 | P1 | Go into a folder, then Back | Scroll position and the folder you came from are restored |
| CL-12 | P1 | Click quickly through ten folders | No late listing, spinner flicker or lost click |
| CL-13 | P1 | Small targets: tab ✕, chevrons, slider buttons, path bar | At least 20×20 pt, with a tooltip if there is no label |

## Keyboard and focus

| ID | P | Do | Must happen |
| --- | --- | --- | --- |
| KB-01 | P0 | Arrow keys, with ⇧ to extend, Home, End | Moves as displayed and scrolls into view |
| KB-02 | P0 | Type `qa-n` quickly, wait, type again | Selects by name; starts over after the pause |
| KB-03 | P0 | Return, type, Return; then Return, type, Esc | Name selected without extension; renamed; Esc keeps the old name. Focus returns to the file |
| KB-04 | P0 | Space, arrow keys, Space | Peek opens, steps, closes; the last file seen is selected |
| KB-05 | P0 | While typing in search or rename: Edit → Undo, Copy, Select All | Acts on the text, never on files |
| KB-06 | P0 | After closing each sheet, popover, search and Peek | Arrow keys work in the file list at once |
| KB-07 | P1 FC | Press every shortcut in the guide's table, except ⇧⌘⌫ | Does what the menu says; none act behind an open sheet |
| KB-08 | P1 | Tab through a window and every sheet | Logical order, visible focus; Return is never destructive, Esc cancels |

## Drag and drop (all FC)

Check the disk after every drop, then undo and check again.

| ID | P | Do | Must happen |
| --- | --- | --- | --- |
| DD-01 | P0 | Drag a file onto a folder in the same view | Folder highlighted, file moved, one Undo brings it back |
| DD-02 | P0 | Drag one of three selected files | All three move, in one Undo step |
| DD-03 | P0 | Drag to another pane, a tab, the sidebar, the path bar | Each either takes the files and shows it, or clearly doesn't |
| DD-04 | P0 | ⌥-drag; ⌘-drag to the `QASmall` disk (US-19.2); ⌥⌘-drag | Copy; move; copy. The pointer shows which. Finder makes an alias with ⌥⌘: a known difference, not a bug |
| DD-05 | P0 | Press Esc during a drag; let go over nothing | Nothing changes, no highlight or line stays |
| DD-06 | P0 | Drop a folder onto itself and into its own subfolder; drop a file where it already is | Refused or ignored, nothing lost |
| DD-07 | P1 | Start dragging slowly | Starts after about 3 pt with a translucent picture; several items show a count |
| DD-08 | P1 | Hold over a closed folder, a tab, a drive | Opens after a moment; leaving earlier doesn't open it |
| DD-09 | P1 | Hold near the top and bottom edge of `Large` | The list scrolls and stops when you leave |
| DD-10 | P1 | Drag an unselected file while others are selected | Only that file is dragged, the others stay selected |
| DD-11 | P1 | Reorder tabs, sidebar rows, widgets | A line shows the place; it survives a relaunch |
| DD-12 | P1 | Drop onto a name that exists | Conflict sheet; Cancel changes nothing |
| DD-13 | P1 | Drag to and from a Finder window in `A` | Works both ways. Close only that Finder window |
| DD-14 | P2 | Drop Shelf: drop, take out, close | Originals untouched |

## Hover and pointer (all FC)

| ID | P | Do | Must happen |
| --- | --- | --- | --- |
| HV-01 | P1 | Move over header buttons, tabs, cards, chips, path bar, sidebar | Same kind, same reaction; gone when the pointer leaves; none on disabled ones |
| HV-02 | P1 | Rest on buttons without a label and on cut-off names | Tooltip with the action or the whole name |
| HV-03 | P1 | Sidebar edge, inspector edge, column borders | Resize pointer; the edge stays under the pointer |
| HV-04 | P2 | Sweep quickly across a full folder | No trail of highlights, no flicker |

## Animation and transitions

| ID | P | Do | Must happen |
| --- | --- | --- | --- |
| MO-01 | P0 | Show and hide sidebar and inspector; ten times quickly | Same speed for both, right end state, no reflow or jump |
| MO-02 | P0 | Open, close and move tabs | Neighbours make room; the active tab is never in doubt |
| MO-03 | P1 | Act during an animation | The click counts; people never have to wait for motion |
| MO-04 | P1 | Peek, sheets, popovers, messages, progress | Similar things appear alike; none jumps in where its siblings fade |
| MO-05 | P1 | Change view, sorting, icon size | No blank frame; the eye can follow |
| MO-06 | P1 | Interface feedback | 0.1–0.3 s *(own)*; longer needs a reason |
| MO-07 | P1 | Reduce Motion on, with permission; otherwise read the source | Movement gone or a fade, everywhere |
| MO-08 | P2 | Copy `Large` with the banner visible | Progress never runs backwards; Cancel reacts at once |
| MO-09 | P2 | Hitches: scroll, sidebar, resize, with a trace | Budgets in plan 3 §3.3; no worse than the last report |

## Menus, feedback, undo

| ID | P | Do | Must happen |
| --- | --- | --- | --- |
| MN-01 | P0 | List every menu with nothing, one file, one folder, several selected | Unavailable commands are dimmed, not silent. Background control may not refresh this state: confirm a failure with FC |
| MN-02 | P0 FC | Open the three context menus | Match `CONTEXT_MENUS.md`; every command is also reachable elsewhere |
| MN-03 | P1 | Labels | "…" only when more input follows; one name per thing everywhere |
| MN-04 | P0 | Rename, move, trash, New Folder, each then Undo and Redo | Disk matches every time; what came back is selected or in sight |
| MN-05 | P1 | Look at the Undo menu item | Record whether it names the action, as Apple suggests |
| MN-06 | P0 | Cause errors: a taken name, no permission, a missing folder | Says what happened and what to do; the input isn't lost |
| MN-07 | P1 | Empty, loading, one item, 200-character name, minimum window size | Never an unexplained blank area; nothing overlaps |

## Everyday journeys

Use only what is on screen and count the actions. Compare with the last report and with the limits in plan 3 §4.1.

| ID | P | Journey |
| --- | --- | --- |
| JR-01 | P0 | Find `qa-invoice.pdf`, preview it, show it in its folder |
| JR-02 | P0 FC | Sort `D` into folders with drag and drop only |
| JR-03 | P0 | Two panes: compare `Left` and `Right`, copy what is missing |
| JR-04 | P1 | Rename three photos, convert them, compress them |
| JR-05 | P1 | Three tabs and a split, quit, relaunch, carry on |
| JR-06 | P1 | Delete the wrong file, get it back in two different ways |
| JR-07 | P1 | Free space: find the largest item, remove it, undo |

For features not covered here (sync, vault, archives, collections, settings, languages), run the matching user story in `Tests/Plans/2-integration-testing.md` §4 and apply the same questions.
