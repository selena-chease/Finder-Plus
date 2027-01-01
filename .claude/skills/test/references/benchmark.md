# Benchmark: other macOS file managers

**Facts checked:** 1 January 2027, from the pages linked here. Nobody ran these apps. "–" means the page doesn't say, **not** that the app lacks it.

| App | Version seen | Source |
| --- | --- | --- |
| Finder | macOS 27.2 | On this Mac, [shortcuts](https://support.apple.com/en-us/102650) |
| ForkLift | 4.7.9, 16 Dec 2026 | [Site](https://binarynights.com/), [manual](https://binarynights.com/manual) |
| Path Finder | 26.1.10, 20 Oct 2026 | [Site](https://www.cocoatech.io/) |
| QSpace Pro | 7.1.1 | [App Store](https://apps.apple.com/us/app/qspace-pro-file-manager/id1469774098) |
| Nimble Commander | 1.9.0 | [Site](https://magnumbytes.com/) |
| Bloom | Nov 2025 | [Review by Cult of Mac](https://www.cultofmac.com/reviews/bloom-app-finder-replacement-for-mac); its own site had no readable feature list |

## Features

The Finder Plus column is from its guide, roadmap and source at `10c8d34`. Check it again before you rely on it.

| Feature | Finder Plus | ForkLift | Path Finder | QSpace | Nimble | Bloom |
| --- | --- | --- | --- | --- | --- | --- |
| Panes | up to 4 | 2 | 2 | 12 layouts | 2 | 10 layouts |
| Filter the folder while typing | roadmap; typing selects by name | yes | yes | yes | yes | in-pane search |
| Transfer queue | roadmap; one progress banner | reorder, error handling, bandwidth limit | – | limit on parallel tasks, Start Now, task window | background operations | progress bar |
| Conflicts | Replace, Keep Both, Skip, Merge | the same plus Replace Older, Stop | – | Keep Both by default, append number | – | – |
| Batch rename | live preview; regex, case and dates on the roadmap | regex, case, date, presets | yes | regex, preview (paid add-on) | yes | yes |
| Archives browsed like folders | roadmap; contents are listed | yes | – | yes, nested (paid add-on) | yes | preview |
| Folder sync | one-way, schedules, filters; two-way on the roadmap | one- and two-way, saved | compare, merge, synchronize | sync, select by difference | – | – |
| Compare two panes | yes | – | compare folders | Sync Select | – | synchronised browsing |
| SFTP, WebDAV, S3, cloud | SMB only; others under Later | yes | – | yes (paid add-on) | SFTP, WebDAV, FTP | cloud drives |
| Shelf | Drop Shelf | – | Drop Stack | Stash Shelf (paid add-on) | – | Portal |
| Select by pattern | roadmap | by name, extension or tag | – | same type, by condition | by mask | – |
| Command palette | roadmap | Quick Open | – | command picker | – | – |
| Custom shortcuts | roadmap | yes | – | yes | – | – |
| Opens in place of Finder | roadmap | yes, with a Terminal command | – | – | – | yes, with a Terminal command |
| Pinch to resize icons | nothing in the source | – | – | yes, off by default | – | – |

## Habits from Finder

These decide whether the app feels right, more than the table above. Test them in the app.

- Option-drag copies, Option-Command-drag makes an alias (Finder Plus copies; it has no ⌥⌘V either), Command-drag to another drive moves; plain drag moves on the same drive and copies to another.
- Click, ⌘-click, ⇧-click, drag around items, ⌘A.
- Return renames, Space previews, ⌘↓ opens, ⌘↑ goes up, typing selects by name.
- Folders open when files are held over them.
- A click on a sorted column heading reverses the order.

## How to compare

1. Start from the feature tested, not from a rival's feature list. Finder is the reference for basic habits; the others for panes, transfers, renaming and sync.
2. For a journey from the checklist, count actions in Finder Plus by doing it. For a rival, count only if its manual describes the steps, and say so.
3. Sort each result:

| Result | Meaning | Goes to |
| --- | --- | --- |
| Worse | We have it, but with more steps, less feedback, no undo or a broken habit | Findings, with a severity |
| Missing, expected | At least two rivals or Finder have it, and it fits an existing feature | "Missing features", with effort S, M or L |
| Missing, niche | One rival, or outside the roadmap's principles | One line at most |
| Better | Ours needs less or is safer | Worth a line, so that it isn't undone by accident |

4. Respect the roadmap's "Not planned" list. Propose roadmap changes in the report; don't edit `ROADMAP.md`. Building a missing feature is a job for `/dev`, not for this skill.

## Decisions, don't report again

- ⌘3 is Gallery and ⌘4 Columns; ⌘D splits into two panes and ⇧⌘D duplicates.
- "Free Up Space" and "Smart Clean" are both used.
- Paste isn't dimmed when there is nothing to paste: the menu could show an old state.
- ⌘⌫ isn't shown in the menu: as a menu shortcut it would be taken from text fields.

## Keeping this current

After a run, update only what you checked, with its date and link. Move a feature out of "roadmap" when it ships.
