# How it is put together

| Part | What it does |
| --- | --- |
| `Sources/MarginCore` | Opening files, pages, marks, leaving out, undo, saved work, exporting and reading copies back. It knows nothing about windows, and it is what the tests test. |
| `Sources/ExceptionGuard` | One function in Objective-C that catches an exception, because Swift can't. |
| `Sources/MarginUI` | The views, in SwiftUI. They take plain values and closures and know nothing about PDFs. |
| `Sources/PrivateStore` | Keeps work, details and signatures, encrypted on this Mac. It knows nothing about PDFs or windows. [docs/storage](storage/README.md) has all about it. |
| `Sources/MarginApp` | The app: the model of a document, the desk its pages lie on, the tools, the windows and the menus. |
| `Sources/Margin` | Starts it. Everything else is in `MarginApp`, where tests can reach it. |
| `Resources` | Icon, wordmark, entitlements and `Info.plist`, the only place that holds the app's name. |

These are for developers and are never put in the app:

| Part | What it does |
| --- | --- |
| `Sources/DeskKit` | Made-up documents, and a hand that works the real window with events of its own. |
| `Sources/desk-check` | Uses them: `jobs` does whole jobs, `pictures <folder>` draws the window, `measure` says how quick it is. The tests kill it in the middle of its work. |
| `Sources/ui-gallery` | Draws every view of `MarginUI` by itself. |
| `Sources/store-check` | The process that the tests of the store kill half way through a save, and the store's measurements. |
| `Sources/export-check` | Makes the copies that `Scripts/verify_export.py` takes apart, measures exports and tries them on a folder of PDFs. |

## The document

A `SourceFile` is a PDF read into memory once, checked against `Limits` and never changed. A `Packet` is a list of `Page`s in the order they will be sent, from one or more source files. A `Page` shows a page of a source or a `PagePicture`, says how often it was turned here, and holds the `Mark`s made on it.

These are plain values. Pages are measured the way they are seen: upright, in points, from the bottom left. `Page.fromFile` turns the coordinates PDFKit uses into those. `Page.drawSheet` and `Mark.draw` are the only code that draws one. The window, the small pages beside it and both kinds of export use them, so what you see is what you send.

### Marks

A `Mark` has an identity that never changes and a kind: pen, highlighter, highlighted words, line, arrow, box, circle, star, hexagon, speech bubble, stamp, text, answer, signature or black area. It can tell how far it is from a click, where its handles are and what it looks like after a drag. `Packet` puts it on a page and remembers that. `Mark.way` says how far several can go together, for moving, duplicating and pasting them.

- `Stroke` smooths what the pointer reported, and no part of the line ends up more than a point from the hand. `CleanShape` says whether a rough stroke clearly was a line, arrow, box or circle, and says nothing when it is in doubt.
- A `Highlight` is an area for each line of words it covers. The highlighter makes one where it begins on a word, and a free stroke everywhere else.
- A `TextNote` is as wide as its words, up to the edge of the paper, until someone gives it a width. `followsWords` says which of the two it is, and `Mark.whole(on:)` sets its lines anew wherever it is put. It is found by its lines and not by its frame.
- An `Answer` is a value, the places of its letters and the blank it belongs to. The core doesn't look for blanks. Letters are measured with `Lettering.font`.
- A `Signature` is made of lines with a varying width and has no size until it is put on a line.
- A `Blackout` says what is printed under it and why it is there, if someone told it. The core never guesses either. The app looks again whenever one was moved or resized. What was typed under it isn't written down: `Page.words(under:)` says both as they are at that moment.

When a page is turned its marks turn with it, words and signatures included.

### Page numbers and a watermark

They aren't marks. `Packet.labels` holds one `PageNumbers` and one `Watermark`, each a small value: the words (with `{n}` and `{total}` for numbers), how numbers are written, where they stand (`LabelPlace`), which pages have them (`LabelPages`) and how they look (`LabelLook`). Each time the list of pages changes, `Packet` gives every page that is sent its `Page.number` and `Page.watermark`, a text and a stamp worked out from that value, the page's size and its place among the pages that count. So they follow pages that are moved, added, turned or left out, and a change to them is one edit of undo, `History.Edit.labels`. What was worked out is kept for each page, and only made again when its size, number or the value changes, so a stroke doesn't set the words of five hundred pages again.

