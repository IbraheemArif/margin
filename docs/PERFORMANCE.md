# What it costs

How quick the app is and how much memory it needs, first with ordinary documents and then with large and strange ones. What is known to be slow is at the end.

## Ordinary documents

Measured with `swift run -c release export-check --measure <folder>` on an M3 Pro, with made-up documents and one line blacked out:

| Document | Export | Last look | Size |
| --- | --- | --- | --- |
| Letter, 2 full pages | 0.1 s | 0.1 s | 0.6 MB |
| The same, scanned with grain | 0.3 s | 0.1 s | 0.8 MB |
| 200 full pages | 2.1 s | 3.9 s | 61 MB |
| 200 full pages, nothing blacked out | 0.4 s | 0.8 s | 0.8 MB |

These are without the words of the pictures, which macOS recognizes one after another. Drawing a page as a picture takes about 35 MB while it lasts, and up to eight pages are worked on at once. The run with 200 pages took 600 MB on top at its highest. More pages don't take more, but for the finished copy, which is held in memory.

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

What documents of thousands of pages, very large pages and broken files cost comes next.

## Coming close

While somebody goes through the blanks, the page comes close to each of them, and letters go on being typed on the way. Measured with `swift run -c release desk-check measure camera` on a Mac mini with an M4 and macOS 26.6, in a window of 1440 by 1002, while a letter is typed every 60 ms. The form has 12 pages and 300 blanks, 25 on each page, and stands by itself or in the middle of a document of 1,000 pages. Two other builds ran on that Mac meanwhile, so the times are no better than this. A frame is the work of the main thread between two pictures of the screen. At 60 frames a second there are 16.7 ms for it, and one that takes longer is late.

| What | The form alone | Inside 1,000 pages |
| --- | --- | --- |
| Frames that were late on the way in | none of 22 | none of 41 |
| On 24 ways between two blanks | 3 of 491, at most one on a way | 3 of 532, at most one on a way |
| On the way back | none of 27 | none of 28 |
| A frame on the way, middle and 95% | 4.9 ms, 13.2 ms | 5.2 ms, 12.9 ms |
| A frame of scrolling the same form by hand | 7.6 ms, 16.7 ms | 4.6 ms, 15.3 ms |
| From the press on Return to the caret in the next blank, middle and longest | 39 ms, 54 ms | 39 ms, 53 ms |
| The same with Tab, which never comes close | 52 ms, 55 ms | 28 ms, 54 ms |
| Sharp after the paper has come to rest | at once | at once |
| Memory far away, close, and after 25 stops | 132 MB, 90 MB, 106 MB | 242 MB, 205 MB, 214 MB |

Each column is one run of four. The way back had no late frame in any of them, and the way in none in six of eight. On the ways between two blanks it depended on the other builds: with them at their busiest, 66 and 76 frames of about 450 were late, up to 14 on one way, and a letter took 25 ms in the middle then.

The paper itself is moved by the Mac's window server, which doesn't wait for the app. What the main thread does for a frame on the way is what it does for a frame of scrolling: it puts the notes of the margin beside the paper. A frame that is late delays those notes, and not the paper.

The frames in which a letter arrived are counted apart, because the letter is what they cost: 18 ms in the middle and 36 ms at most on the way, against 20 to 25 ms for a letter with the paper at rest on the same form. With 300 blanks a letter takes far longer than the 2.3 ms above, which were measured on a form with ten. That is so without coming close as well, and so is the time from Tab to the caret. Both are the next things to make quicker here.

Going through now stops at every blank, and finds the next one in a list that is made when it begins. With 300 blanks it takes 24 ms from Return to the caret in the middle, 23 ms inside 1,000 pages, against 40 and 42 ms the same evening on the same Mac before. The first press, which works out the one size of the way, is the longest with 57 and 66 ms. On a form of 80 pages with 2,000 blanks inside 1,000 pages it took 691 ms before, and a letter 240 ms, because each proposal was compared with every other place of the same value. It is 24 ms and 20 ms now.

Two ways were tried before one was built, on the same form and with the same typing. In the other one the desk was laid out again for every picture, as a pinch does it, with nothing but the movement done on the way: no pictures asked for, no notes made again, no marks or pale value drawn again.

