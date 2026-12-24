# Large and strange documents

What the app does with documents far longer, larger or stranger than usual, and what that costs. The documents are made up on the spot by `Tests/MarginAppTests/StrangeFiles.swift`, with Core Graphics and PDFKit, and nobody in them exists. The tests that measure them run only when asked, because they take up to an hour and a few gigabytes:

```
MARGIN_STRESS=full MARGIN_STRESS_DIR=<folder> swift test --filter stress
```

`MARGIN_STRESS=small` makes every document a few dozen pages long, to see that the tests themselves work. `MARGIN_STRESS_PAGES=1000,5000` chooses the long documents. The documents are kept in the folder, so a second run doesn't make them again, and each result is a row of `results.md` there. Delete the folder afterwards: the largest documents are 300 MB.

The cheap ones of what these tests found are guarded in the usual suite: `LargeTests.swift`, and the first test of `HistoryTests`.

## How they were measured

On a MacBook Pro with an M3 Pro and 18 GB, with macOS 26.4.1, on 20 December 2026, **in a debug build**, while three other builds and their tests ran on the same Mac and its owner worked on it. A debug build draws, reads and compares several times slower than the app, so the times are for comparing with each other and with the row before a fix, not with the table in [ARCHITECTURE.md](ARCHITECTURE.md). The work of the main thread that is measured for a frame is the same as in `desk-check measure`. *Held* is the longest that the main thread didn't answer while something was done, seen from another thread that asks it every few milliseconds: a click would have waited that long. Memory is the footprint that Activity Monitor shows, after free memory was given back.

## What was found and fixed

| What | Before | After |
| --- | --- | --- |
| A PDF of 1,000 or 5,000 pages | Refused: the limit was 500 pages | Opens: the limit is 10,000 |
| Working out the head of the margin, 5,000 pages | 10.1 s | under 0.4 s |
| Working out the notes of the margin, 5,000 pages | 3.3 s | under 0.4 s |
| Opening 1,000 pages, until the window has them | 3.2 s, held 257 ms | 0.39 s, held 9 ms |
| Gliding through 1,000 pages | more than ten minutes, stopped: 63% of the main thread worked out the head of the margin again and again | 1,022 frames, middle 17 ms |
| One change in hand with 5,000 notes in the margin | 881 ms | 73 ms |
| The numbers and the name of 5,000 picked pages | 0.73 s each | under 0.4 s |
| Saying that a copy with something blacked out would have too many pages, 1,000 pages | 13 s | 2 ms |
| Blacking out 3,000 places that Find private found on 1,000 pages, in one step | more than 5 minutes, stopped | 9.5 s, after the first of the two changes to undo steps |
| Blacking out 15,000 such places on 5,000 pages | more than 4 minutes, stopped | 124 s: see what is still slow |
| Gliding through 5,000 pages, a frame | middle 94 ms | middle 83 ms, by passing over pages without blanks |
| 1,500 black areas on 500 pages with one gesture, in the core | 39 s | 4 s |
| The small picture of a page of 1 by 400 points | 73,600 pixels high, 54 MB | 736 pixels high |
| Four tiny pages, memory | 229 MB more | 63 MB more |

What was wrong:

- **The page limit.** `Limits.pages` was 500, so a long manual couldn't be opened at all. It is 10,000 now. The other ceilings of saved work stay as they were, so bringing work back still takes seconds at most.
- **Pages searched for, page by page.** `DocumentModel.page(_:)` searched the list of pages, and the margin asks it for each page and each blank, so its work grew with the square of the pages. It looks pages up now. `DeskLayout.index(of:)` did the same for each note in the margin, and the numbers of picked pages the same for each picked page.
- **Undo steps with thousands of changes.** Each change in a step looked at every change before it, and for each of those at every page. A step keeps the newest last now, knows what its changes are about, and looks only at those that can have changed.
- **A copy that can't be made** was refused only after the words of all pages had been read for it.
- **Small pictures of pages much taller than wide** were as tall as the page asked for. They are at most four times as tall as wide now.
- **The form of 2,000 fields seemed to have no blanks.** The app found all of them; the test read its form with the stand-in that only knows the samples, and asked before the pages were read. It uses the app's reader now and waits for it.


## Measured after the fixes

The 5,000 pages and everything under them come from one run on the finished branch. The 1,000 pages come from a run before the second change to undo steps, which only made blacking out everything at once quicker.

