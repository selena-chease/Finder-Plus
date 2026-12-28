#!/bin/bash
# Runs every regression suite; stops at the first one that fails.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
for suite in core browsing file_tools file_operations protection unit; do
    echo "== $suite"
    if out="$("$ROOT/Scripts/test_$suite.sh" 2>&1)"; then
        grep -E '^(PASS|KNOWN|FIXED)' <<<"$out" || true
    else
        tail -40 <<<"$out"; echo "FAILED: $suite"; exit 1
    fi
done
echo "All suites passed."