`Page.drawn` is the watermark, the number and then the marks, and everything that draws a page draws that, the copies too. So the number is real text in an ordinary copy, in its font, and in a copy of pictures it lies under every black area and nothing of it, its white ground neither, shows through. `Page.marks` doesn't have them: nothing selects, moves, lists or keeps them like a mark. `Page.label(at:)` says whether a click was on one.

While somebody chooses, `Packet.trial` is shown in the place of `labels`. It is no step and is never kept, and whoever makes a copy takes it away first. In the app `DocumentModel.labels` is what the panel in the margin shows, a `LabelChoices`, and `PageLabels.swift` turns it into the value of the core and back. How it looked and where it stood last is kept among the settings, as a `LookOfLabels`, which has no place for the words.

### Words on a page

`PrintedText` is made from the words and lines that someone read on a page. It adds where each letter is, from the file if it has letters and from their usual widths if it is a scan, and which lines belong to a paragraph. `LetterPlaces` holds those places, for printed words as for typed ones. Selecting, copying, the highlighter and its handles all ask `PrintedText`. Whoever asks says what is black on the page, and gets the words without what lies under it. There is no default for that, so it can't be left out by mistake. What a highlight quotes goes by the same areas, in `DocumentModel.quote`, and says *[blacked out]* there.

### Leaving out

A page that was taken out stays in its place in the list, but isn't sent. So it goes back beside its neighbours, however they were moved meanwhile. `Packet.pages` are the ones that go, and `Packet.pagesInOrder` are all of them. `Packet.heldBack` lists those that don't go and all black areas, and `putBack` returns either. Nothing can be removed for good, because the original always has it.

A page that was cropped keeps the marks on what was cut off. `Page.everyMark` has all marks in their order, and is what is turned, moved, undone and kept. `Page.marks` are those that touch what is left of the page, and everything that draws, lists, counts or exports uses only them. `Page.cutOff` are the others. The words under black ones still count as hidden.

### What is hidden

`Hidden` is the one value that says what is hidden in a document: the words under every black area, printed or typed, also on pages that are left out and on what was cropped off; what has to be looked for because of them; where the pages that leave say it; and which pages nobody could read. Only a page that was deleted has no say.

- **Who makes it.** Only a whole `Packet` gives one, so nobody can ask about the pages that leave and forget the others. The app fills it in `PageReading.hidden(in:leaving:)`: it reads the pages with black on them that nobody has read, has `Telling` say what to look for, and looks through the pages that leave.
- **One way of looking.** `Hidden.places(on:among:)` finds the words on a page, for the last look, for the pages that leave and for the offer to cover the same elsewhere, which asks only about the black that was just drawn. `PDFKitReader.places(of:on:)` gives it all words of a page and measures only those that say something.
- **Who needs it.** `CheckedCopy.make`, `LastLook.Request` and, through `CopyName`, everything that writes a file or prints. None of them has a default for it. A new way out can't be written without one, and `WayOut` in the tests is the table that it belongs into.
- **When it is made.** Each time something is about to leave, and never kept for later. `isStill(in:)` says whether one from before is still right: a copy in the last look, a print, *Try again*, *Split anyway* and the files of a split before they get their names ask it. If it isn't, the copy is made again by itself.
- **What it costs.** Nothing while nothing is black. Otherwise one look at every black area, and the words of the pages that leave.
- **Black without words.** `Blackout.text` is what somebody read under it where it lies. `Mark.elsewhere` takes it away whenever the black comes to lie on something else, in the packet itself, and what has none is read for every copy. So nobody has to remember it.
- **If a step is forgotten** it says too much and never too little. A text nobody has sorted is looked for as it is, and a page nobody has looked through is named.

`Telling` says what to look for because of a text that was covered, piece by piece, and only words that everybody uses need company. So it makes no difference what else lies under the same black: a label, a title, an *’s*, the next cell of a table.