| Document | What | Result |
| --- | --- | --- |
| 1,000 pages of text, 2.6 MB | Reading the file | 104 ms |
| | Opening, until the first page is sharp | 0.39 s and 20 ms more, held 9 ms |
| | Gliding to the end, 900 points a frame | middle 17 ms, 95% 49 ms, worst 293 ms |
| | Gliding back | middle 2.4 ms, 95% 28 ms |
| | Memory after opening, at the end, back at the start | 188 MB, 481 MB, 501 MB |
| | Finding a word on every page | 2,000 places in 3.9 s, held 63 ms |
| | Find private | 3,000 places in 23 s, held 54 ms |
| | Pick pages, and picking all of them | 0.66 s, held 166 ms; 0.57 s, held 68 ms |
| | A copy of 20 pages | 6.9 s, held 74 ms |
| | A copy of all | 102 s, held 48 ms |
| | Moving a box on the last page | middle 47 ms a step |
| | Deleting 990 pages, and undoing that | 71 ms and 73 ms |
| | 1,000 remarks added in one step | 1.4 s, held 1.1 s |
| | With them in the margin: gliding, a change in hand | middle 0.3 ms; 15 ms |
| 5,000 pages of text, 13 MB | Reading the file | 477 ms |
| | Opening, until the first page is sharp | 1.1 s and 14 ms more, held 13 ms |
| | Gliding to the end | middle 96 ms, 95% 157 ms, worst 279 ms |
| | Gliding back | middle 2.3 ms, 95% 160 ms |
| | Memory at the end, and back at the start | 1,908 MB, 1,912 MB |
| | Finding a word | the first 2,000 places in 20 s, held 132 ms |
| | Find private | 15,000 places in 118 s, held 199 ms |
| | Blacking out all 15,000 in one step, and undoing that | 124 s, all of it held; 51 s |
| | Pick pages, and picking all of them | 0.8 s, held 305 ms; 0.7 s, held 194 ms |
| | Blacking out on page 4,000 | 84 ms |
| | A copy of all with it | refused in 11 ms, as it should be |
| | A copy of the last 20 pages with it | 3.7 s, held 1.2 s |
| | A copy of all without it | 496 s, held 167 ms |
| | Moving a box on the last page | middle 213 ms a step |
| | Deleting 4,990 pages, and undoing that | 1.6 s and 1.0 s |
| | 3,000 remarks added in one step | 18 s, held 17 s |
| | With them in the margin: gliding, a change in hand | middle 0.4 ms, 95% 84 ms; 57 ms |
| | After closing | 80 MB more than before |
| 1,000 pages, opened, gone through and closed four times | Memory after each, against before the first | −183, −611, −611, −611 MB: nothing grows |
| 300 scanned pages, 354 MB | Opening, until the first page is sharp | 475 ms and 15 ms more, held 4 ms |
| | Gliding to the end and back | middle 9.4 ms and 1.9 ms, 95% 25 ms and 14 ms; 162 MB at the end |
| | Finding a word, which reads every page first | 1,500 places, all read in 129 s, held 39 ms |
| | A copy of 20 pages, and of all | 2.6 s and 37 s |
| 100 pages with 54,500 marks: 5,000 on the first, 500 on each other | One more on the first page | refused: *There are too many marks on this page. The limit is 5000.* |
| | Keeping all of it, away from the main thread | 0.98 s |
| | Opening it with its work, until the first page is sharp | 2.0 s, held 1.2 s; 343 MB |
| | Collecting what is kept, on the main thread | 107 ms |
| | Gliding through it, 300 points a frame | middle 65 ms, 95% 196 ms, worst 408 ms |
| | Deleting the 5,000 marks of the first page, and undoing that | 17 s and 2.2 s |
| A copy with something blacked out | 301 pages | refused before it begins |
| | 300 pages, the most there may be | made and checked in 154 s, 87 MB, at most 132 MB more memory meanwhile |
| Eight windows of 1,000 pages each | Opening all of them | 2.0 s, held 400 ms; 444 MB |
| | After seven were closed | 545 MB |
| The same file twice | Opening it again | the window that has it comes to the front |
| | A copy of it under another name | opens in a window of its own |
| A file written over, and then emptied, while it is open | Its 1,000 pages | stay as they were opened: gliding, finding and a copy of 30 pages work, and nothing is said |
| A full disk while 1,000 pages with 400 marks are kept | While it is full | *Your last changes aren't saved yet.* |
| | Once there is room again | kept by itself; opened again, all 401 marks are there |

## Small pages, in a release build

