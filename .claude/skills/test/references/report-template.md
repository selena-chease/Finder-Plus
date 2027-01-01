# Report template

Save as `Tests/Plans/results/test-<YYYY-MM-DD>.md`. Leave out empty sections, except "Not tested". Keep it short: a reader should know the state of the app after the first ten lines.

```markdown
# UX regression test: <date>, commit `<hash>`

<Mac model>, macOS <version>. Scope: full | quick | <area>. <"Includes uncommitted changes" if so.>

**Verdict: PASS | FAIL | INCOMPLETE.** <One or two sentences: what state the app is in.>

- **Fixed:** <n>, not committed
- **Open:** <n> S1, <n> S2, <n> S3, <n> S4
- **Regressions since <last report>:** <n, or none found>
- **Suites:** <n> checks, <n> failures, after the last fix
- **Not tested:** <the most important gap>

| Area | Pass | Fail | Flaky | Blocked | Not tested |
| --- | --- | --- | --- | --- | --- |
| Clicks and selection / Keyboard / Drag and drop / Hover / Animation / Menus and undo / Journeys |

## Fixed

| # | ID | Before | After | File | Checked |
| --- | --- | --- | --- | --- | --- |
<"Checked" says how: app, test, or not checked. Link before and after pictures.>

## Open findings, most severe first

### <n>. <What the user notices>
S<1-4> · MEASURED | OBSERVED | JUDGEMENT · regression | old | unknown · <ID>
- **Steps:** …
- **Expected:** …, with the guideline or the app it comes from
- **Got:** …, with evidence
- **Suggestion:** …, `file:line`, effort S | M | L

## Compared with other file managers

| Feature | Ours | Theirs | Result |
| --- | --- | --- | --- |
<Worse, missing and better. Link sources. Say which apps were run and which only read about.>

**Suggested next:** <at most three, with reasons>

## Animation and speed

| What | Last report | Now | Limit |
| --- | --- | --- | --- |

## Known and unchanged

<One line each: roadmap items and earlier findings that are still open.>

## Decisions for the user

## Not tested, with reasons

## Left behind on the Mac

<Trash items, clipboard, settings changed and restored.>
```

**Verdict:** FAIL with any open S1, or a regression of S2 or worse. INCOMPLETE if a P0 row is `BLOCKED` or `NOT-TESTED`. Otherwise PASS.
