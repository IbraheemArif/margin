# 0008: AppKit for the desk, SwiftUI around it

Since the window was built, 18 December 2026.

## What was decided

The desk with the pages on it is AppKit and Core Animation: a scroll view, a view that takes the events, and a layer for each page and each mark. The toolbar, the margin, the small pages, the sheets and the settings are SwiftUI. Windows and menus are AppKit.

## Why

What was written down is about the desk. Nothing on it may be a frame late, a pinch should change one number for each page, and ink has to follow the hand. So it draws its own layers and is told of changes directly. For SwiftUI around it no reason is written down.

## What else there was

- *AppKit alone.* The first version was one window built that way.

## What follows

- Two worlds meet in one window, and a good part of the code about the keyboard is there for that. SwiftUI keeps Escape and Tab to itself and goes round within one of its views, so `OverlayHost` and `DocumentStage.tab` hand them on.
- A SwiftUI view answers for its whole rectangle, also where nothing can be seen. `OverlayHost` lets a press through to the page there.
- Scrolling runs on the main thread, or the margin would be a frame behind the paper. So nothing else may hold that thread.
- What is drawn in layers has no accessibility by itself. `DeskAccessibility` tells VoiceOver what is on the page.
- The drawing of a page is the core's, `Page.drawSheet` and `Mark.draw`, for the desk as for a copy. What you see is what you send.
