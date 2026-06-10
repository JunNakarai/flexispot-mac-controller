#!/usr/bin/env bash
set -euo pipefail

# Build the CLI binary and Dock-launchable command apps into dist/.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
SOURCE_DIR="$ROOT_DIR/Sources"
DIST_DIR="$ROOT_DIR/dist"
BIN_DIR="$DIST_DIR/bin"
APP_DIR="$DIST_DIR/apps"
ICON_DIR="$DIST_DIR/icons"
COMMAND_BIN="$BIN_DIR/flexispot-command"
ICON_GENERATOR="$BIN_DIR/generate-icons"

mkdir -p "$BIN_DIR" "$APP_DIR" "$ICON_DIR"
swiftc "$SOURCE_DIR/flexispot-command.swift" -o "$COMMAND_BIN"
swiftc "$SOURCE_DIR/generate-icons.swift" -o "$ICON_GENERATOR"
"$ICON_GENERATOR" "$ICON_DIR"
iconutil -c icns "$ICON_DIR/SitIcon.iconset" -o "$ICON_DIR/SitIcon.icns"
iconutil -c icns "$ICON_DIR/StandIcon.iconset" -o "$ICON_DIR/StandIcon.icns"

create_app() {
    local app_name="$1"
    local command="$2"
    local bundle_id="$3"
    local icon_name="${4:-}"
    local app_path="$APP_DIR/$app_name.app"
    local contents="$app_path/Contents"
    local macos="$contents/MacOS"
    local resources="$contents/Resources"
    local launcher="$macos/$app_name"

    rm -rf "$app_path"
    mkdir -p "$macos" "$resources"

    cat > "$contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>$app_name</string>
    <key>CFBundleIdentifier</key>
    <string>$bundle_id</string>
    <key>CFBundleName</key>
    <string>$app_name</string>
PLIST

    if [[ -n "$icon_name" ]]; then
        cat >> "$contents/Info.plist" <<PLIST
    <key>CFBundleIconFile</key>
    <string>$icon_name</string>
PLIST
        cp "$ICON_DIR/$icon_name.icns" "$resources/$icon_name.icns"
    fi

    cat >> "$contents/Info.plist" <<PLIST
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>12.0</string>
</dict>
</plist>
PLIST

    cp "$COMMAND_BIN" "$launcher"
    chmod +x "$launcher"
}

create_app "FlexiSpot Preset 1" "preset1" "local.flexispot-mac-controller.preset1"
create_app "FlexiSpot Preset 2" "preset2" "local.flexispot-mac-controller.preset2"
create_app "FlexiSpot Sit" "sit" "local.flexispot-mac-controller.sit" "SitIcon"
create_app "FlexiSpot Stand" "stand" "local.flexispot-mac-controller.stand" "StandIcon"

cat <<MESSAGE
Built Dock apps:
  $APP_DIR/FlexiSpot Preset 1.app
  $APP_DIR/FlexiSpot Preset 2.app
  $APP_DIR/FlexiSpot Sit.app
  $APP_DIR/FlexiSpot Stand.app

Before using the apps, save your serial port:
  $COMMAND_BIN --list-ports
  $COMMAND_BIN --save-port /dev/cu.usbserial-XXXX
MESSAGE
