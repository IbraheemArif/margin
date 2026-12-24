# 0002: The original is never changed, and work is kept beside it

Never changing the original dates from the first commit, 18 December 2026. Keeping the work beside it came the same day.

## What was decided

A PDF that is opened is read once and never written to. What a person does to it is kept as the app's own data, in a store apart from the PDF. Marks are Swift values and not PDF annotations. The only way to a changed PDF is a copy, and no copy is saved over a file that was opened, added or compared with.

## Why

- What was taken out can always come back, because the original still has it.
- The very first version, before this repository began, stored marks as PDF annotations and recognised its black boxes by a name in them. Any PDF can contain that name, or lose it. Nothing in a file can make or remove a Swift value.

## What else there was

- *Editing the PDF in place*, as many editors do. See also [0003](0003-a-copy-is-drawn-anew-and-read-back.md).
- *Annotations in the PDF.* Tried, and given up for the reason above.

## What follows

- Nothing that goes wrong in the app can damage the document.
- Command-S makes a copy. Work saves itself, and the window has to say so, because people look for a way to save.
- Other apps don't see the marks until a copy is sent.
- The app has to recognise a PDF when it is opened again, although files are renamed, moved and exchanged, and two people's copies of one blank form hold the same bytes. That is a large part of the code in `Sources/MarginApp/Keeping`. [KEEPING.md](../storage/KEEPING.md) has the rules.
- The work exists only on this Mac, and is lost with the store. See [0010](0010-an-encrypted-store-with-versions.md).