- **What a piece is** says `CoveredPiece`: a word, a number, an address, or a sign between two people. `EverydayWords` asks the Mac about a word: its dictionaries, `NLTagger`, because a dictionary has *smith* and *ellis* too, and the old word list that is on every Mac.
- **A name** is a row of words with capitals, without the labels, which `LabelWords` knows, and without the words that join a sentence. A part that no dictionary has counts by itself: *Ellis* of *Nora Ellis*. Any other part counts together with one beside it, in either order, *Grace Young*, *Young, Grace*, *Grace M. Young*, or after a title, *Ms Young*. By itself such a word is only looked for if nothing else was covered, if it is one of the first names in `EverydayNames`, or if it has a capital in the middle of a sentence. A small word is somebody if no language has it: *whitlock*.
- **A number** is the longest row of pieces with digits, from four digits on, however it is spaced. A comma, a bracket or a word ends it. Letters and digits together count from five signs on, *K1A 0B1*, and one of fewer digits belongs to the words beside it: *48 Ridge Road*.
- **A date** with its day, month and year is looked for in the usual orders (`SaidDate`), and an address of a mail or of the web always.
- **Cells of a table** are texts of their own. `[FoundWord].inCells` parts words that stand further apart than a letter is high, with a tab.
- **What was covered already says what a part of it is worth.** *Young* in *Dear Ms. Young* is a part of *Grace M Young*, so it isn't looked for by itself as well (`CoveredParts`). It makes no difference who covered which, on which page or in what order. So whoever covers all that is offered has nothing left to look at: `endsAfterOnce` in the tests tries that on many papers.

It goes by the words alone, and never by which pages are in memory or which languages the Mac speaks. In doubt it asks. *Find private* goes by the same rule. How often it asks without need is counted, and not felt: before it is changed, look at the tables in `TellingTests`.

That a page couldn't be read is an error, `PageNotRead`, and never an empty list of words. Nobody on the way to a copy turns it into one.

### Undo

Each step keeps only what it changed and how to take that back, about 600 bytes for moving a box, so there is no limit. What isn't on the pages, such as that a blank isn't one, can be a step as well: `Packet.note(aside:)` gives it an id, and whoever did it takes it back when Undo returns that. Carrying out a step backwards gives the step forwards. Changes made with the same `Packet.Gesture` are one step: a drag, also to another page, a line of typing, or the same number covered in five places. A step that comes to nothing, because it was called off or went back to where it began, leaves what could be done again as it was.

### Saved work

`Packet.savedWork` is everything except undo, as a versioned value that can be written as JSON. Version 5 has the page numbers and the watermark. Work without them is still written as before, so that version 6.1 can open it, and what 6.1 put on pages as marks stays marks. It says who read the words under black, which older versions read past: what 0.9.1 and those before it wrote down is read anew, because they left some of it out. It names files and pictures by the SHA-256 of their bytes and never holds them. `Packet(restoring:files:pictures:)` checks all of it as if a stranger had written it, and brings back everything or nothing: a black area that went missing would be sent uncovered. There is a ceiling for a document as a whole, so that bringing it back takes a few seconds at the very most. `SavedWork.fitted` takes work to another version of the same PDF, finds its pages again by their `PageLikeness`, and says what has no place there any more and which pages it had to guess. `SavedWork.without` leaves out the pages of files that are lost. The core doesn't store any of it.

## The app

`DocumentModel` is the one place that says what is so: the packet, the tool in hand and what it draws with, the selected mark, the blank being filled, what was found, and which of our sheets is open. Everything that shows a document reads it, and everything a person does goes there first. It runs on the main actor. The SwiftUI views observe it. The desk is told at once, through `DeskShowing`, so that nothing on it is a frame late.

### The desk

`DeskController` shows the model on a scroll view. Three things are kept apart, so each can be tested alone:

- **Where things lie** is arithmetic. `DeskLayout` places the pages and the margin for a zoom and a window, `TileGrid` cuts a page into pictures.
- **Drawing.** Each page near the window has a `PageLayer`. Everything in it is measured in points of the page, and one transform makes it as large as the zoom says. So a pinch changes one number for each page, and the old pictures follow until new ones are there. `PagePainter` draws those on three threads, into memory the screen reads without another copy. A page is one picture until it is magnified, and then only the parts near the window are drawn. Until its first sharp picture is ready, a page shows its small one from the strip, never white.
- **Input.** `DeskController.press(at:)` decides what a press means, for every tool: a `Press` is what a click there would do and what a drag would do. It is the table in [BEHAVIOUR.md](BEHAVIOUR.md), and the only place where it is written down in code. `Pointing` asks it when the button is pressed, and also for what the pointer looks like, so the pointer can't promise anything else. A `PressGesture` waits until it is clear which of the two it is, and then a `PointerGesture` sees the drag and its end and can be called off. Gestures keep no place on the desk, only on the page, because the paper may be scrolled or made larger while something is held. Every press goes through `DocumentWindow.sendEvent` first. It leaves out the second press of a double click if something else lies there by now, takes a press that only means that nobody wants to watch any more, and gives Escape to whatever is being dragged before anything else hears of it.

