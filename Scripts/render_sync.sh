#!/bin/bash
# Draws the images of Synchronization into Screenshots and docs/assets, or into the folder given.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
STAGE="$(mktemp -d)"
NAME="FinderPlusSync-$$"
trap 'rm -rf "${STAGE:?}"; defaults delete "$NAME" >/dev/null 2>&1 || true' EXIT
mkdir -p "$STAGE/home" "$STAGE/pages" "$STAGE/out"
sources=()
for source in "$ROOT"/Sources/*.swift; do
    [[ "$(basename "$source")" == "FilesApp.swift" ]] || sources+=("$source")
done
build() {
    swiftc -Onone -j 4 -parse-as-library -swift-version 5 -target "$(uname -m)-apple-macosx15.0" "${sources[@]}" "$ROOT/Scripts/$1" -o "$STAGE/$2" 2>&1 | grep -E "error:" || true
}
build render_screenshots.swift pages-renderer &
build SyncScreenshots.swift "$NAME" &
wait
(cd "$ROOT" && CFFIXED_USER_HOME="$STAGE/home" "$STAGE/pages-renderer" "$STAGE/pages")
cp "$STAGE/pages/sync.png" "$STAGE/out/"
CFFIXED_USER_HOME="$STAGE/home" "$STAGE/$NAME" "$STAGE/out" "$STAGE/pages/sync.png" -AppleLanguages "(en)" -AppleLocale en_US
if [[ $# -gt 0 ]]; then
    mkdir -p "$1" && cp "$STAGE"/out/* "$1/"
else
    cp "$STAGE"/out/*.png "$ROOT/Screenshots/"
    for image in "$STAGE"/out/*.png; do
        small="$ROOT/docs/assets/$(basename "$image")"
        sips -z 1216 1920 "$image" --out "$small" >/dev/null
        # A palette makes them a third of the size, if ImageMagick is there.
        if command -v magick >/dev/null; then magick "$small" -strip +dither -colors 256 "PNG8:$small"; fi
    done
fi
