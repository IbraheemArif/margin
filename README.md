# margin.

A native PDF editor for Mac, for the everyday jobs: fill in a form, sign it, draw on a page, black something out, choose which pages to send.

I needed this tool myself, and I hope it helps other people too. It is free, it runs on your Mac, and it never uploads your files: macOS doesn't let it use the network. All it may do is read and write the files you choose, and print.

> **This is an early version.** It does whole jobs from start to finish, but it has only been tried on made-up documents, and nobody independent has reviewed it. Please don't rely on it yet to remove sensitive information from a real document.

![The margin. window with a rental agreement open](docs/window.png)

## What works today

- **Open** a PDF, also a locked one, or a photo of a page. Each has a window of its own, or a tab.
- **Scroll and zoom** one long sheet of pages. They are drawn sharp at every size, also in a document with 500 pages.
- **Select** the words of a page to copy them, look them up or mark them.
- **Draw** with a pen, a highlighter, arrows, boxes and circles. A rough circle, box, line or arrow becomes a clean one when you hold still at the end, and Undo gives back yours. The highlighter takes whole words.
- **Type** on the page itself.
- **Fill** in a form: Tab goes to what waits next, and one letter goes in each square where there are squares.
- **Find** words, also the ones you wrote yourself. It says which pages it can't read.
- **Sign.** Draw your name once. After that, a click on a line puts it there.
- **Black out** whole words, or any part of a page. If the same is written elsewhere, it offers to cover that too, and says so once more before the copy is sent.
- **Choose pages.** Reorder them, turn them, hold them back, drop PDFs and photos between them, save some as a PDF of their own, or drag a page out to Finder.
- **The margin** beside the paper lists what still needs you and what you hold back, level with the place it is about. Where it knows no blanks, it says which page you are on.
- **One last look.** Before a copy can be sent or saved, it is opened again and read back to you.
- **Print** what would be sent, with the Mac's own print panel.
- **It keeps your work** by itself, encrypted on this Mac and apart from your PDFs. Quit whenever you like: the next time, everything is where it was and you go on reading where you stopped, also if the file was renamed or moved. **Forget** really deletes it.
- Undo without a limit, and everything can be done with the keyboard and with VoiceOver.

## What isn't there yet

- **Finding blanks.** So far it only knows the blanks of its own sample form. On any other document, pick up Fill and click where you want to write.
- **Scans.** Find, selecting, the highlighter and the black bars know only words that are text in the PDF. Crooked pages can't be straightened yet.
- Blacking out that keeps the rest of the text as it was. Today such a copy is made of pictures.

## Build it

You need Xcode 26. The app is made for macOS 14 or newer, but so far it has only been run on macOS 26.

```sh
Scripts/build-app.sh
open Margin.app
```

The build is signed only for your own Mac. Your work is locked with a key in your Keychain, and to macOS every such build is another app: after a new one it asks for your login password before it hands over the key. Set `SIGNING_IDENTITY` to a certificate of your own to avoid that.

## How a copy is made

Your original is never changed. There is nothing to save: Command-S makes a copy, and so does **Send a copy**. A copy is a new PDF, drawn from scratch with only the pages you kept.

Text in it can still be searched and selected. Links, bookmarks, comments, attachments and the document's title and author are not copied across, and filled-in forms become part of the page. A digital signature and a password don't go along either. If your PDF has any of this, the last look names it, except for the title and author.

Things hidden on the pages you keep do stay, such as text under a drawn shape or the location inside a photo. One trace of a removed page can stay too: a font it shared with a kept page may still show which letters it used. [SECURITY.md](SECURITY.md) has the whole list.

## How blacking out works

Drawing a black box over text in a PDF normally leaves the text in the file. When something is blacked out, margin. makes every page of the copy into a picture, writes the black into it, and only then does anything else with it. Print is kept at 300 dpi, photos and scans at 200. The original text, links, forms, attachments and metadata are not copied across.

So that the copy can still be searched, your Mac reads the finished pictures and adds the words it finds. It never sees what is under the black.

Up to 300 pages can be sent this way at a time, and up to 500 in an ordinary copy. Very large pages get fewer dots, and a page that would need less than 144 dpi is refused: about 31 by 31 inches.

## Check it yourself

`Samples/` has a made-up three-page document with a marker hidden in four places: visible text, invisible text, metadata and an attachment. This exports it with the same code the window uses, then has two other PDF libraries look for the marker in the copies. You need Python 3.11 or newer.

```sh
Scripts/check-export.sh
```

`swift test` runs the app's own tests. Some of them work the real window with a pointer and a keyboard of their own, in a window that can't be seen. `swift run desk-check jobs` shows two whole jobs done that way, step by step.

## Files

| File | What it is |
| --- | --- |
| `Sources/MarginCore` | Pages, marks, undo and exporting |
| `Sources/MarginUI` | The views, which know nothing about PDFs |
| `Sources/MarginApp` | The app: windows, the desk the pages lie on, tools and menus |
| `Sources/PrivateStore` | Keeps your work, details and signatures, encrypted |
| `Sources/Margin` | Starts it |
| `Tests` | Tests for all of them |
| `Scripts/build-app.sh` | Builds, signs and checks `Margin.app` |
| `Scripts/check-export.sh` | Checks exported copies for anything left behind |
| `Scripts/make_sample.py` | Makes the sample document |

[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) explains how it fits together, [docs/storage](docs/storage/README.md) how your work is kept, [docs/DESIGN.md](docs/DESIGN.md) how it should look, and [CONTRIBUTING.md](CONTRIBUTING.md) how to help.

## Licence

[GPL-3.0-or-later](LICENSE): use it, change it and share it, and keep what you share open too. The font Margin Display has a licence of its own, the [SIL Open Font License](Sources/MarginUI/Fonts/MarginDisplay-OFL.txt). The name and icon are separate, see [TRADEMARKS.md](TRADEMARKS.md).
