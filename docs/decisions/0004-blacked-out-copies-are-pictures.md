# 0004: A copy with something blacked out is made of pictures

Since the first commit, 18 December 2026.

## What was decided

If anything in a copy is blacked out, every page of it becomes a picture. The black is written straight into the memory of that picture before anything else looks at it. The pages decide this, and no caller can ask for the other kind. A page that was cropped or whited out becomes a picture by itself.

## Why

- A black box drawn over text leaves the text in the file. A picture has no text under the black.
- The black pixels are written and not drawn, because drawing softens edges and depends on settings that a page's own content can change. Writing to memory doesn't.
- The black comes before everything else, because the size of a compressed picture, its list of colours and even the choice of a format say something about what is in it.

## What else there was

- *Taking only the covered words out of the page.* The other pages and the rest of the text could then stay as they are. Why this wasn't chosen isn't written down. It would mean finding every place where a PDF can hold a word, which is what [0003](0003-a-copy-is-drawn-anew-and-read-back.md) avoids.

## What follows

- Two copies that differ only in what was blacked out are the same, byte for byte, apart from their date. A test checks that.
- The words have to be read from the finished pictures to make the copy searchable. Whoever reads them is given a `FinishedPicture`, which has no way back to the page.
- Such a copy is larger and takes longer. 200 full pages are 61 MB and take about a minute, nearly all of it for reading the words from the pictures. An ordinary copy of them is 0.8 MB and takes about a second. With a logo on each page it is about three minutes.
- There are limits: 300 pages, and no page so large that it would get less than 144 dpi.
- Screen readers get the words that were recognised, without any structure.
