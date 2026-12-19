#!/bin/bash
# Builds the app in the project folder, signed for this Mac only.
# Set SIGNING_IDENTITY to sign with a certificate instead.
set -euo pipefail
cd "$(dirname "$0")/.."

name="$(plutil -extract CFBundleName raw Resources/Info.plist)"
executable="$(plutil -extract CFBundleExecutable raw Resources/Info.plist)"
app="$name.app"

swift build -c release --product "$executable"

# Made anew each time, so that nothing from an older build is left in it.
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/Fonts"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/AppIcon.icns "$app/Contents/Resources/"
# The font goes with its licence.
cp Sources/MarginUI/Fonts/MarginDisplay.ttf Sources/MarginUI/Fonts/MarginDisplay-OFL.txt \
  "$app/Contents/Resources/Fonts/"
cp "$(swift build -c release --show-bin-path)/$executable" "$app/Contents/MacOS/"
# The symbols hold folder names from the Mac that built it.
strip -S -x "$app/Contents/MacOS/$executable"

codesign --force --options runtime --entitlements Resources/Margin.entitlements \
  --sign "${SIGNING_IDENTITY:--}" "$app"
Scripts/check-app.sh "$app"
