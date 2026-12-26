#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

CONFIG="release"
if [[ "${1:-}" == "--debug" ]]; then
    CONFIG="debug"
fi

if [[ ! -f "$ROOT_DIR/Resources/AppIcon.icns" ]]; then
    echo "Generating AppIcon.icns..."
    swift "$ROOT_DIR/scripts/generate_icon.swift"
fi

echo "Building NotchDrawer ($CONFIG)..."
swift build -c "$CONFIG" --product NotchDrawer

BIN_PATH="$ROOT_DIR/.build/$CONFIG/NotchDrawer"
APP_DIR="$ROOT_DIR/dist/NotchDrawer.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_PATH" "$MACOS_DIR/NotchDrawer"
cp "$ROOT_DIR/Resources/Info.plist" "$CONTENTS_DIR/Info.plist"
cp "$ROOT_DIR/Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
chmod +x "$MACOS_DIR/NotchDrawer"

if command -v codesign >/dev/null 2>&1; then
    if [[ "${NOTCHDRAWER_ADHOC:-0}" == "1" ]]; then
        echo "Ad-hoc signing NotchDrawer.app for public distribution..."
        codesign --force --identifier "com.notchdrawer.app" --sign - "$APP_DIR"
    else
        CERT_NAME="${NOTCHDRAWER_SIGN_IDENTITY:-NotchDrawer Local Dev}"
        if security find-identity -v -p codesigning 2>/dev/null | grep -Fq "\"$CERT_NAME\""; then
            echo "Signing NotchDrawer.app with persistent certificate '$CERT_NAME'..."
            codesign --force --identifier "com.notchdrawer.app" --sign "$CERT_NAME" "$APP_DIR"
        else
            echo "Ad-hoc signing NotchDrawer.app (tip: run ./scripts/setup_dev_cert.sh once so macOS remembers folder permissions across rebuilds)..."
            codesign --force --identifier "com.notchdrawer.app" --sign - "$APP_DIR"
        fi
    fi
fi

echo "Built: $APP_DIR"
echo "Run:   open \"$APP_DIR\""
