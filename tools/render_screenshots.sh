#!/usr/bin/env bash
# Renders the README screenshots into docs/screenshots/ from sample data (debug build only).
# The app runs from a temporary bundle with its own bundle ID, so it shares no preferences
# or Keychain items with the installed app, and it never reads the Keychain at all.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c debug
BUNDLE=".build/screenshots/PersonalToolsScreenshots.app"
rm -rf "$BUNDLE"
mkdir -p "$BUNDLE/Contents/MacOS"
cp .build/debug/PersonalTools "$BUNDLE/Contents/MacOS/"
cp Resources/Info.plist "$BUNDLE/Contents/"
plutil -replace CFBundleIdentifier -string "id.rezajuliandri.personaltools.screenshots" "$BUNDLE/Contents/Info.plist"
codesign --force --sign - "$BUNDLE"
"$BUNDLE/Contents/MacOS/PersonalTools" --render-screenshots "$PWD/docs/screenshots"
rm -rf "$BUNDLE"
