# The window

What a person sees and works with, and where it keeps what they did. All of it is in `Sources/MarginApp`, with views from `Sources/MarginUI`.

`DocumentModel` is the one place that says what is so: the packet, the tool in hand and what it draws with, the selected mark, the blank being filled, what was found, and which of our sheets is open. Everything that shows a document reads it, and everything a person does goes there first. It runs on the main actor. The SwiftUI views observe it. The desk is told at once, through `DeskShowing`, so that nothing on it is a frame late.

## What is known of the pages

The margin, its head, the toolbar and the menus ask all the time what waits in the blanks, what is blacked out and what was written beside the pages. `KnownPages` keeps that for each page as `PageFacts`, with the totals of all of them. `DocumentModel.know` works it out again for the pages it is given. Nobody has to remember to call it: whatever the facts follow from tells by itself. The packet can only be changed in `change` and `adjust`, which pass on `Packet.takeChanges`. Blanks and leaning scans lie in `FoundOnPages`, which has no way to change a page without saying which, and what the person said about blanks, comments, chapters and the look of answers tell in their `didSet`. So a change costs as much as the pages it touches, however long the document is.

- `PageFacts` follow from one page alone. What is in hand comes on top where it is asked for, and so does what depends on all pages: `Offered` holds what is proposed, because a value is proposed only once in a document. It is kept until a blank, a saved detail or the day is another one.
- Whose line is whose depends on all pages as well: a signature on page 2 says that a line on page 5 is somebody else's. So `PageFacts.unfilled` has every blank that somebody has to fill in, and `DocumentModel.waiting(on:_:)` those of them that wait for this person. Nothing that is shown may ask for the first and mean the second. `DocumentModel.signers` is kept only as long as no line to sign and no date is different on any page (`signingChange`), the names in *Yours* and the signature in use are the same, and it is as true as before that every page was read. A letter typed anywhere else doesn't touch it.
- `PageNotes` are the notes about one page. While they say the same they are the same object, so the desk knows at once whether the margin has to be made again. `NoteMeasure` keeps where the notes go while the paper is scrolled. A note with `stays` goes along with its page: `NoteLayout.held` says where such notes are, and looks only at those near the window.
- Something new that `facts(of:)` looks at has to tell in the same way, and gets a case in `findSomething` in `KnowingTests`, which changes every one of these sources in a random order.
- Views read `KnownPages.signs`, such as whether anything waits at all. They are made again when the answer changes, and not with every number.

A step about thousands of places goes through `change(many:)`: blacking out everything that was found, and undoing that. It is worked out aside on a copy of the packet and put in its place all at once, so half of it is never seen, kept or sent. The words under the black, which the notes in the margin say, come with it (`WordsAside`), and are only used for a page that is still the same. It was asked for, so nothing that is pressed next calls it off, not even closing the list it came from: Undo takes it back.

Whatever somebody does next comes after it. That is true in one place: `DocumentWindow` finishes the step (`finishLargeStep`) before it hands on any key or press, before any command key, and before the Mac hears whether something in a menu can be done. So no command has to think of it, and each finds the document as it will be. What only looks, such as scrolling, zooming and moving the pointer, waits for nothing, and the button for Undo only asks (`canStep`). Something that comes another way, such as a drop, a file that was read, or VoiceOver, is held by these:

- **Any other change** comes after it, in `DocumentModel.edit`. So does everything that leaves by the pages as they are: a copy, a split, a page that is dragged out, the clipboard.
- **Letting go of the document** finishes it as well: closing, quitting, going back to the original, and going on with other work (`finishAndSettle`, which looks again after each time it has waited). `hasWork` counts it.
- **Other pages in their place** (`replacePages`) call it off for good, because by then it is about pages that are gone.

`whateverIsPressedNext` in `LargeStepTests` is the table of what somebody can press meanwhile. A new way to go on belongs into it.

`KnowingTests` and `PageListTests` compare all of this with a fresh count after long random series of changes, and `LargeTests` count how many pages were looked at.

## The desk

`DeskController` shows the model on a scroll view. These are kept apart, so each can be tested alone:

