# The document

What a document is, what can lie on its pages, and how it is undone and kept. All of it is in `Sources/MarginCore`.

A `SourceFile` is a PDF read into memory once, checked against `Limits` and never changed. A `Packet` is a list of `Page`s in the order they will be sent, from one or more source files. A `Page` shows a page of a source or a `PagePicture`, says how often it was turned here, and holds the `Mark`s made on it.

These are plain values. Pages are measured the way they are seen: upright, in points, from the bottom left. `Page.fromFile` turns the coordinates PDFKit uses into those. `Page.drawSheet` and `Mark.draw` are the only code that draws one. The window, the small pages beside it and both kinds of export use them, so what you see is what you send.

A packet keeps its pages in a `PageList`, and nothing else changes them. It knows where each page is and which page each mark is on, so nobody has to go through thousands of pages to find one. Every change ends with `settle`, which brings that up to date for the pages it touched, and `Packet.takeChanges` says which those were. Only when pages come, go or change places are all of them looked at.

## Marks

A `Mark` has an identity that never changes and a kind: pen, highlighter, highlighted words, line, arrow, box, circle, star, hexagon, speech bubble, stamp, text, answer, signature, black area, or only a place that a remark in the margin is about. It can tell how far it is from a click, where its handles are and what it looks like after a drag. `Packet` puts it on a page and remembers that. `Mark.way` says how far several can go together, for moving, duplicating and pasting them.

- `Stroke` smooths what the pointer reported, and no part of the line ends up more than a point from the hand. `CleanShape` says whether a rough stroke clearly was a line, arrow, box or circle, and says nothing when it is in doubt.
- A `Highlight` is an area for each line of words it covers. The highlighter makes one where it begins on a word, and a free stroke everywhere else.
- A `TextNote` is as wide as its words, up to the edge of the paper, until someone gives it a width. `followsWords` says which of the two it is, and `Mark.whole(on:)` sets its lines anew wherever it is put. It is found by its lines and not by its frame.
- An `Answer` is a value, the places of its letters and the blank it belongs to. The core doesn't look for blanks. Letters are measured with `Lettering.font`.
- A `Signature` is made of lines with a varying width and has no size until it is put on a line.
- A `Blackout` says what is printed under it and why it is there, if someone told it. The core never guesses either. The app looks again whenever one was moved or resized. What was typed under it isn't written down: `Page.words(under:)` says both as they are at that moment.

When a page is turned its marks turn with it, words and signatures included.

## Page numbers and a watermark

They aren't marks. `Packet.labels` holds one `PageNumbers` and one `Watermark`, each a small value: the words (with `{n}` and `{total}` for numbers), how numbers are written, where they stand (`LabelPlace`), which pages have them (`LabelPages`) and how they look (`LabelLook`). Each time the list of pages changes, `Packet` gives every page that is sent its `Page.number` and `Page.watermark`, a text and a stamp worked out from that value, the page's size and its place among the pages that count. So they follow pages that are moved, added, turned or left out, and a change to them is one edit of undo, `History.Edit.labels`. What was worked out is kept for each page, and only made again when its size, number or the value changes, so a stroke doesn't set the words of five hundred pages again.

`Page.drawn` is the watermark, the number and then the marks, and everything that draws a page draws that, the copies too. So the number is real text in an ordinary copy, in its font, and in a copy of pictures it lies under every black area and nothing of it, its white ground neither, shows through. `Page.marks` doesn't have them: nothing selects, moves, lists or keeps them like a mark. `Page.label(at:)` says whether a click was on one.

While somebody chooses, `Packet.trial` is shown in the place of `labels`. It is no step and is never kept, and whoever makes a copy takes it away first. In the app `DocumentModel.labels` is what the panel in the margin shows, a `LabelChoices`, and `PageLabels.swift` turns it into the value of the core and back. How it looked and where it stood last is kept among the settings, as a `LookOfLabels`, which has no place for the words.

## Words on a page

`PrintedText` is made from the words and lines that someone read on a page. It adds where each letter is, from the file if it has letters and from their usual widths if it is a scan, and which lines belong to a paragraph. `LetterPlaces` holds those places, for printed words as for typed ones. Selecting, copying, the highlighter and its handles all ask `PrintedText`. Whoever asks says what is black on the page, and gets the words without what lies under it. There is no default for that, so it can't be left out by mistake. What a highlight quotes goes by the same areas, in `DocumentModel.quote`, and says *[blacked out]* there.

## Leaving out

A page that was taken out stays in its place in the list, but isn't sent. So it goes back beside its neighbours, however they were moved meanwhile. `Packet.pages` are the ones that go, and `Packet.pagesInOrder` are all of them. `Packet.heldBack` lists those that don't go and all black areas, and `putBack` returns either. Nothing can be removed for good, because the original always has it.

