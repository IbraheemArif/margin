#!/bin/bash
# Shows what the login Keychain does with the key of a sandboxed app that was built on this Mac
# without a certificate, and what happens to that key when the app is built again.
#
# It makes one Keychain item of its own and deletes it. macOS makes a sandbox folder for the test app
# in ~/Library/Containers, and only you can delete that one.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build --product store-check
binary="$(swift build --show-bin-path)/store-check"
work="$(mktemp -d)"
service="store-check.$(uuidgen)"

cat >"$work/entitlements.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>com.apple.security.app-sandbox</key>
	<true/>
	<key>com.apple.security.files.user-selected.read-write</key>
	<true/>
</dict>
</plist>
PLIST

# Two builds of the same app. Only the version differs, which is enough for another signature.
for build in 1 2; do
  contents="$work/$build/StoreCheck.app/Contents"
  mkdir -p "$contents/MacOS"
  cp "$binary" "$contents/MacOS/StoreCheck"
  plutil -create xml1 "$contents/Info.plist"
  plutil -insert CFBundleIdentifier -string "org.example.store-check" "$contents/Info.plist"
  plutil -insert CFBundleExecutable -string "StoreCheck" "$contents/Info.plist"
  plutil -insert CFBundlePackageType -string "APPL" "$contents/Info.plist"
  plutil -insert CFBundleVersion -string "$build" "$contents/Info.plist"
  codesign --force --options runtime --entitlements "$work/entitlements.plist" --sign - \
    "$work/$build/StoreCheck.app" 2>/dev/null
done

ask() { "$work/$1/StoreCheck.app/Contents/MacOS/StoreCheck" keychain "$2" "$service"; }
trap 'ask 1 delete >/dev/null 2>&1 || true; rm -rf "$work"' EXIT

failed=0
expect() {
  local build="$1" action="$2" wanted="$3" got
  got="$(ask "$build" "$action" 2>&1)" || true
  if [[ "$got" == $wanted ]]; then echo "ok      build $build, $got"; else
    echo "FAILED  build $build, $got (expected: $wanted)"
    failed=1
  fi
}

expect 1 where "in the sandbox"
expect 1 load "load: no key"
expect 1 create "create: a key (*)"
made="$(ask 1 load)"
expect 1 load "load: a key (*)"
expect 1 create "create: ${made#load: }"

echo "The app is built again:"
expect 2 where "in the sandbox"
expect 2 load "load: keyRefused"
expect 2 create "create: keyRefused"
expect 2 look "look: 0"
expect 2 put-back "put-back: keyDoesNotFit"
expect 1 load "$made"
expect 2 delete "delete: done"
expect 1 load "load: no key"
expect 1 look "look: -25300"
expect 1 put-back "put-back: it was gone"
expect 1 load "load: a key (*)"
expect 1 delete "delete: done"

echo "The whole store, with its key in the login Keychain:"
expect 2 store "store: saved and found 7, its file can be found again: true"
expect 2 load "load: no key"

echo "The other Keychain, without a provisioning profile (-25300 is not found, -34018 not entitled):"
expect 1 data-protection "data protection Keychain: looking gives -25300, adding gives -34018"
exit "$failed"
