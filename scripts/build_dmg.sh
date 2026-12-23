#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$ROOT_DIR/Resources/Info.plist")"
NOTCHTRAY_ADHOC=1 "$ROOT_DIR/scripts/build_app.sh"

APP_DIR="$ROOT_DIR/dist/NotchTray.app"
DMG_PATH="$ROOT_DIR/dist/NotchTray-${VERSION}.dmg"
STAGE_DIR="$(mktemp -d)"
trap 'rm -rf "$STAGE_DIR"' EXIT

ditto "$APP_DIR" "$STAGE_DIR/NotchTray.app"
ln -s /Applications "$STAGE_DIR/Applications"

rm -f "$DMG_PATH"
echo "Creating installer DMG..."
hdiutil create \
    -volname "NotchTray ${VERSION}" \
    -srcfolder "$STAGE_DIR" \
    -ov \
    -format UDZO \
    "$DMG_PATH" >/dev/null

SHA256="$(shasum -a 256 "$DMG_PATH" | awk '{print $1}')"
echo "Built:  $DMG_PATH"
echo "SHA256: $SHA256"
