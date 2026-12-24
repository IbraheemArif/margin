#!/bin/bash
# Makes the disk image that people download: signed, checked by Apple, and checked again here.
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

Scripts/test.sh all -Xswiftc -warnings-as-errors
Scripts/check-export.sh
UNIVERSAL=1 Scripts/build-app.sh

# Apple looks at the app and then at the image. Both get their own stamp, so the first start works
# without the internet too.
work="$(mktemp -d)"
ditto -c -k --keepParent "$app" "$work/app.zip"
xcrun notarytool submit "$work/app.zip" --keychain-profile "$NOTARY_PROFILE" --wait
rm "$work/app.zip"
rmdir "$work"
xcrun stapler staple "$app"

Scripts/make-disk-image.sh "$app" "$image"
xcrun notarytool submit "$image" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$image"

spctl --assess --type execute --verbose "$app"
spctl --assess --type open --context context:primary-signature --verbose "$image"
shasum -a 256 "$image" | tee "$image.sha256"

# The same image without its number, for the address that always gives the newest release:
# https://github.com/IbraheemArif/margin/releases/latest/download/Margin.dmg, which the website links to.
cp "$image" "$(basename "$app" .app).dmg"
