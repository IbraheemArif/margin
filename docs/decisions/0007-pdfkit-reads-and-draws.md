# 0007: PDFKit reads and draws PDFs

Since the first commit, 18 December 2026.

## What was decided

PDFs are opened, drawn and searched with what macOS has: PDFKit and Core Graphics. There is no PDF engine of our own, and none by somebody else.

## Why

Nobody wrote down why. What can be seen: it is part of the Mac, so it adds nothing to the app, draws a page as Preview does and is repaired with macOS. It also fits [0009](0009-no-dependencies.md).

## What else there was

*PDFium* and *pypdf* are in the repository's checks, as readers that share nothing with the app. They aren't in the app.

## What follows

- What macOS can't open, the app can't open. It doesn't repair broken files, and says so.
- PDFKit's objects can't be used from two threads at once. Each `SourceFile` lends them to one user at a time, and opens its bytes once more for whoever would have to wait.
- PDFKit remembers every page it was asked about, so a file is opened anew after a while.
- It throws exceptions for some files that are only odd, and Swift can't catch those. `ExceptionGuard` does, for single calls.
- Nothing can stop macOS once it draws a page. `FormReading` therefore follows a page's instructions itself first and turns away what would take too long.
- Mistakes in macOS are the app's mistakes for whoever uses it, and may differ from one version to the next.
- Two things don't rely on it: `CopyFile`, which looks for leftovers in a copy, and `DrawingReader`, which needs exact lines.
