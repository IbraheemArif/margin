# Copies

How a copy is made, read back and let go. Making and reading are in `Sources/MarginCore`, letting go in `Sources/MarginApp/Sending`. What a copy promises is in [SECURITY.md](../../SECURITY.md).

## Sending

`CheckedCopy` can only be made by making a copy and passing `LastLook`, and it needs what is `Hidden` in the document. `Outbox`, saving, `Printing` and dragging a page out take nothing else, and a `CopyName` to go with it, which only `Hidden` can make. If the name of the document says something that is blacked out, the last look says so and proposes one without it. `VisionReader` is the `WordReader` that macOS brings along.

`FinishedPDFs` says where finished PDFs go. It is in `Settled`, for all windows and the settings. The folder itself is a `KeptFolder`, a security-scoped bookmark that has access only while its `use` runs. `NewFile` writes into it: under a hidden name, and then with `renamex_np` and `RENAME_EXCL`, which fails if the name is taken. `FolderPanel` makes the Mac's windows that the permission comes from. Tests put folders of their own in the place of Documents, and say themselves what was chosen in a panel: one that wasn't shown names a real folder.

A page that is dragged out has nobody to ask in the middle of the drag. `PagePromise` is given the whole document as it was when the page was taken, and makes the same copy with the same checks. If the page still says something, no file is written, and a message leads to the last look for it.

A copy counts its pages from 1. `CheckedCopy.make` is told what is written under them in the window, and everything that leaves it calls them by those numbers, what went wrong as well. `Page.leavesBehind` says what its file has that a copy can't carry, and the last look names that. The window only knows the copy in the last look while that is open. Whatever is handed to another app remembers which copy it was and has a file of its own, because that can take longer than the slip is there, and another may be on its way at the same time.

## Exporting

`Export.data` makes a whole new PDF in memory and returns it, or throws. `Export.problem` says ahead whether the limits of a copy with something blacked out would stop it. `Packet.save` writes it in one step and refuses every file the pages came from. Because the two are separate, a problem can never leave half a file.

There are two kinds of copy. The pages decide which, and a caller can't overrule them:

- **Ordinary.** macOS draws each page into a new PDF. Text stays text. Only what is drawn is copied.
- **Pictures**, if anything is blacked out. `PrintedPage` draws each page into a bitmap and writes the black straight into its memory. Of a cropped page it draws only the part that others see.

Only after that does anything look at the pixels. Print and drawings are kept at 300 dpi in a format without blur, with at most 256 colours: those that cover an area stay exact, and the soft edges of letters share a few steps. Photos, scans and soft shadows become a JPEG at 200 dpi, with the black drawn once more on top to keep its edge sharp. Very large pages get fewer pixels, but at least 144 dpi, or they are refused.

## Searchable copies

`Export.data` can be given a `WordReader`. It is shown only the finished picture, with the black already in it, and whether everything on it is print: that is read without guessing by the words of a language, which is more than twice as quick. It is print only if all that can be seen there are letters of a font, beside long rules and frames (`OnlyPrint`). A picture, words that nobody can see, outlines without a font, a drawing or a signature may be a name in somebody's hand, which is hard to read. Such a page is read with that help, and so is every page about which this isn't sure. Its words are written as text that isn't drawn. Words that touch a black area are left out, and so are words where nothing can be seen.

## Several pages at once

`SeveralPages` works on a few pages at once, as many as the Mac has cores and memory for and never more than eight, and hands over what came of each in the order of the pages on the thread that asked. So a copy, and what is said about it, is the same with any number of threads, and a test compares them byte for byte. At most twice as many results as threads wait for their turn, so the memory doesn't grow with the pages. Pages that become pictures are made that way, and every copy is read back that way. Print goes into a copy as print, which only one thread can write. `InTurn` is the same for tasks: `PageReading.eachPage` reads the words of many pages with it, for what the last look has to know beforehand. *Find private* uses `HelpedWork` instead: whoever asks works on the pages as well, because a long copy can hold every thread, and then work that was handed out wouldn't even begin.

What is looked for among the words of a page is prepared once (`HeldText`), and so are the words (`HeldText.Said`), because there can be hundreds of details on hundreds of pages.

## The last look

`LastLook.report` gets the finished bytes and what was asked for, and opens the bytes afresh. `CopyFile` reads every object in them without a PDF library, also ones nothing refers to. `CopyContent` follows the drawing instructions. `PageLook` draws each page and looks at it. The report says what they found. If it isn't what was asked for, there is a `CopyMismatch` and no report.

The same words may stand in two places and be covered in one. `LeftPlaces` are the other ones: where someone found them before the copy was made, as long as they really are covered somewhere. If everything in the copy that says them stands in such a place and can be seen there, the report says so. If anything does not, the copy is stopped. What it says then names the pages and never the words, because people send pictures of such a message to whoever may help.

It shares no code with `PrintedPage`, so that a mistake in one doesn't hide in the other.
