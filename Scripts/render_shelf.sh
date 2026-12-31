#!/bin/bash
# Draws the Drop Shelf images into Screenshots and docs/assets, or into the folder given.
# Needs a Mac with a notch, its built-in display in use, and Screen Recording permission for the terminal.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
STAGE="$(mktemp -d)"
NAME="FinderPlusShelf-$$"
trap 'rm -rf "$STAGE"; defaults delete "$NAME" >/dev/null 2>&1 || true' EXIT
mkdir -p "$STAGE/home" "$STAGE/samples" "$STAGE/out"
sources=()
for source in "$ROOT"/Sources/*.swift; do
    [[ "$(basename "$source")" == "FilesApp.swift" ]] || sources+=("$source")
done
swiftc -Onone -parse-as-library -swift-version 5 -target "$(uname -m)-apple-macosx15.0" \
    "${sources[@]}" "$ROOT/Scripts/ShelfScreenshots.swift" -o "$STAGE/$NAME" 2>&1 | grep -E "error:" || true
CFFIXED_USER_HOME="$STAGE/home" "$STAGE/$NAME" "$STAGE/out" "$STAGE/samples" "$ROOT/Screenshots/browser.png" -AppleLanguages "(en)" -AppleLocale en_US
if [[ $# -gt 0 ]]; then
    mkdir -p "$1" && cp "$STAGE"/out/* "$1/"
else
    cp "$STAGE"/out/*.png "$ROOT/Screenshots/"
    cp "$STAGE"/out/*.jpg "$ROOT/docs/assets/"
fi
