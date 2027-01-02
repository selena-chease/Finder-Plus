#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="Finder Plus"
APP_BUNDLE="${SCRIPT_DIR}/${APP_NAME}.app"
STAGE_DIR="$(mktemp -d)"
STAGE_APP="${STAGE_DIR}/${APP_NAME}.app"
CONTENTS_DIR="${STAGE_APP}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"
ICONSET_DIR="${STAGE_DIR}/AppIcon.iconset"

trap 'rm -rf "${STAGE_DIR}"' EXIT

echo "Building ${APP_NAME}.app..."

mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"

# 1. Compile SwiftUI macOS binary
swiftc \
    -O \
    -parse-as-library \
    -swift-version 5 \
    -target "$(uname -m)-apple-macosx15.0" \
    -framework SwiftUI \
    -framework AppKit \
    -framework UniformTypeIdentifiers \
    -framework Carbon \
    -framework NetFS \
    -framework PDFKit \
    -framework Quartz \
    -framework QuickLook \
    -framework QuickLookUI \
    -framework QuickLookThumbnailing \
    -framework AVFoundation \
    -framework AVKit \
    -framework Security \
    -framework CoreServices \
    -framework ImageCaptureCore \
    -framework CryptoKit \
    -framework Network \
    -framework SystemConfiguration \
    -framework CoreImage \
    "${SCRIPT_DIR}"/Sources/*.swift \
    -o "${MACOS_DIR}/${APP_NAME}"

# 2. Generate AppIcon.icns from the original generated artwork
swift "${SCRIPT_DIR}/Scripts/make_icon.swift" "${ICONSET_DIR}"
iconutil -c icns "${ICONSET_DIR}" -o "${RESOURCES_DIR}/AppIcon.icns"

# 3. Copy Info.plist
cp "${SCRIPT_DIR}/Resources/Info.plist" "${CONTENTS_DIR}/Info.plist"

# 3b. Copy the translations of text written in English in the code
for LPROJ in "${SCRIPT_DIR}"/Resources/*.lproj; do
    [ -d "${LPROJ}" ] && cp -R "${LPROJ}" "${RESOURCES_DIR}/"
done

# 3c. Copy the web app that iPhone Access shows
cp -R "${SCRIPT_DIR}/Resources/Web" "${RESOURCES_DIR}/Web"

# 4. Strip extended attributes and ad-hoc sign in clean staging dir (avoids external-drive xattr issues)
xattr -cr "${STAGE_APP}"
codesign --force --deep --options runtime --sign - "${STAGE_APP}"
codesign --verify --deep --strict "${STAGE_APP}"

# 5. Copy signed bundle into project directory
rm -rf "${APP_BUNDLE}"
ditto --norsrc "${STAGE_APP}" "${APP_BUNDLE}"

echo "Built successfully: ${APP_BUNDLE}"
