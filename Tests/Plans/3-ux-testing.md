# Layer 3: UX testing plan

**Goal:** judge how the app feels: speed, ease of use, animation, visual consistency and fit with Apple's guidelines.
**Executor:** an AI agent with a shell, Xcode's command line tools and desktop control.
**Baseline:** commit `cf3e35c`.
**Run first:** [1-unit-testing.md](1-unit-testing.md) and [2-integration-testing.md](2-integration-testing.md)

## 1. Rules

1. Follow the **safety rules, setup and commands of Layer 2**, sections 1 and 2. Use its test copy; it is signed so Instruments can attach.
2. **Measure before judging.** Every finding needs a number, a screenshot or a source line. "Feels slow" isn't a finding.
3. Mark each finding `MEASURED`, `OBSERVED` (seen on screen) or `JUDGEMENT` (your opinion). Never present a judgement as a measurement.
4. Screenshots can't prove smoothness. Use the hitch recording for that.
5. Changing system settings (Reduce Motion, Increase Contrast, text size) needs the user's permission. Record the old value and restore it.
6. Report problems. Don't edit `Sources/`.

## 2. Apple reference values

Checked against Apple's documentation on 27 December 2026.

| Topic | Value | Source |
| --- | --- | --- |
| Text size on macOS | 13 pt default, 10 pt minimum | [Typography](https://developer.apple.com/design/human-interface-guidelines/typography) |
| Control size on macOS | 28×28 pt default, 20×20 pt minimum | [Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility) |
| Contrast, text up to 17 pt | 4.5:1 | Same |
| Contrast, 18 pt and larger, or bold | 3:1 | Same |
| Reduce Motion | Fewer automatic and repetitive animations; prefer fades to movement | Same |
| Hitches | ≤ 10 ms/s good, ≤ 25 warning, ≤ 50 critical | [Understanding hitches](https://developer.apple.com/documentation/xcode/understanding-hitches-in-your-app) |
| Hangs | Under 100 ms is rarely noticed; tools report above 250 ms | [Understanding hangs](https://developer.apple.com/documentation/xcode/understanding-hangs-in-your-app) |

## 3. Part A: Performance

### 3.1 Conditions

- Use the optimised build from Layer 2, section 2.1. Connect power, close heavy apps, and don't compile at the same time.
- Record the Mac model, macOS version and memory.
- Repeat each timing 5 times. Report the **median and maximum**.
- Create the big folder outside the app: `mkdir "$A/Huge" && for i in $(seq 1 10000); do : > "$A/Huge/qa-huge $i.txt"; done`

### 3.2 Baseline already measured

M2 Pro, 16 GB, optimised build, small text files on the internal disk. The timings are from a small test program calling the app's code, without drawing. Use them to spot regressions, not as targets for the visible result. They were measured at `30d0e04`; the listing and sorting code (`Models.swift`, `BrowserModel.swift`) hasn't changed since.

| Operation | 1,000 items | 10,000 items |
| --- | --- | --- |
| `DirectoryLoader.load` (median) | 36 ms | 427 ms |
| `DirectoryLoader.sort` by name | 13 ms | 113 ms |
| `BrowserModel.reload` until items are ready | 56 ms | 576 ms |

App memory (`footprint`) a few seconds after launch, also at `30d0e04`: 74–81 MB. `leaks`: 3 leaks, 96 bytes in total. Measure both again before comparing.

### 3.3 Budgets

These are this plan's proposed targets, except where the source is Apple. Ask the user before treating a proposed target as a release blocker.

| ID | Measure | Target | Fail |
| --- | --- | --- | --- |
| PF-01 | Launch to a usable Home | ≤ 1.0 s | > 2.0 s |
| PF-02 | Open a 1,000-item folder | ≤ 300 ms | > 1 s |
| PF-03 | Open a 10,000-item folder | ≤ 1.5 s, window stays responsive | > 3 s, or any hang > 250 ms |
| PF-04 | Scroll `Huge` in Icons, List and Tree, 10 s each | ≤ 10 ms/s hitch ratio (Apple) | > 25 ms/s |
| PF-05 | Switch view mode with 1,000 items | ≤ 200 ms | > 500 ms |
| PF-06 | Search field, typing | No hang > 100 ms | Any hang > 250 ms (Apple) |
| PF-07 | Folder search results, 1,000 files | First results ≤ 500 ms | > 2 s |
| PF-08 | Idle CPU after 60 s on Home, and with clock and status widgets on | ≤ 1% average | > 5% |
| PF-09 | Memory after opening `Huge` and returning Home, 10 times | Growth ≤ 20% after the second cycle | Grows every cycle |
| PF-10 | Copy 1,000 files with the banner visible | No hang > 250 ms; Cancel reacts ≤ 500 ms | Beachball |
| PF-11 | Resize the window for 10 s with 1,000 icons | ≤ 10 ms/s | > 25 ms/s |
| PF-12 | Two windows, four panes each | Same limits as PF-02 and PF-04 | – |
| PF-13 | Edit → Select All in `Huge`, then right-click | ≤ 500 ms each | > 1 s |
| PF-14 | Set Operations → Union of two copies of `Large` | Progress ≤ 500 ms; Cancel reacts ≤ 500 ms; no hang > 250 ms | Beachball |

### 3.4 How to measure

```bash
# PID: use the ps command from Layer 2, section 2.2
# Hitches and hangs while you scroll or animate. Start it, then act in the app.
xcrun xctrace record --template 'Animation Hitches' --attach "$PID" --time-limit 15s --output "$QA/evidence/PF-04.trace"
xcrun xctrace export --input "$QA/evidence/PF-04.trace" --xpath '/trace-toc/run/data/table[@schema="hitches"]' > "$QA/evidence/PF-04-hitches.xml"
xcrun xctrace export --input "$QA/evidence/PF-04.trace" --xpath '/trace-toc/run/data/table[@schema="potential-hangs"]' > "$QA/evidence/PF-04-hangs.xml"

# Where the time goes, for any failure
xcrun xctrace record --template 'Time Profiler' --attach "$PID" --time-limit 10s --output "$QA/evidence/PF-xx-cpu.trace"

# Memory and leaks
footprint -p "$PID" | sed -n 2p
leaks "$PID" | grep 'leaks for'

# Idle CPU: 12 samples over a minute. Skip the first line, which isn't a real sample.
top -l 13 -s 5 -pid "$PID" -stats pid,cpu | awk -v p="$PID" '$1==p {n++; if (n>1) {s+=$2; c++}} END {print s/c "%"}'
```

- **Hitch ratio** = total hitch time in ms ÷ seconds of *active* scrolling or animation, not the whole recording.
- Record an idle trace first. If it shows hitches too, the Mac was busy: rerun.
- **Launch time:** screenshots are too coarse for budgets under a second. Use the `App Launch` template with `--launch -- <binary>` and `--env CFFIXED_USER_HOME=$QA/home`. If that isn't possible, report launch as `OBSERVED`.
- Opening and switching times: use the trace's main-thread activity, or a screen recording at 60 fps, counting frames.

## 4. Part B: Ease of use

### 4.1 Task walkthroughs

Do each task as a first-time user, using only what is visible. **Don't use knowledge from the source code or README.** Record actions, wrong turns, dead ends and seconds.

| ID | Task | Max. actions |
| --- | --- | --- |
| EU-01 | Find `qa-invoice.pdf` and preview it | 4 |
| EU-02 | Copy a file from one folder to another | 6 |
| EU-03 | Undo an accidental delete | 1 |
| EU-04 | Rename 3 photos to `Trip 001…` | 6 |
| EU-05 | Show two folders side by side | 2 |
| EU-06 | Find what uses the most space | 3 |
| EU-07 | Protect a file with a password for the first time | 10 |
| EU-08 | Back up a folder to another one, repeatably | 8 |
| EU-09 | Switch to light mode | 4 |
| EU-10 | Hide a sidebar item, then bring it back | 5 |
| EU-11 | Combine two folders of the same name without losing files | 6 |
| EU-12 | Return a file from the Trash to where it was (use `qa-returning.txt`) | 3 |
| EU-13 | Find a file's exact size and lock it | 4 |

For each, answer yes or no with evidence:

- Is the next step visible without guessing?
- Is there feedback within 100 ms of each click?
- Do error messages say what happened **and** what to do next?
- Is it clear beforehand which actions can't be undone? Lock and permission changes in Get Info aren't part of Undo: check that the sheet says so.

### 4.2 Expectations carried over from Finder

| ID | A Finder user tries | Baseline from the source |
| --- | --- | --- |
| FX-01 | Arrow keys move the selection | Missing in Icons and Columns: no arrow-key handler. List and Tree use native tables, so check them |
| FX-02 | Typing a name selects the file | Missing |
| FX-03 | `⌘C`, `⌘X`, `⌘V`, `⌘Z`, `⇧⌘Z` for files | Present in the Edit menu |
| FX-04 | Copy here, paste in Finder, and the reverse | Present: shared clipboard |
| FX-05 | `⌘A` selects all | Present. In Columns it does nothing when the selection is in a deeper folder: check that this doesn't look broken |
| FX-06 | `⌘⌫` moves to Trash, `⌘I` opens Get Info | Present. `⌘⌫` isn't shown next to Move to Trash in the File menu, so it can't be discovered there |
| FX-07 | Drag a rectangle around files | Check |
| FX-08 | `⇧⌘N`, `⌘T`, `⌘W`, `⌘1`–`⌘4`, Space, Return | `⌘3` is Gallery and `⌘4` is Columns here, the reverse of Finder. Record as a decision for the user |
| FX-09 | Right-click a file inside a multi-selection | Acts on the whole selection in Icons, List, Tree and Gallery. *Suspected bug:* Columns still passes only the clicked file (`BrowserView.swift:1579`) |
| FX-10 | `⇧⌘D`, `⌃⌘A`, `⌃⌘N` | Duplicate, Make Alias, New Folder with Selection. In Finder, `⌘D` duplicates; here it toggles Dual Pane. Record as a decision |
| FX-11 | Right-click a file outside the selection | As in Finder: Icons and Gallery select it; List, Columns and Tree keep the selection and outline the file while the menu is open |

FX-01 and FX-02 are already on the roadmap. Report them once as confirmed, not as new bugs. **FX-09 matters most:** a menu that acts on fewer or more files than are highlighted is a FAIL.

### 4.3 States

Check each page (Home, browser, search, all Tools pages, collections, workspaces, tags, Settings) in these states: empty, loading, error, one item, very many items, very long names (200 characters), and right after an action. A blank area without an explanation is a finding.

## 5. Part C: Animation

### 5.1 Inventory at the baseline

| Animation | Source | Respects Reduce Motion |
| --- | --- | --- |
| Sidebar show and hide, 0.24 s | `FilesApp.swift:80` | Yes |
| Recents collapse, 0.22 s | `HomeView.swift:376` | Yes |
| Search field focus, 0.2 s | `SearchView.swift:508` | Yes |
| Home, 0.18 s | `HomeView.swift:1084` | **No** |
| Column view scrolling, 0.15 s | `BrowserView.swift:1573` | **No** |
| Markdown outline scrolling, 0.2 s | `MarkdownView.swift:204` | **No** |
| Space Lens hover, 0.12 s | `SpaceLensView.swift:456` | **No** |
| Space Lens bubbles, spring 0.55 s | `SpaceLensView.swift:534` | **No** |

Refresh the list first: `grep -nE 'withAnimation|\.animation\(|\.transition\(' Sources/*.swift`

### 5.2 Checks

| ID | Check | Pass |
| --- | --- | --- |
| AN-01 | Record hitches while toggling the sidebar 10 times in a full folder | ≤ 10 ms/s |
| AN-02 | Toggle the sidebar rapidly | Ends in the right state; no flicker or text reflow |
| AN-03 | Interrupt: open a new Space Lens folder during the bubble animation | No jump; clicks aren't blocked |
| AN-04 | Peek, sheets, popovers, tab switch, view switch | Consistent with each other. List any that appear abruptly where similar ones animate |
| AN-05 | Turn on Reduce Motion (with permission), repeat all eight | Movement gone or replaced by a fade. **Five failures expected** |
| AN-06 | Durations | Interface feedback 0.1–0.3 s; anything longer has a reason |
| AN-07 | Progress | Indicators only for real work; the transfer banner never goes backwards |
| AN-08 | Drag and drop | Insertion line and drop target visible; a cancelled drag leaves nothing behind |

## 6. Part D: Visual consistency

### 6.1 Screenshot matrix

Capture each screen at 720×640 (the minimum) and about 1440×900, in **Light and Dark**:

Home · Icons · List · Tree · Columns · Gallery · dual pane with inspector · four panes · search results · Peek · conflict sheet, with and without Merge · Get Info · archive contents · Trash with its bar · batch rename · Smart Clean · Space Lens (both charts) · Sync · Packages · AI Agents · Tags · Memories · Vault · Workspace · About This Mac · all seven Settings sections

Then repeat only Home, Icons, Smart Clean and Settings with: yellow accent, Finder folder style, German, Japanese, and the smallest and largest icon size.

Don't capture personal data. Packages, AI Agents and About This Mac show details of the real Mac: crop or skip them.

### 6.2 Checks per screenshot

- [ ] Nothing cut off, overlapping or misaligned. Long text ends in "…" and has a tooltip.
- [ ] Same kind of element, same look: buttons, cards, headers, empty states.
- [ ] Margins match between similar pages.
- [ ] One clear main action per page.
- [ ] Destructive buttons look different and aren't the default.
- [ ] Selected, hovered, disabled and focused states can be told apart.
- [ ] Capitalisation and wording are consistent ("Favorites" or "Bookmarks", not both).

### 6.3 Design values in the source

| Value | Baseline | Finding |
| --- | --- | --- |
| Font sizes | 32 different sizes, with half points from 9 to 13.5 | No type scale. Propose about 6–8 steps |
| Text under 10 pt | 42 places | Below Apple's minimum. List each and say whether it is text or a symbol |
| Corner radii | 16 different values | `Theme.cardRadius` (12) exists; 9 and 10 are used most for similar shapes |
| `Color.white` and `Color.black` outside `Theme.swift` | 63 lines | Sort into justified (over images) and not |

```bash
grep -ohE 'font\(\.system\(size: [0-9.]+' Sources/*.swift | sort | uniq -c
grep -nE 'size: [0-9](\.5)?[,)]' Sources/*.swift
grep -ohE 'cornerRadius: [0-9.]+' Sources/*.swift | sort | uniq -c | sort -rn
grep -nE 'Color\.(white|black)' Sources/*.swift | grep -v Theme.swift
```

## 7. Part E: Apple design guidelines

### 7.1 Contrast, computed from `Theme.swift`

Lowest and highest ratio against the window, sidebar and card backgrounds:

| Colour | Light | Dark | Small text (4.5:1) |
| --- | --- | --- | --- |
| `text` | 15.0–17.7 | 14.5–16.5 | Pass |
| `secondary` | 5.7–6.7 | 5.8–6.6 | Pass |
| `tertiary` | **2.9–3.4** | **3.2–3.7** | **Fails in both** |
| `accent` (default) | **3.4–4.0** | **4.0–4.6** | **Fails** on most backgrounds |
| `red` | **2.9–3.4** | 4.8–5.4 | **Fails** in light |
| `orange` | **1.8–2.1** | – | **Fails** in light |
| `green` | **1.7–2.0** | – | **Fails** in light |
| `yellow` | **1.2–1.4** | – | **Fails** in light |

A failing value matters only where the colour is used for text or a symbol that carries meaning. **Task:** find those uses (`grep -n 'Theme.tertiary' Sources/*.swift`), confirm each on a screenshot, and report by screen. Also check white text on custom accents such as yellow, and text over each Home backdrop.

### 7.2 Platform checks

| ID | Check | Pass |
| --- | --- | --- |
| HG-01 | List the menu bar | One File and one View menu, in standard order. *Suspected bug:* `CommandMenu("File")` and `("View")` in `FilesApp.swift` may add duplicates |
| HG-02 | Edit menu in every text field: search, inline rename, sheets, notes, Markdown editor | Undo, Redo, Cut, Copy, Paste and Select All act on the text, not on files. The app decides this itself (`EditCommand` in `FileActions.swift`), so test each field. **`⌘Z` while typing must never undo a file move** |
| HG-03 | Menu items that can't do anything now | Greyed out, not silently ignored. *Expected finding:* Undo, Redo, Paste, Duplicate, Make Alias, Put Back and Compress have no `disabled` rule in `FilesApp.swift` |
| HG-04 | "…" in labels | Only where more input is needed |
| HG-05 | Window | Close, minimise, zoom, full screen, drag by title bar, double-click title bar |
| HG-06 | Settings | Opens with `⌘,`, applies at once, no Save button |
| HG-07 | Default and cancel buttons | Return and Esc work in every sheet; the default is never destructive. Check Empty Trash, by Layer 2's rules: **Cancel only** |
| HG-08 | Click areas | At least 20×20 pt. Measure with Accessibility Inspector. Check tab close, info and Peek arrow buttons (22 pt frames) first |
| HG-09 | SF Symbols | Same meaning, same symbol; weight matches nearby text |
| HG-10 | Dark mode | No pure-white areas, no black shadows that vanish |
| HG-11 | Increase Contrast, Reduce Transparency | Borders and text get clearer. The source reads neither setting, so expect a finding |
| HG-12 | Drop Shelf at the top of the screen | Doesn't cover the menu bar in a harmful way, with and without a notch |
| HG-13 | Files opened from other apps, folders dropped on the Dock icon | Works or is clearly unsupported. *Known gap* |

### 7.3 Accessibility

| ID | Check | Pass |
| --- | --- | --- |
| AX-01 | Every control has a name and role (Accessibility Inspector audit per screen) | No unnamed buttons |
| AX-02 | Files in Icons, Columns, Gallery and on tag pages | One element per item with its name; kind, size, tags, comparison mark and selected state exposed; can be opened without a mouse |
| AX-03 | Keyboard only: open, select, rename and delete a file | Possible, with visible focus. `focusEffectDisabled` is used in the browser and Peek, so check what replaces the focus ring |
| AX-04 | VoiceOver order: sidebar, header, content, status bar | Logical; hidden sidebar is skipped |
| AX-05 | Colour isn't the only signal | Tags, tab colours and charts also have text or shape |
| AX-06 | Sunburst and bubbles | The same data is available as a readable list |

VoiceOver speech can't be checked by an agent without audio. Use the inspector's output and mark the listening test `NOT-TESTED`.

## 8. Severity

| Level | Meaning | Example |
| --- | --- | --- |
| **S1** | Blocks a task or risks data | `⌘Z` in a text field undoes a file move |
| **S2** | Slows or misleads many users | Hang over 250 ms, unreadable text |
| **S3** | Noticeable inconsistency | Different radii on neighbouring cards |
| **S4** | Polish | Uneven spacing by 1 pt |

Report at most 25 findings, most severe first. Combine repeats into one finding with a list of places.

## 9. Execution order

1. Setup from Layer 2, then the source checks (5.1, 6.3, 7.1). They need no screen control.
2. Part A on a quiet Mac.
3. Parts B and C.
4. Screenshot matrix, then Parts D and E from the images.
5. System-setting checks last (AN-05, HG-11). Restore the settings and confirm.
6. Clean up as in Layer 2, section 6.

## 10. Exit criteria

- [ ] Every ID has a status and evidence.
- [ ] No S1. Every S2 has a proposed fix.
- [ ] PF-03, PF-04 and PF-06 pass.
- [ ] Key text meets the contrast table on Home, the browser and Settings in both modes.
- [ ] System settings restored.

## 11. Report

Write `Tests/Plans/results/ux-<YYYY-MM-DD>.md`:

```markdown
# UX results: <date>, commit <hash>, <Mac model>, macOS <version>
Verdict: PASS | FAIL

| Area | Score 1–5 | One-line reason |
| Performance / Ease of use / Animation / Consistency / Apple guidelines |

## Performance
| ID | Median | Max | Target | Status |

## Findings
### <n>. <title>  (S1–S4 · MEASURED | OBSERVED | JUDGEMENT)
Where / What happens / Why it matters, with guideline / Evidence / Suggested fix and `file:line`

## Known gaps confirmed
## Decisions for the user
## Not tested, with reasons
```

**Scores:** 5 = no S1–S3 findings, 4 = S3 only, 3 = one S2, 2 = several S2, 1 = any S1.
