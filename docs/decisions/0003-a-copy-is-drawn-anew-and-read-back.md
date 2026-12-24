# 0003: A copy is drawn from scratch and read back

Drawn from scratch since the first commit, 18 December 2026, and read back since later that day.

## What was decided

A copy begins as an empty PDF, and the pages that go are drawn into it. Nothing is taken out of the original. Before a copy can leave, the finished bytes are opened again and compared with what was asked for. If something is wrong, there is no copy.

## Why

The very first version, before this repository began, edited the PDF and saved it. After removing a page, the copy still had that page's bookmarks and the document's title and author. Finding everything worth deleting in a PDF means knowing every place to look. Starting with an empty file doesn't.

It is read back because the code that makes copies can be wrong, too. Stopping a good copy is a nuisance, and letting a bad one go can't be undone, so in doubt it stops.

## What else there was

- *Editing the PDF and saving it.* Tried, and given up for the reason above.

## What follows

- Links, bookmarks, fillable fields, comments, attachments and tags for screen readers aren't in the copy. Form fields become part of the page. The last look names what stays behind, except for the title and the author.
- On pages with transparency, strong colours can shift slightly.
- What is hidden on a page that is kept stays, because the page is drawn with it. [SECURITY.md](../../SECURITY.md#what-isnt) lists it.
- Each copy takes the time to make it and then to read it, and that grows with its pages. [PERFORMANCE.md](../PERFORMANCE.md) has the numbers.
- `LastLook` shares no code with `PrintedPage`, and `CopyFile` reads the bytes without a PDF library, so that one mistake doesn't hide another. That is more code to keep. What it can't notice is in [SECURITY.md](../../SECURITY.md#the-last-look).
- `CheckedCopy` has no public initializer. Saving, sending, printing and dragging a page out take nothing else, so a new way out can't forget the check.
- `export-check --try <folder>` makes and reads back both kinds of copy of every PDF in a folder, to find good copies that are stopped.

The [roadmap](../../ROADMAP.md) has a copy that keeps links, contents and fields where that is safe. That will need a record of its own.