| What | Laid out once, layers moved | Laid out for every picture |
| --- | --- | --- |
| Late frames on the way in, alone and inside 1,000 pages | none of 21, none of 40 | 1 of 24, 6 of 26 |
| On 24 ways between two blanks | 4 of 489, 3 of 532 | 17 of 500, 83 of 454 |
| On the way back | none of 28, none of 27 | 3 of 38, 4 of 53 |
| What a late frame holds up | the notes in the margin | the paper |
| From the press to the caret, middle | 41 ms, 38 ms | 37 ms, 57 ms |
| Sharp after the paper has come to rest, at most | at once | 11 ms |

The first one was built. The second isn't in the code any more.

## Large and strange documents

What the app does with documents far longer, larger or stranger than usual, and what that costs. The documents are made up on the spot by `Tests/MarginAppTests/StrangeFiles.swift`, with Core Graphics and PDFKit, and nobody in them exists. The tests that measure them run only when asked, because they take up to an hour and a few gigabytes:

```
MARGIN_STRESS=full MARGIN_STRESS_DIR=<folder> swift test --filter stress
```

`MARGIN_STRESS=small` makes every document short, none longer than 240 pages, to see that the tests themselves work. `MARGIN_STRESS_PAGES=1000,5000` chooses the long documents. The documents are kept in the folder, so a second run doesn't make them again, and each result is a row of `results.md` there. Delete the folder afterwards: the largest documents are 300 MB.

The cheap ones of what these tests found are guarded in the usual suite: `LargeTests.swift`, `PageListTests`, and the first test of `HistoryTests`.

## Changing the size

Until 0.9.4 every report of two fingers laid the desk out again, and with it the margin, which on a form took about as long as a frame. Now a hand that leads the size only sets one transform on the layers of the desk, the notes of the margin hold still, and the desk is laid out once when the hand rests. A step with an end, such as plus or a step of the wheel, lays the desk out once and the window server brings the paper there. Measured with `swift run -c release desk-check measure zoom large form scan photo` on a Mac mini with an M4 and macOS 26.6, in a window of 2560 by 1440 at two pixels a point, while other builds ran on it. The time is what the main thread needs for one report of the hand or one frame, in the middle and at 95%, and a frame is late when that is more than 16.7 ms.

| What | Before | Layers moved | And the notes held still |
| --- | --- | --- | --- |
| Form with 300 blanks, a slow pinch | 13.7 ms, 17.6 ms; 5 and 11 of 62 late | 7.7 to 8.3 ms, 11.5 to 13.4 ms; 1 or 2 of 62 late | 1.1 to 2.0 ms, 5.4 to 9.3 ms; 1 to 4 of 62 late |
| The same, a quick pinch | 16.5 to 17.4 ms; 8 and 14 of 17 late | 7.5 to 10.8 ms; 1 or 2 of 17 late | 1.0 to 3.2 ms; 1 of 17 late |
| The same, fingers with Command | 16.3 ms; 31 of 70 late | 8.0 ms; 1 of 70 late | 1.2 to 2.0 ms, 4.4 to 7.3 ms; none or 1 of 70 late |
| The same, the number in the bar dragged | 17.1 ms; 34 of 61 late | 7.7 to 9.8 ms; 1 to 6 of 61 late | 1.1 to 1.4 ms, 5.6 to 6.3 ms; 1 of 61 late |
| The same, plus four times and minus four times | 13.0 ms, 31 ms; 22 of 80 late | 3.7 to 7.0 ms, 28 to 34 ms; 8 to 11 of 80 late | 3.0 to 4.5 ms, 16 to 18 ms; 3 or 4 of 80 late |
| The same, twelve steps of the wheel with Command | 11.0 ms, 22 ms; 8 of 72 late | 6.0 to 6.3 ms, 25 to 27 ms; 9 to 11 of 72 late | 2.5 to 5.4 ms, 12 to 14 ms; none to 2 of 72 late |
| The same with a blank in hand, a slow pinch | not measured | 7.7 to 7.9 ms, 14 ms; 1 of 62 late | 1.5 to 1.6 ms, 6.0 to 6.4 ms; 1 of 62 late |
| Scan of 10 pages at 300 dpi, a slow pinch | 5.7 to 6.0 ms, 7.4 to 8.2 ms; none late | 3.1 to 5.2 ms, 5.0 to 5.8 ms; none late | 0.3 to 0.8 ms, 2.1 to 5.1 ms; none late |
| Photo of 12 megapixels, a slow pinch | 4.2 to 4.7 ms, 7.6 ms; none late | 4.5 to 5.4 ms, 5.0 to 6.1 ms; none late | 0.9 ms, 5.2 to 5.5 ms; none late |
| Sharp after the hand rests: form, scan, photo | at once, 55 ms, 168 to 180 ms | at once, 48 to 85 ms, 68 ms out and 200 to 248 ms in | at once, 65 ms, 68 ms out and 204 ms in |