- **Where things lie** is arithmetic. `DeskLayout` places the pages and the margin for a zoom and a window, `TileGrid` cuts a page into pictures.
- **Drawing.** Each page near the window has a `PageLayer`. Everything in it is measured in points of the page, and one transform makes it as large as the zoom says. So a pinch changes one number for each page, and the old pictures follow until new ones are there. `PagePainter` draws those on three threads, into memory the screen reads without another copy. A page is one picture until it is magnified, and then only the parts near the window are drawn. Until its first sharp picture is ready, a page shows its small one, never white.
- **Small pictures** follow what is seen. The strip, the grid of all pages and the desk each say which pages are in view with `PagePictures.see`. Those get a picture as sharp as the screen, then those up to four screens around them, the nearest first. `PictureDrawer` draws them on two threads and forgets what was asked for before and isn't begun, so nothing is drawn for a place that was scrolled past. All windows share the 100 MB of `PictureBudget`: what is in view comes first, and the rest is divided equally. When macOS says that memory is short, only what is in view stays. Of every page that had a picture a tiny one is kept, 48 pixels wide and 6 KB, and it is shown at once when somebody comes back. It goes when the page changes, so that it never shows what isn't so. Of a page that is far longer or wider than others only the beginning is drawn, because no more is seen of it there. Each page has a `Cell` that its preview observes, so a new picture changes one preview and not the strip.
- **The strip** has rows only for the pages that are seen and one on both sides. `PageStripLayout` knows all heights, so where a page lies is arithmetic, and the strip is as quick at page 5,000 as at the first. `StripSight` gives each page its row. While somebody scrolls, a page that comes into sight takes the row of one that has gone, which is far cheaper than making one. When the pages themselves change, each keeps its row and is seen going to its place. `CurrentPage` is the only part that follows the page in view, and nothing does while the strip is closed.
- **Input.** `DeskController.press(at:)` decides what a press means, for every tool: a `Press` is what a click there would do and what a drag would do. It is the table in [BEHAVIOUR.md](../BEHAVIOUR.md), and the only place where it is written down in code. `Pointing` asks it when the button is pressed, and also for what the pointer looks like, so the pointer can't promise anything else. A `PressGesture` waits until it is clear which of the two it is, and then a `PointerGesture` sees the drag and its end and can be called off. Gestures keep no place on the desk, only on the page, because the paper may be scrolled or made larger while something is held. Every press goes through `DocumentWindow.sendEvent` first. It leaves out the second press of a double click if something else lies there by now, takes a press that only means that nobody wants to watch any more, and gives Escape to whatever is being dragged before anything else hears of it.

**Seen from close by.** When several things are written one after another, nothing is laid out again on the way, because that takes longer than a frame. `CloseUp` is a view of the desk: what lies in the middle and how much larger it is. A flight from one to the next is one animation of the layers that everything lies in, which the Mac's window server runs by itself, so it stays smooth whatever the app does meanwhile. `PageLayer.prepareCloseUp` draws the next few places sharp before anybody is there.

**Coming close.** While somebody goes through the blanks, the page itself comes close to each of them, and they type in it all the way. `Camera` is that walk: where one was, the one size of all its stops, and whether the person has taken the size over. A walk calls `beginComingClose`, `comeClose` for each stop and `endComingClose`, and nothing else. The desk is laid out once, at the goal. So the text view, the caret, a click, VoiceOver and an input method are right from the first moment, and whatever is worked out meanwhile is worked out for where the paper will be. What is seen comes from where it was: a `Flight` says how far behind it still is, as a spring without a bounce for the size and the place, and the three layers that everything on the desk lies in are given that way as one animation, which the Mac's window server runs whatever the app does meanwhile. A new goal lays the desk out again and goes on from the place and the speed there are, and a press, a scroll or a pinch lays it out as it is seen at that moment (`stopFlight`). The margin and the messages are views over the desk and no layers of it. They have their new places at once as well, and `DocumentStage` lets the window server slide them from where they were with the same spring. Only the notes on the margin hear where the paper is seen with every picture of the screen, through `DeskPlace`, as they do while somebody scrolls. For the whole walk the margin has one form: `DeskLayout` lets it stand at the right edge from the first way on, if it has no room beside the paper at the size of the walk. `PageLayer.keepFar` keeps the page as it was seen from far away under the pictures from close by, and the pages that were in view before the walk stay on the desk as they were, so nothing is the small picture on the way there or back. Laying the desk out for every picture instead was measured against this on a form with 300 blanks, see [PERFORMANCE.md](../PERFORMANCE.md).

