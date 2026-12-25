# 0006: One model for a window

Since the window was built, 18 December 2026.

## What was decided

`DocumentModel` is the one place that says what is so in a window: the pages and their marks, the tool in hand, what is selected, the blank being filled, what was found, which sheet is open. The desk, the margin, the small pages, the toolbar and the menus show it and ask it for changes. None of them keeps anything of its own that could disagree with it.

## Why

One document is shown in five places at once. With one model, two of them can't say different things. The comment at the top of the type gives this as its reason.

## What else there was

Nothing else is written down.

## What follows

- The SwiftUI views observe the model. The desk is told at once, through `DeskShowing`, because it must not be a frame late.
- The model lives on the main thread. Whatever takes long gets a copy of the `Packet`, which is a plain value, and works in the background.
- The type is large. It is spread over the files in `Sources/MarginApp/Document`, one for each thing a person does.
- Everything that shows the model has to hear what a change touched. A change is told with its pages, and only what is known of those is worked out again: see [WINDOW.md](../architecture/WINDOW.md#what-is-known-of-the-pages). [PERFORMANCE.md](../PERFORMANCE.md#a-change-looks-only-at-the-pages-it-touches) has the numbers.
