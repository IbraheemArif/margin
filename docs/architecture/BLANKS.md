# Finding blanks

How the places to write are found on a form, also where the PDF has no fields. The rules are in `Sources/FormReading`. They know nothing about the app: a page goes in, and a list of `Blank`s comes out. `FormFinder` in `Sources/MarginApp/Engines` asks them and decides what the window shows.

## From a page to its blanks

`FormReader.read` does it in this order:

1. **What is drawn.** `DrawingReader` follows the page's own instructions, so lines and boxes have exact places and aren't measured from a picture. It also adds up how long macOS would need to draw the page (`Effort`). A page that would take too long is turned away here, because nothing can stop macOS once it has begun.
2. **Is it a scan?** `PageKind` compares what can be seen with what the page says is there. A page of lines and letters goes on to step 4.
3. **Reading a scan.** A photo, and a page that was laid straight, are pictures without a file. `Page.withContent` puts them on a page of their own, and from there on they are read like any scan. The page is drawn in grey, and what follows is worked out along the way it leans. `ScanReader` finds lines and boxes in the picture, and `TextRecognizer` reads the words with Vision, on this Mac. This takes about a second a page, so it is only done when someone asks.
4. **What could be a blank.** `BlankFinder` goes from the most telling shapes to the least: rows of squares, tables, boxes, tick boxes, single lines. What one step uses up is gone for the next. Fields that are built into the PDF count as well (`PageField`), but only their name and kind: their places are often crooked.
5. **What it asks for.** `Naming` finds the words that name a blank. Official forms number their questions, explain them in the same breath and let dots lead from the words to the blank, which is what `Questions` is about. `Purpose` says whether they ask for a name, an address, a date or something else that is known.
6. **How sure that is.** Everything that speaks for or against a blank is a number with its reason (`Sureness`). The words beside it, the blanks like it and the rest of the page have their say (`Weighing`). The sum becomes a `confidence` from 0 to 1.

## What the window makes of it

| How sure | What happens |
| --- | --- |
| At least 0.5 | It is shown once someone wants to fill something in |
| At least 0.8 | It also counts as something that is left to do |
| Three or more on the page are at least 0.95, signatures not counted | The page is clearly a form, and its blanks are shown unasked |

Where many forms print a label in the corner of a wide cell and nothing else, there is no line or box to find. `LabelledRoom` looks for empty paper beside such labels, and only on pages where other blanks were found.

Someone who clicks where nothing was found means that there is a blank, and gets one.

`FormFinder` remembers what it read, up to 300 scans, by what the page looks like without its turns and its crop. So no scan is read twice.

## The name of a blank

A blank is called by its kind and its middle, such as `line 317 669`, and an answer that is kept remembers that name. The middle is measured like the file, so the name stays when the page is turned or cropped. Empty paper beside a label is `paper 302 255`. Up to 0.9.4 that was `room 302 255` and measured on the page as it was seen, so such a name only counts on a page that is neither turned nor cropped.

A rule that finds an edge a little further on gives the blank another name. `SamePlaces` finds out which blank an older answer means, by where it stands, and gives that one the name the answer knows. A name alone is never enough: if the answer stands somewhere else, the blank that has the name by now gets another one. What was said not to be needed is found by the place in its name, and only among blanks of its kind.

A page that was laid straight is another picture, and the names on it begin with `straight`, as in `straight line 301 411`. `WorkState.Blanks.follow` writes down where the places went that aren't needed, beside the names from before, which Undo needs. After *Remove Straightening* `goBack` does the same the other way round. Work of 0.9.4 has no such places, because that version found no blanks on a straight page. Then, and after *Remove Straightening*, the sheet under the page is laid straight once more only to know where each point goes. That takes a second for a page, is done aside, and no page is looked through before (`retrace` in `Crooked.swift`).

**A line to sign never goes, and never counts as done, because of something that was typed, said or kept about another blank.** Where nothing was found once and somebody has made a blank and filled it in, the one that is found there now is left out, but only if the letters stand in it, if it has no answer of its own, and if it isn't a line to sign. In doubt somebody is asked once more. Otherwise a form that nobody has signed would be ready to send. `SamePlacesTests` holds this over all papers that the tests have, however they are turned, cropped and laid straight.

Up to 0.9.4 some lines to sign weren't known as such: the one in the wide cell of a W-9, and three lines with only *Tenant* under each. The reader says so with `isNewToSign`. A stroke of the pen, a text or an answer that one of those versions has put on such a line counts there as it did then, and nobody is asked to sign again. Whatever is drawn there now doesn't. `WorkState.earlierMarks` keeps which marks these are; work that an older version has kept has no such list, so everything on its pages is.

`SamePlacesTests` opens a W-9 that 0.9.4 has filled in. If a change of yours renames many blanks, let the version before it fill in such a form, and keep that as a sample as well.

## Who signs

`BlankFinder.signers(at:)` reads what is said at each line to sign: in its label, under it, in its row or in a heading over it. `Signatory.whoSigns` finds the party in those words, and what may be names of people. Only words from the list `parties` in `SignerWords.swift` name a party. Everything else that may say who signs leaves a `Blank.Signer` without one.

`names` are only those that stand at the line by themselves. `Signatory.isName` tells them from *House Rules* and *Account Holder* with the words in `WordsOfForms.swift`: if a form asks somebody alone who signs, the word that is missing belongs there, unless people are called that. What may be a name in a heading, or is left of *Signature of Nora Ellis*, is in `guesses`. `words` say who signs where no party is known, such as *Physician*. They only count for whoever clicks a line, and `holdsBack` is false if there is nothing but them.

`Signers` in the app puts the lines of the whole document together with the signatures on them. It signs along only what is certain, and takes for somebody else's only a line of another known party. So a word that is missing on the list costs a click, and never a signature in the wrong place. `PapersFromLifeTests` is the table of papers it has to be right about: add yours there before changing a word or a rule.

A click on a line goes through `DocumentModel.sign(_:)`, however it was made, and `hand(for:_:)` in `WhoSignsHere.swift` says with which signature, or that somebody has to be asked. It compares names: those that are printed at the lines, and those that `NamesAtLines` finds typed beside them. `SignerName` answers two questions about two names. `isCertainly` is for whatever is signed or offered without a question, and `mayBe` for not asking somebody who has clicked. Both are in one table in `NamesAtLinesTests`. `SignerCaption` does the same for two captions. Pages that are signed and still to be read are read first. `Blank.Signer.group` says which lines of one party stand together. A kept signature has no owner and no name of its own. All that is known of it is where it stands in the document.

## Changing a rule

A wrong answer is only understood by what led to it. `FormReader.reasons(on:)` gives everything that was considered on a page with the reasons for and against it, and `FormReader.boxes(on:)` the closed shapes. Both are there for whoever writes the rules, and the app doesn't use them.

A rule that helps one form can harm ten others. Draw the form that was read wrongly as a made-up one in the test, as `FormFinderTests` does, and run `KnownFormTests`, `ScannedFormTests` and `RealFormTests` as well.
