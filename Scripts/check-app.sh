#!/bin/bash
# Checks what the built app may do and what is in it.
# Use: check-app.sh <app>
set -euo pipefail
app="$1"
project="$(cd "$(dirname "$0")/.." && pwd)"

fail() {
  echo "FAILED: $1" >&2
  exit 1
}

codesign --verify --strict "$app"
signature="$(codesign --display --verbose=2 "$app" 2>&1)"
[[ "$signature" =~ flags=[^[:space:]]*runtime ]] || fail "The hardened runtime is off."

# Exactly the three that are meant to be there: the sandbox, the files someone chooses, and printing.
# A network entitlement would make this fail.
asked="$(plutil -convert xml1 -o - "$project/Resources/Margin.entitlements")"
given="$(codesign --display --entitlements - --xml "$app" 2>/dev/null | plutil -convert xml1 -o - -)"
[[ "$given" == "$asked" ]] || fail "The entitlements are $given and should be $asked."

# The tools for developers are in none of the app's files.
executable="$app/Contents/MacOS/$(plutil -extract CFBundleExecutable raw "$app/Contents/Info.plist")"
if strings -a "$executable" | grep -q -e "Harbour & Vale" -e "SampleFiles"; then
  fail "The app holds the tools or the made-up documents for developers."
fi
# It has no code of its own that could use the network, also if the sandbox weren't there.
if otool -L "$executable" | grep -q -e "Network.framework" -e "CFNetwork" -e "WebKit"; then
  fail "The app is linked with something that uses the network."
fi

# Anything left from an older build would be signed along with the rest.
found="$(cd "$app" && find . -type f | LC_ALL=C sort)"
# After notarizing, Apple's ticket is stapled on as Contents/CodeResources. It is allowed only when it is one.
if [[ -f "$app/Contents/CodeResources" ]] && xcrun stapler validate -q "$app" 2>/dev/null; then
  found="$(grep -vx "./Contents/CodeResources" <<<"$found")"
fi
expected="./Contents/Info.plist
./Contents/MacOS/$(plutil -extract CFBundleExecutable raw "$app/Contents/Info.plist")
./Contents/Resources/AppIcon.icns
./Contents/Resources/Fonts/MarginDisplay-OFL.txt
./Contents/Resources/Fonts/MarginDisplay.ttf
./Contents/_CodeSignature/CodeResources"
[[ "$found" == "$expected" ]] ||
  fail "The app holds other files than it should. Delete it and build again. Found: $found"

echo "$app is sandboxed, may only use files you choose and print, and can't use the network."