**Seen from close by.** When several things are written one after another, nothing is laid out again on the way, because that takes longer than a frame. `CloseUp` is a view of the desk: what lies in the middle and how much larger it is. A flight from one to the next is one animation of the layers that everything lies in, which the Mac's window server runs by itself, so it stays smooth whatever the app does meanwhile. `PageLayer.prepareCloseUp` draws the next few places sharp before anybody is there.

Each mark has a layer of its own, drawn by `Mark.draw`. A drag only moves it, undo can show it going back, and the page under it never has to be drawn again. The dots round a selected mark are worked out in one place, `Mark.dots(on:)`, for drawing them and for pressing them. The line being drawn is a shape layer that is changed with each report of the pointer. It reaches 12 ms ahead of the last report, where the pointer will be when the line is seen.

Words are selected with no tool or with Fill. A `WordSelection` is where it began and where it ends, each a page and a number of letters, so it can reach over several pages. The words of a page are read by `PageTexts` in the background, once they may be needed, and the ones used last are remembered.

The page in view is `DocumentModel.currentPage`. `DeskLayout.pageRead` works it out from where the desk is scrolled to, and a page someone went to or clicked on counts until they scroll or until it is out of sight. `userScrolls` is called for everything that is someone scrolling: the wheel, the trackpad, the scroller, the keys and a drag past the edge. Steps of a wheel and of keys go through `DeskController.step`, and sizes that are chosen through `DeskController.show`. What happens while the paper still glides counts from `resting`, where it will be in a moment. Whether a place can be seen is asked in one way, `DeskController.isSeen`, for `reveal` as for the caret: where the paper comes to rest, beside the margin, and not under anything.

Scrolling runs on the main thread. macOS would rather do it elsewhere, but then the margin would be a frame behind the paper.

### Typing on a page

`TypingView` is the Mac's own text view, and draws nothing. It takes the keys, so that input methods, dead keys, services and VoiceOver work as everywhere. The letters on the page are the mark itself, drawn by the core, and the caret stands where the core says they are. That is why nothing moves when typing ends, and why a letter can stand in a small square. `TypingPace` cuts typing into steps for undo.

The text view doesn't know where lines are broken on the page or in a blank, so `TypingController` asks `TypingGeometry` for every key that goes by lines. A drag over the letters is a `PointerGesture` like any other. What has no room is refused before it is on the page, in one place, `DocumentModel.hasRoom`.

Find looks through the print of the pages, with `PageReading`, and through what was written on them. `WordSearch` is used for both.

### The keyboard

A press on a button never moves the keyboard, so nothing has to give it back: `OverlayHost` declines it while the window hands out a press. Only the pages at the left take it, and not the buttons among them, which say where they are with `answersToPointer`. Sheets and the bar borrow it through `lendKeyboard` and return it through `giveKeyboardBack` in `DocumentWindowController`, and there is no other way. On the desk it belongs to the text being typed, or else to the paper: `DeskController.keyboard` says which. A text waits while Find or a sheet has the keyboard, and its caret is hidden. A key that the part with the keyboard doesn't know ends in `DocumentWindowController.keyDown`, which passes it to the paper. When the keyboard gets into the small pages, however it does, `DocumentWindow.makeFirstResponder` lets go of what is selected on the paper. SwiftUI keeps Escape and Tab to itself: `OverlayHost` hands on the first, and `DocumentStage.tab` leads from one part to the next, because SwiftUI only goes round within one of its views. `DeskController.tab` goes to what waits, and leaves the paper once nothing does.

Two things lie over the document and take its keys. The open card never has the keyboard: `DocumentWindow` hands every key to `takeCardKey`, and `CardContent.goal` says where it leads. All pages at a glance borrow the keyboard, see `followGrid`, and `DocumentModel.gridHand` is the page that the keys are at there. Picking pages for a new PDF is the same grid with `DocumentModel.picking` beside it, which goes when the grid does. `PickedNumbers` reads and writes the numbers, and the copy is made by `send(aim:only:)` like every other. What a key means among small pages is said in `PageKey`, for them and for the strip.

