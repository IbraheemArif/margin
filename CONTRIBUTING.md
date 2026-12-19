# Contributing

Thank you for looking. For anything bigger than a small fix, please open an issue first, so you don't spend time on something that won't fit.

## Build and test

You need Xcode 26. There is no Xcode project: open the folder itself, or use the terminal.

```sh
swift build
swift test
Scripts/build-app.sh      # makes Margin.app and checks what it may do
Scripts/check-export.sh   # needs Python 3.11 or newer
xcrun swift-format lint --strict --recursive Package.swift Sources Tests
```

All five have to pass. If you changed something that can be seen, run `swift run -c release desk-check pictures Pictures` as well and look at what it draws: the real window, at work on made-up documents. `desk-check measure` says how quick it is. `xcrun swift-format format -i -r Package.swift Sources Tests` fixes most of what the last one finds.

## What a change needs

- A test, if it touches `MarginCore`. For anything about exporting, make the test fail first: leave something behind on purpose and see that it is found.
- Whatever [docs/DESIGN.md](docs/DESIGN.md) says about how it looks and moves.
- The same words in the app, `README.md` and `SECURITY.md`. If a change makes one of them untrue, correct it in the same pull request.
- No new Swift dependencies and no new entitlements. The app must keep working without a network.
- Made-up documents only, also in issues and tests.

[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) explains how the parts fit together.
