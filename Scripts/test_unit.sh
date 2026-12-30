#!/bin/bash
# Runs the unit suites named as arguments, or all of them, in parallel.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
[[ $# -gt 0 ]] || set -- Operations State Tools Feature
sources=()
for source in "$ROOT"/Sources/*.swift; do
    [[ "$(basename "$source")" == "FilesApp.swift" ]] || sources+=("$source")
done
run() {
    mkdir -p "$STAGE/$1-home"
    swiftc -Onone -j 3 -parse-as-library -swift-version 5 -target "$(uname -m)-apple-macosx14.0" \
        -module-cache-path "$STAGE/module-cache" \
        "${sources[@]}" "$ROOT/Tests/UnitSupport.swift" "$ROOT/Tests/$1UnitTests.swift" \
        -o "$STAGE/$1" >"$STAGE/$1.log" 2>&1 || return 1
    CFFIXED_USER_HOME="$STAGE/$1-home" "$STAGE/$1" >"$STAGE/$1.log" 2>&1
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