*Before* is the code just before this change. *Layers moved* is the first step, two runs: a hand only sets a transform, and the margin still places its notes with every report. *And the notes held still* is what the app does now, two runs on the form and one on the others, the second with that Mac nearly to itself. The other builds on that Mac decide a good part of these numbers, so each run also draws the same picture of the window at rest for comparison: in these runs that took 2.5 to 2.8 ms, and 4.0 ms for the blank in hand. In busier moments, with that picture at 3.5 to 5.0 ms, the slow pinch on the form took 15.9 to 18.3 ms with 22 and 33 of 62 frames late in 0.9.4, and 10.4 to 13.0 ms with 3 to 13 late after the first step. How it is on a Mac that does nothing else is not measured yet.

After the first step the margin was what was left on a form. SwiftUI placed its notes again whenever the paper beside them moved: in a sample of the pinch, six tenths of the main thread's time were inside that update, and less than a twentieth in the desk's own code. So the notes hold still while the size changes, and are put level when the paper rests. With SwiftUI told nothing at all, a report of the hand took 0.4 ms. The number in the bar alone costs SwiftUI about 3 ms each time it is drawn, which is why it follows a hand 20 times a second, and that is what shows at 95%. The one late frame of a pinch is the layout when the fingers lift, 33 to 45 ms on the form, at a moment when nothing on the screen moves. A step with an end still lays the desk out once before it flies, so the frame in which a key is pressed can be late, and the movement after it isn't.

A plan of 100,000 lines is sharp only 0.4 to 0.7 s after the hand rests, because that is how long its lines take to draw, and a photo of 12 megapixels 0.2 s after a pinch in. The compositor was measured inside the app, not in the window server: a picture of the whole window took it 2.5 to 2.8 ms, with or without the shadows of the pages.

## How they were measured

On a MacBook Pro with an M3 Pro and 18 GB, with macOS 26.4.1, on 20 December 2026, **in a debug build**, while three other builds and their tests ran on the same Mac and its owner worked on it. A debug build draws, reads and compares several times slower than the app, so the times are for comparing with each other and with the row before a fix, not with the tables above. Copies and *Find private* were measured again in a release build, below, and are much quicker since. The work of the main thread that is measured for a frame is the same as in `desk-check measure`. *Held* is the longest that the main thread didn't answer while something was done, seen from another thread that asks it every few milliseconds: a click would have waited that long. Memory is the footprint that Activity Monitor shows, after free memory was given back.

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
| Blacking out 15,000 such places on 5,000 pages | more than 4 minutes, stopped | 124 s, and far less since: see below |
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

## Knowing what is hidden

Since 0.9.2 every copy knows what is blacked out in the whole document. Measured on 24 December 2026 on the same MacBook Pro in a **release build**, one after the other and with nothing else being tested, with `--filter stressHidden`. The copies are of 20 pages, from a document with one black area.

| Pages | | 0.9.1 | 0.9.2 |
| --- | --- | --- | --- |
| 1,000 | Opening, until the first page is sharp | 185 ms | 183 ms |
| | Covering something | 4.9 ms | 4.5 ms |
| | A copy of 20 other pages | 508 ms | 312 ms |
| | A copy of 20 pages, the black one among them | 19 s | 20 s |
| 5,000 | Opening, until the first page is sharp | 729 ms | 793 ms |
| | Covering something | 23 ms | 30 ms |
| | A copy of 20 other pages | 671 ms | 387 ms |
| | A copy of 20 pages, the black one among them | 21 s | 19 s |

