# margin.

A native PDF editor for Mac. Read and mark up anything, fill in and sign a form, black something out for good, and choose which pages to send.

I needed this tool myself, and I hope it helps other people too. It is free, it runs on your Mac, and it never uploads your files: macOS doesn't let it use the network. All it may do is read and write the files you choose, and print.

> **This is an early version.** It does whole jobs from start to finish, but it has only been tried on made-up documents, and nobody independent has reviewed it. Please don't rely on it yet to remove sensitive information from a real document.

![The margin. window with a rental agreement open](docs/window.png)

## What it does

**For every PDF**

- **Every tool is in sight, with its name**, in a toolbar over the page. Nothing has to be looked for.
- **Read** it as one long sheet, one page at a time, as a grid of all pages, or on dark paper at night. Contents, bookmarks and links work, and a magnifier is there for small print.
- **Write in the margin.** Select words and write a note beside them. Your highlights and notes are listed there with the words themselves, and so are comments that other people left in the file.
- **Find** words, and see every place in a list. Scans are read too, on your Mac, so you can search, select and copy from them. A crooked one is straightened with one click.
- **Draw and type** on the page: pens, a highlighter that takes whole words, lines, arrows, shapes, stamps, page numbers and a watermark. What you type takes the font, size and ink of the print around it.
- **Change printed words.** Press *Edit text*, click the line, and type. The old words are gone from the copy.
- **Pages.** Turn, leave out or delete one with the signs on its preview, drag it to another place, crop it, or add pages from other PDFs and from photos. A page that is left out stays in your document, but isn't in the copy you send. Join files, or split one by chapter, by size or every few pages.
- **Pick pages** for a PDF of their own: click the ones you want, or type *1-3, 7-9*, and save or send them. Then pick others for somebody else.
- **Compare** two versions, with what changed listed in the margin. **Copy a table** as a table.

**For forms**

- It finds the blanks that are printed on the page, also where the PDF has no fields, and names them from the words beside them. Tab goes to what waits next, and one letter goes in each square where there are squares.
- **Go through**, at the top of the margin, takes you from one blank your saved details fit to the next and shows them there. Return uses them, Delete leaves the blank empty. Nothing is saved unless you choose to.
- **Sign** by drawing your name once. After that, a click on a line puts it there. **Date** does the same with today's date, written the way the form asks for it.

**Before anything leaves**

- **Black out** words or areas. **Find private** looks for names, numbers and addresses on all pages and lists each one beside the page before it covers them together. What was underneath is gone from the copy.
- **One last look.** Before a copy can be sent, saved or printed, it is opened again and read back to you, beside the pages that go out.
- **One folder for finished PDFs**, if you like. The first time you save a copy you are asked, and from then on **Save in margin** puts it there with one press, and never in the place of another file. *Save as…* asks for the name and the place.
- The copy can be made smaller, locked with a password, or saved as pictures. Your original is never changed.

**Your work is saved** by itself, encrypted on this Mac and apart from your PDFs. *Saved* beside the name says so, and when. Quit whenever you like: the next time, everything is where it was, also if the file was renamed or moved. Open a PDF you have worked on, and you choose between going on with that and **starting fresh**. Either way nothing is lost: *Saved* leads back to the other one. **Forget** really deletes it. Undo has no limit, and nearly everything can be done with the keyboard and with VoiceOver.

## What isn't there yet

- A page with something blacked out on it can't keep the rest of its text as it was. Such a copy is made of pictures, with the words that can still be seen added again.
- Photos that were taken at an angle are turned straight, but not flattened.
- Translating, and signing by holding paper up to the camera.

## Build it

You need Xcode 26. The app is made for macOS 14 or newer, but so far it has only been run on macOS 26.

```sh
Scripts/build-app.sh
open Margin.app
```

The build is signed only for your own Mac. Your work is locked with a key in your Keychain, and to macOS every such build is another app: after a new one it asks for your login password before it hands over the key. Set `SIGNING_IDENTITY` to a certificate of your own to avoid that.

## How a copy is made

Your original is never changed. Your work on it is saved by itself, so Command-S makes a copy, and so does **Send a copy**. A copy is a new PDF, drawn from scratch with only the pages you kept.

Text in it can still be searched and selected. Links, bookmarks, comments, attachments and the document's title and author are not copied across, and filled-in forms become part of the page. A digital signature and a password don't go along either. If your PDF has any of this, the last look names it, except for the title and author.

Things hidden on the pages you keep do stay, such as text under a drawn shape or the location inside a photo. One trace of a removed page can stay too: a font it shared with a kept page may still show which letters it used. [SECURITY.md](SECURITY.md) has the whole list.

## How blacking out works

Drawing a black box over text in a PDF normally leaves the text in the file. When something is blacked out, margin. makes every page of the copy into a picture, writes the black into it, and only then does anything else with it. Print is kept at 300 dpi, photos and scans at 200. The original text, links, forms, attachments and metadata are not copied across.

So that the copy can still be searched, your Mac reads the finished pictures and adds the words it finds. It never sees what is under the black.

Up to 300 pages can be sent this way at a time, and up to 10,000 in an ordinary copy. Very large pages get fewer dots, and a page that would need less than 144 dpi is refused: about 31 by 31 inches.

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

[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) explains how it fits together, [docs/storage](docs/storage/README.md) how your work is saved, [docs/DESIGN.md](docs/DESIGN.md) how it should look, [CONTRIBUTING.md](CONTRIBUTING.md) how to help, and [ROADMAP.md](ROADMAP.md) what comes next.

## Licence

[GPL-3.0-or-later](LICENSE): use it, change it and share it, and keep what you share open too. The font Margin Display has a licence of its own, the [SIL Open Font License](Sources/MarginUI/Fonts/MarginDisplay-OFL.txt). The name and icon are separate, see [TRADEMARKS.md](TRADEMARKS.md).