Pictures of pages follow what is seen, and so do the rows of the strip: see [ARCHITECTURE.md](ARCHITECTURE.md). `stressSmallPages` measures both at 1,000, 5,000 and 10,000 pages of text: scrolling the strip to the end and back at 900 points a frame, gliding over the paper, all pages at a glance, and closing. These are from a MacBook Pro with an M3 Pro and 18 GB, on 24 December 2026, while other builds ran on it. *Before* is 0.9.1 on the same Mac.

| | 1,000 pages | 5,000 pages | 10,000 pages |
| --- | --- | --- | --- |
| Until all pictures are drawn that are asked for after opening | 1.8 s → 13 ms | 16 s → 26 ms | 42 s → 12 ms |
| The longest that this held the window | 11 → 1.7 ms | 145 → 4.4 ms | 988 → 10 ms |
| Memory after the strip was scrolled to the end and back | 403 → 131 MB | 1,985 → 176 MB | 3,798 → 184 MB |
| Memory after gliding through all pages at a glance | 924 → 236 MB | 2,649 → 253 MB | not measured → 407 MB |

Of these, the sharp pictures of all windows together take at most 100 MB, and the tiny ones that stay 6 KB for each page that was seen. After a document of 5,000 pages was opened, gone through and closed, the process holds as much as before, 159 MB against 170. In 0.9.1 it was 1,456 MB, and 2,859 MB after the second time: the list of small pages kept the document and its pictures.

**Pages of 72 by 14,400 points.** Gliding through a file with pages of many sizes had one frame of 0.6 s on the way down and one of 1.3 to 1.9 s on the way up, in each of 24 runs, also with the strip closed. So it wasn't the other work on the Mac. It is gone since the strip works out by itself where its rows lie, and no longer leaves that to a list of SwiftUI: the longest frame in the same runs is 25 ms.

## Strange files

| File | What happens |
| --- | --- |
| Cut off in the middle, without a table of objects, with a table that points 7 bytes too far, 0 bytes, a PNG called .pdf | Refused at once: *This file can't be read as a PDF or a picture.* macOS doesn't repair them either |
| With a password, also one that only allows printing | Asks for it |
| Only printing allowed, without a password to open it | Refused: *Whoever made this PDF doesn't allow it to be changed or copied* |
| A drawing that draws itself, operators that don't exist, a stream that claims to be compressed, a font that is missing | Open in about 0.1 s, draw what can be drawn, and copy |
| A picture that can't be read | Opens and draws. The copy is refused after 16 s: *The copy of page 1 doesn't look like the page. Hold that page back, and the others can go.* |
| Right to left, Chinese, Japanese, emoji, ligatures, a word of 1,000 letters, text turned at angles | Open and copy. The last look says that there are words on it that nobody can see |
| One page of 5 by 5 metres | Opens, sharp in 10 ms, an ordinary copy in 1.5 s |
| Pages from 1 by 1 point to 14,400 by 72, turned by the file | Open and copy |
| 2,000 fields on 40 pages, 10,000 comments on one page, 50,000 in a file, 1,000 links and contents 200 deep | Open in 0.1 s and copy. The page with 10,000 comments is sharp after 235 ms |
| The form of 2,000 fields with Fill | All 2,000 are blanks, read in 8.7 s, held 59 ms. Going to the last one 408 ms, held 143 ms; a letter typed there middle 48 ms |

## Still slow or limited

- **Each change looks at every page.** After every change the packet makes its list of the pages that are sent again, and the margin, the bar and the head of the margin each go through all pages, a few times a frame. With 5,000 pages that is most of a frame while gliding, 213 ms for each step of moving a box, and 124 s for blacking out 15,000 places at once, all of it on the main thread. Each step should be told what changed, and what is worked out from all pages kept until then. That is the next thing to do.
- **Find stops at 2,000 places.** It says so now, *3 of more than 2000*, so nobody takes them for all. It doesn't find more: whether it should is a choice of design. Blacking out doesn't depend on it: the last look reads every page.
- **Opening a long piece of work held the window for 1.2 s** with 54,500 marks, and a copy of 20 pages with something blacked out held it for 1.2 s in a document of 5,000 pages. Where was not looked into.
- **Pick pages** held the window for 305 ms with 5,000 pages, while the grid of all of them was made.
- **A page tree without branches.** macOS reads the pages of such a file in a time that grows with the square of their number: 4 s for 8,000 pages, against 1.3 s with branches, which most apps write.
- **A picture that can't be read** stops a copy of its page. That is safe, but the person can only hold the page back.
