#!/bin/bash
# Runs the unit suites named as arguments, or all of them, in parallel.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
STAGE="$(mktemp -d)"
# macOS keeps preferences by the name of the program, not in the home folder below.
# With a name of their own, two runs at once don't change each other's settings.
name() { echo "FinderPlusTests-$1-$$"; }
cleanup() {
    rm -rf "$STAGE"
    for suite in Operations State Tools Feature; do
        defaults delete "$(name "$suite")" >/dev/null 2>&1
        rm -f "$HOME/Library/Preferences/$(name "$suite").plist"
    done
}
trap cleanup EXIT
[[ $# -gt 0 ]] || set -- Operations State Tools Feature
sources=()
for source in "$ROOT"/Sources/*.swift; do
    [[ "$(basename "$source")" == "FilesApp.swift" ]] || sources+=("$source")
done
run() {
    mkdir -p "$STAGE/$1-home"
    swiftc -Onone -j 3 -parse-as-library -swift-version 5 -target "$(uname -m)-apple-macosx15.0" \
        -module-cache-path "$STAGE/module-cache" \
        "${sources[@]}" "$ROOT/Tests/UnitSupport.swift" "$ROOT/Tests/$1UnitTests.swift" \
        -o "$STAGE/$(name "$1")" >"$STAGE/$1.log" 2>&1 || return 1
    CFFIXED_USER_HOME="$STAGE/$1-home" "$STAGE/$(name "$1")" >"$STAGE/$1.log" 2>&1 || return 1
    # A program that ends before its last test also exits with 0.
    grep -q '^DONE' "$STAGE/$1.log"
}
pids=()
for suite in "$@"; do run "$suite" & pids+=($!); done
failed=0; i=0
for suite in "$@"; do
    if wait "${pids[$i]}"; then echo "== $suite passed"; else echo "== $suite FAILED"; failed=1; fi
    grep -E '^(PASS|FAIL|KNOWN|FIXED|DONE)|error:|Fatal error' "$STAGE/$suite.log"
    i=$((i + 1))
done
exit $failed
