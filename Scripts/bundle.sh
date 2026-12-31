#!/bin/sh
# Builds a release binary and wraps it into build/PFGUI.app.
set -e
cd "$(dirname "$0")/.."

SDK_FLAGS=$(Scripts/sdk-flags.sh)

swift build -c release $SDK_FLAGS
BIN=$(swift build -c release $SDK_FLAGS --show-bin-path)

APP=build/PFGUI.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/PFGUI" "$APP/Contents/MacOS/PFGUI"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$APP" >/dev/null 2>&1

echo "Built $APP"