Keys without Command that no menu may have are in `PaperKey`, where the paper, the card and the help read them.

Keys with Command go to the window before the menu bar. `DocumentWindow` keeps the ones for deleting and for the arrows while someone types, because the menus use them for pages.

### What the app gets from elsewhere

`Engines` holds two protocols with a stand-in each. Putting in the real engine means writing one adapter and changing `Engines.standIns()`.

| Protocol | What for | The stand-in |
| --- | --- | --- |
| `FormReading` | The blanks on a page, where the letters of an answer go, and how long a blank may become | `FormFinder`, with the rules in `Sources/FormReading`. It shows the blanks of a page unasked only if the page is clearly a form, and otherwise once someone picks up Fill or Sign. Scans are read only then. In the tests `SampleForms` knows the made-up papers |
| `PageReading` | Words, finding, the same text elsewhere, what may be private, straightening | `PDFKitReader` reads the text of PDFs, and `ScanWords` that of pages that are only pictures, with Vision. `Straightening` lays those level. It suggests nothing |

Whose line is whose is worked out in two steps. `BlankFinder.signers(at:)` reads who is named at each line, `Signatory.whoSigns` takes the role and the name out of those words, and `SignerRole` and `SignerName` say of two of them whether they are the same, different or unclear. `Signers` in the app puts the lines of the whole document together with the signatures on them. Whatever is unclear is never signed along. `DocumentModel.signers` keeps the answer only until a page or a blank changes.

A blank is measured on the page as it is seen and has an identity that stays the same each time the page is read, because answers remember it. Blanks a person added are kept the way the file measures, so they turn with the page. They grow with what is written in them, up to the next word.

`PrivateKinds` finds what people often have to black out. It reads line by line and column by column, so that two names under each other don't become one, and it learns from the whole document: whoever is named once is found everywhere. `Hiding` is what was found while somebody looks at it, and nothing is on the pages before they agree.

### The bars

`TitleBar` and `Toolbar` each lie in a view of their own over the window, and `WindowRoot` puts them and the document under each other. How high the toolbar is comes from `ToolbarMeasure`, which is worked out from the window and the size of text alone. The toolbar draws itself by the same numbers, so the paper begins right under it and never moves when another tool is taken.

What stands in the toolbar is a `ToolbarTool`, and what is in hand is a `HandTool` with its options, something saved that is carried, or a search for private details. `DocumentModel.litTool` is the one place that says which button that lights, and `DocumentModel.pickUp` the one that says what a button takes.

The buttons of the title bar send the commands of the menus. `CommandCard` shows what `DocumentWindowController.card` says. Each item on it names a command of the menus, and `validateMenuItem` decides for both whether it can be used now. So neither can offer something that the menus wouldn't.

### Keeping work

`Keeper` is where everything is kept: in `WorkInStore`, which is the encrypted store, or in `WorkInMemory` as long as that can't be opened. Both do what `WorkKeeping` says and find work by the same rules. [storage/KEEPING.md](storage/KEEPING.md) explains the rules and why they are so.

- **Opening a file.** `ReadFile` reads it, and `WorkKeeping.look` decides what there is for it. If there is work on this very file, `FoundWork.offer` says how much, and the window asks before anything is shown (`WindowState.Phase.offering`). Without that question, because somebody chose the work from a list or never wants to be asked (`Settled.asksAboutWork`), it is put back before the window shows anything. Anything else is a `WorkQuestion`, and nothing of it is shown before it is answered. If there is nothing but a question, nothing is kept before something is done.
- **While someone works**, each document has a `Saver`, the one holder of whatever isn't safe on disk. A change starts a wait of 0.7 seconds, and then everything that has changed until then is saved at once. Only collecting it happens on the main thread. Files that were added are written before the first state that names them, and once. The bar says *Saved* only when nothing has changed since the last save that is safe on disk, and only once things have come to rest, so that it doesn't flicker.
- **What is kept** of a document is a `WorkState`: the saved work of the core, what was said about blanks, which files were added, so that no copy is ever saved over them, and a glance at it for the list of recent documents and for recognising it. It has a version of its own. One that is too new isn't opened, and isn't touched.
- **Earlier work comes back** through `DocumentModel.take`, whenever that is. A copy that was being made or looked at belongs to what was there before, so it is put away and made again.
- **Closing and quitting** wait for the savers, for eight seconds at most. Nobody sees an alert unless something can't be saved, or there is ink on the signature pad.

