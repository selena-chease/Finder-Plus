#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
swiftc -Onone -parse-as-library -swift-version 5 \
    -target "$(uname -m)-apple-macosx15.0" \
    "$ROOT/Sources/ProtectedArchive.swift" "$ROOT/Sources/WorkingFiles.swift" "$ROOT/Sources/Localization.swift" "$ROOT/Sources/FileToolStrings.swift" "$ROOT/Tests/ProtectionRegressionTests.swift" \
    -o "$STAGE/protection-regressions"
# A home folder of its own: tests must not touch the user's settings.
mkdir -p "$STAGE/home"
CFFIXED_USER_HOME="$STAGE/home" "$STAGE/protection-regressions"
