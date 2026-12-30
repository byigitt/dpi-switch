#!/bin/bash
# Builds DPI Switch and installs it into /Applications.
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
app="build/DPI Switch.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp Info.plist "$app/Contents/"
cp "$(swift build -c release --show-bin-path)/DPISwitch" "$app/Contents/MacOS/"
codesign --force --sign - "$app"

# Quitting restores the network settings, so wait for it before replacing the app.
if pkill -x DPISwitch; then
    while pgrep -qx DPISwitch; do sleep 0.2; done
fi
rm -rf "/Applications/DPI Switch.app"
cp -R "$app" /Applications/
open "/Applications/DPI Switch.app"
