# Basic functionality coverage extension

**Baseline:** `7fbc2ff` (29 December 2026). Extends the
[unit plan](1-unit-testing.md); existing cases remain unchanged.

**Goal:** exercise everyday file-manager paths that the existing automated
suites cover only indirectly or not at all. In particular, test automatic
updates rather than explicit refreshes, the latest request winning over
superseded work, accurate sharing targets, recovery from partial operations,
and bounded search and preview behavior.

## Execution

- Implement these cases in `FeatureUnitTests.swift`. The current default test
  runner, `test_all.sh`, and the existing Feature CI job then include them
  automatically.
- Use `Unit.scratch` under the temporary home installed by `test_unit.sh`;
  use separate fixture directories for each workflow.
- Use condition-based waits with a timeout for asynchronous listings. Never
  call `reload()` to make a filesystem-watcher test pass.
- Test data safety using a fake Trash inside the fixture. Do not mount disks,
  launch apps, play media, invoke sharing services, or use the real clipboard.
- Run `./Scripts/test_unit.sh Feature` twice, record all failed checks, and
  leave production code unchanged. If an unrelated Feature case crashes, use
  `FINDER_PLUS_BASIC_ONLY=1 ./Scripts/test_unit.sh Feature` to run only BF-01
  through BF-29. Run the other suites when the environment permits. Do not
  treat compilation or permission failures as successful tests.

## Cases

| ID | Workflow | Expected |
| --- | --- | --- |
| BF-01 | First asynchronous folder load | Complete listing, no spinner |
| BF-02 | Add a file externally | File appears without manual refresh |
| BF-03 | Rename one file and remove a selected file externally | Listing updates; surviving selection remains, deleted selection is removed |
| BF-04 | Navigate quickly through three folders, change filter and sort | Only the final directory and latest view options apply; selection is cleared |
| BF-05 | Change the old and current folder after navigating | Only the current folder's change appears |
| BF-06 | Select All with an active filter | Exactly the visible files selected |
| BF-07 | Context-click one of the selected files | All selected targets in display order |
| BF-08 | Share duplicate paths, an equivalent path and a web URL | Deduplicated file URLs, sorted deterministically |
| BF-09 | Share a symlink and its target | Both paths stay distinct; no target substitution |
| BF-10 | Context-click an equivalent form of a selected path | Share the whole selection |
| BF-11–13 | Read cached share targets, change selection, then clear it | Cache reflects each selection, including empty |
| BF-14 | Copy a batch with a missing middle source | Partial error contains only the completed copy journal |
| BF-15 | Inspect source and destination after the error | Originals intact; third item not copied |
| BF-16–17 | Undo and redo the partial copy | Restore the previous state and then only the completed copy using fake Trash |
| BF-18 | Search a tree containing hidden folders, a Photos library and a link outside the root | Only ordinary in-scope matches |
| BF-19 | Search for text inside and beyond the first 100 KB | Find only the text inside the bounded read |
| BF-20 | Replace an in-progress local search | Only the newer query's results and counts publish |
| BF-21 | Clear a pending search | No pending work, stale results or counts |
| BF-22 | Preview 85 visible files and a hidden file | Count 85; first 80 files in natural name order |
| BF-23 | Preview a 3000 × 100 image | 2400 × 80 thumbnail; original image dimensions retained |
| BF-24 | Preview a very long Unicode line in TXT and Markdown | Plain text is visually wrapped without losing characters; Markdown is unchanged |
| BF-25–26 | Preview RTF and video URLs | Routes to native Quick Look and media preview respectively |
| BF-27 | Scan no supplied disks, then duplicate startup-disk URLs | Exactly one startup disk in each case |
| BF-28 | Inspect startup-disk metadata | Valid capacity, startup category, not ejectable |
| BF-29 | Add a file after the folder is listed and before it is watched | File appears without manual refresh |

## Scope limits

This is functional model and filesystem coverage, not a measure of source-line
coverage or UI rendering. Native share sheet service behavior, actual media
playback, external drive mounting/ejection, and keyboard focus in real windows
remain integration/UX tests. System Spotlight results are intentionally not used
by the new search cases because indexing state is machine-dependent.
