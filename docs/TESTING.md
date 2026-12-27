# How we know that it works

Most of the tests are about two promises: nothing private stays in a copy, and no work is lost. The rest make sure that the window does what [BEHAVIOUR.md](BEHAVIOUR.md) says.

## The levels

| Level | What it is for | Where |
| --- | --- | --- |
| Unit | What a document is, what a copy contains, how work is stored, how views are laid out. No window | `Tests/MarginCoreTests`, `Tests/MarginUITests`, `Tests/PrivateStoreTests`, and the suites in `Tests/MarginAppTests` that aren't `WindowTests` |
| Window | The real window, worked by a hand of its own, from the first click to the finished copy | `WindowTests`, spread over the files in `Tests/MarginAppTests` |
| Attack | The store: killed, damaged, filled up, exchanged. Each test stands for something that went wrong once | `Tests/PrivateStoreAttack` |
| Other readers | Copies taken apart by two PDF libraries that the app doesn't use | `Scripts/check-export.sh` |
| The finished app | What it may do and what is in it | `Scripts/check-app.sh`, which `Scripts/build-app.sh` runs |
| Stress and speed | Documents of thousands of pages, strange files, time and memory | `Tests/MarginAppTests/StressTests.swift` and `desk-check measure` |
| A person | How it feels, and what no test can reach | [At the end of this page](#what-only-a-person-can-check) |

The rules that find blanks, in `Sources/FormReading`, have no tests of their own. They are tested through the app's `FormFinder`: in `FormFinderTests` on made-up pages, in `ScannedFormTests` on crooked scans and photos of them, in `RealFormTests` in the window, and in `KnownFormTests` on the W-9, with the name and the place of each of its 22 blanks.

That W-9 is the only paper here that nobody made up. It is an empty form of the Internal Revenue Service, a work of the United States that everybody may pass on, and its revision of March 2024 lies in `Tests/MarginAppTests/Fixtures/forms`.

## Running them

```sh
Scripts/test.sh                               # all of them, in two processes one after the other
Scripts/test.sh quick                         # everything but the window, as on GitHub with every push
Scripts/test.sh quick 1                       # a third of that. GitHub runs 1, 2 and 3 on three Macs side by side
Scripts/test.sh window                        # the window by itself
Scripts/test.sh window 1                      # a third of that, for three Macs side by side: 1, 2 or 3
Scripts/test.sh fast                          # whatever makes a copy, optimized as in the finished app
swift test --filter HistoryTests              # one suite
swift test --filter blackComesBackAfterACrop  # one test, by the name of its function
swift test --filter '^MarginCoreTests'        # one folder
```

Beside hundreds of others, which take every thread there is, the window would wait seconds for its files, and its tests would fail without a reason. For the same reason a plain `swift test` can fail. What stands after `quick` or `window` goes to `swift test`, such as `Scripts/test.sh quick --filter ScanTests`. At the end the script says again what failed, in a few lines.

| What | About how long, on an M3 Pro |
| --- | --- |
| The quick ones | A few minutes |
| All | About an hour. Nearly all of it is the window |

The window tests run one after another. Nothing is seen of them, and you can go on working meanwhile. A Mac that is very busy makes them slow, and then one that waits for something can give up.

Two groups only run when they are asked for: the stress tests, and those that use the real login Keychain (`TEST_LOGIN_KEYCHAIN=1 swift test --filter KeychainTests`), because a locked one would ask for a password. [storage](storage/README.md#working-on-it) has more about the store.

## Writing one

- **Make it fail first.** A test that can't fail says nothing. For anything about copies, leave something behind on purpose and see that it is found.
- **Take the lowest level that can show it.** If it can be said about a `Packet`, it needs no window.
- **Call it what it proves,** as a sentence: *What was blacked out, cropped away and shown again is still black, and not in the copy*.
- **Test the edges:** nothing, one, very many, cancelled halfway, twice in a row.
- **Never use a real document,** or a real name, address or number. Phone numbers come from a range that is kept for examples, and other numbers have a wrong check digit or are an example that an authority prints. `python3 Scripts/check_numbers.py` finds those that could be somebody's and says what to use instead. It knows the numbers of about twenty countries, and no names or streets.

A test says the same on every Mac, whatever its settings are:

- **Something that moves** is tested twice, with `arguments: Movement.allCases`: with one it moves, and with the other, which is *Reduce Motion*, the end is right at once. `Desk.work` and `Desk.onRunLoop` are told which one it is, and tell the app and SwiftUI, which would otherwise ask the Mac.
- **A screen** has one pixel for a point or two. What depends on it is tested with both, by `DeskController.saidPixels`.
- **A limit of time** goes through `Pace.limit`, which gives a slower Mac more. `Pace.work` counts only what the thread itself did, and not what other tests did meanwhile. How long something takes to stop is asked of `timeToStop`, because a test that waits for a thread itself only measures the others. What is stopped needs a thread as well before it can notice. In a full quick run a task that does nothing waited 3 seconds for any thread and 22 for the main one, so a limit of a second there says nothing about the app. Such a test belongs among those of the window, which run by themselves.
- **Without a printer** the tests of printing test what they can, and say what they didn't.
- **Waiting** is for something that happens, with `hand.wait` or `isSoon`, and not for a number of seconds.

### A test of the window

This is a whole one:

```swift
extension WindowTests {
  @Test("A number that was blacked out isn't in the copy")
  func blackedOutNumberIsGone() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("b")
      desk.hand.drag(from: desk.hand.onPage(0, 75, 675), to: desk.hand.onPage(0, 200, 675))
      #expect(desk.marks().first?.blackout?.text == "Passport 5550104728")

      desk.hand.command("s")
      #expect(desk.hand.wait(40) { desk.model.sheet != .lastLook(.working) })
      let copy = try #require(desk.model.copyToSend)
      let text = try #require(PDFDocument(data: copy.data)?.string)
      #expect(text.contains("Born") && !text.contains("5550104728"), "\(text)")
    }
  }
}
```

`Desk`, in `Tests/MarginAppTests/Support.swift`, is a window with a made-up document in it. `Desk.work` opens it, runs the test and puts everything away. It works from the run loop, because the app's own tasks would have to wait for a test that runs in a task.

`desk.hand` is a `Hand`, from `Sources/DeskKit`. It puts together the real window, transparent and behind all others, and sends it real events. The app never comes to the front.

| To | Use |
| --- | --- |
| Point at something on a page | `hand.onPage(page, x, y)`, in points from the top left of the page as it is read. Pages count from 0 |
| Click, drag, type | `hand.click`, `hand.drag`, `hand.type`, `hand.press(.escape)`, `hand.command("z")` |
| Scroll and zoom | `hand.scroll`, `hand.wheel`, `hand.swipe`, `hand.pinch` |
| Choose from the menu bar | `hand.choose("Turn Right")` |
| Take a tool by its letter | `desk.take("b")` |
| See what is on a page | `desk.marks(0)` |
| See what was printed, copied or read aloud | `hand.printed`, `hand.clipboard`, `hand.voice` |

- **Do what a person could do.** Call the model only to set something up or to look at it.
- **Wait for a state, never for time.** `hand.wait { … }` goes on as soon as something is so, and gives up after 10 seconds unless told otherwise. Put it in an `#expect`, or nobody hears that it gave up. `hand.settle()` is the moment between two events. A longer one is only for showing that something *doesn't* happen.
- **To quit and start the app again,** use `Shelf.work` from `KeepingSupport.swift`. `shelf.sit()` is a `Sitting`: the whole app, from its launch until it quits, on an encrypted store in a temporary folder. After `quit()`, the next one knows only what the first one kept.

A test says in `ReduceMotion` which of the two it is about, with that setting or without. `Glide` and `Theme` go by it, so it never depends on the Mac. The `Hand` has settings of its own, `SettingsInMemory`, so nothing is left on the Mac.

If a dozen threads ask macOS for their first font at the same moment, it may never answer any of them. So the app asks for one in `Theme.prepare`, alone and before the first window, and the tests do the same as they are loaded, in `Tests/FirstFont`. `Tests/TestSupport` says what a mark or a page is in a few words when a test fails, and how quick the Mac is that they run on.

### Documents

`Papers`, in `Sources/DeskKit`, draws documents that look like everyday ones: a form, a rental agreement, a bank statement, an invoice, a photo of a page. `StrangeFiles.swift` has the broken and the enormous ones, and `RawPDF`, in `Tests/MarginCoreTests`, writes a PDF by hand, for whatever Apple's libraries would never write. Nobody in any of them exists.

### Where the black lies

`DrawnInkTests` prints lines that are 0.6 to 1.1 font sizes apart, two sizes on a line, small print under a heading and tight tables, covers every word by itself and by drags, and looks on the drawn page whether all ink of the words is under the black. It never asks PDFKit where a word stands, because that is where the mistakes come from. It also drags from each word of a table to each other one, with cells of one to three lines and the sums at the top, in the middle and at the foot: no word may be black by 3 to 97 percent, and the two at the ends of a drag have to be black all over. The usual run takes three fonts and one line height for the tables, and one with `MARGIN_STRESS` eight fonts and all of the tables.

```sh
MARGIN_STRESS=small swift test --filter DrawnInkTests
```

### What Find private misses

`Tests/Papers` has twenty invented papers, two of them again as scans, and beside each its right answers, written down before the code. `PrivatePapersTests` opens them, looks for what is private as the window does, and compares by the area on the page: whatever isn't under the black can still be read.

```sh
PAPERS_REPORT_DIR=<folder> swift test --filter PrivatePapersTests                      # a few seconds
MARGIN_STRESS=small PAPERS_REPORT_DIR=<folder> swift test --filter PrivatePapersTests  # the scans as well
WRITE_PAPER_SUMS=1 MARGIN_STRESS=small swift test --filter PrivatePapersTests          # writes the new sums
```

It prints a table by paper and one by kind, and writes every single mistake in words into the folder, one file for each paper. *Missed* is what can still be read of something that is private, also if it is only a part or a title. *For nothing* is what covers a trap, something that begins off, or a word that none of the lists names. A first name that stands alone is counted by itself.

It fails if more is missed or found for nothing on any paper than `Tests/Papers/measured/sums.json` says. If you made it better, write the new sums and commit them with your change. Never write worse ones to make it pass. The Mac recognises other names from one version of macOS to the next, so each version has its own sums, and only yours are written. On one that isn't in the file, all papers together may be a tenth worse than on the others. Where the file can't be written, the sums are printed. A kind of the answers that the app doesn't have is judged by the closest one: see `PaperJudgement.kind(of:)`.

`MARGIN_PAPERS=<folder>` measures papers that lie elsewhere, with the same table and files, and neither compares nor writes any sums.

To add a paper, write its `.html` with the private words marked and its answers in it, as in the others, run `Tests/Papers/make.sh <name>`, and write the sums. The [README there](../Tests/Papers/README.md) says what the lists mean. Write the answers before you look at what the app finds.

`OtherPapersTests` has more than eighty short ones, written line by line with what is private in braces: a payslip from India, a birth certificate, a chat, a list of members, a contract in which hardly anything is private. They say whether something that helps on the twenty holds elsewhere too. Write a few new ones before you change a rule, and look at what they say the first time: that is what papers cost which nobody has tried.

`EmptyFormsTests` has what is printed on every copy of a form, and a few empty forms in which nothing may be ticked. With `MARGIN_FORMS=<folder>` it looks at real ones as well, most of which aren't ours to hand on. We use two public forms of the United States: the model lease HUD-90105-A, which the Department of Housing and Urban Development has among its forms on hud.gov, and the W-9 of the Internal Revenue Service on irs.gov. An empty form of a tax office or a housing department is the quickest way to see what is found for nothing.

Before you add a rule, ask on which hundred other papers it holds. No rare name, street or company of a test belongs in the code. Common first names do: the list in `FirstNames` is there for people and not for our numbers, and the twenty papers know some of the names in it. So these papers show whether something gets worse, and not how good it is. How good it is was measured on papers that nobody who builds it has seen. `Reason.$leftOut` leaves out one source while something is measured. If nothing gets worse without it, it goes.

### Seeing it

If something looks different, draw it. This makes a picture of the window in each of its states, without showing it. `Snapshot` takes them with the compositor that also draws the screen.

```sh
swift run -c release desk-check pictures Pictures
```

With names after the folder it draws only those whose name has one of them in it, such as `form` or `find`. `swift run desk-check jobs` does two whole jobs, a form and an agreement, and says each step.

### Pictures for the website

`swift run -c release desk-check site <documents> <folder>` works the window the same way and writes what the website shows: the window with each of its tools at work, the toolbar alone with each of them (`bar-…`), `window.json` with the places of its buttons, the last look, the pages of the scenes, the finished agreement as paper, the signs of the toolbar as SVG, and the example files. Names after the two folders make only those, such as `sign`, `look` or `statement`. It needs `cwebp`, and it stops if a number that was blacked out is still in an example.

`<folder>` is what the website serves as it is, and only `app`, `files` and `papers` in it are written. The documents are public ones and aren't in the repository: *Lease - Alder Lane.pdf* (the model lease HUD-90105-A of the U.S. housing department), *W-9.pdf* and *Tax guide 2026.pdf* (Form W-9 and Publication 17 of the U.S. tax office) and *Agriculture.pdf* (Title 7 of the U.S. Code). Places on them are written in `SitePictures.swift` and `SiteStates.swift`, so another edition may need others. The bank statement, the form of the vet and the rental agreement are those of `DeskKit`. Most tools are shown on the agreement, one thing each, while it lies still: `SiteAgreement.swift`. The pictures look the same on every Mac: `UsualMac.swift`. What is typed into them is made up, and the day is always the same.

## Copies

Each kind of thing that must not be in a copy has a test that hides a marker there. `contains(_:in:)`, in `Tests/MarginCoreTests/Inspection.swift`, looks for it in every byte of the copy, also in what can be decompressed, in several encodings and written as hex. `Pixels` looks at the picture in the file itself, for what is under a black area.

The app's own last look is tested with copies that were tampered with. It must stop each of them.

`HiddenTests` is a table. It takes each thing that can be hidden, printed, typed, on a page that was left out or in the name of the file, past each `WayOut`. A new way out of the app belongs into it.

Then two readers that share nothing with the app do it again:

```sh
Scripts/check-export.sh    # needs Python 3.11 or newer; set PYTHON if python3 is older
```

`export-check` makes five copies of the document in `Samples`, with the code that the window uses: a page removed, a page by itself, something blacked out, the same with words that can be searched, and the same turned. `Scripts/verify_export.py` takes them apart with pypdf and PDFium. It first shows that both find the marker in the sample, because otherwise finding nothing in a copy would mean nothing.

To see whether good copies are stopped by mistake, give it a folder of PDFs of any kind. It prints their names, so take care where you paste that:

```sh
swift run -c release export-check --try <folder>
```

## The store

The tests run `store-check` as a second process and kill it at every step of a save, of adding a file and of forgetting, and at random moments. They fill up a real small disk, take away permissions, change single bytes, put older files back and exchange the key. Whatever the app said was saved has to be there, and what was forgotten must not come back. A window test does the same to the whole app, with `desk-check keep`.

`Tests/PrivateStoreTests/Fixtures` has stores that the first version wrote. Every later version has to open them, so those files are never changed. [FORMAT.md](storage/FORMAT.md#versions) has the rules for a new version.

## Speed

Nothing may hold the main thread long enough to be felt while somebody scrolls, types or draws, and nothing may read every page only because a document was opened.

```sh
swift run -c release desk-check measure
swift run -c release desk-check measure seen form
MARGIN_STRESS=small MARGIN_STRESS_DIR=<folder> swift test --filter stress
```

The first measures the window with 500 pages. In a window that nobody can see, SwiftUI goes through its animations as often as it can, so there it is let do so once a frame. The second plays fingers that change the size of the pages, and says what somebody sees in each picture of the screen: how sharp the print is, whether the notes are level, and whether anything moves once the fingers are lifted. A change to zooming is judged by that and not by how quick it is, because a zoom that was quick and looked wrong is how 0.11 went out. The third tries the stress tests on short documents, in about a quarter of an hour. With `full` instead of `small` they take up to an hour and a few gigabytes. [PERFORMANCE.md](PERFORMANCE.md) has the results, and says how to choose the number of pages. A change that does something for every page belongs in `StressTests.swift`, at 1,000 and 5,000 pages. If it can be guarded cheaply, add a test to `LargeTests.swift` as well.

## With made-up people who have never seen it

These people are simulated: how far the hand is off, how quickly they read and how long they stay are numbers in a file. It shows where the window is hard to use, and doesn't replace anybody who tries it.

`desk-room` uses the hand of the window tests for somebody who only gets pictures: blurred at a glance, sharp where they look closely, with small print as grey lines. What macOS would open, such as a menu, an alert or a panel, is taken over in `PlainMac` and said in words, and the app waits for the answer as always. Each room is a process with a store, settings, clipboard and temporary folder of its own. `Fence` starts it inside a sandbox that lets it write nowhere else and keeps it from the Keychain, so nothing of whoever owns the Mac is touched, also where the room forgot something. Start it with `swift run -c release desk-room --port 4400 --person <people.json> <id> --papers <folder> --into <folder> --behind <folder>`, and send it what the person does as a list of words, such as `["ada", "tap", "300", "200"]`.

`DeskRoomTests` open such rooms and talk to them as the people in them do. They run with the quick tests.

## On GitHub

| When | What |
| --- | --- |
| Every pull request, and every push to `main` | The style of the code, the links in the docs, the phone and identity numbers in the tests, a build in which a warning is an error, the quick tests on three Macs side by side, those about copies once more with the optimized code that people get, the finished app and what it may do, and the copies with two other readers |
| Every night, and when it is started by hand | All of that, and beside it every test of the window, on three more Macs |
| Before a release, on the maintainer's Mac | All tests, the copies and the finished app. [RELEASING.md](RELEASING.md) says how |

A pull request is therefore green before its window tests have run. If you changed something in `MarginApp` or `MarginUI`, run the ones about it yourself.

It runs on macOS 26 and Apple silicon only. Nothing there tries macOS 14 or an Intel Mac, and neither the stress tests nor `desk-check measure` run there.

## What only a person can check

- How scrolling, pinching and drawing feel, with a trackpad and a mouse, in front of a real screen. The measurements end where the compositor begins.
- Mail, Messages and AirDrop taking a copy, and a page coming out of a printer.
- The Mac's own windows for opening, saving and printing. The tests put an answer in their place.
- What macOS asks about the Keychain, in a signed build and after an update.
- Whether VoiceOver makes sense to somebody who relies on it. The tests check the names and the order, not what it is like.
- macOS 14 and 15, and an Intel Mac.
- Whether it is clear. Fill in a form, sign it, black something out, send it, quit, and open it again.
