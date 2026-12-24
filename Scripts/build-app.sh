#!/bin/bash
# Builds the app in the project folder, signed for this Mac only.
# Set SIGNING_IDENTITY to sign with a certificate instead, and UNIVERSAL=1 to build for Macs with
# Intel processors too.
set -euo pipefail
cd "$(dirname "$0")/.."

name="$(plutil -extract CFBundleName raw Resources/Info.plist)"
executable="$(plutil -extract CFBundleExecutable raw Resources/Info.plist)"
app="$name.app"

build=(swift build -c release --product "$executable")
[[ -z "${UNIVERSAL:-}" ]] || build+=(--arch arm64 --arch x86_64)
"${build[@]}"

# Made anew each time, so that nothing from an older build is left in it.
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/Fonts"
cp Resources/Info.plist "$app/Contents/Info.plist"
# The day the version was released, for *About*. One that has none yet in the changelog isn't released.
version="$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)"
day="$(sed -n "s/^## \[$version\] - \([0-9-]*\)$/\1/p" CHANGELOG.md)"
if [[ -n "$day" ]]; then
  plutil -insert MarginVersionDate -string "$day" "$app/Contents/Info.plist"
elif [[ -n "${SIGNING_IDENTITY:-}" ]]; then
  echo "CHANGELOG.md doesn't say on which day $version is released." >&2
  exit 1
fi
cp Resources/AppIcon.icns "$app/Contents/Resources/"
# The font goes with its licence.
cp Sources/MarginUI/Fonts/MarginDisplay.ttf Sources/MarginUI/Fonts/MarginDisplay-OFL.txt \
  "$app/Contents/Resources/Fonts/"
cp "$("${build[@]}" --show-bin-path)/$executable" "$app/Contents/MacOS/"
# The symbols hold folder names from the Mac that built it.
strip -S -x "$app/Contents/MacOS/$executable"

sign=(codesign --force --options runtime --entitlements Resources/Margin.entitlements)
# Apple only accepts a signature that says when it was made.
[[ -z "${SIGNING_IDENTITY:-}" ]] || sign+=(--timestamp)
"${sign[@]}" --sign "${SIGNING_IDENTITY:--}" "$app"
Scripts/check-app.sh "$app"