What can go wrong is a `Notice` with words from `MarginUI`. One about the document is shown first, then a question about it, and then everything else, one after another. `WindowState.shown` decides that. Each has the name of what it is about, so that there is never more than one about the same thing, and `unsay` takes it away when its reason is gone.

### Sending

`CheckedCopy` can only be made by making a copy and passing `LastLook`, and it needs what is `Hidden` in the document. `Outbox`, saving, `Printing` and dragging a page out take nothing else, and a `CopyName` to go with it, which only `Hidden` can make. If the name of the document says something that is blacked out, the last look says so and proposes one without it. `VisionReader` is the `WordReader` that macOS brings along.

`FinishedPDFs` says where finished PDFs go. It is in `Settled`, for all windows and the settings. The folder itself is a `KeptFolder`, a security-scoped bookmark that has access only while its `use` runs. `NewFile` writes into it: under a hidden name, and then with `renamex_np` and `RENAME_EXCL`, which fails if the name is taken. `FolderPanel` makes the Mac's windows that the permission comes from. Tests put folders of their own in the place of Documents, and say themselves what was chosen in a panel: one that wasn't shown names a real folder.

A page that is dragged out has nobody to ask in the middle of the drag. `PagePromise` is given the whole document as it was when the page was taken, and makes the same copy with the same checks. If the page still says something, no file is written, and a message leads to the last look for it.

A copy counts its pages from 1. `CheckedCopy.make` is told what is written under them in the window, and everything that leaves it calls them by those numbers, what went wrong as well. `Page.leavesBehind` says what its file has that a copy can't carry, and the last look names that. The window only knows the copy in the last look while that is open. Whatever is handed to another app remembers which copy it was and has a file of its own, because that can take longer than the slip is there, and another may be on its way at the same time.

### Testing the window

`DeskKit.Hand` puts together the real window, transparent, and sends it events. Nobody has to be at the computer, and the app never comes to the front. `Snapshot` draws the window with the compositor that also draws the screen. SwiftUI goes through animations in a window nobody can see as often as it can, so `desk-check measure` lets it do so once a frame.

`Sitting` is a whole app on a store in a temporary folder, from its launch until it quits. A second one in the same place knows only what the first one kept.

A test that works the window does it from the run loop and not from a task, with `Desk.work`. The app's own tasks would wait for it otherwise.

A test says in `ReduceMotion` which of the two it is about, with that setting or without. `Glide` and `Theme` go by it, so it never depends on the Mac. The `Hand` has settings of its own, `SettingsInMemory`, so nothing is left on the Mac.

If a dozen threads ask macOS for their first font at the same moment, it may never answer any of them. So the app asks for one in `Theme.prepare`, alone and before the first window, and the tests do the same as they are loaded, in `Tests/FirstFont`. `Tests/TestSupport` says what a mark or a page is in a few words when a test fails, and how quick the Mac is that they run on.

## Exporting

`Export.data` makes a whole new PDF in memory and returns it, or throws. `Export.problem` says ahead whether the limits of a copy with something blacked out would stop it. `Packet.save` writes it in one step and refuses every file the pages came from. Because the two are separate, a problem can never leave half a file.

There are two kinds of copy. The pages decide which, and a caller can't overrule them:

- **Ordinary.** macOS draws each page into a new PDF. Text stays text. Only what is drawn is copied.
- **Pictures**, if anything is blacked out. `PrintedPage` draws each page into a bitmap and writes the black straight into its memory. Of a cropped page it draws only the part that others see.

Only after that does anything look at the pixels. Print and drawings are kept at 300 dpi in a format without blur, with at most 256 colours: those that cover an area stay exact, and the soft edges of letters share a few steps. Photos, scans and soft shadows become a JPEG at 200 dpi, with the black drawn once more on top to keep its edge sharp. Very large pages get fewer pixels, but at least 144 dpi, or they are refused.

### Searchable copies

