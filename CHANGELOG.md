# Changelog

What changed for the people who use margin., newest first. The numbers follow [Semantic Versioning](https://semver.org): before 1.0, anything may still change.

## [Unreleased]

- **A document can't get stuck waiting for its fonts.** If many pages asked for a font at the same moment, macOS could leave all of them without an answer. The app now asks once by itself when it starts, which takes a few thousandths of a second.
- **Escape works right after a note in the margin.** With *Reduce Motion* on, the keys went nowhere once a note was done: Escape didn't put the tool away, and the letters of the tools did nothing until the next click.
- **A command right after *Fit the Page* is about the page you see.** With *Reduce Motion* on, one that came within a tenth of a second could be about another page.
- **No false alarm after a full disk.** If the app ended before a document with an added photo or file was saved for the first time, and the disk was full at the next start, it later said that something else had deleted that file. It had tidied up itself, and nothing you had saved was missing.

## [0.9.1] - 2026-12-21

**A new icon:** the *m.* of the wordmark, cream and rust on the deep sage of the app. At the smallest sizes, in Finder lists and menus, its letters are drawn heavier so they stay clear.

## [0.9.0] - 2026-12-20

The first version for other people.

**Highlights**

- Every tool in sight, with its name, in one toolbar.
- Fill in a form blank by blank, with your saved details proposed where they fit.
- Black out what is private, and see the copy before it leaves.
- Page numbers and a watermark, the way Word does them.
- Your work saves itself, and *Revert to Original* is always there.
- Opens PDFs of up to 10,000 pages.

### The window

- **Every tool is in sight, with its name**, in a toolbar over the page. Colours and sizes sit right under it, never over the paper.
- **The page goes with the window.** It stays as large as it can be, with nothing over it. A size you choose stays; a double click on the number gives it back.
- **The margin says what to do next**, with the button for it. It gives its room to the page when it has nothing to say.
- **Fewer messages**, and never two at once. *Undo* is always in the title bar.
- **A large screen is used**: larger previews, a wider margin, and the whole page in view.
- **Go on where you left off.** What you opened last is listed with its first page.

### Forms and signing

- **Go through a form blank by blank.**
  - Your saved details show in each blank they fit, pale, until you say yes.
  - Return uses them, Delete leaves the blank empty, or type something else.
  - *Use all the rest* fills in what is left in one go.
  - Your address only goes where it is yours: not under *Your employer*, *Emergency contact* or *Former addresses*, and never twice for different questions.
- **Put today's date** on a line with two clicks.
- **Yours** opens your saved details, signatures and stamps, to drag onto the page.

### Pages

- **Turn, leave out or delete a page** with the signs on its preview. A page that is left out stays in your document, but not in the copy you send.
- **Pick pages for a new PDF.** Click the ones you want, or type *1-3, 7-9*. Then pick others for somebody else.
- **Page numbers, as in Word and Google Docs**, with *Numbers* in the toolbar.
  - Top or bottom; left, centre, right, or alternating on facing pages.
  - *Page 1 of 9*, *i ii iii*, or your own words.
  - All pages or some, starting at any number, in the page's font or your own.
  - The pages show them while you choose. A click on any of them changes them all, and they follow when pages move.
- **Watermark** has the same choices, across the page or straight.
- **Correct a printed line** with a click on it, also on a scan.

### Before anything leaves

- **See every private detail that was found**, kind by kind, before anything is blacked out.
- **See the pages and the copy side by side** before you send it.

### Saving

- **You can see that your work is saved.** *Saved* stands beside the name. A press on it says when, shows your original in Finder, and can forget the document. If something can't be saved, it says why.
- **One folder for finished PDFs.** Chosen once, then *Save in margin* is one press. A name that is taken gets a number; nothing is ever replaced.
- **Finished PDFs in the settings.** Choose another folder, or switch between saving there and choosing each time, without losing it.
- **Revert to Original**, under *Saved* and in the File menu.
  - It says first what goes, page numbers and the watermark included.
  - Undo brings it all back, and your work before it stays as earlier work.
  - A document made by joining files goes back to what was joined.
- **Continue, or start fresh.** Opening a PDF you worked on, you choose. Starting fresh keeps the earlier work, a press on *Saved* away.

### Everything it does

| Part | What it does |
| :-- | :-- |
| **Reading** | One long sheet, page by page or all at once. Dark paper, contents, bookmarks, links, a magnifier, and reading aloud. |
| **Notes** | In the margin beside their words, with highlights and other people's comments in one list. |
| **Scans** | Searched, selected and copied from, read on your Mac. Crooked ones are straightened. |
| **Forms** | Finds the blanks printed on a page, names them, and sets answers in the font of the form. |
| **Signing** | Draw your name once. After that, a click on a line puts it there. |
| **Marks** | Drawing, typing, shapes, stamps, page numbers, a watermark, and changing printed words. |
| **Blacking out** | Takes away what is underneath, one word at a time or everything of one kind, and offers to cover the same thing elsewhere. |
| **Pages** | Reorder, turn, crop, leave out, delete, add from PDFs and photos. Join, split and compare files. |
| **Long documents** | Up to 10,000 pages, and thousands of places blacked out or filled in at once. |
| **Copies** | Every copy is read back to you first. Smaller, locked with a password, or saved as pictures. |
| **Privacy** | Work saved by itself, encrypted on your Mac. Your PDFs are never changed. No account, no tracking, no internet. |

A made-up form is included to try it on.
