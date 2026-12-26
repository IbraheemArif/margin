#!/bin/bash
# Makes the disk image that people download: signed, checked by Apple, and checked again here. At the end it writes down
# in docs/releases what was made and what each check said. If anything fails, it stops, and there is no record.
# docs/RELEASING.md says what has to be there first.
set -euo pipefail
cd "$(dirname "$0")/.."

: "${SIGNING_IDENTITY:?Set it to the name of a Developer ID Application certificate.}"
: "${NOTARY_PROFILE:?Set it to the name given to notarytool store-credentials.}"
[[ -z "$(git status --porcelain)" ]] || {
  echo "There are changes that aren't committed. A release is made from what everyone can see." >&2
  exit 1
}

version="$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)"
app="$(plutil -extract CFBundleName raw Resources/Info.plist).app"
grep -q "^## \[$version\]" CHANGELOG.md || {
  echo "CHANGELOG.md has nothing about $version." >&2
  exit 1
}
image="$(basename "$app" .app)-$version.dmg"
commit="$(git rev-parse HEAD)"

said="$(mktemp -d)"
trap 'rm -rf "$said"' EXIT

# Runs one check, shows what it says and keeps that for the record. If it fails, the release ends here.
check() {
  local name="$1"
  shift
  "$@" 2>&1 | tee "$said/$name"
}

# Sends something to Apple and waits. It is told apart here, because notarytool itself doesn't fail if Apple refuses.
notarize() {
  check "$1" xcrun notarytool submit "$2" --keychain-profile "$NOTARY_PROFILE" --wait
  grep -q "status: Accepted" "$said/$1" || {
    echo "Apple didn't accept $2." >&2
    exit 1
  }
}

# First, because it takes a moment and the rest takes an hour.
check github Scripts/check-github.sh "$commit"
if [[ -n "${TESTS:-}" ]]; then
  # The window takes the keyboard for half an hour, and another Mac can do that. Whatever ran there, both parts have to
  # say that they passed. The window can come in several parts side by side, and then each of them says so.
  tested="on another Mac"
  check tests "$TESTS" "$commit"
else
  tested="on this Mac"
  check tests Scripts/test.sh all -Xswiftc -warnings-as-errors
fi
[[ "$(grep -acE "Test run with [1-9][0-9]* tests? .*passed after" "$said/tests")" -ge 2 ]] || {
  echo "The tests didn't say twice that they passed: once for all but the window, and once for the window." >&2
  exit 1
}
check export Scripts/check-export.sh
# The tests aren't optimized and the app is. So two whole jobs are done with that, up to the finished copies.
check jobs swift run -c release desk-check jobs
check app env UNIVERSAL=1 Scripts/build-app.sh

# Apple looks at the app and then at the image. Both get their own stamp, so the first start works
# without the internet too.
work="$(mktemp -d)"
ditto -c -k --keepParent "$app" "$work/app.zip"
notarize apple-app "$work/app.zip"
rm "$work/app.zip"
rmdir "$work"
xcrun stapler staple "$app"

check image Scripts/make-disk-image.sh "$app" "$image"
notarize apple-image "$image"
xcrun stapler staple "$image"

check opens-app spctl --assess --type execute --verbose "$app"
check opens-image spctl --assess --type open --context context:primary-signature --verbose "$image"
shasum -a 256 "$image" | tee "$image.sha256"

# The same image without its number, for the address that always gives the newest release:
# https://github.com/IbraheemArif/margin/releases/latest/download/Margin.dmg, which the website links to.
cp "$image" "$(basename "$app" .app).dmg"

# All of that took an hour. What was tested and what was built have to be the commit that the record names.
[[ "$(git rev-parse HEAD)" == "$commit" && -z "$(git status --porcelain)" ]] || {
  echo "The files were changed while the release was made. Nothing is written down, and the image shouldn't go out." >&2
  exit 1
}

# What a check said, in one line of a table: all lines that match, or the last one.
line() {
  local lines
  if [[ -n "${2:-}" ]]; then lines="$(grep -a "$2" "$said/$1")"; else lines="$(tail -1 "$said/$1")"; fi
  sed -E 's/^[^[:alnum:]]+//; s/[|]/ /g' <<<"$lines" | paste -s -d "~" - | sed 's/~/<br>/g'
}

# What Apple said, with the number under which it can be asked again.
apple() { echo "Accepted, $(awk '$1 == "id:" { id = $2 } END { print id }' "$said/$1")"; }

mkdir -p docs/releases
record="docs/releases/$version.md"
cat >"$record" <<RECORD
# $version

Written by \`Scripts/release.sh\` when everything below had passed. It says what the script did, and not what was tried by hand.

| | |
| --- | --- |
| Version | $version, build $(plutil -extract CFBundleVersion raw Resources/Info.plist) |
| Commit | \`$commit\` |
| Image | $image, $(stat -f %z "$image") bytes |
| SHA-256 | \`$(cut -d " " -f 1 "$image.sha256")\` |
| Made | $(date -u "+%Y-%m-%d %H:%M") UTC, on macOS $(sw_vers -productVersion), with $(xcodebuild -version | paste -s -d " " -) |

| Check | What it said |
| --- | --- |
| GitHub, for this commit | $(line github "https") |
| Tests, $tested: all but the window, then the window | $(line tests "Test run with") |
| Copies, taken apart by two other PDF readers | $(line export) |
| A form and an agreement, from opening to the copy, with the optimized code | $(line jobs) |
| What the app may do | $(line app) |
| The app on the image is the one that was checked | $(line image) |
| Apple, about the app | $(apple apple-app) |
| Apple, about the image | $(apple apple-image) |
| A Mac opens the app | $(line opens-app "accepted\|source=") |
| A Mac opens the image | $(line opens-image "accepted\|source=") |
RECORD
echo "$record says what was made and checked. Commit it once the release is out."
