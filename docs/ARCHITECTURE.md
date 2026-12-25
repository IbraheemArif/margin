# How it is put together

This page is the overview: the parts, what happens between opening a PDF and sending a copy, and where to look for what. Four pages have the rest:

| Page | What it explains |
| --- | --- |
| [The document](architecture/DOCUMENT.md) | Pages, marks, page numbers, undo and saved work |
| [Copies](architecture/COPIES.md) | How a copy is made, read back and let go |
| [The window](architecture/WINDOW.md) | The desk, typing, the keyboard, the toolbar and keeping work |
| [Finding blanks](architecture/BLANKS.md) | How the places to write are found on a form |

[decisions](decisions/README.md) says why it is done this way, [storage](storage/README.md) how work is kept on disk, [TESTING.md](TESTING.md) how we know that it works, and [PERFORMANCE.md](PERFORMANCE.md) what it costs. How it behaves is in [BEHAVIOUR.md](BEHAVIOUR.md) and how it looks in [DESIGN.md](DESIGN.md).

## The parts

```mermaid
flowchart TD
  accTitle: The parts of the app and which of them uses which
  accDescr: Margin uses MarginApp. MarginApp uses MarginUI, MarginCore, FormReading and PrivateStore. MarginCore uses ExceptionGuard. No arrow goes back.
  Margin["Margin: starts the app"] --> MarginApp["MarginApp: windows, desk, tools, menus"]
  MarginApp --> MarginUI["MarginUI: views"]
  MarginApp --> MarginCore["MarginCore: the document and its copies"]
  MarginApp --> FormReading["FormReading: finds blanks"]
  MarginApp --> PrivateStore["PrivateStore: keeps work, encrypted"]
  MarginCore --> ExceptionGuard["ExceptionGuard: catches exceptions"]
```

An arrow means *uses*, and all of them point down. `MarginApp` is the only part that knows the four under it, and none of those four knows another. So each can be read, built and tested by itself. `Package.swift` says the same, and the compiler holds everybody to it.

| Part | What it does |
| --- | --- |
| `Sources/MarginCore` | Opening files, pages, marks, leaving out, undo, saved work, exporting and reading copies back. It knows nothing about windows. |
| `Sources/ExceptionGuard` | One function in Objective-C that catches an exception, because Swift can't. |
| `Sources/MarginUI` | The views, in SwiftUI. They take plain values and closures and know nothing about PDFs. The words of the interface are here as well, in `Words`. |
| `Sources/FormReading` | Finds the places on a page where someone is meant to write. It knows nothing about the app. |
| `Sources/PrivateStore` | Keeps work, details and signatures, encrypted on this Mac. It knows nothing about PDFs or windows. |
| `Sources/MarginApp` | The app: the model of a document, the desk its pages lie on, the tools, the windows and the menus. |
| `Sources/Margin` | Starts it. Everything else is in `MarginApp`, where tests can reach it. |
| `Resources` | Icon, wordmark, entitlements and `Info.plist`, which has the app's name and version. |

These are for developers and are never put in the app:

| Part | What it does |
| --- | --- |
| `Sources/DeskKit` | Made-up documents, and a hand that works the real window with events of its own. |
| `Sources/desk-check` | Uses them: `jobs` does whole jobs, `pictures <folder>` draws the window, `site <documents> <folder>` makes everything the website shows of the app, `measure` says how quick it is. The tests kill it in the middle of its work. |
| `Sources/desk-room` | A room for a made-up person who has never seen the app. They work it with one hand and by looking at pictures of the screen, and a log says what came of it. |
| `Sources/ui-gallery` | Draws every view of `MarginUI` by itself. It needs a folder of drawings, given with `--art`, that isn't in this repository. `desk-check pictures` needs nothing. |
| `Sources/store-check` | The process that the tests of the store kill half way through a save, and the store's measurements. |
| `Sources/export-check` | Makes the copies that `Scripts/verify_export.py` takes apart, measures exports and tries them on a folder of PDFs. |

## From opening a PDF to sending a copy

