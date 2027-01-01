---
name: dev
description: Develop a new Finder Plus feature from start to finish - pick the branch or worktree of the major version, study how other file managers do it, implement, test, update the docs, commit and push.
argument-hint: "[major version] [feature description]"
disable-model-invocation: true
---

# Develop a Finder Plus feature

Request: `$ARGUMENTS`

Running this skill is the user's approval to commit and push the finished feature to the branch chosen in step 1. It doesn't cover force-pushing, merging version branches, tagging, releasing or bumping the version in `Resources/Info.plist`.

## 1. Choose where to work

Read the request as an optional major version, then the feature description.

- The first word is a version if it is a number such as `2`, `v2` or `2.0`. Only the major part counts: `2.1` also means version 2.
- In `3 pane presets`, the number belongs to the description. If you can't tell, ask.
- If there is no description, ask for one.

The current major version is the first part of `CFBundleShortVersionString` in `Resources/Info.plist` on `main`.

| Version given | Where to work |
| --- | --- |
| None, or the current major | `main`, in the main checkout (the first line of `git worktree list`) |
| Higher than the current major | Branch `v<major>`, in the worktree `.claude/worktrees/v<major>` of the main checkout |
| Lower than the current major | Ask: there is no branch for old versions |

All features of one major version share one branch and worktree. Run `git fetch origin` first, then from the main checkout, for version 2:

- **The worktree exists** (`git worktree list`): use it.
- **Only the branch exists**, locally or on origin: `git worktree add .claude/worktrees/v2 v2`
- **Neither exists:** `git worktree add --no-track -b v2 .claude/worktrees/v2 origin/main`

Move the session into the worktree with `EnterWorktree` and its `path`, if that tool is available. Otherwise use absolute paths, and check that every edit lands in the worktree.

Then run `git status` and `git pull --ff-only` (skip the pull if the branch isn't on origin yet). If the branches have diverged, stop and ask. Uncommitted changes you find belong to the user: leave them alone, and ask if the feature needs the same lines. If a version branch is behind `main`, mention it in the final report, but don't merge.

## 2. Understand the feature

- Search `Sources/` for what already exists, and reuse it. Read the matching parts of `USER_GUIDE.en.md`, and `CONTEXT_MENUS.md` for menu changes.
- Find the item in `ROADMAP.md`, if it is there, and follow its notes, the **Principles** and **Not planned**.

## 3. Check how other file managers do it

Do this for every feature, before designing it. Use web search and official documentation, not memory alone.

- Always check **Finder**, which sets what Mac users expect, and **Total Commander**.
- Add one to three others that are known for this kind of feature, such as ForkLift, Path Finder, Commander One, Marta, Nimble Commander, QSpace, Directory Opus, Windows File Explorer or Dolphin.

For each, note how the feature is reached (menu, shortcut, drag), its defaults, its edge cases and what users complain about. Then tell the user in a few lines what you found and which behavior you chose. Where the apps disagree, prefer Finder's names, shortcuts and behavior, unless another app's way is clearly better. Take ideas, not code, text or artwork.

Ask the user only if a choice would change the feature substantially. Otherwise decide, and carry on.

## 4. Implement

- Follow the style of the surrounding code. Prefer Apple frameworks; add no third-party dependencies.
- The app supports macOS 15, so guard newer APIs with `#available`. A new framework needs a `-framework` line in `build.sh`.
- Operations on files go to the Trash rather than delete, support Undo, and handle name conflicts, cancellation and missing permissions.
- Translate all interface text into all 10 languages, the way nearby text does it: `Resources/*.lproj/Localizable.strings`, `Sources/FileToolStrings.swift` or `L10n`.
- Check that new shortcuts are free.

## 5. Test

1. Add tests to the matching file in `Tests/`. Changes to user files need tests for conflicts, cancellation and Undo. Follow the safety rules in `Tests/Plans/1-unit-testing.md`, above all the redirected home folder and the real Trash.
2. While working, run only the matching suite, for example `./Scripts/test_unit.sh Feature`.
3. At the end, run `./Scripts/test_all.sh`. It compiles each suite, so run it in the background.
4. Check that the app builds. `build.sh` replaces `Finder Plus.app` in its own folder, which the user may be running from the main checkout, so build a copy in a temporary folder:

   ```bash
   SRC="$(mktemp -d)/src" && mkdir "$SRC" && cp -R build.sh Sources Resources Scripts Screenshots "$SRC/" && "$SRC/build.sh"
   ```

5. If the feature is visible, try it in the running app. Use the isolated test copy and the safety rules in `Tests/Plans/2-integration-testing.md`, with `$SRC` as `REPO`. Never drive the user's own copy. If you can't control the desktop, say that the interface was not checked.

Fix what fails. Never weaken a test to make it pass. If a test already failed before your change, say so. Don't commit while the build or a test fails because of your change.

## 6. Update the docs

| File | When |
| --- | --- |
| `CHANGELOG.md` | Always. A new section at the top: `## <Feature>, <day month year>` |
| `USER_GUIDE.en.md` and `USER_GUIDE.hu.md` | Always for visible changes, both with the same content. Include the shortcuts table and the contents list |
| `ROADMAP.md` | Remove the item that shipped, also from **Suggested next three** and **Good small wins**. Rewrite it if part of it is left |
| `README.md` | For a headline feature or an important shortcut |
| `CONTEXT_MENUS.md` | When a context menu changes |
| `Tests/Plans/` | When the tests or user stories described there change |

Write for users: what it does and where to find it, in plain words, like the existing text.

## 7. Commit and push

1. Read the whole `git diff`. Remove debug code and unrelated changes.
2. Stage the feature's files by name, never with `git add -A`, and check `git diff --cached --stat`.
3. Commit with a short imperative title, such as `Add an Open in submenu to the context menu of folders`, and a few lines on what changed. One feature is one commit, unless it has clearly separate parts.
4. Push to the same branch: `git push origin main`, or `git push -u origin v<major>`. If the push is rejected, run `git pull --rebase`, test again if that brought in changes to `Sources/`, and push once more. Never force-push. If there are conflicts you can't resolve safely, stop and ask.

Keep the worktree: the next feature of that version continues in it.

## 8. Report

Say briefly what was built and how to use it, what you took from the other file managers, the test results, what was not checked, and the branch and commit that were pushed.
