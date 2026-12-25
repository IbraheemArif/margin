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

Black out and White out take whole words. `Page.words(among:)` gives them in one order, whoever wrote them: the print, the fields of the PDF, which a file has nowhere among its print, and what was typed here. `CoveringDrag` says what a drag over them takes. It makes ready once what it has to know about the page, and works out from that where the black is at each move of the hand. The words under it are only asked for when the hand lets go.

What a file says about the height of its letters can be anything, so the black goes by their ink, see [0016](../decisions/0016-black-goes-by-the-ink.md). Of each word `PDFKitReader` says how far its letters reach, which `LetterShapes` asks PDFKit letter by letter. On a line at an angle PDFKit says that wrongly, so there only the box around the word counts. Lines that touch it takes for one, and says of the end of each and of the first letters of the next that they stand somewhere else, its box around the word too. `LineJumps` takes its arithmetic back. On a line with a heading, or with a large first letter, PDFKit says that every word is as high as that, and takes the end of the heading and what stands behind it for one word. `OwnHeights` puts both right with the fonts of the page. Finding, selecting, copying, highlighting and *Edit text* go by the same places, so what is worked out for lines that touch is only used there, and `PlacesStayTests` holds that against the test papers. Whether black hides a word is decided in one place, `UnderBlack.swift`: by its ink, by each part of it where its letters are of several sizes, and by all black of its page together.

`words(on:)` and `bareWords(on:)` cut and measure the words in the same way, and the second doesn't say how they are printed. That is what takes most of the time, so everything that only looks for words asks for bare ones: what lies under black, where else it stands, and *Find private*. If they weren't the same, something could be covered and not be looked for. A test holds them against each other.

## Leaving out

A page that was taken out stays in its place in the list, but isn't sent. So it goes back beside its neighbours, however they were moved meanwhile. `Packet.pages` are the ones that go, and `Packet.pagesInOrder` are all of them. `Packet.heldBack` lists those that don't go and all black areas, and `putBack` returns either. Nothing can be removed for good, because the original always has it.

A page that was cropped keeps the marks on what was cut off. `Page.everyMark` has all marks in their order, and is what is turned, moved, undone and kept. `Page.marks` are those that touch what is left of the page, and everything that draws, lists, counts or exports uses only them. `Page.cutOff` are the others. The words under black ones still count as hidden.

## What is hidden

`Hidden` is the one value that says what is hidden in a document: the words under every black area, printed or typed, also on pages that are left out and on what was cropped off; what has to be looked for because of them; where the pages that leave say it; and which pages nobody could read. Only a page that was deleted has no say.

- **Who makes it.** Only a whole `Packet` gives one, so nobody can ask about the pages that leave and forget the others. The app fills it in `PageReading.hidden(in:leaving:)`: it reads the pages with black on them that nobody has read, has `Telling` say what to look for, and looks through the pages that leave.
- **One way of looking.** `Hidden.places(on:among:)` finds the words on a page, for the last look, for the pages that leave and for the offer to cover the same elsewhere, which asks only about the black that was just drawn. `PDFKitReader.places(of:on:)` gives it the same words that a drag covers and that are read under black, and measures no page that can't say it.
- **Who needs it.** `CheckedCopy.make`, `LastLook.Request` and, through `CopyName`, everything that writes a file or prints. None of them has a default for it. A new way out can't be written without one, and `WayOut` in the tests is the table that it belongs into.
- **When it is made.** Each time something is about to leave, and never kept for later. `isStill(in:)` says whether one from before is still right: a copy in the last look, a print, *Try again*, *Split anyway* and the files of a split before they get their names ask it. If it isn't, the copy is made again by itself.
- **What it costs.** Nothing while nothing is black. Otherwise one look at every black area, and the words of the pages that leave. Several pages are looked through at once, and `look(at:printed:)` takes what came of each, one after another.
- **Black without words.** `Blackout.text` is what somebody read under it where it lies. `Mark.elsewhere` takes it away whenever the black comes to lie on something else, in the packet itself, and what has none is read for every copy. So nobody has to remember it. Several bars can hide a word together, so what one of them says can change when another one beside it is moved, taken away or brought back: `DocumentModel.lookBesideBlack` looks once more under those, after every change and on that page only.
- **If a step is forgotten** it says too much and never too little. A text nobody has sorted is looked for as it is, and a page nobody has looked through is named.