Each mark has a layer of its own, drawn by `Mark.draw`. A drag only moves it, undo can show it going back, and the page under it never has to be drawn again. The dots round a selected mark are worked out in one place, `Mark.dots(on:)`, for drawing them and for pressing them. The line being drawn is a shape layer that is changed with each report of the pointer. It reaches 12 ms ahead of the last report, where the pointer will be when the line is seen.

Words are selected with no tool or with Fill. A `WordSelection` is where it began and where it ends, each a page and a number of letters, so it can reach over several pages. The words of a page are read by `PageTexts` in the background, once they may be needed, and the ones used last are remembered.

The page in view is `DocumentModel.currentPage`. `DeskLayout.pageRead` works it out from where the desk is scrolled to, and a page someone went to or clicked on counts until they scroll or until it is out of sight. `userScrolls` is called for everything that is someone scrolling: the wheel, the trackpad, the scroller, the keys and a drag past the edge. Steps of a wheel and of keys go through `DeskController.step`, and sizes that are chosen through `DeskController.show`. What happens while the paper still glides counts from `resting`, where it will be in a moment. Whether a place can be seen is asked in one way, `DeskController.isSeen`, for `reveal` as for the caret: where the paper comes to rest, beside the margin, and not under anything.

Scrolling runs on the main thread. macOS would rather do it elsewhere, but then the margin would be a frame behind the paper.

## Typing on a page

`TypingView` is the Mac's own text view, and draws nothing. It takes the keys, so that input methods, dead keys, services and VoiceOver work as everywhere. The letters on the page are the mark itself, drawn by the core, and the caret stands where the core says they are. That is why nothing moves when typing ends, and why a letter can stand in a small square. `TypingPace` cuts typing into steps for undo.

The text view doesn't know where lines are broken on the page or in a blank, so `TypingController` asks `TypingGeometry` for every key that goes by lines. A drag over the letters is a `PointerGesture` like any other. What has no room is refused before it is on the page, in one place, `DocumentModel.hasRoom`.

Find looks through the print of the pages, with `PageReading`, and through what was written on them. `WordSearch` is used for both.

## The keyboard

A press on a button never moves the keyboard, so nothing has to give it back: `OverlayHost` declines it while the window hands out a press. Only the pages at the left take it, and not the buttons among them, which say where they are with `answersToPointer`. Sheets and the bar borrow it through `lendKeyboard` and return it through `giveKeyboardBack` in `DocumentWindowController`, and there is no other way. On the desk it belongs to the text being typed, or else to the paper: `DeskController.keyboard` says which. A text waits while Find or a sheet has the keyboard, and its caret is hidden. A key that the part with the keyboard doesn't know ends in `DocumentWindowController.keyDown`, which passes it to the paper. When the keyboard gets into the small pages, however it does, `DocumentWindow.makeFirstResponder` lets go of what is selected on the paper. SwiftUI keeps Escape and Tab to itself: `OverlayHost` hands on the first, and `DocumentStage.tab` leads from one part to the next, because SwiftUI only goes round within one of its views. `DeskController.tab` goes to what waits, and leaves the paper once nothing does.

Two things lie over the document and take its keys. The open card never has the keyboard: `DocumentWindow` hands every key to `takeCardKey`, and `CardContent.goal` says where it leads. All pages at a glance borrow the keyboard, see `followGrid`, and `DocumentModel.gridHand` is the page that the keys are at there. Picking pages for a new PDF is the same grid with `DocumentModel.picking` beside it, which goes when the grid does. `PickedNumbers` reads and writes the numbers, and the copy is made by `send(aim:only:)` like every other. What a key means among small pages is said in `PageKey`, for them and for the strip.

