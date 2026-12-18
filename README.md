# margin.

A native PDF editor for Mac, for the everyday jobs: draw on a page, sign it, black something out, choose which pages to send.

I needed this tool myself, and I hope it helps other people too. It is free, it runs on your Mac, and it never uploads your files: macOS doesn't let it use the network.

> **This is an early version.** It works, but it is small, and it has only been checked on the sample document and on made-up test files. Please don't rely on it yet to remove sensitive information from a real document.

![The margin. window with a sample floor plan open](docs/window.png)

## What works today

- Open a PDF, add another PDF to it, extract a page, reorder pages, remove pages.
- Pen, highlighter, arrow, rectangle, ellipse and text notes
- A signature drawn on the page
- Blacking out, with an export that removes what is underneath
- Undo

## What is planned

- Forms: finding the lines, boxes and ticks on a page and setting your answers exactly on them
- A margin beside the page that lists what still needs you and holds what you are not sending
- A signature you can reuse, and your own details ready to fill in
- Straightening scans
- Blacking out that keeps the rest of the text searchable

## Build it

You need Xcode 26. The app is made for macOS 14 or newer, but so far it has only been run on macOS 26.

```sh
Scripts/build-app.sh
open Margin.app
```

The app opens with a made-up sample document to try things on. The build is signed only for your own Mac.

## How exporting works

Your original is never changed. An export is a new PDF, drawn from scratch with only the pages you kept.

Text in it can still be searched and selected. Links, bookmarks, comments, attachments and the document's title and author are not copied across, and filled-in forms become part of the page.

Things hidden on the pages you keep do stay, such as text under a drawn shape or the location inside a photo. One trace of a removed page can stay too: a font it shared with a kept page may still show which letters it used. [SECURITY.md](SECURITY.md) has the whole list.

## How blacking out works

Drawing a black box over text in a PDF normally leaves the text in the file. When a page has something blacked out, margin. exports a new PDF in which every page is a picture at 144 dpi. The original text, links, forms, attachments and metadata are not copied across.

That has a cost: the exported copy can't be searched or selected. It also has limits:

- Up to 100 pages, and up to 20 megapixels a page
- Upright pages with a standard crop only. The app refuses to export others this way.

## Check it yourself

`Samples/` has a made-up three-page document with a marker hidden in four places: visible text, invisible text, metadata and an attachment. This exports it with the same code the window uses, then has two other PDF libraries look for the marker in the copies. You need Python 3.11 or newer.

```sh
Scripts/check-export.sh
```

`swift test` runs the app's own tests. They look in many more places.

## Files

| File | What it is |
| --- | --- |
| `Sources/MarginCore` | Pages, marks, undo and exporting |
| `Sources/Margin` | The window, built on AppKit |
| `Tests` | Tests for `MarginCore` |
| `Scripts/build-app.sh` | Builds, signs and checks `Margin.app` |
| `Scripts/check-export.sh` | Checks exported copies for anything left behind |
| `Scripts/make_sample.py` | Makes the sample document |

[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) explains how it fits together, and [CONTRIBUTING.md](CONTRIBUTING.md) how to help.

## Licence

[GPL-3.0-or-later](LICENSE): use it, change it and share it, and keep what you share open too. The name and icon are separate, see [TRADEMARKS.md](TRADEMARKS.md).
