#!/bin/bash
# Shows that an app with the entitlements of this one can open a file again that it was handed
# before it was quit, also after the file was renamed and moved. That is what the list of recent
# documents needs.
#
# Set SIGNING_IDENTITY to sign with a certificate. macOS makes a sandbox folder for the test app in
# ~/Library/Containers, and only you can delete that one.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build --product store-check
binary="$(swift build --show-bin-path)/store-check"
work="$(cd "$(mktemp -d)" && pwd -P)"
key="$(openssl rand -hex 32)"
services="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework"
app="$work/FilesCheck.app"
trap '"$services/Support/lsregister" -u "$app" 2>/dev/null || true; rm -rf "$work"' EXIT

info="$app/Contents/Info.plist"
mkdir -p "$app/Contents/MacOS" "$work/somewhere else"
cp "$binary" "$app/Contents/MacOS/FilesCheck"
plutil -create xml1 "$info"
plutil -insert CFBundleIdentifier -string "org.example.files-check" "$info"
plutil -insert CFBundleExecutable -string "FilesCheck" "$info"
plutil -insert CFBundlePackageType -string "APPL" "$info"
plutil -insert LSUIElement -bool true "$info"
plutil -insert CFBundleDocumentTypes -json \
  '[{"CFBundleTypeRole":"Viewer","LSHandlerRank":"None","LSItemContentTypes":["com.adobe.pdf"]}]' \
  "$info"
codesign --force --options runtime --entitlements Resources/Margin.entitlements \
  --sign "${SIGNING_IDENTITY:--}" "$app" 2>/dev/null

# Starts the app the way Finder does, without bringing it to the front, and prints what it says.
ask() {
  local action="$1" path="$2" answer="$work/answer"
  shift 2
  : >"$answer"
  open -g -j -n -W -a "$app" --stdout "$answer" --stderr "$answer" "$@" \
    --args files "$action" "$key" "$path"
  cat "$answer"
}

failed=0
expect() {
  if [[ "$2" == "$3" ]]; then echo "ok      $1: $2"; else
    echo "FAILED  $1: $2 (expected: $3)"
    failed=1
  fi
}

before="$work/Before.pdf"
after="$work/somewhere else/After.pdf"
echo "Any contents" >"$before"
expect "handed over" "$(ask keep "$before" "$before")" "kept, with a bookmark that lasts"
mv "$before" "$after"
expect "after quitting" "$(ask find "$after")" "found and read as After.pdf"
exit "$failed"