Keys without Command that no menu may have are in `PaperKey`, where the paper, the card and the help read them.

Keys with Command go to the window before the menu bar. `DocumentWindow` keeps the ones for deleting and for the arrows while someone types, because the menus use them for pages.

## What the app gets from elsewhere

`Engines` is what the window asks for without knowing how it is done. `Engines.real` puts it together for the app. To put in another one, write a type that does what the protocol says and change that function.

| Protocol | What for | In the app | In the tests |
| --- | --- | --- | --- |
| `FormReading` | The blanks on a page, where the letters of an answer go, and how long a blank may become | `FormFinder`, with the rules in `Sources/FormReading` ([BLANKS.md](BLANKS.md)). It shows the blanks of a page unasked only if the page is clearly a form, and otherwise once someone picks up Fill or Sign. Scans are read only then | `SampleForms`, which knows the made-up papers, or `FormFinder` where the finding itself is tested |
| `PageReading` | Words, finding, the same text elsewhere, whether a page is a scan, straightening | `PDFKitReader` reads the text of PDFs, and `ScanWords` that of pages that are only pictures, with Vision. `Straightening` lays those level | The same |
| `WorkKeeping`, behind `Keeper` | Work, details and signatures | `WorkInStore`, the encrypted store, and `WorkInMemory` until that is open | Either, in a temporary folder and with a key in memory |

A blank is measured on the page as it is seen and has an identity that stays the same each time the page is read, because answers remember it. Blanks a person added are kept the way the file measures, so they turn with the page. They grow with what is written in them, up to the next word.

`PrivateFinder`, in `Sources/MarginApp/FindPrivate`, finds what people often have to black out. What is seen on a page and what follows from it are kept apart:

1. **The page as it is laid out.** `PageText` puts its words into cells and lines, so that two names under each other don't become one, and digits that each have a box become one number. `LabelsOnPage` says what a label asks for: beside it, under it, in its column, or over the line to sign on.
2. **What is seen, and why.** `PageReasons` collects sightings: a number, a person, an address, each with its reasons. A reason has a source, such as a title, a label, a form or a list of words, and a weight of 1, 2, 4 or 8. Some speak against it. Every page is looked at by itself, several at once.
3. **What it means for the document.** `Judgement` never looks at a page. It puts together what is the same number or the same person, counts each source once, and takes what reaches 4. A reason against it only counts where it was seen: *Miller Street* takes nobody away who signs as *Anna Miller* on the next page.
4. **Everywhere it stands.** `EverywhereSearch` looks for each detail on every page with `SoughtDetails`, which is how blacked out words are looked for as well, and `PlaceOnPage` says which areas have to be covered.

So a `PrivateDetail` is one number or one person in the whole document, with every place and with the reasons that it was found for. [0015](../decisions/0015-find-private-goes-by-reasons.md) says why.

`PrivateFindings` puts the details in the order of the list and their places in that of the pages, once and away from the main thread, because a long document can have a hundred thousand. `PrivateChoice` is what of it will be black: each detail takes its places or leaves them. `Hiding` is both while somebody looks at it, with the place that was gone to, and nothing is on the pages before they agree. `LeftReadable` knows what they left readable on purpose, a detail by its words and a single place by where the file of its page has it, so that a later list begins without a tick there. Only the window has it, and nothing writes it down. In the margin `PrivateList` has the head and the foot, and `PrivateLinesView` draws the lines: one view for all of them, because a view for each was too slow.

## Showing a document

`DocumentWindowController` makes everything that shows a document under what the window still shows (`prepare`), and brings it to the front with its pages in the next turn (`show`). Each of the two takes less time than anybody notices. A page is never seen without its marks: `PageLayer` puts them on together with the page, and `MarkLayer.layers` draws them beside each other, because a page can have thousands.

## The bars

`TitleBar` and `Toolbar` each lie in a view of their own over the window, and `WindowRoot` puts them and the document under each other. How high the toolbar is comes from `ToolbarMeasure`, which is worked out from the window and the size of text alone. The toolbar draws itself by the same numbers, so the paper begins right under it and never moves when another tool is taken.

