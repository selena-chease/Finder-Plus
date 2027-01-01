#!/bin/bash
# Builds a major version of Finder Plus and puts the app in the main checkout.
# Usage: build.sh [major version]. Only reads from git.
# FINDER_PLUS_DEST puts the app in another folder, to try this script out.
set -euo pipefail

fail() { echo "error: $*" >&2; exit 1; }
version() { /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$1" 2>/dev/null; }

[[ $# -le 1 ]] || fail "give one version, such as 2"
HERE="$(cd "$(dirname "$0")" && pwd)"
# The first worktree listed is the main checkout.
MAIN="$(git -C "$HERE" worktree list --porcelain | sed -n '1s/^worktree //p')"
[[ -n "$MAIN" && -f "$MAIN/build.sh" ]] || fail "the main checkout was not found"
DEST="${FINDER_PLUS_DEST:-$MAIN}"
[[ -d "$DEST" ]] || fail "no such folder: $DEST"

current="$(version "$MAIN/Resources/Info.plist")" || fail "no version in $MAIN/Resources/Info.plist"
current="${current%%.*}"
asked="${1:-$current}"
[[ "$asked" =~ ^[vV]?([0-9]+)(\.[0-9]+)*$ ]] || fail "“$asked” is not a version. Give a major version, such as 2"
major="${BASH_REMATCH[1]}"

if [[ "$major" == "$current" ]]; then SOURCE="$MAIN"; else SOURCE="$MAIN/.claude/worktrees/v$major"; fi
if [[ ! -f "$SOURCE/build.sh" ]]; then
    found="$current (main)"
    for folder in "$MAIN"/.claude/worktrees/v*/; do
        [[ -f "$folder/build.sh" ]] && found+=", $(basename "$folder" | tr -d v)"
    done
    fail "there is no folder for version $major. Found: $found"
fi
full="$(version "$SOURCE/Resources/Info.plist")" || fail "no version in $SOURCE/Resources/Info.plist"
[[ "${full%%.*}" == "$major" ]] || fail "$SOURCE holds version $full, not $major"

echo "Building version $full from $SOURCE"
changes="$(git -C "$SOURCE" --no-optional-locks status --porcelain -- build.sh Sources Resources Scripts Screenshots | wc -l | tr -d ' ')"
[[ "$changes" == 0 ]] || echo "note: includes $changes uncommitted change(s)"

APP="$DEST/Finder Plus.app"
# In the same folder, so that the finished app only has to be renamed.
NEW="$DEST/.Finder Plus new.$$.app"; OLD="$DEST/.Finder Plus old.$$.app"
STAGE="$(mktemp -d)"
cleanup() {
    # Stopped between the two renames: the old app goes back.
    [[ -d "$OLD" && ! -e "$APP" ]] && mv "$OLD" "$APP"
    rm -rf "$STAGE" "$NEW" "$OLD"
}
trap cleanup EXIT
trap 'exit 130' INT TERM

# A copy, so that edits made meanwhile don't end up half in the build,
# and because build.sh replaces the app in its own folder.
mkdir "$STAGE/src"
for item in build.sh Sources Resources Scripts Screenshots; do cp -R "$SOURCE/$item" "$STAGE/src/"; done
if ! "$STAGE/src/build.sh" >"$STAGE/log" 2>&1; then
    # The compiler's errors, or what was said last when another step failed.
    { grep 'error:' "$STAGE/log" || tail -5 "$STAGE/log"; } | sed "s|$STAGE/src/||" | sort -u | head -20 >&2
    fail "the build failed; the app in $DEST was not changed"
fi
built="$STAGE/src/Finder Plus.app"
codesign --verify --deep --strict "$built" || fail "the signature of the new app is not valid"

ditto --norsrc "$built" "$NEW"
[[ -e "$APP" ]] && mv "$APP" "$OLD"
mv "$NEW" "$APP"

echo "Built: $APP (version $(version "$APP/Contents/Info.plist"))"
if pgrep -f "^$APP/Contents/MacOS/" >/dev/null; then
    echo "note: Finder Plus is running from there; quit and reopen it to use the new build"
fi
