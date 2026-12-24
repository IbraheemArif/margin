# Finding blanks

How the places to write are found on a form, also where the PDF has no fields. The rules are in `Sources/FormReading`. They know nothing about the app: a page goes in, and a list of `Blank`s comes out. `FormFinder` in `Sources/MarginApp/Engines` asks them and decides what the window shows.

## From a page to its blanks

`FormReader.read` does it in this order:

1. **What is drawn.** `DrawingReader` follows the page's own instructions, so lines and boxes have exact places and aren't measured from a picture. It also adds up how long macOS would need to draw the page (`Effort`). A page that would take too long is turned away here, because nothing can stop macOS once it has begun.
2. **Is it a scan?** `PageKind` compares what can be seen with what the page says is there. A page of lines and letters goes on to step 4.
3. **Reading a scan.** The page is drawn in grey, and what follows is worked out along the way it leans. `ScanReader` finds lines and boxes in the picture, and `TextRecognizer` reads the words with Vision, on this Mac. This takes about a second a page, so it is only done when someone asks.
4. **What could be a blank.** `BlankFinder` goes from the most telling shapes to the least: rows of squares, tables, boxes, tick boxes, single lines. What one step uses up is gone for the next. Fields that are built into the PDF count as well (`PageField`), but only their name and kind: their places are often crooked.
5. **What it asks for.** `Naming` finds the words that name a blank, and `Purpose` whether they ask for a name, an address, a date or something else that is known.
6. **How sure that is.** Everything that speaks for or against a blank is a number with its reason (`Sureness`). The words beside it, the blanks like it and the rest of the page have their say (`Weighing`). The sum becomes a `confidence` from 0 to 1.

## What the window makes of it

| How sure | What happens |
| --- | --- |
| At least 0.5 | It is shown once someone wants to fill something in |
| At least 0.8 | It also counts as something that is left to do |
| Three or more on the page are at least 0.95, signatures not counted | The page is clearly a form, and its blanks are shown unasked |

Where many forms print a label in the corner of a wide cell and nothing else, there is no line or box to find. `LabelledRoom` looks for empty paper beside such labels, and only on pages where other blanks were found.

Someone who clicks where nothing was found means that there is a blank, and gets one.

## Who signs

`BlankFinder.signers(at:)` reads who is named at each line to sign: in its label, under it, at the start of its row or in a heading over it. `Signatory.whoSigns` takes the role and the name out of those words, and `SignerRole` and `SignerName` say of two of them whether they are the same, different or unclear.

`Signers` in the app puts the lines of the whole document together with the signatures on them and says whose is whose. Whatever is unclear is never signed along. The words are in `SignerWords.swift`: a missing one means that a line is unclear, and never that it is signed for somebody else.

## Changing a rule

A wrong answer is only understood by what led to it. `FormReader.reasons(on:)` gives everything that was considered on a page with the reasons for and against it, and `FormReader.boxes(on:)` the closed shapes. Both are there for whoever writes the rules, and the app doesn't use them.

A rule that helps one form can harm ten others. Draw the form that was read wrongly as a made-up one in the test, as `FormFinderTests` does, and run `ScanTests` and `RealFormTests` as well.
