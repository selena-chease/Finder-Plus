#!/bin/bash
# Runs every regression suite; stops at the first one that fails.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
for suite in core browsing file_tools file_operations protection; do
    echo "== $suite"
    "$ROOT/Scripts/test_$suite.sh" 2>&1 | grep -E "^PASS|Precondition failed|Fatal error|error:|trap" || true
    [[ "${PIPESTATUS[0]}" == 0 ]] || { echo "FAILED: $suite"; exit 1; }
done
echo "All suites passed."
