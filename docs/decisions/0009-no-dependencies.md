# 0009: No dependencies

Since the first commit, 18 December 2026.

## What was decided

`Package.swift` names no other package. The app is made of its own code and of what macOS brings along.

## Why

Nobody wrote down why. What can be seen to follow is above all that everything that treats a private page is either in this repository or part of macOS, so it can be read or is trusted already.

## What else there was

For the checks around the app, packages by others are used on purpose: pypdf and PDFium look for leftovers in copies, because they share nothing with it, and dmgbuild makes the disk image. They are fixed to one version by checksum in `Scripts`, and nothing of them is in the app.

## What follows

- A build needs Xcode and nothing else, and doesn't use the network.
- `Scripts/check-app.sh` can list every file in the app: there are six.
- Some things had to be written here that a library would have, such as reading the objects of a PDF, drawing icons from SVG paths and finding blanks.
- Reading words on scans and recognising names is as good as Vision and Natural Language in the version of macOS that somebody has.
- A pull request that adds a package needs a very good reason and a new record.
