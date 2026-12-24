# The document

What a document is, what can lie on its pages, and how it is undone and kept. All of it is in `Sources/MarginCore`.

A `SourceFile` is a PDF read into memory once, checked against `Limits` and never changed. A `Packet` is a list of `Page`s in the order they will be sent, from one or more source files. A `Page` shows a page of a source or a `PagePicture`, says how often it was turned here, and holds the `Mark`s made on it.

These are plain values. Pages are measured the way they are seen: upright, in points, from the bottom left. `Page.fromFile` turns the coordinates PDFKit uses into those. `Page.drawSheet` and `Mark.draw` are the only code that draws one. The window, the small pages beside it and both kinds of export use them, so what you see is what you send.

## Marks

A `Mark` has an identity that never changes and a kind: pen, highlighter, highlighted words, line, arrow, box, circle, star, hexagon, speech bubble, stamp, text, answer, signature, black area, or only a place that a remark in the margin is about. It can tell how far it is from a click, where its handles are and what it looks like after a drag. `Packet` puts it on a page and remembers that. `Mark.way` says how far several can go together, for moving, duplicating and pasting them.

- `Stroke` smooths what the pointer reported, and no part of the line ends up more than a point from the hand. `CleanShape` says whether a rough stroke clearly was a line, arrow, box or circle, and says nothing when it is in doubt.
- A `Highlight` is an area for each line of words it covers. The highlighter makes one where it begins on a word, and a free stroke everywhere else.
- A `TextNote` is as wide as its words, up to the edge of the paper, until someone gives it a width. `followsWords` says which of the two it is, and `Mark.whole(on:)` sets its lines anew wherever it is put. It is found by its lines and not by its frame.
- An `Answer` is a value, the places of its letters and the blank it belongs to. The core doesn't look for blanks. Letters are measured with `Lettering.font`.
- A `Signature` is made of lines with a varying width and has no size until it is put on a line.
- A `Blackout` says what was under it and why, if someone told it. The core never guesses either. The app looks again whenever one was moved or resized.

When a page is turned its marks turn with it, words and signatures included.

## Page numbers and a watermark

They aren't marks. `Packet.labels` holds one `PageNumbers` and one `Watermark`, each a small value: the words (with `{n}` and `{total}` for numbers), how numbers are written, where they stand (`LabelPlace`), which pages have them (`LabelPages`) and how they look (`LabelLook`). Each time the list of pages changes, `Packet` gives every page that is sent its `Page.number` and `Page.watermark`, a text and a stamp worked out from that value, the page's size and its place among the pages that count. So they follow pages that are moved, added, turned or left out, and a change to them is one edit of undo, `History.Edit.labels`. What was worked out is kept for each page, and only made again when its size, number or the value changes, so a stroke doesn't set the words of five hundred pages again.

`Page.drawn` is the watermark, the number and then the marks, and everything that draws a page draws that, the copies too. So the number is real text in an ordinary copy, in its font, and in a copy of pictures it lies under every black area and nothing of it, its white ground neither, shows through. `Page.marks` doesn't have them: nothing selects, moves, lists or keeps them like a mark. `Page.label(at:)` says whether a click was on one.

While somebody chooses, `Packet.trial` is shown in the place of `labels`. It is no step and is never kept, and whoever makes a copy takes it away first. In the app `DocumentModel.labels` is what the panel in the margin shows, a `LabelChoices`, and `PageLabels.swift` turns it into the value of the core and back. What was chosen last is kept among the settings.

## Words on a page

`PrintedText` is made from the words and lines that someone read on a page. It adds where each letter is, from the file if it has letters and from their usual widths if it is a scan, and which lines belong to a paragraph. `LetterPlaces` holds those places, for printed words as for typed ones. Selecting, copying, the highlighter and its handles all ask `PrintedText`, and it leaves out words under a black area whenever it is asked, so nobody has to remember that.

## Leaving out

A page that was taken out stays in its place in the list, but isn't sent. So it goes back beside its neighbours, however they were moved meanwhile. `Packet.pages` are the ones that go, and `Packet.pagesInOrder` are all of them. `Packet.heldBack` lists those that don't go and all black areas, and `putBack` returns either. Nothing can be removed for good, because the original always has it.

A page that was cropped keeps the marks on what was cut off. `Page.everyMark` has all marks in their order, and is what is turned, moved, undone and kept. `Page.marks` are those that touch what is left of the page, and everything that draws, lists, counts or exports uses only them. `Page.cutOff` are the others. The words under black ones are still among `LastLook.heldWords`.

## Undo

Each step keeps only what it changed and how to take that back, about 600 bytes for moving a box, so there is no limit. What isn't on the pages, such as that a blank isn't one, can be a step as well: `Packet.note(aside:)` gives it an id, and whoever did it takes it back when Undo returns that. Carrying out a step backwards gives the step forwards. Changes made with the same `Packet.Gesture` are one step: a drag, also to another page, a line of typing, or the same number covered in five places. A step that comes to nothing, because it was called off or went back to where it began, leaves what could be done again as it was.

## Saved work

`Packet.savedWork` is everything except undo, as a versioned value that can be written as JSON. Version 5 has the page numbers and the watermark. Work without them is still written as before, so that version 6.1 can open it, and what 6.1 put on pages as marks stays marks. It names files and pictures by the SHA-256 of their bytes and never holds them. `Packet(restoring:files:pictures:)` checks all of it as if a stranger had written it, and brings back everything or nothing: a black area that went missing would be sent uncovered. There is a ceiling for a document as a whole, so that bringing it back takes a few seconds at the very most. `SavedWork.fitted` takes work to another version of the same PDF, finds its pages again by their `PageLikeness`, and says what has no place there any more and which pages it had to guess. `SavedWork.without` leaves out the pages of files that are lost. The core doesn't store any of it.

## Threads

Everything in the core can be used from any thread. PDFKit's own objects can't, so each `SourceFile` lends them out to one user at a time, and opens its bytes once more for whoever would have to wait.

`SourceFile` opens its bytes anew after a while, because PDFKit remembers every page it was asked about, up to half a megabyte for one. PDFKit throws exceptions for some files that are only odd: `LentPage.attempt` catches those where they are known to happen, when a page is drawn and when the fonts of its words are looked up, and the document they happened in is never used again.

Keep the `Packet` you change on the main thread and hand a copy of it to the background. Exports and the last look take as long as drawing every page does: run them in a task, pass `progress`, and cancel the task to stop them.
