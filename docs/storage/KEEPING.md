# What the app makes of it

The store keeps states and files, and knows nothing about PDFs. This page says how the app uses it: who holds what isn't safe yet, how a PDF is recognised, and how work gets from one to another. The code is in `Sources/MarginApp/Keeping`.

The promise is that what someone did is there tomorrow, on the right document, or the app says plainly that it isn't.

## One holder for everything that isn't safe

Each document that has anything to keep has a `Saver`, and only that writes it. It holds the state until it is on disk, tries again for as long as it takes, and knows whether it is **settled**: nothing was done since the last save that arrived, and that save is in the place where things are kept now. Closing a window and quitting ask the savers and nobody else.

- **The store opens late**, because macOS asks about its key or the disk is slow. Until then everything is in memory. Once it is open, no saver is settled any more, because its work lies in the wrong place, and the next save begins it anew in the store. So nothing has to remember to move it, and nothing can be called kept while it isn't.
- **A window that closed meanwhile** has no saver any more. `Keeper` makes one for each piece of work that is left in memory, and that one goes on like any other.
- **A change and a look** are different things. Opening a PDF puts it among the recent documents, and its small picture is drawn anew now and then. That is saved like the rest (`Saver.touch`), but if it can't be, nothing is lost. Nobody is told, nobody is asked, and the document closes as if it had been.
- **A record that gets lost** while its document is open, or is exchanged for an older one, is written again from the window, which has the last state. Every window does so when the store reports something of the kind, because the report doesn't say which document it was.
- **Agreeing to lose something** is the only way to let go of work that isn't safe. Then another window can open the document at once, as it was saved last.

The bar only repeats what the saver of that document knows. *Saved* is said of work that lies in the store, and *Only until you quit* of work that is only in memory.

## Which PDF is this?

Three things can be known about a file, and each proves something else.

| What is the same | What it proves |
| --- | --- |
| Its contents, and the number the file system gave it | It is the very file that was worked on |
| Its contents | Nothing about whose it is. It may be a copy, the same file written again, or the same blank form for the next person |
| Its place, or its number | Nothing about what is in it. It may be a new version, or another document that got the same name |

`PrivateStore.find` returns all work for each of the three and judges nothing. `WorkKeeping.look` in `FoundWork.swift` decides, and it is the only place that does:

1. Work on **this very file** is offered (`FoundWork.offer`): the window asks whether to go on with it or to start fresh, and shows nothing of it before. Reading what there is for that opens nothing and changes nothing. If nobody wants to be asked, the one that was worked on last is gone on with. But if any of them can't be read, or has a question of its own that was never answered, then it is shown or asked about by a message, and there is no offer: never two questions, one after the other.
2. Otherwise it asks about work on a file with **the same contents**.
3. Otherwise it asks about the last work on what lay **in this place**. If the two PDFs have a page in common, it is another version, and the app offers to bring the marks. If they have none, it says that this isn't the PDF that was worked on here, and Return starts fresh.

What is left out of every question:

- A document that was only looked at. Someone who read a PDF is never asked about their work on it. What can't be read counts as work, because it would otherwise vanish in silence.
- Work that a newer one in the same place was begun with, because that has everything from it.

A question that someone closes, or works past, isn't answered. Its works are noted in the state (`unanswered`), and the next time it is asked again beside what was done since. *Start fresh* and forgetting are answers, and so is *Continue* once the work is there: if the app ends before that, it is asked again.

Starting fresh begins another work on the same file, as if there were none, and only once something is done. `WorkKeeping.earlier` finds the others, and going back to one is like carrying on: what is open is saved and closed first, and deleted only if nothing was done in it.

Choosing a document from the list names the work and not the file. If another file lies in its old place by now, the app asks about it like about any other. Only when someone has shown it the file as well is there nothing to ask.

While a window is open, its file can be replaced too. The app remembers the number, the size and the time of the file it read. If that isn't so any more, the file opens in a window of its own.

### Pages

A page is known again in another version by its **likeness**: 16 bytes made from its size and its letters, and if it has fewer than a hundred of those also from how it looks in squares of eight greys, sixteen along its longer side. A page without words on which there is next to nothing, such as an empty one, has no likeness, because it looks like any other. Pages with the same likeness go together, first those that are still in order and then those that were moved. Whatever is left is paired by its place between them, and that is a guess. So the app names every page that is left out or has black on it and was only guessed, or that looks like another one of its document. If such a page has no place any more, it says that too, because what was on it may be on a new page.