`Telling`, in `Sources/MarginApp/Engines`, says what to look for because of a text that was covered, piece by piece, and only words that everybody uses need company. So it makes no difference what else lies under the same black: a label, a title, an *’s*, the next cell of a table.

- **What a piece is** says `CoveredPiece`: a word, a number, an address, or a sign between two people. `EverydayWords` asks the Mac about a word: its dictionaries, `NLTagger`, because a dictionary has *smith* and *ellis* too, and the old word list that is on every Mac.
- **A name** is a row of words with capitals, without the labels, which `LabelWords` knows, and without the words that join a sentence. A part that no dictionary has counts by itself: *Ellis* of *Nora Ellis*. Any other part counts together with one beside it, in either order, *Grace Young*, *Young, Grace*, *Grace M. Young*, or after a title, *Ms Young*. By itself such a word is only looked for if nothing else was covered, if it is one of the first names in `EverydayNames`, or if it has a capital in the middle of a sentence. A small word is somebody if no language has it: *whitlock*.
- **A number** is the longest row of pieces with digits, from four digits on, however it is spaced. A comma, a bracket or a word ends it. Letters and digits together count from five signs on, *K1A 0B1*, and one of fewer digits belongs to the words beside it: *48 Ridge Road*.
- **A date** with its day, month and year is looked for in the usual orders (`SaidDate`), and an address of a mail or of the web always.
- **Cells of a table** are texts of their own. `[FoundWord].inCells` parts words that stand further apart than a letter is high, with a tab.
- **What was covered already says what a part of it is worth.** *Young* in *Dear Ms. Young* is a part of *Grace M Young*, so it isn't looked for by itself as well (`CoveredParts`). It makes no difference who covered which, on which page or in what order. So whoever covers all that is offered has nothing left to look at: `endsAfterOnce` in the tests tries that on many papers.

It goes by the words alone, and never by which pages are in memory or which languages the Mac speaks. In doubt it asks. *Find private* goes by the same rule. How often it asks without need is counted, and not felt: before it is changed, look at the tables in `TellingTests`.

That a page couldn't be read is an error, `PageNotRead`, and never an empty list of words. Nobody on the way to a copy turns it into one.

## Undo

Each step keeps only what it changed and how to take that back, about 600 bytes for moving a box, so there is no limit. What isn't on the pages, such as that a blank isn't one, can be a step as well: `Packet.note(aside:)` gives it an id, and whoever did it takes it back when Undo returns that. Carrying out a step backwards gives the step forwards. Changes made with the same `Packet.Gesture` are one step: a drag, also to another page, a line of typing, or the same number covered in five places. A step that comes to nothing, because it was called off or went back to where it began, leaves what could be done again as it was.

## Saved work

`Packet.savedWork` is everything except undo, as a versioned value that can be written as JSON. Version 5 has the page numbers and the watermark. Work without them is still written as before, so that an app that doesn't know them can open it, and numbers that such an app put on the pages as marks stay marks. It says who read the words under black, which older versions read past: what 0.9.1 and those before it wrote down is read anew, because they left some of it out. It names files and pictures by the SHA-256 of their bytes and never holds them. `Packet(restoring:files:pictures:)` checks all of it as if a stranger had written it, and brings back everything or nothing: a black area that went missing would be sent uncovered. There is a ceiling for a document as a whole, so that bringing it back takes a few seconds at the very most. `SavedWork.fitted` takes work to another version of the same PDF, finds its pages again by their `PageLikeness`, and says what has no place there any more and which pages it had to guess. `SavedWork.without` leaves out the pages of files that are lost. The core doesn't store any of it.

## Threads

Everything in the core can be used from any thread. PDFKit's own objects can't, so each `SourceFile` lends them out to one user at a time, and opens its bytes once more for whoever would have to wait.

`SourceFile` opens its bytes anew after a while, because PDFKit remembers every page it was asked about, up to half a megabyte for one. PDFKit throws exceptions for some files that are only odd: `LentPage.attempt` catches those where they are known to happen, when a page is drawn and when the fonts of its words are looked up, and the document they happened in is never used again.

Keep the `Packet` you change on the main thread and hand a copy of it to the background. Exports and the last look take as long as drawing every page does: run them in a task, pass `progress`, and cancel the task to stop them.