A name that stands twice on every page is offered to be covered everywhere after 3.1 s with 1,000 pages, and after 33 s with 5,000. Meanwhile the window goes on: it is held for 0.2 s at most.

Nearly all of a copy with something black in it goes into reading its pictures, so that it can be searched. What made that quicker since comes next.

## Copies and Find private in a release build

Measured by themselves, one after another, on a Mac with an M4 and 16 GB with macOS 26.6.1 that did little else, on 24 December 2026. A page of text has about 560 words. *A copy* is made and read back, all of it. Memory is the most it took on top meanwhile, with the copy itself.

| What | Before | After |
| --- | --- | --- |
| A copy of 20 pages of text, out of 1,000 or 5,000 | 0.18 s | 0.13 s |
| A copy of 1,000 pages of text | 9.0 s, 0.5 GB | 5.0 s, 0.3 GB |
| A copy of 5,000 pages of text | 65 s, 2.3 GB | 26 s, 0.3 GB |
| A copy of 20 pages of text with something blacked out | 19 s | 6.9 s |
| A copy of 300 such pages | 253 s | 96 s, 0.5 GB |
| Finding where 900 details that are blacked out on 300 pages stand elsewhere | 3.4 s | 0.2 s |
| Reading that copy back | 18 s | 5.1 s |
| A copy of 300 scanned pages, 354 MB | 15 s | 11 s |
| The same with something blacked out | 96 s | 39 s |
| The window held at the end of a copy of 20 pages with something blacked out, out of 5,000 | 56 ms, in a debug build 1.2 s | 63 ms, in a debug build 0.11 s |
| Find private on 1,000 pages, 3,000 places | 15 s | 2.6 s |
| Find private on 5,000 pages, 15,000 places | 68 s | 14 s |

### Find private and its list

The search goes by reasons now, and its list has a line for each detail. Measured on a MacBook Pro with an M3 Pro and 18 GB with macOS 26.4.1, in a release build, while others worked on the same Mac, on 24 December 2026. *Papers* are the pages of our twenty test papers again and again, with about 27 places on each. Of three rounds the first is on the left.

| What | Before | After |
| --- | --- | --- |
| Text, 1,000 pages, 3,000 places | 4.0, 3.2, 2.9 s | 2.0, 1.8, 1.8 s |
| Text, 5,000 pages, 15,000 places | 15, 16, 15 s | 9.2, 10, 10 s |
| Papers, 1,000 pages, 27,600 places | 11, 10, 10 s | 4.2, 3.6, 3.7 s |
| Papers, 5,000 pages, 138,000 places | 53, 56, 57 s | 19, 18, 18 s |
| The most memory meanwhile, 5,000 pages of papers | 1,051 MB | 661 MB |
| The window held when the list comes, for 138,000 places | 276 ms | 53 ms |

The list is drawn by one view, and only what can be seen of it. With 3,000 lines and with 99,000, a frame of scrolling takes 1 ms in the middle and 5 ms in 95 of 100, and ticking a line, a whole kind, or opening one holds the window for 8 to 32 ms. Made of a view for each line it was 100 ms and more for a frame.

What was slow:

- **One page after another.** Pages that become pictures are made several at once now, and more of them are read back at once: see [COPIES.md](architecture/COPIES.md#several-pages-at-once).
- **How the letters look** was found out for every word that was only looked for. That took 6 of the 8 ms that reading a page takes.
- **Guessing by the words of a language.** Recognition did that for every page that became a picture, and it took more than half of the time. Print doesn't need it: of 3,998 words of our made-up papers 21 weren't read without it, and 17 with it. Scans still have it, and so has every page with anything on it that isn't a letter of a font, a long rule or a frame.
- **Hundreds of details** were each made ready anew for every page, and every part of the copy was decompressed again for each of them.
- **The copy was kept open** with every page that had been looked at. It is opened again every 48 pages.
- **The window was held** at the end of a copy with something blacked out, because for each page that still said it, every page of the document was asked whether the word is a name there. No page is asked for that now. Whether something is a name is decided once for each word, by the word alone. A quick Mac didn't show it in a release build. What was left was the margin, which went through all pages. That is what comes next.

A copy of pages with something blacked out can't be much quicker than this. macOS recognizes the words in one picture after another, whoever asks and on whichever part of the chip: 0.28 s for a full page of print and 0.7 s with guessing, with one thread as with eleven. Everything else takes 0.02 s a page. Without the words it would be a copy nobody can search.

*Cancel* closes the last look at once. Behind it at most the two pages that are being recognized are broken off, and nothing was written.

**A page may say what it likes.** No page of 2,000 words may hold the search for longer than a few seconds, and twice as many pages take twice as long. `StrangePagesTests` holds the first and `SoughtDetailsTests` the second. Measured on 24 December 2026 in a release build on the M3 Pro, with the words given and not read from a PDF: of 120 pages that say two to four odd things again and again, none took longer than 0.6 s. The dearest page has 2,000 different mail addresses, 1.5 s. A list with 50 numbers of its own on each page takes 0.7 s for 250 pages and 3 s for 1,000, with 50,000 details. A table of random digits takes 1.2 s for 50 pages and 4.4 s for 200.

## A change looks only at the pages it touches

What the margin, the toolbar and the menus know about the pages is kept for each page, see [WINDOW.md](architecture/WINDOW.md#what-is-known-of-the-pages). `StressKnownTests` measures what that is for. Both columns are **a release build** on the same Mac mini with an M4 and 16 GB, with macOS 26.6.1 and no screen, on 24 December 2026. The left one is version 0.9.1. *Held* counts a wait that isn't over yet as well, which it didn't in the tables above.

| What | 1,000 pages before | after | 5,000 pages before | after |
| --- | --- | --- | --- | --- |
| Gliding right after opening, 900 points a frame: middle, 95%, worst | 2.5, 19, 58 ms | 1.7, 9.7, 46 ms | 26, 44, 62 ms | 1.2, 11, 40 ms |
| Until all pages are looked through for blanks, after 1,200 such frames | at once | at once | 45 s | at once |
| Gliding later, 120 points a frame: middle, 95%, worst | 1.0, 12, 32 ms | 1.1, 10, 24 ms | 0.7, 39, 47 ms | 0.8, 30, 44 ms |
| Moving a box, a step: middle, 95%, worst | 12, 21, 48 ms | 3.4, 4.0, 14 ms | 45, 93, 110 ms | 3.3, 4.2, 11 ms |
| Typing a letter, held: middle, 95%, worst | 14, 24, 36 ms | 13, 16, 33 ms | 39, 86, 89 ms | 8.7, 46, 53 ms |
| *Pick pages*, held, opened at the last page | 112 ms | 69 ms | 738 ms | 97 ms |
| Blacking out three places on each page in one step | 1.2 s, all held | 82 ms, held 45 ms | 24 s, all held | 226 ms, held 84 ms |
| Undoing that | 276 ms, all held | 41 ms, held 23 ms | 7.8 s, all held | 104 ms, held 65 ms |

| 100 pages with 54,500 marks | Before | After |
| --- | --- | --- |
| Opening it with its work, held | 276 ms | 76 ms |
| Putting all the marks on the pages, in the core | 38 s | 2.0 s |
| Deleting the 5,000 marks of the first page, and undoing that, held | 1.1 s and 587 ms | 21 ms and 57 ms |
| Gliding through it, 300 points a frame: middle, 95%, worst | 2.4, 60, 90 ms | 1.6, 12, 20 ms |

After blacking out everything, version 0.9.1 went on being busy: with 1,000 pages single frames took up to 17 s on the MacBook Pro. Each black area with a number in it had its page read to see whether it was a date of birth, and each page that was read had all notes made again. What was found as something else is no date, and no page is read only for that.

## Small pages, in a release build

Pictures of pages follow what is seen, and so do the rows of the strip: see [WINDOW.md](architecture/WINDOW.md#the-desk). `stressSmallPages` measures both at 1,000, 5,000 and 10,000 pages of text: scrolling the strip to the end and back at 900 points a frame, gliding over the paper, all pages at a glance, and closing. These are from a MacBook Pro with an M3 Pro and 18 GB, on 24 December 2026, while other builds ran on it. *Before* is 0.9.1 on the same Mac.

| | 1,000 pages | 5,000 pages | 10,000 pages |
| --- | --- | --- | --- |
| Until all pictures are drawn that are asked for after opening | 1.8 s → 13 ms | 16 s → 26 ms | 42 s → 12 ms |
| The longest that this held the window | 11 → 1.7 ms | 145 → 4.4 ms | 988 → 10 ms |
| Memory after the strip was scrolled to the end and back | 403 → 131 MB | 1,985 → 176 MB | 3,798 → 184 MB |
| Memory after gliding through all pages at a glance | 924 → 236 MB | 2,649 → 253 MB | not measured → 407 MB |

Opening all pages at a glance with 5,000 pages took 112 to 119 ms in 0.10 and takes 18 to 20 ms since 0.11, on the same Mac on 26 December.

Of these, the sharp pictures of all windows together take at most 100 MB, and the tiny ones that stay 6 KB for each page that was seen. After a document of 5,000 pages was opened, gone through and closed, the process holds as much as before, 159 MB against 170. In 0.9.1 it was 1,456 MB, and 2,859 MB after the second time: the list of small pages kept the document and its pictures.

**Pages of 72 by 14,400 points.** Gliding through a file with pages of many sizes had one frame of 0.6 s on the way down and one of 1.3 to 1.9 s on the way up, in each of 24 runs, also with the strip closed. So it wasn't the other work on the Mac. It is gone since the strip works out by itself where its rows lie, and no longer leaves that to a list of SwiftUI: the longest frame in the same runs is 25 ms.

## All of it together

What the sections above are about was made side by side, and then measured in one app against 0.9.2, on 24 December 2026: a **release build** on a MacBook Pro with an M3 Pro and 18 GB and macOS 26.4.1, both in turn, with a document of text, while other work went on on the same Mac. `stressTableShort` and `stressTableLong` were run for this and aren't in the repository. With 1,000 pages each round is given, three of them, and with 5,000 pages two.

| What | 1,000 pages in 0.9.2 | now | 5,000 pages in 0.9.2 | now |
| --- | --- | --- | --- | --- |
| Opening, until the first page is sharp | 263, 446, 202 ms | 254, 168, 186 ms | 869, 725 ms | 723, 624 ms |
| How long that held the window | 192, 361, 125 ms | 140, 58, 64 ms | 326, 219 ms | 142, 56 ms |
| Gliding through all pages, the middle frame | 8.6, 11, 8.9 ms | 2.6, 2.1, 2.4 ms | 37, 23 ms | 2.0, 2.2 ms |
| 95% of the frames are quicker than | 26, 36, 27 ms | 9.3, 8.9, 8.6 ms | 84, 83 ms | 7.2, 7.8 ms |
| The worst frame | 39, 105, 41 ms | 57, 24, 39 ms | 342, 185 ms | 61, 68 ms |
| Typing a letter, held, the middle one | 23, 25, 25 ms | 12, 13, 14 ms | 57, 56 ms | 9.7, 13 ms |
| The worst letter | 31, 100, 38 ms | 45, 26, 28 ms | 103, 87 ms | 52, 70 ms |
| A copy of 20 pages | 285, 267, 266 ms | 254, 225, 231 ms | 350, 329 ms | 285, 314 ms |
| The same with something black on them | 21, 20, 19 s | 8.1, 8.0, 8.0 s | 22, 23 s | 8.2, 8.8 s |
| A copy of all pages | 8.7, 8.7, 8.7 s | 6.6, 6.3, 6.5 s | 45, 50 s | 36, 41 s |
| Memory after all that | 728, 626, 1,056 MB | 264, 462, 484 MB | 1,861, 2,066 MB | 552, 474 MB |
| Closing, until all of it is gone | 341, 360, 409 ms | 326, 307, 303 ms | 404, 674 ms | 354, 326 ms |
| Memory 30 s after closing | 90, 220, 649 MB | 271, 426, 321 MB | 349, 393 MB | 381, 148 MB |

The last line goes up and down in both and shows no winner: see [Still slow or limited](#still-slow-or-limited).

**A copy with something black is only that much quicker for pages of nothing but print.** A logo, a signature or a drawing on a page could have words in it, so such a page is read as carefully as a scan. With a small logo on each of 1,000 pages, as letters and statements have it, 20 pages take 18 and 19 s, and 20 s in 0.9.2. 100 pages take 92 s, and 101 s in 0.9.2. The same pages without the logo take 7.7 and 8.7 s, and 50 s.

What isn't in the table was measured before 0.9.2 was joined to it, against 0.9.1, on a Mac mini with an M4 and 16 GB. Three times are the middle, 95% and the worst.

| What | 1,000 pages in 0.9.1 | now | 5,000 pages in 0.9.1 | now |
| --- | --- | --- | --- | --- |
| Scrolling the small pages, 900 points a frame | | 1.7, 5.3, 11 ms | | 1.7, 5.2, 12 ms |
| Moving a box, a step | 12, 21, 48 ms | 2.8, 5.4, 29 ms | 45, 93, 110 ms | 2.8, 5.9, 31 ms |
| The same while the same words are offered to be covered on every page | | 3.3, 4.5, 29 ms | | 3.6, 4.6, 11 ms |
| Blacking out three places on each page in one step | 1.2 s, all held | 93 ms, held 51 ms | 24 s, all held | 263 ms, held 82 ms |
| Undoing that | 276 ms, all held | 32 ms, held 19 ms | 7.8 s, all held | 83 ms, held 30 ms |
| Until a name that stands twice on every page is offered to be covered everywhere | | 1.4 s | | 11 s |
| *Find private*, three places on each page | 15 s | 3.1 s | 68 s | 14 s |
| A copy of 20 pages with three black areas on every page of the document | | 12 s | | 36 s |
| A copy of 300 pages with something black on them | 253 s | 88 s | 253 s | |

**When a large *Black out* comes back** from being worked out aside, the window has to do all that follows from it in one go, or the margin would say something else than the pages. With 15,000 places on 5,000 pages that held it for 157 ms on the M3 Pro, the middle of eight times. Now it is 100 ms, and 117 at worst: the words under the black are worked out aside as well, and where the notes stand is sorted without carrying all that is known of the pages around. Of what is left, 25 ms are the notes and the numbers of all pages, 21 the desk with its margin, 9 the order in which things were covered, and about 40 the views that show it.

Two things were slower together than each change by itself, and were put right: what is offered to be covered as well was gone through for every step of a box that was moved, and what was typed on a page was looked up again for each of its black areas.

## Blacking out by hand

A drag over a crowded page, in a release build on a Mac with an M4 and 16 GB, on 24 December 2026. The hand reports up to a hundred and twenty times a second, and there are 16 ms for everything that follows from it.

| Words on the page | | 0.9.2 | Now |
| --- | --- | --- | --- |
| 5,000 | When the drag begins | nothing | 0.3 ms |
| | One move of the hand | middle 2.0 ms, at most 9.1 ms | middle 1.5 ms, at most 2.2 ms |
| 30,000 | One move of the hand | middle 97 ms | middle 101 ms |

Reading the words of a page also measures how far each letter reaches, for whoever covers some and for whoever looks where else they stand, because both have to find the same words. Here the old way and the new one took turns in one release build, on the same Mac, which had other work beside it. So only the two columns can be compared, and not these times with those above. The best of several runs:

| What | Before | Now |
| --- | --- | --- |
| The words of a page of text without their style | 2.9 ms | 5.7 ms |
| The same with small print beside a large name, where the fonts are needed too | 2.9 ms | 15 ms |
| Where 950 other pages say a number that stands on 450 of them | 0.8 s | 1.7 s |
| The same for a name that stands on every page | 0.7 s | 2.3 s |

Most of it is one thing: the first time somebody asks about a letter of a page, PDFKit works for 1.8 ms, and all others are nearly free then. A page that can't say what is looked for isn't measured, and takes as long as before. *Find private* reads the same words of every page, so it takes longer than where its times stand above: 3.7 s for 1,000 pages of text, 7.8 s for 1,000 pages of papers and 39 s for 5,000, with 675 MB at the most. More than half of that is the reading: 1.9, 4.8 and 24 s. Other builds ran on the same Mac meanwhile. The copy itself takes as long as before: 8.8 s for these 950 pages, and 91 s for 300 pages with something blacked out on 50 of them, against 95 s.

## Strange files

| File | What happens |
| --- | --- |
| Cut off in the middle, without a table of objects, with a table that points 7 bytes too far, 0 bytes, a PNG called .pdf | Refused at once: *This file can't be read as a PDF or a picture.* macOS doesn't repair them either |
| With a password, also one that only allows printing | Asks for it |
| Only printing allowed, without a password to open it | Refused: *Whoever made this PDF doesn't allow it to be changed or copied* |
| A drawing that draws itself, operators that don't exist, a stream that claims to be compressed, a font that is missing | Open in about 0.1 s, draw what can be drawn, and copy |
| A picture that can't be read | Opens and draws. The copy is refused after 16 s: *The copy of page 1 doesn't look like the page. Leave that page out, and the others can go.* |
| Right to left, Chinese, Japanese, emoji, ligatures, a word of 1,000 letters, text turned at angles | Open and copy. The last look says that there are words on it that nobody can see |
| One page of 5 by 5 metres | Opens, sharp in 10 ms, an ordinary copy in 1.5 s |
| Pages from 1 by 1 point to 14,400 by 72, turned by the file | Open and copy |
| 2,000 fields on 40 pages, 10,000 comments on one page, 50,000 in a file, 1,000 links and contents 200 deep | Open in 0.1 s and copy. The page with 10,000 comments is sharp after 235 ms |
| The form of 2,000 fields with Fill | All 2,000 are blanks, read in 8.7 s, held 59 ms. Going to the last one 408 ms, held 143 ms; a letter typed there middle 48 ms |
| A line for a tenant and one for a landlord on each page, in a release build on a Mac mini with M4 | Whose line is whose takes 3 ms to work out with 1,000 pages and 9 ms with 5,000, once after a signature, a date or the pages are different. The first signature, which takes 5,000 notes out of the margin, holds the window for 56 ms, and a letter typed there for 13 ms |

## Still slow or limited

- **Thousands of black areas that all say something else.** Everything that is black anywhere in a document is looked for in every part of a copy. With 15,000 different details, that takes 30 s of the 36 s for a copy of 20 pages. It can be stopped, and the window goes on meanwhile.
- **With the small pages open** about one frame in sixteen takes 10 to 25 ms while the paper glides past at 900 points a frame, whenever another page comes into view.
- **Covering thousands of places that are offered** at once holds the window: for 80 ms with 2,000 places, and for 0.2 s with 10,000.
- **Memory after closing.** After 1,000 pages were worked through and copied, macOS shows between 90 and 680 MB for the app, another number each time, in 0.9.2 as in this version. Only some 30 MB of its ordinary heap are in use then. The rest is empty heap that macOS hasn't taken back yet. Another 500 to 600 MB are set aside as memory that it may take at any time, and aren't in that number. Five documents one after another don't add to it. `malloc_zone_pressure_relief`, which is meant to ask for that, does nothing on macOS 26: it returns at once and gives back 0 bytes, also in a program of a few lines that has freed hundreds of megabytes.
- ***Pick pages* and all pages at a glance** hold the window for 65 to 142 ms while they open, 90 to 100 as a rule, with 1,000 pages as with 5,000. That is SwiftUI putting up the thirty or so pages that are seen first, and not their pictures, which are drawn on other threads. It would take a grid that works out its places by itself and uses its rows again, as the strip at the left does.
- **Page numbers and a watermark** are worked out for all pages while they are chosen, on the main thread.
- **Find stops at 2,000 places.** It says so now, *3 of more than 2000*, so nobody takes them for all. It doesn't find more: whether it should is a choice of design. Blacking out doesn't depend on it: the last look reads every page.
- **A page tree without branches.** macOS reads the pages of such a file in a time that grows with the square of their number: 4 s for 8,000 pages, against 1.3 s with branches, which most apps write.
- **A picture that can't be read** stops a copy of its page. That is safe, but the person can only leave the page out.