`Export.data` can be given a `WordReader`. It is shown only the finished picture, with the black already in it, and its words are written as text that isn't drawn. Words that touch a black area are left out, and so are words where nothing can be seen.

### The last look

`LastLook.report` gets the finished bytes and what was asked for, and opens the bytes afresh. `CopyFile` reads every object in them without a PDF library, also ones nothing refers to. `CopyContent` follows the drawing instructions. `PageLook` draws each page and looks at it. The report says what they found. If it isn't what was asked for, there is a `CopyMismatch` and no report.

The same words may stand in two places and be covered in one. `LeftPlaces` are the other ones: where someone found them before the copy was made, as long as they really are covered somewhere. If everything in the copy that says them stands in such a place and can be seen there, the report says so. If anything does not, the copy is stopped. What it says then names the pages and never the words, because people send pictures of such a message to whoever may help.

It shares no code with `PrintedPage`, so that a mistake in one doesn't hide in the other.

## Threads

Everything in the core can be used from any thread. PDFKit's own objects can't, so each `SourceFile` lends them out to one user at a time, and opens its bytes once more for whoever would have to wait.

`SourceFile` opens its bytes anew after a while, because PDFKit remembers every page it was asked about, up to half a megabyte for one. PDFKit throws exceptions for some files that are only odd: `LentPage.attempt` catches those where they are known to happen, when a page is drawn and when the fonts of its words are looked up, and the document they happened in is never used again.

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

The window, measured with `swift run -c release desk-check measure` on the same Mac, with a document of 500 full pages. A frame is the work of the main thread. At 120 frames a second there are 8.3 ms for it.

| What | Middle | 95% | Longest |
| --- | --- | --- | --- |
| Scrolling as one reads, 1,200 frames | 1.1 ms | 3.9 ms | 9.0 ms |
| Flicking through, 12 pages a second, 1,200 frames | 1.5 ms | 5.5 ms | 9.4 ms |
| Zooming | 2.8 ms | 4.9 ms | 22 ms |
| Ink, from a report of the pointer until the line is handed to the compositor | 0.1 ms | 0.3 ms | 0.6 ms, the very first 13 ms |
| Moving a mark | 3.6 ms | 8.6 ms | 19 ms |
| Typing a letter in a blank | 2.3 ms | | 7.3 ms |

Each of the first two was late twice. From opening the file to a sharp first page it takes 53 ms. At 400% a page is sharp again 107 ms after it came to rest, and 90 of those are for seeing whether it has. The app uses 86 MB after opening, 202 MB after going through all pages in three ways, and 275 MB at the end, after magnifying to 400%. Going through the pages again and again adds nothing.

All of that is with the store at work. Earlier work with 20,000 marks on those 500 pages makes it 0.4 s from opening the file to a sharp first page. To save it, the main thread collects it in 1.4 ms, and the rest takes half a second elsewhere.

These numbers end where the compositor begins. How it feels in front of a real screen can't be measured this way.

What documents of thousands of pages, very large pages and broken files cost is in [PERFORMANCE.md](PERFORMANCE.md).

## Why it is done this way

**Why not edit the PDF and save it?** The first version did. After removing a page, the copy still had that page's bookmarks and the document's title and author. Finding everything worth deleting in a PDF means knowing every place to look. Starting with an empty file doesn't.

The price is that links, bookmarks, fillable fields, comments and tags for screen readers aren't in the copy. Form fields become part of the page. On pages with transparency, strong colours can shift slightly.

**Why aren't marks stored as PDF annotations?** The first version recognized its black boxes by a name stored in the annotation. Any PDF can contain that name, or lose it. Now a mark is a Swift value, and nothing in a file can make or remove one.

**Why are black pixels written and not drawn?** Drawing softens edges and depends on settings that a page's own content can change. Writing to memory doesn't.

**Why must the black come before everything else?** The size of a compressed picture, its list of colours and even the choice of a format say something about what is in it. Two copies that differ only in what was blacked out are the same, byte for byte, apart from their date. A test checks that.

**What if the last look is wrong?** Stopping a good copy is a nuisance, and letting a bad one go can't be undone, so in doubt it stops. To keep that rare, `export-check --try <folder>` makes both kinds of copy of every PDF in a folder and has them read back. What it can miss is in [SECURITY.md](../SECURITY.md).
