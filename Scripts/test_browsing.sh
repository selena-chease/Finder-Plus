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
# The compiler lists the texts of the code, to be checked against the translations.
mkdir -p "$STAGE/texts"
swiftc -Onone -parse-as-library -swift-version 5 \
    -emit-localized-strings -emit-localized-strings-path "$STAGE/texts" \
    -target "$(uname -m)-apple-macosx14.0" \
    "${sources[@]}" "$ROOT/Tests/BrowsingRegressionTests.swift" \
    -o "$STAGE/browsing-regressions"
# A home folder of its own: tests must not touch the user's collections or settings.
mkdir -p "$STAGE/home"
FINDER_PLUS_ROOT="$ROOT" FINDER_PLUS_TEXTS="$STAGE/texts" CFFIXED_USER_HOME="$STAGE/home" "$STAGE/browsing-regressions"