```mermaid
flowchart TD
  accTitle: What happens from opening a PDF to sending a copy
  accDescr: The same as the numbered list under this picture.
  file[("Your PDF")] -->|"read once, never written to"| read["ReadFile"]
  read --> look["Earlier work on it? Then the window asks first"]
  look --> model["DocumentModel, with a Packet of pages"]
  model <-->|"shows and changes"| window["The desk, the margin, the toolbar"]
  model -->|"after each change"| store[("PrivateStore, encrypted")]
  model -->|"Send a copy, save or print"| export["Export draws a new PDF"]
  export --> last["LastLook reads it back"]
  last -->|"something is wrong"| stop["Says what. Nothing leaves"]
  last -->|"it is what was asked for"| checked["CheckedCopy"]
  checked --> out["Saved, handed over or printed"]
```

1. **Read.** `ReadFile` reads every byte of the file once, on a thread of [`DiskThreads`](architecture/WINDOW.md#disks-that-dont-answer), and makes a `SourceFile` of it. From here on the app works with those bytes. The file itself is never written to.
2. **Look for earlier work.** `WorkKeeping.look` looks in the store for work on this file. If there is some, the window asks before it shows anything of it.
3. **Show it.** `DocumentModel` holds the `Packet`, which is the list of pages with the marks on them. The desk, the margin, the toolbar and the menus all show that one model and send every change to it. Blanks and words are read from the pages in the background.
4. **Keep it.** After a change, the document's `Saver` hands the new state to `PrivateStore`, which encrypts it and writes it into the app's own folder, apart from the PDF.
5. **Make a copy.** `DocumentModel.send` has `Export` draw the pages that go into a new PDF. If anything is blacked out, each page becomes a picture, with the black in it, before anything else happens.
6. **Read it back.** `LastLook` opens the finished bytes afresh and compares them with what was asked for. If something is wrong, it says what, and there is no copy.
7. **Let it go.** What passes is a `CheckedCopy`. The code that saves, sends and prints takes nothing else, so a copy that nobody checked can't leave.

## I want to change …

| What | Where to look |
| --- | --- |
| A word the app says | `Sources/MarginUI/Words/Words+English.swift` and the files beside it. What is said about a file or a copy that can't be used is in `Sources/MarginCore/Problem.swift`, and about the store in `Sources/PrivateStore/StoreProblem.swift` |
| A colour, a size or how something moves | `Palette.swift`, `Measure.swift` and `Motion.swift` in `Sources/MarginUI/Theme`, after [DESIGN.md](DESIGN.md) |
| What a click or a drag on the page does | `Sources/MarginApp/Desk/Press.swift`. It is the table in [BEHAVIOUR.md](BEHAVIOUR.md), in code |
| How a tool draws while the button is down | Its gesture in `Sources/MarginApp/Tools` |
| Which tools there are, and their letters | `Sources/MarginUI/Toolbar/ToolbarTool.swift`, `HandTool.swift` beside it, and `Sources/MarginApp/Document/ToolInHand.swift` |
| What a mark is and how it looks on the page | `Mark.swift`, `MarkShape.swift` and `MarkDrawing.swift` in `Sources/MarginCore` |
| A command of the menus or its key | `Sources/MarginApp/App/MainMenu.swift`, and `Sources/MarginApp/Window/MenuCommands.swift` for what it does and when it can |
| The notes in the margin | `Notes.swift`, `HeldNotes.swift` and `HeadOfMargin.swift` in `Sources/MarginApp/Document` for what they say, `Sources/MarginUI/Margin` for how they look |
| Which blanks are found on a form | `Sources/FormReading/BlankFinder.swift`, and `Sources/MarginApp/Engines/FormFinder.swift` for which of them are shown |
| What is proposed for a blank | `Sources/MarginApp/Document/Filling.swift` |
| What *Find private* finds | `Sources/MarginApp/FindPrivate/PrivateFinder.swift`, and what is beside it |
| Another country's numbers, addresses, labels or titles there | A line in `NumberShapes`, `AddressWords`, `AskedFor` or `WordKinds` |
| How words on a scan are read | `Sources/MarginApp/Engines/ScanWords.swift` |
| What is in a copy | `Sources/MarginCore/Export.swift`, and `PrintedPage.swift` beside it if something is blacked out. Read [COPIES.md](architecture/COPIES.md) first |
| What stops a copy | `Sources/MarginCore/LastLook.swift` |
| What counts as hidden, and which of it gives something away | `Sources/MarginCore/Hidden.swift`, and `Sources/MarginApp/Engines/Telling.swift` |
| What is kept of a document | `Sources/MarginApp/Keeping/WorkState.swift`, and `Sources/MarginCore/SavedWork.swift` for the pages and marks. Old work has to go on opening |
