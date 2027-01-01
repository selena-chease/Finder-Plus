#!/bin/bash
# Isolated test copy of Finder Plus for the /test skill.
#
#   qa.sh setup          build the working tree, create fixtures and the test copy
#   qa.sh launch|quit    start or quit the test copy (never the user's app)
#   qa.sh pid            process id of the test copy, if it runs
#   qa.sh rebuild        build the working tree again and swap it into the test copy.
#                        Quick and unoptimised; `rebuild release` before measuring speed
#   qa.sh guard          check that the user's own settings and app are untouched
#   qa.sh clean          quit, then delete what setup created
#
# QA is the run folder. Its name has to contain /finderplus-qa-.
set -euo pipefail
REPO="$(cd "$(dirname "$0")/../../../.." && pwd)"
QA="${QA:-/private/tmp/finderplus-qa-$(date +%Y%m%d)}"
SRC="$QA-src"
LOG="$QA.log"
BASE="$QA.baseline"
ID="com.kristof.finderplus.uitest"
APP="$QA/Finder Plus Test.app"
BIN="$APP/Contents/MacOS/Finder Plus"
PLAN="$REPO/Tests/Plans/2-integration-testing.md"
REAL_STORE="$HOME/Library/Application Support/Finder Plus/store.json"
[[ "$QA" == */finderplus-qa-* ]] || { echo "Refusing: QA must contain /finderplus-qa-" >&2; exit 1; }

pid() {
    ps -axo pid=,comm= | awk -v p="$BIN" '{pid=$1; sub(/^ *[0-9]+ /,""); if ($0==p) print pid}'
}

# Builds a copy of the working tree, including changes that aren't committed.
# build.sh replaces the .app beside it, so it must not run in the repository:
# the user may have that app open.
build() {
    rm -rf "$SRC"; mkdir -p "$SRC"
    (cd "$REPO" && git ls-files -z -co --exclude-standard -- Sources Resources Scripts Screenshots build.sh \
        | while IFS= read -r -d '' f; do [[ -e "$f" ]] && printf '%s\0' "$f"; done \
        | tar --null -T - -cf -) | tar -xf - -C "$SRC"
    if [[ "${1:-}" == quick ]]; then
        sed -i '' "s/^    -O \\\\$/    -Onone -j $(sysctl -n hw.ncpu) \\\\/" "$SRC/build.sh"
        grep -q -- '-Onone' "$SRC/build.sh" || { echo "build.sh has changed: no line with -O" >&2; exit 1; }
    fi
    "$SRC/build.sh" >"$LOG" 2>&1 || { tail -40 "$LOG" >&2; echo "Build failed, see $LOG" >&2; exit 1; }
}

stamp() { # path: checksum, or "missing"
    if [[ -f "$1" ]]; then shasum -a 256 "$1" | cut -d' ' -f1; else echo missing; fi
}

snapshot() {
    echo "store $(stamp "$REAL_STORE")"
    echo "app $(stamp "$REPO/Finder Plus.app/Contents/MacOS/Finder Plus")"
}

quit() {
    local p; p="$(pid)"
    [[ -n "$p" ]] || return 0
    osascript -e "quit app id \"$ID\"" >/dev/null 2>&1 || true
    for _ in $(seq 1 20); do [[ -z "$(pid)" ]] && return 0; sleep 0.5; done
    echo "The test copy (PID $p) is still running, probably behind a dialog." >&2
    return 1
}

case "${1:-}" in
setup)
    [[ ! -e "$QA" ]] || { echo "Refusing: $QA exists. Run clean first, or set another QA." >&2; exit 1; }
    snapshot >"$BASE"
    build
    # The plan is the only place where the fixtures are defined.
    awk '/<!-- setup-script -->/ {wait=1; next} wait && /^```bash/ {on=1; wait=0; next} on && /^```/ {exit} on' \
        "$PLAN" >"$QA-setup.sh"
    [[ -s "$QA-setup.sh" ]] || { echo "No setup script found in $PLAN" >&2; exit 1; }
    REPO="$SRC" QA="$QA" bash "$QA-setup.sh"
    # On a fresh home the app first asks for Full Disk Access, and it saves nothing
    # until that is answered. Decline it here, and start in English like the plans.
    store="$QA/home/Library/Application Support/Finder Plus/store.json"
    echo '{"folderBookmarks":[],"workspaces":[],"networkServers":[],"pinnedFolders":[],"recentPaths":[],"language":"en","fullDiskAccessDeclined":true}' >"$store"
    "$0" launch; sleep 3; "$0" quit
    # After a normal quit the app has written every setting. If it kept the seed or
    # set it aside as corrupt, PersistedState has a new required field: add it above.
    if ls "${store%.json}".corrupt-* >/dev/null 2>&1 || [[ "$(stat -f %z "$store")" -lt 400 ]]; then
        echo "The app didn't accept the prepared settings: $store" >&2; exit 1
    fi
    ;;
launch)
    [[ -z "$(pid)" ]] || { echo "Already running: $(pid)"; exit 0; }
    open -n -g --env CFFIXED_USER_HOME="$QA/home" "$APP"
    for _ in $(seq 1 20); do [[ -n "$(pid)" ]] && { echo "PID $(pid)"; exit 0; }; sleep 0.5; done
    echo "The test copy didn't start" >&2; exit 1
    ;;
quit) quit ;;
pid) pid ;;
rebuild)
    quit
    if [[ "${2:-}" == release ]]; then build; else build quick; fi
    cp "$SRC/Finder Plus.app/Contents/MacOS/Finder Plus" "$BIN"
    for l in "$SRC"/Resources/*.lproj; do ditto "$l" "$APP/Contents/Resources/$(basename "$l")"; done
    codesign --force --deep --options runtime --entitlements "$QA/debug.entitlements" --sign - "$APP" 2>/dev/null
    codesign --verify --deep --strict "$APP"
    echo "Rebuilt $APP"
    ;;
guard)
    if diff "$BASE" <(snapshot); then echo "Untouched: the user's settings and app"
    else echo "CHANGED since setup. Expected only if the user works in Finder Plus or built it meanwhile." >&2; exit 1; fi
    ;;
clean)
    quit
    rm -rf "$QA" "$SRC" "$QA-setup.sh" "$LOG" "$BASE"
    defaults delete "$ID" >/dev/null 2>&1 || true
    echo "Removed $QA"
    ;;
*) sed -n '2,13p' "$0"; exit 2 ;;
esac
