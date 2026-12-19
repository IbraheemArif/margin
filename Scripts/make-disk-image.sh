#!/bin/bash
# Puts the built app on a disk image, ready to be downloaded.
# Use: make-disk-image.sh <app> <disk image>
# Needs Python 3.11 or newer; set PYTHON if python3 is an older one.
# Set SIGNING_IDENTITY to sign the image as well.
set -euo pipefail
app="$(cd "$1" && pwd)"
image="$2"
here="$(cd "$(dirname "$0")" && pwd)"
work="$here/../.build/disk-image"
python="${PYTHON:-python3}"

"$python" -c 'import sys; sys.exit(sys.version_info < (3, 11))' || {
  echo "This needs Python 3.11 or newer. Set PYTHON to one and try again." >&2
  exit 1
}
"$here/check-app.sh" "$app"

mkdir -p "$work"
[[ -d "$work/python" ]] || "$python" -m venv "$work/python"
"$work/python/bin/pip" install --quiet --disable-pip-version-check \
  --require-hashes -r "$here/disk-image/requirements.txt"

name="$(plutil -extract CFBundleDisplayName raw "$app/Contents/Info.plist")"
"$work/python/bin/dmgbuild" -s "$here/disk-image/settings.py" \
  -D "app=$app" -D "here=$here/disk-image" "$name" "$image" >/dev/null

if [[ -n "${SIGNING_IDENTITY:-}" ]]; then
  codesign --force --timestamp --sign "$SIGNING_IDENTITY" "$image"
fi
hdiutil verify -quiet "$image"

# What somebody gets who opens it has to be the app that was checked, and nothing else.
mount="$(mktemp -d)"
hdiutil attach -quiet -nobrowse -readonly -mountpoint "$mount" "$image"
trap 'hdiutil detach -quiet "$mount"; rmdir "$mount"' EXIT
"$here/check-app.sh" "$mount/$(basename "$app")"
[[ "$(readlink "$mount/Applications")" == "/Applications" ]]
diff -r "$app" "$mount/$(basename "$app")"
echo "$image is ready."
