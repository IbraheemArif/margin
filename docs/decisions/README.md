# Decisions

Why margin. is built the way it is. Each record is half a page: what was decided, why, what else there was, and what follows from it, also what it costs.

| | Decision |
| --- | --- |
| [0001](0001-no-network-and-a-sandbox.md) | No network, and a sandbox |
| [0002](0002-the-original-is-never-changed.md) | The original is never changed, and work is kept beside it |
| [0003](0003-a-copy-is-drawn-anew-and-read-back.md) | A copy is drawn from scratch and read back |
| [0004](0004-blacked-out-copies-are-pictures.md) | A copy with something blacked out is made of pictures |
| [0005](0005-layers-that-point-one-way.md) | Layers that point one way, and a core that knows no windows |
| [0006](0006-one-model-for-a-window.md) | One model for a window |
| [0007](0007-pdfkit-reads-and-draws.md) | PDFKit reads and draws PDFs |
| [0008](0008-appkit-desk-swiftui-around-it.md) | AppKit for the desk, SwiftUI around it |
| [0009](0009-no-dependencies.md) | No dependencies |
| [0010](0010-an-encrypted-store-with-versions.md) | Work is kept in an encrypted store with versions |
| [0011](0011-one-toolbar-with-every-tool.md) | One toolbar with every tool and its name |
| [0012](0012-the-app-proposes.md) | The app proposes, and the person decides |
| [0013](0013-tests-work-the-real-window.md) | Tests work the real window |
| [0014](0014-gpl-and-a-protected-name.md) | GPL-3.0, and a name that is protected |
| [0015](0015-find-private-goes-by-reasons.md) | *Find private* goes by reasons that add up |
| [0016](0016-black-goes-by-the-ink.md) | Black goes by the ink of the letters |

The first fourteen were written down on 23 December 2026, after they were made, from the code, the docs and the history. The dates in them are those of the commits. Where nobody wrote down a reason at the time, the record says so instead of guessing one.

## When to write one

When something is decided that will be expensive to change later: what a copy contains, what is on disk, what may be linked, how the parts depend on each other, what a person can rely on. Not for what a commit message can say, and not for how something looks or behaves. That belongs in [DESIGN.md](../DESIGN.md) and [BEHAVIOUR.md](../BEHAVIOUR.md).

Take the next number and the four headings of the others. Put it in the same pull request as the change, and add it to the table. A decision that is changed gets a new record. The old one stays, with a line at its top that says which one took its place.
