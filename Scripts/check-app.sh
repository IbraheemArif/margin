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

# Exactly the two that are meant to be there. A network entitlement would make this fail.
asked="$(plutil -convert xml1 -o - "$project/Resources/Margin.entitlements")"
given="$(codesign --display --entitlements - --xml "$app" 2>/dev/null | plutil -convert xml1 -o - -)"
[[ "$given" == "$asked" ]] || fail "The entitlements are $given and should be $asked."

# Anything left from an older build would be signed along with the rest.
found="$(cd "$app" && find . -type f | LC_ALL=C sort)"
expected="./Contents/Info.plist
./Contents/MacOS/$(plutil -extract CFBundleExecutable raw "$app/Contents/Info.plist")
./Contents/Resources/AppIcon.icns
./Contents/Resources/Linden Court - working packet.pdf
./Contents/Resources/Wordmark.png
./Contents/_CodeSignature/CodeResources"
[[ "$found" == "$expected" ]] ||
  fail "The app holds other files than it should. Delete it and build again. Found: $found"

echo "$app is sandboxed, may only use files you choose, and can't use the network."