As long as there is an old page that wasn't found, no new one counts as new. Otherwise a page that was left out and changed a little could come back as one nobody has seen, and be sent.

The likenesses are read in the background after a document is opened, and are kept with its state. If the app quits before that, the pages of that version are only known by their numbers.

## From one document to another

Work is only ever gone on with on the very file it belongs to. To any other file it is **copied**: to a file with the same contents, to another version, and to the document itself if a file that was added to it is lost. The work it came from stays as it was and where it was.

Nothing of a copy counts before it is whole:

1. `begin(copying:)` copies the added files and hands over the old state. It saves neither.
2. The app fits the state to the new PDF, away from the store.
3. The window shows it, together with the message about what to check.
4. Then it is saved for the first time.

If the app is stopped before the last step, it is as if nobody had pressed the button, and the question is asked again. What is left of the files is deleted when the store is next opened. So there is never work that looks finished and whose black areas nobody was told to check.

The copy notes what it was begun with (`continues`). While both lie in the same place, the older one isn't listed or offered, and it goes when the newer one is forgotten. A file that was moved away only made room for the next one of the same name, such as a blank form for somebody else, so its work is listed, offered and forgotten by itself. Where it is now is found by its number on the disk, because a bookmark finds whatever has the old name. If something was done to the older work after it was copied, in a window that was still open, it counts by itself as well. That is how a file that a service writes again every night, or one on a memory stick without file numbers, doesn't fill the list with copies of itself. Each of them does stay in the store until it is forgotten.

`continues` is only set if the two are the same document: they hold the same, or have a page in common. Marks that were brought to a wrong document by mistake never hide the right one.

**Work that may be older** than the last there was looks like any other, so the store says which it is (`Document.mayBeOlder`, see [PROTECTION.md](PROTECTION.md)). The message when it is opened says so, before anything else there is to say. It is said for a PDF that was only read as well: the state in which something was blacked out may be the one that is missing. The state keeps that mark until something is changed in it, also when only the place where someone was reading is saved.

**An added file that is lost** takes only its own pages with it. Nothing of them can be sent, so nothing goes out that was blacked out on them. Everything else that is wrong with a state still stops all of it, because a black area could be missing.

## Forgetting

With a document goes other work on the very same file, and what either was begun with (`WorkKeeping.family`), in one step. Otherwise it would be there again the next time the file is opened. The sheet says how much that is. Work on a copy somewhere else stays.

Once something was deleted there is no way back, so the windows are emptied and the lists too, whether or not the rest could be deleted (`leftover`, `Saver.stop`). Then it says that not everything could be deleted, with a button to try again. It only says that nothing was deleted if that is so, and then everything stays open and goes on being saved.

A copy that was handed to Mail or Messages stays for two minutes, also after its window was closed, because whoever took it may still be reading it. When its document is forgotten it goes at once.

## What is in a state

`WorkState` is the body of a document's record. Since the first version these were added, all of them optional, so its version is still 1:

| Field | What for |
| --- | --- |
| `files` | Every file that was added: where it was, its number on its disk, and for a photo what its own file held. No copy is saved over any of them, also after it was renamed. Before, there was only the place, in `originals`, which is still read |
| `unanswered` | Work that was asked about without an answer |
| `glance.changedAt` | When something was last done. The date in the record is that of the last save, and opening is one |
| `glance.pages` | The likeness of each page |
| `glance.continuedAt` | When something was last done to the work that this one was begun with, by the time it was copied |
| `formLook` | The font, size and colour somebody chose for the answers, if not like the form |
| `mayBeOlder` | Nothing proves that it is the last state there was, and nothing was changed since |
| `earlierMarks` | What versions up to 0.9.4 have written and drawn, which knew fewer lines to sign. Not there in what they have kept themselves |
| `glance.file` | The document itself among its added files, if it was dropped on the window without a file. It is opened from there, because its copy on disk goes when the app quits |

The saved work of the core in it has a version of its own, and is always written with the lowest one that can hold it. The fourth is for a page with marks on what was cut off, in `cutOff`, each with its place among all marks of the page. An app that only knows the third would leave them out without a word, and black areas with them. So it doesn't open such work, and says that a newer version made it. Work without `cutOff` is read as before.

Files that only Undo could bring back are deleted once there are more than 100 of them, and only after a state was saved that doesn't name them. Undo adds them again.
