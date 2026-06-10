#!/usr/bin/env bash
set -euo pipefail

# Build the menu bar app bundle and supporting CLI binary into dist/.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
SOURCE_DIR="$ROOT_DIR/Sources"
DIST_DIR="$ROOT_DIR/dist"
BIN_DIR="$DIST_DIR/bin"
APP_DIR="$DIST_DIR/apps"
ICON_DIR="$DIST_DIR/icons"
APP_NAME="FlexiSpot Menu"
APP_PATH="$APP_DIR/$APP_NAME.app"
CONTENTS="$APP_PATH/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"
APP_BIN="$MACOS/$APP_NAME"
ICON_GENERATOR="$BIN_DIR/generate-icons"

mkdir -p "$BIN_DIR" "$APP_DIR" "$ICON_DIR"
swiftc "$SOURCE_DIR/flexispot-command.swift" -o "$BIN_DIR/flexispot-command"
swiftc "$SOURCE_DIR/generate-icons.swift" -o "$ICON_GENERATOR"
"$ICON_GENERATOR" "$ICON_DIR"
iconutil -c icns "$ICON_DIR/StandIcon.iconset" -o "$ICON_DIR/StandIcon.icns"

rm -rf "$APP_PATH"
mkdir -p "$MACOS" "$RESOURCES"
swiftc "$SOURCE_DIR/flexispot-menubar.swift" -o "$APP_BIN"
cp "$ICON_DIR/StandIcon.icns" "$RESOURCES/StandIcon.icns"

cat > "$CONTENTS/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>$APP_NAME</string>
    <key>CFBundleIdentifier</key>
    <string>local.flexispot-mac-controller.menubar</string>
    <key>CFBundleName</key>
    <string>$APP_NAME</string>
    <key>CFBundleIconFile</key>
    <string>StandIcon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>12.0</string>
    <key>LSUIElement</key>
    <true/>
</dict>
</plist>
PLIST

chmod +x "$APP_BIN"

cat <<MESSAGE
Built menu bar app:
  $APP_PATH

Before launching, save your serial port:
  $DIST_DIR/bin/flexispot-command --save-port /dev/cu.usbserial-XXXX
MESSAGE
