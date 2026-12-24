<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/art/wordmark-light.svg">
    <img src="docs/art/wordmark.svg" alt="margin." width="280">
  </picture>
</p>

<p align="center">
  <b>A native PDF editor for Mac.</b><br>
  Mark it up, fill it in, sign it and send it.<br>
  Whatever you would rather keep stays in the margin.
</p>

<p align="center">
  <a href="https://github.com/IbraheemArif/margin/releases/latest/download/Margin.dmg"><img alt="Download for Mac" src="https://img.shields.io/badge/Download_for_Mac-free-1C302C?style=for-the-badge"></a>
</p>

<p align="center">
  <img alt="macOS 14 or later" src="https://img.shields.io/badge/macOS-14_or_later-3D5A52?style=flat-square">
  <img alt="Apple silicon and Intel" src="https://img.shields.io/badge/Apple_silicon_and_Intel-3D5A52?style=flat-square">
  <img alt="Notarized by Apple" src="https://img.shields.io/badge/notarized_by_Apple-3D5A52?style=flat-square">
  <a href="LICENSE"><img alt="Licence GPL-3.0" src="https://img.shields.io/badge/licence-GPL--3.0-3D5A52?style=flat-square"></a>
</p>

> [!IMPORTANT]
> **0.9.1 and blacking out:** words that you black out on one page and that also stand on another aren't always pointed out to you. Look through the other pages before you send. [Which cases, and what to do](https://github.com/IbraheemArif/margin/releases/tag/v0.9.1). The repair, 0.9.2, is being tested.

<p align="center">
  <a href="https://getmargin.ca">Website</a> &nbsp;·&nbsp;
  <a href="https://github.com/IbraheemArif/margin/releases">What's new</a> &nbsp;·&nbsp;
  <a href="ROADMAP.md">Roadmap</a> &nbsp;·&nbsp;
  <a href="CONTRIBUTING.md">Help make it</a>
</p>

https://github.com/user-attachments/assets/b836b7f1-fef5-4119-bd5d-e644bd4de581

![The margin. window: a rental agreement with a circled date, two blacked-out details, and the margin saying that one signature is still missing](docs/window.png)

> [!IMPORTANT]
> **This is an early version.** It does whole jobs from start to finish, but it has only been tried on made-up documents, and nobody independent has reviewed it yet. Please don't rely on it yet to remove sensitive information from a real document.

## Why margin.

| Stays on your Mac | Leaves nothing behind | Free and open |
| :-- | :-- | :-- |
| No account and no upload. macOS doesn't even let it use the internet. | Blacked-out words are gone from the copy, not just covered. Every copy is read back to you first. | Use it, read it, change it. Anyone can check how it treats a private page. |

## What it does

| Every PDF | |
| :-- | :-- |
| **Read** | One long sheet, page by page, or all pages at once. Dark paper, contents, links and a magnifier. |
| **Notes** | Write beside the words. Highlights, notes and other people's comments in one list. |
| **Find** | Every place in a list. Scans are read on your Mac, and crooked ones straightened. |
| **Draw and type** | Pens, shapes, stamps, page numbers and a watermark. What you type matches the print around it. |
| **Edit text** | Click a printed line and type. The old words are gone from the copy. |
| **Pages** | Turn, move, crop, leave out, add from PDFs and photos. Join, split and compare files. |
| **Pick pages** | Click the ones you want, or type *1-3, 7-9*, for a PDF of their own. |

| Forms | |
| :-- | :-- |
| **Fill in** | Finds the blanks printed on the page, also where the PDF has no fields. One letter per square. |
| **Go through** | Shows your saved details in each blank they fit. Return uses them, Delete leaves it empty. |
| **Sign and date** | Draw your name once. After that, one click puts it on a line. |

| Before anything leaves | |
| :-- | :-- |
| **Black out** | Words or areas. *Find private* lists names, numbers and addresses before it covers them. |
| **One last look** | Every copy is opened again and read back to you, beside the pages that go out. |
| **Finished PDFs** | One folder and one press. Nothing is ever replaced. Smaller, locked or as pictures, if you like. |

