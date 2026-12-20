# Design

The look is deep sage with paper on it. The page is the only bright thing in the window, because it is the only thing being sent. Everything else stays quiet until it is needed.

There is one look, in light and dark mode alike.

## Colour

| Name | Hex | Where |
| --- | --- | --- |
| Desk | `#182F25`, lit to `#234636` from the top | Behind the pages |
| Bar | `#1A3328` | Title bar |
| Margin | `#193629` to `#2B5544` in the first 46 pt, then to `#31604E` | The strip beside the page |
| Tray | `#315B4A` | Tools |
| Text | `#F3F5EA` | On green |
| Soft text | `#B9CBBD` | Second lines on green |
| Faint text | `#93AF9E` | Page numbers, status |
| Sage | `#A8CDB4` | Selection, focus ring on green |
| Cream | `#F4F1E4` | The chosen tool, main buttons on green. Text on it is `#16291F` |
| Paper | `#FFFEFA` | Our own sheets. A PDF page is drawn on plain white |
| Deep button | `#1F4436` | Main buttons on paper |
| Pencil | `#B44832` | Marks people draw. `#E08A6B` for the small arrows on green |
| Pen | `#23324A` | Signatures and answers |
| Find | `#2E7358` | The line under the blank being filled |

Rust means someone made a mark, or something is waiting for one. It never decorates.

Text on its ground is at least 4.5 to 1. With Increase Contrast on, hairlines double in strength and soft text becomes text.

## Type

- Controls and notes: the system font. 13.5 medium for names, 12 regular for second lines, 13 semibold for buttons.
- Quiet moments: Margin Display, light. 27 in the margin, 33 to 35 on sheets, 78 in the empty window. Tracking about -2.5%.
- Numbers that change use tabular figures.

## The window

Smallest size 900 by 600. Opens at 1440 by 900, or as large as the screen allows.

- **Bar**, 52. Document name, *Kept on this Mac*, the words *Pages*, *View* and *Document*, find, magnifier, zoom, **Send a copy**. The words stand in the middle of the window and never move, whatever is said beside the name. Each opens a card like the tray, 8 under the bar, with two columns of 280.
- **Pages**, 132 on the left. Each 78 wide, 18 apart. No panel behind them: they lie on the desk. A ring is round the one in view. Chosen ones lie on a plate of sage.
- **The paper**, with the margin attached to its right edge. Together they are centred in what is left.
- **The margin**, 296. It scrolls with the paper. When the paper is wider than the window, the margin stays at the right and the paper slides under it.
- **The tray**, 50 high, 22 from the bottom, centred under the paper. Tools never move. A tool's own options rise in a second strip above it.

The paper casts a soft shadow onto the margin, so the margin reads as lying underneath.

## The margin

A note sits level with the thing it is about, like a note in the margin of a book. Scrolling keeps them level.

- Notes are at least 8 apart. When two want the same place, the later one moves down, and the one being worked on keeps its place.
- A small arrow crosses the edge of the paper towards a blank. Things held back have no arrow, because nothing is waiting.
- A page held back waits beside the gap it left, as a small tilted sheet.
- The head stays at the top: one line of serif that says how things stand. *Five left to fill*, *One thing left*, *Ready to send*. One soft line under it.
- Notes that are out of view are counted at the foot: *3 more below*.

## Controls

- Corners: 6 for small buttons, 8 for large ones, 10 inside the tray, 14 for the tray and sheets. Paper has square corners. Corners are continuous curves and not parts of a circle, and what follows them, borders, the light along the top, shadows and focus rings, follows the same curve.
- Nothing to press is smaller than 28 high, with at least 32 of space to hit.
- Hover lightens the ground a little. Press darkens it at once. Keyboard focus is a 2 pt sage ring, 3 away.
- Buttons say what happens: *Put back*, *Use*, *Save…*. No icon without a name in its tooltip and for VoiceOver.

## Motion

Motion shows where something went, and nothing else moves.

| What | How |
| --- | --- |
| Press | 90 ms |
| Tool change, hover | 140 ms |
| A note arriving or leaving | spring, 320 ms, no bounce |
| A page going to the margin or coming back | spring, 420 ms, along a slight arc |
| Going to a blank | 380 ms, only if it is out of view |
| Another size, from the bar, the menus, the keys or a wheel | 240 ms. Pinching and dragging the number follow the hand |
| Last look | 240 ms from the button that opened it |

Every movement can be interrupted and reversed from where it is. With Reduce Motion on, things fade in 120 ms instead of moving. Typing and drawing are never animated or delayed, and neither is scrolling with the fingers. A wheel and the keys go in steps, and the paper glides from one to the next in 240 ms.

## Words

Plain and short, in sentence case. Say what happened and what to do next. No exclamation marks, no jargon, no *oops*.

- *This PDF is locked. Type its password to open it.*
- *This copy would replace the PDF you opened. Choose another name.*
- *Page 4 is too large for a copy with something blacked out. Hold it back, and the others can go.*
