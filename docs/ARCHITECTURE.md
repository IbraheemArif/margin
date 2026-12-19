# How it is put together

| Part | What it does |
| --- | --- |
| `Sources/MarginCore` | Opening files, pages, marks, holding back, undo, saved work, exporting and reading copies back. It knows nothing about windows, and it is what the tests test. |
| `Sources/Margin` | The app: one window built with AppKit. It is the first one and will be replaced, so it uses only a part of what the core can do. |
| `Sources/export-check` | A command for developers. It makes the copies that `Scripts/verify_export.py` takes apart, measures exports and tries them on a folder of PDFs. It is never put in the app. |
| `Resources` | Icon, wordmark, entitlements and `Info.plist`, the only place that holds the app's name. |

## The model

A `SourceFile` is a PDF read into memory once, checked against `Limits` and never changed. A `Packet` is a list of `Page`s in the order they will be sent, from one or more source files. A `Page` shows a page of a source or a `PagePicture`, says how often it was turned here, and holds the `Mark`s made on it.

These are plain values. Pages are measured the way they are seen: upright, in points, from the bottom left. `Page.fromFile` turns the coordinates PDFKit uses into those. `Page.draw` is the only code that draws one. The window, the small pages beside it and both kinds of export use it, so what you see is what you send.

### Marks

A `Mark` has an identity that never changes and a kind: pen, highlighter, line, arrow, box, circle, text, answer, signature or black area. It can tell how far it is from a click, where its handles are and what it looks like after a drag. `Packet` puts it on a page and remembers that.

- `Stroke` smooths what the pointer reported, and no part of the line ends up more than a point from the hand. `CleanShape` says whether a rough stroke clearly was a line, arrow, box or circle, and says nothing when it is in doubt.
- An `Answer` is a value, the places of its letters and the blank it belongs to. The core doesn't look for blanks. Letters are measured with `Lettering.font`.
- A `Signature` is made of lines with a varying width and has no size until it is put on a line.
- A `Blackout` says what was under it and why, if someone told it. The core never guesses either.

When a page is turned its marks turn with it, words and signatures included.

### Holding back

A page that was taken out stays in its place in the list, but isn't sent. So it goes back beside its neighbours, however they were moved meanwhile. `Packet.heldBack` lists those pages and all black areas, and `putBack` returns either. Nothing can be removed for good, because the original always has it.

### Undo

Each step keeps only what it changed and how to take that back, about 600 bytes for moving a box, so there is no limit. Carrying out a step backwards gives the step forwards. Changes made with the same `Packet.Gesture` are one step: a drag, a line of typing, or the same number covered in five places.

### Saved work

`Packet.savedWork` is everything except undo, as a versioned value that can be written as JSON. It names files and pictures by the SHA-256 of their bytes and never holds them. `Packet(restoring:files:pictures:)` checks all of it as if a stranger had written it, and brings back everything or nothing: a black area that went missing would be sent uncovered. The core doesn't store it anywhere.

## Exporting

`Export.data` makes a whole new PDF in memory and returns it, or throws. `Packet.save` writes it in one step and refuses every file the pages came from. Because the two are separate, a problem can never leave half a file.

There are two kinds of copy. The pages decide which, and a caller can't overrule them:

- **Ordinary.** macOS draws each page into a new PDF. Text stays text. Only what is drawn is copied.
- **Pictures**, if anything is blacked out. `PrintedPage` draws each page into a bitmap and writes the black straight into its memory. Of a cropped page it draws only the part that others see.

Only after that does anything look at the pixels. Print and drawings are kept at 300 dpi in a format without blur, with at most 256 colours: those that cover an area stay exact, and the soft edges of letters share a few steps. Photos, scans and soft shadows become a JPEG at 200 dpi, with the black drawn once more on top to keep its edge sharp. Very large pages get fewer pixels, but at least 144 dpi, or they are refused.

### Searchable copies

`Export.data` can be given a `WordReader`. It is shown only the finished picture, with the black already in it, and its words are written as text that isn't drawn. Words that touch a black area are left out, and so are words where nothing can be seen.

### The last look

`LastLook.report` gets the finished bytes and what was asked for, and opens the bytes afresh. `CopyFile` reads every object in them without a PDF library, also ones nothing refers to. `CopyContent` follows the drawing instructions. `PageLook` draws each page and looks at it. The report says what they found. If it isn't what was asked for, there is a `CopyMismatch` and no report.

It shares no code with `PrintedPage`, so that a mistake in one doesn't hide in the other.

## Threads

Everything in the core can be used from any thread. PDFKit's own objects can't, so each `SourceFile` lends them out to one user at a time, and opens its bytes once more for whoever would have to wait.

Keep the `Packet` you change on the main thread and hand a copy of it to the background. Exports and the last look take as long as drawing every page does: run them in a task, pass `progress`, and cancel the task to stop them.

## What it costs

Measured with `swift run -c release export-check --measure <folder>` on an M3 Pro, with made-up documents and one line blacked out:

| Document | Export | Last look | Size |
| --- | --- | --- | --- |
| Letter, 2 full pages | 0.1 s | 0.2 s | 0.6 MB |
| The same, scanned with grain | 0.3 s | 0.1 s | 0.8 MB |
| 200 full pages | 8 s | 7 s | 61 MB |
| 200 full pages, nothing blacked out | 0.4 s | 1.4 s | 0.7 MB |

Drawing a page as a picture takes about 35 MB while it lasts, and the last look does that for four pages at once. At its highest, the run with 200 pages used 660 MB, and one with 5 pages 360 MB.

## Why it is done this way

**Why not edit the PDF and save it?** The first version did. After removing a page, the copy still had that page's bookmarks and the document's title and author. Finding everything worth deleting in a PDF means knowing every place to look. Starting with an empty file doesn't.

The price is that links, bookmarks, fillable fields, comments and tags for screen readers aren't in the copy. Form fields become part of the page. On pages with transparency, strong colours can shift slightly.

**Why aren't marks stored as PDF annotations?** The first version recognized its black boxes by a name stored in the annotation. Any PDF can contain that name, or lose it. Now a mark is a Swift value, and nothing in a file can make or remove one.

**Why are black pixels written and not drawn?** Drawing softens edges and depends on settings that a page's own content can change. Writing to memory doesn't.

**Why must the black come before everything else?** The size of a compressed picture, its list of colours and even the choice of a format say something about what is in it. Two copies that differ only in what was blacked out are the same, byte for byte, apart from their date. A test checks that.

**What if the last look is wrong?** Stopping a good copy is a nuisance, and letting a bad one go can't be undone, so in doubt it stops. To keep that rare, `export-check --try <folder>` makes both kinds of copy of every PDF in a folder and has them read back. What it can miss is in [SECURITY.md](../SECURITY.md).