A page that was cropped keeps the marks on what was cut off. `Page.everyMark` has all marks in their order, and is what is turned, moved, undone and kept. `Page.marks` are those that touch what is left of the page, and everything that draws, lists, counts or exports uses only them. `Page.cutOff` are the others. The words under black ones still count as hidden.

## What is hidden

`Hidden` is the one value that says what is hidden in a document: the words under every black area, printed or typed, also on pages that are left out and on what was cropped off; which of them give something away; where the pages that leave say them; and which pages nobody could read. Only a page that was deleted has no say.

- **Who makes it.** Only a whole `Packet` gives one, so nobody can ask about the pages that leave and forget the others. The app fills it in `PageReading.hidden(in:leaving:)`: it reads the pages with black on them that nobody has read, has `Telling` sort the words, and looks through the pages that leave.
- **One way of looking.** `Hidden.places(on:among:)` finds the words on a page, for the last look, for the pages that leave and for the offer to cover the same elsewhere, which asks only about the black that was just drawn. `PDFKitReader.places(of:on:)` gives it all words of a page and measures only those that say something.
- **Who needs it.** `CheckedCopy.make`, `LastLook.Request` and, through `CopyName`, everything that writes a file or prints. None of them has a default for it. A new way out can't be written without one, and `WayOut` in the tests is the table that it belongs into.
- **When it is made.** Each time something is about to leave, and never kept for later. `isStill(in:)` says whether one from before is still right: a copy in the last look, *Try again* and *Split anyway* ask it.
- **What it costs.** Nothing while nothing is black. Otherwise one look at every black area, and the words of the pages that leave. Several pages are looked through at once, and `look(at:printed:)` takes what came of each, one after another.
- **If a step is forgotten** it says too much and never too little. A word nobody has sorted tells something, and a page nobody has looked through is named.

`Telling`, in `Sources/MarginApp/Engines`, decides what gives something away: numbers, words that no dictionary has, and names. Names of everyday words, such as *Grace Young*, look like labels, such as *Bank Account*. So several words with capitals that stand together are a name, unless `LabelWords` knows them from forms, letters and contracts. A single one is a name if `EverydayNames` has it, some 600 first names that are in a dictionary too, or if a sentence writes it with a capital. Black often covers more than a name: a label, a title, an *’s*, a second name after a slash. So the name by itself is always among what is looked for. It goes by the words alone, and never by which pages are in memory. In doubt it asks. *Find private* goes by the same rule.

That a page couldn't be read is an error, `PageNotRead`, and never an empty list of words. Nobody on the way to a copy turns it into one.

## Undo

Each step keeps only what it changed and how to take that back, about 600 bytes for moving a box, so there is no limit. What isn't on the pages, such as that a blank isn't one, can be a step as well: `Packet.note(aside:)` gives it an id, and whoever did it takes it back when Undo returns that. Carrying out a step backwards gives the step forwards. Changes made with the same `Packet.Gesture` are one step: a drag, also to another page, a line of typing, or the same number covered in five places. A step that comes to nothing, because it was called off or went back to where it began, leaves what could be done again as it was.

## Saved work

`Packet.savedWork` is everything except undo, as a versioned value that can be written as JSON. Version 5 has the page numbers and the watermark. Work without them is still written as before, so that version 6.1 can open it, and what 6.1 put on pages as marks stays marks. It names files and pictures by the SHA-256 of their bytes and never holds them. `Packet(restoring:files:pictures:)` checks all of it as if a stranger had written it, and brings back everything or nothing: a black area that went missing would be sent uncovered. There is a ceiling for a document as a whole, so that bringing it back takes a few seconds at the very most. `SavedWork.fitted` takes work to another version of the same PDF, finds its pages again by their `PageLikeness`, and says what has no place there any more and which pages it had to guess. `SavedWork.without` leaves out the pages of files that are lost. The core doesn't store any of it.

## Threads

Everything in the core can be used from any thread. PDFKit's own objects can't, so each `SourceFile` lends them out to one user at a time, and opens its bytes once more for whoever would have to wait.

`SourceFile` opens its bytes anew after a while, because PDFKit remembers every page it was asked about, up to half a megabyte for one. PDFKit throws exceptions for some files that are only odd: `LentPage.attempt` catches those where they are known to happen, when a page is drawn and when the fonts of its words are looked up, and the document they happened in is never used again.

Keep the `Packet` you change on the main thread and hand a copy of it to the background. Exports and the last look take as long as drawing every page does: run them in a task, pass `progress`, and cancel the task to stop them.
