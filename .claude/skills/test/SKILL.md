---
name: test
description: End-to-end UX regression test of Finder Plus in the running app. Drives an isolated test copy through clicks, selection, drag and drop, keyboard, menus, animations and transitions, compares it with Finder, ForkLift, Path Finder, QSpace, Nimble Commander and Bloom and with Apple's guidelines, fixes small problems, and writes a dated report. Use for /test, "test the UX", "regression test the app" or "compare with other file managers". Not for running only the unit suites (Scripts/test_all.sh).
argument-hint: "[area, e.g. drag | selection | tabs | search] [quick] [no-fix]"
---

# /test: UX regression test

Find what got worse, what feels wrong and what rivals do better in features that **already exist**. Fix the small things, report the rest.

Arguments: `$ARGUMENTS`

| Argument | Effect |
| --- | --- |
| none | Full run: every phase below |
| an area | Only the matching sections of the checklist, plus the smoke test, suites and report |
| `quick` | Smoke test, the P0 rows of the checklist and areas changed since the last report. No traces, no web |
| `no-fix` | Skip phase 5; list the fixes instead |

## Read first

| File | For |
| --- | --- |
| `Tests/Plans/2-integration-testing.md` §1, §3 | **Safety rules, all binding**, and how to drive the app |
| [references/interactions.md](references/interactions.md) | The checklist: what to do and what has to happen |
| [references/benchmark.md](references/benchmark.md) | Rivals, sources and known gaps |
| `Tests/Plans/3-ux-testing.md` §2, §3, §7 | Apple's values, performance budgets, how to measure |
| The latest UX report in `Tests/Plans/results/` | Open findings and decisions already made |
| `CONTEXT_MENUS.md`, `COPY_CUT_PASTE.md` (if there), `ROADMAP.md` | Intended menus; when a file is copied or moved; gaps that are already planned |

The plans say "report, don't fix". That holds during phases 1 to 4 here too: a fix halfway through invalidates what was already tested. Labels in the plans can be out of date; compare with `CHANGELOG.md` and the source before calling a difference a bug. The roadmap lags too: it still lists spring-loaded folders, which already work.

## Safety, in short

- Drive only `com.kristof.finderplus.uitest`. Never click in, quit, replace or rebuild the user's own Finder Plus.
- Change files only inside `$QA/home`. Check the path bar before every move, rename, delete or drop.
- Never confirm Empty Trash, never tick Unused apps, never submit a server login, never pick a share service.
- **The clipboard is the user's real one.** An earlier run destroyed its contents. Do file copy, cut and paste only if the user agreed in phase 0; otherwise mark those rows `BLOCKED`.
- System settings (Reduce Motion, Increase Contrast and so on) only with the user's yes. Note the old value and restore it.
- No installing rivals. Finder may be *looked at* for comparison, only in a folder inside `$QA/home`.

## Phase 0: Prepare

