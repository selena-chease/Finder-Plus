---
name: build
description: Build a major version of Finder Plus and put the finished app in the main checkout, replacing the Finder Plus.app there. Changes nothing in git.
argument-hint: "[major version]"
disable-model-invocation: true
---

# Build a version of Finder Plus into the main checkout

Version: `$ARGUMENTS`

Running this skill is the user's approval to replace `Finder Plus.app` in the main checkout, and nothing else there.

**No git operations.** Don't fetch, pull, switch branches, add a worktree, merge, stash, commit or push, not even to make a build work. The script only reads the list of worktrees.

## Build

Run the script from the project folder, with the version as given. It takes about three minutes, so allow it 10:

```bash
.claude/skills/build/scripts/build.sh $ARGUMENTS
```

| Version | What is built |
| --- | --- |
| None, or the major version in `Resources/Info.plist` of the main checkout | The main checkout |
| Any other, such as `2`, `v2` or `2.0` | The worktree `.claude/worktrees/v<major>` of the main checkout |

The script builds the files as they are on disk, including changes that aren't committed. It works on a copy in a temporary folder, and replaces the app only once the build has succeeded and its version is the one asked for.

## If it fails

Show the error and stop. The app that was there is still in place.

- **No such version:** the script lists the ones it found. Don't create the worktree; `/dev` does that.
- **Compile error:** name the file and line. Don't fix it unless the user asks.

## Report

In a line or two: the version and the folder it was built from, and a link to the app. Pass on what the script says about uncommitted changes, and about a running copy: it stays the old version until the user quits and reopens it. Never quit or open the app yourself.
