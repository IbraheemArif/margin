# Contributing

Thank you for looking. This page is the first hour: build it, find your way, change something, send it.

## Build it and run it

You need a Mac with Xcode 26. There is nothing else to install and no Xcode project.

```sh
git clone https://github.com/IbraheemArif/margin.git
cd margin
Scripts/build-app.sh
open Margin.app
```

The first build takes some minutes. To read, change and test the code in Xcode, open the folder itself.

- After every new build macOS asks for the password of your Mac, because the key to saved work is in your Keychain, and to macOS each build is another app. Set `SIGNING_IDENTITY` to a certificate of your own to avoid that.
- Your build and the released app share one place for saved work. If you also use margin. for real things, change `CFBundleIdentifier` in `Resources/Info.plist` while you try something out, and don't commit that.

*Help* in the menu bar offers a made-up form to try everything on.

## Find your way

[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) begins with a picture of the parts. Under it is a table for *I want to change …*, with the file to look in. [docs/decisions](docs/decisions/README.md) says why things are the way they are.

## Find something to do

- Issues marked [*good first issue*](https://github.com/IbraheemArif/margin/issues?q=is%3Aopen+label%3A%22good+first+issue%22). Each names the file, what somebody would notice, and how to check it.
- Any other [issue](https://github.com/IbraheemArif/margin/issues) that nobody has taken. Say there that you are on it.
- *Still slow or limited* in [docs/PERFORMANCE.md](docs/PERFORMANCE.md#still-slow-or-limited). For something on the [roadmap](ROADMAP.md) please ask first, because it may be half built already.
- Anything that behaves differently from [docs/BEHAVIOUR.md](docs/BEHAVIOUR.md). One of the two is wrong.

For anything bigger than a small fix, please open an issue first, so you don't spend time on something that won't fit. The end of the roadmap says what margin. won't do.

## Make a change

1. Write the test first and see it fail. [docs/TESTING.md](docs/TESTING.md) shows how, also for the window. For anything about copies, leave something behind on purpose and see that it is found.
2. Make the change, in the lowest layer that can do it.
3. If it can be seen, look at it: `swift run -c release desk-check pictures Pictures` draws the real window in each of its states. [docs/DESIGN.md](docs/DESIGN.md) says how it should look and move.
4. If it does something for every page, measure it with a long document.

**A wording, a comment or a colour** needs none of the ceremony: the quick tests and a picture are enough, and the maintainer runs the rest. **Copies, blacking out and saved work** need all of it, because somebody could be hurt by a mistake there.

Then these have to pass:

```sh
Scripts/test.sh quick        # everything but the window, a few minutes
swift test --filter <what you changed>
Scripts/build-app.sh        # makes Margin.app and checks what it may do
Scripts/check-export.sh     # if it touches copies; needs Python 3.11 or newer
xcrun swift-format lint --strict --recursive Package.swift Sources Tests
python3 Scripts/check_docs.py
python3 Scripts/check_numbers.py    # no number in a test can be somebody's
```

`xcrun swift-format format -i -r Package.swift Sources Tests` fixes most of what `swift-format lint` finds. GitHub runs them again for a pull request, but the tests of the window only at night, so run those that are about your change yourself.

## What a pull request needs

- One thing. Two changes are two pull requests.
- A test that fails without it, or a word on why there can't be one.
- Docs that are still true. The same words stand in the app, in `README.md` and in `SECURITY.md`.
- A line in `CHANGELOG.md`, if somebody who uses the app would notice.
- No new Swift packages and no new entitlements. The app has to work without a network.
- Made-up documents only, also in pictures and in issues.

What you send is shared under the licence of the project, [GPL-3.0 or later](LICENSE).

## How commits are written

A commit is one whole thing that builds and passes. Its message is one plain English sentence that says what is better now, for a person who uses the app or for one who works on it. If the reason isn't obvious, it follows after an empty line.

> Open documents of up to ten thousand pages, and keep the margin, picking and copies quick in them

> Take back a drag with Command-Z in the middle of it, and not what was done before

## What a review looks at

- **It works:** also with nothing, with one, with thousands, when it is cancelled, and when it is done twice.
- **It is safe:** no work can be lost. Nothing blacked out or left out gets into a copy, a log, a file name or a temporary file. Every file is treated as if a stranger had made it.
- **It is clear:** names say what a thing is, a function does one thing, comments say why and not what.
- **It fits:** it is in the right layer, and nothing is there twice.
- **It is tested:** the test fails when the code is wrong.
- **It is quick:** nothing on the main thread grows with the document.
- **Everybody can use it:** with the keyboard alone, with VoiceOver, with larger text, more contrast and less motion.

## How decisions are made

In the open, in issues and pull requests. The maintainer decides, and says why. What would be expensive to change later gets a short record in [docs/decisions](docs/decisions/README.md), in the same pull request.

Please be kind to each other: [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md). Something private that was left in a copy, or any other security problem, never goes into an issue: [SECURITY.md](SECURITY.md#telling-me-about-a-problem).
