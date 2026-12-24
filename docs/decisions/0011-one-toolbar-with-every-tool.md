# 0011: One toolbar with every tool and its name

Since 20 December 2026.

## What was decided

Every tool stands in one toolbar over the page, with its name under its sign and its options beside or under it. Nothing lies over the paper, and the toolbar is as high with one tool as with another. It can't be rearranged.

## Why

No commit says why it was changed. The rules in [BEHAVIOUR.md](../BEHAVIOUR.md) show what was gained: before, the options of a tool could lie over the blank that was just clicked, and the page had to glide out of their way. That rule is gone.

## What else there was

- *A tray* with the tools, floating over the page, with their options above it. The first window had it.
- *Cards.* A day later, *Pages*, *View* and *Document* in the title bar each opened a card with everything of their kind. Only the card for *View* is left.

## What follows

- The tools take room from the page all the time. In a small window the last ones go into a list behind **»**, and the others keep their names.
- `ToolbarMeasure` works out the height from the window and the size of text alone. Whoever adds an option has to fit it into that height, and the page never jumps.
- Everything in the toolbar is in the menus too, with the same rules for when it can be used.