What stands in the toolbar is a `ToolbarTool`, and what is in hand is a `HandTool` with its options, something saved that is carried, or a search for private details. `DocumentModel.litTool` is the one place that says which button that lights, and `DocumentModel.pickUp` the one that says what a button takes.

The buttons of the title bar send the commands of the menus. `CommandCard` shows what `DocumentWindowController.card` says. Each item on it names a command of the menus, and `validateMenuItem` decides for both whether it can be used now. So neither can offer something that the menus wouldn't.

## Disks that don't answer

A server that is gone, a file that is still in the cloud or a stick that is dying says nothing for minutes or for good, and macOS never calls off whoever asked it. So there is one rule for every file that somebody chose, also for only asking which one it is or whether it is there:

- **It is touched on `DiskThreads`,** never on the main thread and never on the threads that tasks run on. There is one of those for each core, and once disks hold them all, nothing goes on any more, not even saving or quitting. `DiskThreads.run` is for what mostly waits, and `DiskThreads.read` for reading a whole file: there they take turns, and one that takes long gives up its place.
- **Nobody waits for a disk that isn't theirs.** Saving a copy asks where the originals of all open documents are now. `SilentDisk` gives each of them three seconds, on a thread of its own. The place that the copy goes to was asked before and has answered, so it isn't on a disk that says nothing. What was noted about the originals when they were opened is compared in any case.
- **Nothing is deleted on a guess.** Whether older work still belongs to a newer one depends on where its file lies now. If its disk says nothing, the older work isn't offered nor listed beside the newer one, but *Forget* leaves it alone.
- **What was asked may be out of date when the answer comes.** `Windows.isOpen` asks again if a file was opened meanwhile. `FinishedPDFs.use` changes nothing if something else was chosen since. Copies into the same file wait for each other. A window that is made for a file waits a moment before it is seen, because another one may show that file already, and they come to the front in the order in which somebody asked for them.
- **Quitting has a limit for everything,** and `finished(within:)` takes the time from the main thread, which nothing holds.

The app's own folder, with the store and what is handed to other apps, isn't meant by this. `SilentDisk.onAsk` lets tests make a disk silent and see who asks it: see `SilentDiskTests`.

## Keeping work

`Keeper` is where everything is kept: in `WorkInStore`, which is the encrypted store, or in `WorkInMemory` as long as that can't be opened. Both do what `WorkKeeping` says and find work by the same rules. [storage/KEEPING.md](../storage/KEEPING.md) explains the rules and why they are so.

- **Opening a file.** `ReadFile` reads it, and `WorkKeeping.look` decides what there is for it. If there is work on this very file, `FoundWork.offer` says how much, and the window asks before anything is shown (`WindowState.Phase.offering`). Without that question, because somebody chose the work from a list or never wants to be asked (`Settled.asksAboutWork`), it is put back before the window shows anything. Anything else is a `WorkQuestion`, and nothing of it is shown before it is answered. If there is nothing but a question, nothing is kept before something is done.
- **While someone works**, each document has a `Saver`, the one holder of whatever isn't safe on disk. A change starts a wait of 0.7 seconds, and then everything that has changed until then is saved at once. Only collecting it happens on the main thread. Files that were added are written before the first state that names them, and once. The bar says *Saved* only when nothing has changed since the last save that is safe on disk, and only once things have come to rest, so that it doesn't flicker.
- **What is kept** of a document is a `WorkState`: the saved work of the core, what was said about blanks, which files were added, so that no copy is ever saved over them, and a glance at it for the list of recent documents and for recognising it. It has a version of its own. One that is too new isn't opened, and isn't touched.
- **Earlier work comes back** through `DocumentModel.take`, whenever that is. A copy that was being made or looked at belongs to what was there before, so it is put away and made again.
- **Closing and quitting** wait for the savers, for eight seconds at most. Nobody sees an alert unless something can't be saved, or there is ink on the signature pad.

What can go wrong is a `Notice` with words from `MarginUI`. One about the document is shown first, then a question about it, and then everything else, one after another. `WindowState.shown` decides that. Each has the name of what it is about, so that there is never more than one about the same thing, and `unsay` takes it away when its reason is gone.