**Your work saves itself**, encrypted on this Mac and apart from your PDFs, which are never changed. Undo has no limit, and nearly everything works with the keyboard and VoiceOver.

## Install

1. [Download `Margin.dmg`](https://github.com/IbraheemArif/margin/releases/latest/download/Margin.dmg) (about 12 MB).
2. Open it and drag **margin.** to Applications.

It needs macOS 14 or later, on an Apple silicon or Intel Mac. Each release lists the checksum of its disk image.

## Not there yet

- A page with something blacked out is sent as a picture, with its visible words added back for searching.
- Photos taken at an angle are turned straight, but not flattened.
- Translating, and signing on paper in front of the camera. See the [roadmap](ROADMAP.md).

## More about it

<details>
<summary><b>How a copy is made</b></summary>

<br>

Your original is never changed. Your work is saved by itself, so Command-S makes a copy, and so does **Send a copy**. A copy is a new PDF, drawn from scratch with only the pages you kept.

- Text in it can still be searched and selected.
- Links, bookmarks, comments, attachments, the title and the author are not copied across. Filled-in forms become part of the page. A digital signature and a password don't go along either. If your PDF has any of this, the last look names it, except for the title and author.
- Things hidden on the pages you keep do stay, such as text under a drawn shape or the location inside a photo. A font that a removed page shared with a kept one may still show which letters it used.

[SECURITY.md](SECURITY.md) has the whole list.

</details>

<details>
<summary><b>How blacking out works</b></summary>

<br>

Drawing a black box over text in a PDF normally leaves the text in the file. When something is blacked out, margin. makes every page of the copy into a picture, writes the black into it, and only then does anything else with it.

- Print is kept at 300 dpi, photos and scans at 200.
- The original text, links, forms, attachments and metadata are not copied across.
- So that the copy can still be searched, your Mac reads the finished pictures and adds the words it finds. It never sees what is under the black.
- Up to 300 pages can be sent this way at a time, and up to 10,000 in an ordinary copy. A page that would get less than 144 dpi is refused: about 31 by 31 inches.

</details>

<details>
<summary><b>Build it, and check it yourself</b></summary>

<br>

You need Xcode 26. The app is made for macOS 14 or newer.

```sh
Scripts/build-app.sh
open Margin.app
```

The build is signed only for your own Mac. Your work is locked with a key in your Keychain, and to macOS every such build is another app, so after a new one it asks for your login password. Set `SIGNING_IDENTITY` to a certificate of your own to avoid that.

`Samples/` has a made-up document with a marker hidden in four places: visible text, invisible text, metadata and an attachment. This exports it with the same code the window uses, then has two other PDF libraries look for the marker in the copies. It needs Python 3.11 or newer.

```sh
Scripts/check-export.sh
```

`Scripts/test.sh` runs the app's own tests. Some of them work the real window with a pointer and a keyboard of their own, in a window that can't be seen. `swift run desk-check jobs` shows two whole jobs done that way, step by step.

</details>

<details>
<summary><b>Where things are</b></summary>

<br>

| Folder | What it is |
| :-- | :-- |
| `Sources/MarginCore` | Pages, marks, undo and exporting |
| `Sources/MarginUI` | The views, which know nothing about PDFs |
| `Sources/MarginApp` | The app: windows, the desk the pages lie on, tools and menus |
| `Sources/PrivateStore` | Keeps your work, details and signatures, encrypted |
| `Tests` | Tests for all of them |
| `Scripts` | Building, checking exports, making releases |

[ARCHITECTURE.md](docs/ARCHITECTURE.md) explains how it fits together, [storage](docs/storage/README.md) how your work is saved, [DESIGN.md](docs/DESIGN.md) how it should look, and [PERFORMANCE.md](docs/PERFORMANCE.md) what large documents cost.

</details>

## Licence

[GPL-3.0-or-later](LICENSE): use it, change it and share it, and keep what you share open too. The font Margin Display has its own licence, the [SIL Open Font License](Sources/MarginUI/Fonts/MarginDisplay-OFL.txt). The name and icon are separate, see [TRADEMARKS.md](TRADEMARKS.md).

<sub>I needed this tool myself, and I hope it helps other people too.</sub>
