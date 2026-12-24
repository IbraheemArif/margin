# 0013: Tests work the real window

Since the window was built, 18 December 2026.

## What was decided

The window is tested whole, with real events. `Hand` in `Sources/DeskKit` puts together the window that the app shows, invisible, and moves a pointer, types and scrolls in it. Tests call what a person can reach, and look at what a person would get: the marks on the page, the message, the bytes of the copy.

## Why

Whether the keyboard comes back after a button, or a double click lands on what lies underneath, can't be seen in one part alone. The hand never brings the app to the front and takes no click or key from whoever is working at the Mac, so the tests can run beside other work.

## What else there was

- *Xcode's UI tests.* They work the app from outside and need an Xcode project, which this repository doesn't have. Whether they were considered isn't written down.

## What follows

- The tests need a Mac with a window system, and run one after another, because they share one keyboard and one pointer. All of them take about half an hour, so on GitHub they run once a week and not on every push.
- They work from the run loop, through `Desk.work`. From a task, the app's own tasks would have to wait for the test.
- What macOS does outside the window is put in the place of the real thing: panels, the printer, the clipboard, the voice, the Keychain.
- They can't say how it feels. That takes a person with a trackpad in front of a real screen. [TESTING.md](../TESTING.md) has the list.