1. `git status --short` and `git log --oneline <commit of the last report>..HEAD`. Keep both: the first lists files you must not touch in phase 5 (the user's unfinished work), the second says where regressions are likely. Test those areas first.
2. Ask the user **once**, in a single question, for what the run needs: may it take the screen for a while (drags, double-clicks, hover and context menus can't be done in the background), and may it overwrite the clipboard. Without an answer, or unattended, do the background part and mark the rest `BLOCKED`.
3. Create the test copy, in the background (a few minutes):

   ```bash
   export QA=/private/tmp/finderplus-qa-$(date +%Y%m%d)      # pass it to every call
   .claude/skills/test/scripts/qa.sh setup                   # builds the working tree, makes fixtures
   .claude/skills/test/scripts/qa.sh launch
   ```

   `$QA/home` is the app's home; fixtures are in `$QA/home/Documents/QA`. Setup declines the app's question about Full Disk Access, because the app saves no settings until it is answered. Never grant the test copy that access. If `$QA` exists from an earlier run, use another name ending, don't delete it unseen.
4. Once the build is done, run the suites. `test_all.sh` stops at the first failure; the six `Scripts/test_*.sh` don't depend on each other, so two or three can run at once. Never while you measure speed. A failure is the first finding; it doesn't stop the run.
5. With the test copy **running** (an app that isn't running can't be found), request access to `com.kristof.finderplus.uitest`, and take a screenshot. Smoke test: Home appears, `Documents/QA/Alpha` opens, every view mode shows the same files. If that fails, stop and report.

## Phase 1: Drive the interactions

Work through [references/interactions.md](references/interactions.md) in order of priority.

- **Pick the tool that proves the row.** `app_*` tools work in the background: single clicks, typing, menu bar, screenshots. Double-clicks, every drag, hover, context menus, ⌘/⇧/⌥ with a click and real ⌘ keys need full control (`computer_batch`). A menu command that works doesn't prove its shortcut works.
- After each step that changes files, check the disk as well. The disk decides.
- Judge every step as a user: did something answer at once, was it clear what would happen, where did focus and selection end up, could it be undone?
- On a failure, reproduce it once from a clean state. Passes the second time: `FLAKY`. Before blaming the app, rule out the tool (the plans and old reports list its quirks).
- Save evidence: `screencapture -x -o -l <window_id> "$QA/evidence/<ID>.png"`, with the id from `app_list_windows`.

Seen on 1 January 2027 with the background tools, **none of them a bug of the app**:

| What the tool does | So |
| --- | --- |
| A drag says "ok", but nothing is dropped | Drag rows only with full control |
| A double-click only selects | Open with File → Open; test double-clicks with full control |
| A menu command says "Pressed", but nothing happens, for example Go to Folder… on Home while the window was on another Space | Bring the window to the current Space, take a screenshot, repeat once; otherwise full control |

Statuses: `PASS`, `FAIL`, `FLAKY`, `BLOCKED` (couldn't be run, say why), `NOT-TESTED`. Never turn a step you couldn't perform into a pass, and never infer one from the source.

## Phase 2: Animation and transitions

1. Refresh the inventory: `grep -nE 'withAnimation|\.animation\(|\.transition\(' Sources/*.swift`. For each entry check that it follows Reduce Motion, and its duration against its neighbours.
2. Run the motion rows of the checklist. Look for movement that is missing where a similar element animates, and for movement that delays the user.
3. Smoothness can't be judged from screenshots. Measure with the *Animation Hitches* recording in plan 3 §3.4, on a quiet Mac, and compare with the last report. Without a trace, write `OBSERVED`, not "smooth".

## Phase 3: Compare with rivals

Follow "How to compare" in [references/benchmark.md](references/benchmark.md). Two questions per feature: **is something missing**, and **is ours worse to use** (more steps, less feedback, no undo, a broken Finder habit)? Refresh facts that are older than three months on the web; send several searches together. Vendor pages describe features, not how they feel: never claim to have tried an app that wasn't run.

## Phase 4: Triage

One entry per problem, repeats merged. Each has a severity (S1 blocks or risks data, S2 slows or misleads, S3 visible inconsistency, S4 polish), evidence marked `MEASURED`, `OBSERVED` or `JUDGEMENT`, and the source line.

Drop what is already decided (see "Decisions" in the benchmark and old reports). List what is on the roadmap in one line, not as new.

## Phase 5: Fix small things

Fix it without asking only if **all** of these hold:

- The cause is understood and the problem was seen or measured in the app, or is unambiguous in the source.
- It restores intended behaviour or follows a cited guideline, Finder, or how the same app does it elsewhere. It isn't a matter of taste.
- It is contained: about 30 lines or fewer, in one or two source files, with no new dependency, setting or stored format.
- It doesn't touch how files are moved, copied, deleted, replaced, synced, undone, encrypted or cleaned, or any permission. **A bug there is reported, however small the fix looks.**
- It changes no shortcut, no menu order and no default.
- The file has no uncommitted changes of the user.

Typical: a missing tooltip or `disabled` state, a hover or drop highlight that one list lacks, a wrong cursor, an animation that ignores Reduce Motion, a truncated label, a hit area under 20 pt, wrong focus after a sheet closes, a missing "…".

For each fix:

1. Make the smallest change, in the style around it, reusing `Theme` and `Interaction.swift`. Reuse existing texts; a new one needs all ten languages, and the browsing suite checks that.
2. Add a check to `Tests/FeatureUnitTests.swift` if the logic can be tested without a window.

After a few fixes: `qa.sh rebuild` (under half a minute, unoptimised; `rebuild release` if you measure speed afterwards), `qa.sh launch`, repeat the failed row **and** its neighbours, take the "after" picture. Then run `./Scripts/test_all.sh`. If a fix doesn't hold or breaks something, take back your own edit by hand (never `git checkout` or `git restore` a file) and report the problem as open.

Stop at 10 fixes per run so they can be reviewed. If users can see a fix, add it to `CHANGELOG.md`; update `USER_GUIDE.en.md`, `USER_GUIDE.hu.md` or `CONTEXT_MENUS.md` only where they now say something wrong. Leave everything uncommitted unless the user asks for a commit.

## Phase 6: Report and clean up

1. Write `Tests/Plans/results/test-<YYYY-MM-DD>.md` from [references/report-template.md](references/report-template.md). If it exists, add `-2`. Write it in English, like the other reports. Copy only the pictures it cites to `Tests/Plans/results/test-<date>-evidence/`, without personal data (the Mac's own tags on Home and in All Tags, Packages, AI Agents, About This Mac, "All files" search).
2. Update facts, sources and dates in `references/benchmark.md` if phase 3 changed them.
3. `qa.sh guard`, then `qa.sh clean`. Restore system settings. Release the apps.
4. Tell the user: the verdict, what was fixed, the three most important open findings, what wasn't tested, and which `qa-…` items are in their Trash. Link the report.
