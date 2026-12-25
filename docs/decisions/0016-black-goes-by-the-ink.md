# 0016: Black goes by the ink of the letters

Since 24 December 2026.

## What was decided

How large the black over a word is, whether black hides a word, and which words a drag takes are all decided by where the ink of its letters is. What a PDF says about the height of its font only says how high the bar over a line is, as long as it touches nothing else. All words of a page are cut and measured in one way, whoever asks for them.

## Why

Three things went wrong because the height of the font was trusted. The ring of an *Å* and the end of a slanted letter looked out. Beside a large name the black over small print was as high as the name, and covered the lines under it. And of three thin bars over one line each was too thin to count, so nobody was told that the same name stands on another page. One rule answers all three.

## What else there was

- **More room around every word.** It would have to be as large as the longest tail of any font, and cover parts of the lines above and below.
- **Drawing the page and looking at its pixels.** It is exact, but takes as long as drawing the page, says nothing about which ink belongs to which word, and goes wrong on a dark ground and beside a rule. PDFKit knows the outline of each letter and says it for a whole page in two milliseconds.
- **Putting right each of the three by itself.**

## What follows

- `PDFPage.characterBounds(at:)` is relied on. It counts the letters without the breaks between lines, lays a line that runs up the page flat, and says only the middle between two letters that lie over each other. `LetterShapes` knows all of that, and tests hold it against Core Text for seven fonts.
- *Find private* covers by the same rule. Where only a part of a printed word is private, such as the number of *Client:4471093* or the birthday at the foot of a passport, `PartsOfWords` says where these letters stand. If it can't say that of every letter of the word, all of the word goes.
- Of a line at an angle it says where the letters would be if it lay flat, which is wrong by some points already at one degree. Such lines are told from level ones by the boxes of their words, and there the black goes by the box alone. [SECURITY.md](../../SECURITY.md) says what can look out.
- Where lines touch, PDFKit takes them for one, and how it puts letters beside each other then ruins the places of the first ones of a line. `LineJumps` works these out again. That depends on arithmetic of macOS that nobody has written down, so `DrawnInkTests` doesn't ask PDFKit at all: it draws the page and looks whether the ink is under the black. If another macOS does it differently, that test fails.
- In a table a sum can stand in the middle beside a cell of two lines, and then the PDF says that all of them lie over each other. So a bar ends where the letters of the next line begin, and is parted word by word where it can't. Making the words themselves lower there was tried first. It moved the letters for selecting and copying too, and wasn't needed.
- On a page with a line that isn't even, the fonts have to be looked up also for whoever only wants the words. That takes five times as long as before, and twice as long on any other page. [PERFORMANCE.md](../PERFORMANCE.md#blacking-out-by-hand) has the numbers. The other way was words that are cut in two ways, and then something could be covered and not be looked for.
- What earlier versions read under black is read anew once.
