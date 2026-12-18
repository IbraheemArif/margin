# How it is put together

| Part | What it does |
| --- | --- |
| `Sources/MarginCore` | Opening files, pages, marks, undo and exporting. It knows nothing about windows, and it is what the tests test. |
| `Sources/Margin` | The app: one window built with AppKit. |
| `Sources/export-check` | A command for developers. It makes the copies that `Scripts/verify_export.py` takes apart. It is never put in the app. |
| `Resources` | Icon, wordmark, entitlements and `Info.plist`, the only place that holds the app's name. |

## The model

A `SourceFile` is a PDF read into memory once, checked against `Limits` and never changed. A `Packet` is a list of `Page`s in the order they will be sent, from one or more source files. A `Page` points at a page in its source and holds the `Mark`s made on it.

These are plain values. Undo keeps the earlier list of pages and puts it back, so it can't disagree with what was done.

Pages are measured the way they are seen: upright, in points, from the bottom left. `Page.draw` is the only code that draws one. The window, the small pages beside it and both kinds of export use it, so what you see is what you send.

## Exporting

`Export.data` makes a whole new PDF in memory and returns it, or throws. `Packet.save` writes it in one step and refuses every file the pages came from. Because the two are separate, a problem can never leave half a file.

There are two kinds of copy. The pages decide which, and a caller can't overrule them:

- **Ordinary.** macOS draws each page into a new PDF. Text stays text. Only what is drawn is copied.
- **Pictures**, if anything is blacked out. Each page is drawn into a bitmap, and the black is written straight into its memory.

## Why it is done this way

**Why not edit the PDF and save it?** The first version did. After removing a page, the copy still had that page's bookmarks and the document's title and author. Finding everything worth deleting in a PDF means knowing every place to look. Starting with an empty file doesn't.

The price is that links, bookmarks, fillable fields, comments and tags for screen readers aren't in the copy. Form fields become part of the page. On pages with transparency, strong colours can shift slightly.

**Why aren't marks stored as PDF annotations?** The first version recognised its black boxes by a name stored in the annotation. Any PDF can contain that name, or lose it. Now a mark is a Swift value, and nothing in a file can make or remove one.

**Why are black pixels written and not drawn?** Drawing softens edges and depends on settings that a page's own content can change. Writing to memory doesn't.
