#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
sources=()
for source in "$ROOT"/Sources/*.swift; do
    [[ "$(basename "$source")" == "FilesApp.swift" ]] && continue
    sources+=("$source")
done
swiftc -Onone -parse-as-library -swift-version 5 \
    -target "$(uname -m)-apple-macosx14.0" \
    "${sources[@]}" "$ROOT/Tests/BrowsingRegressionTests.swift" \
    -o "$STAGE/browsing-regressions"
# A home folder of its own: tests must not touch the user's collections or settings.
mkdir -p "$STAGE/home"
FINDER_PLUS_ROOT="$ROOT" CFFIXED_USER_HOME="$STAGE/home" "$STAGE/browsing-regressions"
