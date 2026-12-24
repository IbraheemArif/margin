# Contributing

Thank you for looking. For anything bigger than a small fix, please open an issue first, so you don't spend time on something that won't fit.

## Build and test

You need Xcode 26. There is no Xcode project: open the folder itself, or use the terminal.

```sh
swift build
Scripts/test.sh           # all tests, about 40 minutes
Scripts/build-app.sh      # makes Margin.app and checks what it may do
Scripts/check-export.sh   # needs Python 3.11 or newer
xcrun swift-format lint --strict --recursive Package.swift Sources Tests
```

All five have to pass. If you changed something that can be seen, run `swift run -c release desk-check pictures Pictures` as well and look at what it draws: the real window, at work on made-up documents. `desk-check measure` says how quick it is. `xcrun swift-format format -i -r Package.swift Sources Tests` fixes most of what the last one finds.

### The tests

`Scripts/test.sh` runs them in two processes: `quick` is everything but the window and takes a few minutes, and `window` is the window by itself. GitHub runs the first for every push and pull request, and the second every night. Beside hundreds of others, which take every thread there is, the window would wait seconds for its files, and its tests would fail without a reason. For the same reason a plain `swift test` can fail. Anything after that goes to `swift test`, such as `Scripts/test.sh quick --filter ScanTests`. At the end it says again what failed, in a few lines.

A test says the same on every Mac, whatever its settings are:

- **Something that moves** is tested twice, with `arguments: Movement.allCases`: with one it moves, and with the other, which is *Reduce Motion*, the end is right at once. `Desk.work` and `Desk.onRunLoop` are told which one it is.
- **A limit of time** goes through `Pace.limit`, which gives a slower Mac more. `Pace.work` counts only what the thread itself did, and not what other tests did meanwhile. How long something takes to stop is asked of `timeToStop`, because a test that waits for a thread itself only measures the others.
- **Without a printer** the tests of printing test what they can, and say what they didn't.
- **Waiting** is for something that happens, with `hand.wait` or `isSoon`, and not for a number of seconds.

## What a change needs

- A test, if it touches `MarginCore`. For anything about exporting, make the test fail first: leave something behind on purpose and see that it is found.
- Whatever [docs/DESIGN.md](docs/DESIGN.md) says about how it looks and moves.
- The same words in the app, `README.md` and `SECURITY.md`. If a change makes one of them untrue, correct it in the same pull request.
- No new Swift dependencies and no new entitlements. The app must keep working without a network.
- Made-up documents only, also in issues and tests.

[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) explains how the parts fit together.
