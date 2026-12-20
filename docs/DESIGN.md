# Design

The look is deep sage with paper on it. The page is the only bright thing in the window, because it is the only thing being sent. Everything else stays quiet until it is needed.

There is one look, in light and dark mode alike.

## Colour

| Name | Hex | Where |
| --- | --- | --- |
| Desk | `#182F25`, lit to `#234636` from the top | Behind the pages |
| Bar | `#1A3328` | Title bar and toolbar |
| Tool in hand | `#41735C` to `#35604C` | What the tool in hand lies on. Its name on it is white |
| Margin | `#193629` to `#2B5544` in the first 46 pt, then to `#31604E` | The strip beside the page |
| Raised | `#315B4A` | Cards and messages |
| Text | `#F3F5EA` | On green |
| Soft text | `#B9CBBD` | Second lines on green |
| Faint text | `#93AF9E` | Page numbers, status |
| Sage | `#A8CDB4` | Selection, focus ring on green |
| Cream | `#F4F1E4` | Main buttons on green. In the bar and the toolbar it is *Send a copy* alone. Text on it is `#16291F` |
| Paper | `#FFFEFA` | Our own sheets. A PDF page is drawn on plain white |
| Deep button | `#1F4436` | Main buttons on paper |
| Pencil | `#B44832` | Marks people draw. `#E08A6B` for the small arrows on green |
| Pen | `#23324A` | Signatures and answers |
| Find | `#2E7358` | The line under the blank being filled |

Rust means someone made a mark, or something is waiting for one. It never decorates.

Text on its ground is at least 4.5 to 1, also under the pointer and on what is chosen. On cards and messages soft text is `#C0D1C4`, and `#DCE8DE` under the pointer. Faint text is too pale for them. With Increase Contrast on, hairlines double in strength and soft text becomes text.

## Type

- Controls and notes: the system font. 13.5 medium for names, 12 regular for second lines, 13 semibold for buttons.
- Quiet moments: Margin Display, light. 27 in the margin, 33 to 35 on sheets, 78 in the empty window. Tracking about -2.5%.
- Numbers that change use tabular figures.

## The window

Smallest size 900 by 600. Opens at 1440 by 900, or as large as the screen allows.

- **Title bar**, 52. From the left: a sign for the pages, the name, *Kept on this Mac*, which goes first when there is no room. From the right: **Send a copy**, *Save…*, print, a sign for the margin, the find field, a sign for the ways to look at the pages, the zoom, Undo and Redo. The field is 210 wide, 280 in a large window, 150 below 1240, and a sign below 1020. While somebody looks for something it is as wide as 300.
- The card with the ways to look at the pages hangs 8 under its sign, with two columns of 280. Its rows are 45 high and 1 apart, with a few words on one line under each name. With larger text they take two lines, and then every row is as high as the highest.
- **Toolbar**, on the same ground under it, over the whole window. Every tool has a sign of 21 with its name under it, 11.5 medium, on a place 54 high. In a large window that is 24, 12.5 and 66. All of them are seen with their names at every size: if room is short, they give up the space beside the names first, and only for larger text in a small window do the names get smaller. *Yours* is a switch among them and not a tool.
- **The options** of the tool in hand stand beside the tools if the widest there are fit there. Otherwise they have a row of their own, 40 high, on a slightly darker ground. It is there with every tool, so that the paper never jumps. A short hint stands at its end, or alone in it.
- *Large* is a window of at least 1750 by 980.
- A message lies 8 under the toolbar.
- **Pages**, 132 on the left with previews of 92, 14 apart. In a large window, from 1750 by 980, 212 with previews of 150. They have a ground of their own, a little darker than the desk, with a hairline at the right. A ring is round the one in view. Chosen ones lie on a plate of sage.
  - At the top, 44 high, *Pages* and the sign for all of them at a glance.
  - Under the pointer, or where the keys have led, a preview has three signs on a raised plate over its foot: turn, hold back, delete. Each is 28, or 34 in a large window. The preview doesn't move for them.
  - Under the last page a dashed place, *Add*. Under that *Stays here*, sunken, its corners 12: there the pages lie that aren't in the copy, as large as the others and turned by 1.6 degrees.
  - At the foot *Turn*, *Delete*, *Crop* and *More*, with their names. They stay while the pages scroll. What can't be done is dimmed.
- **The paper**, with the margin attached to its right edge. Together they are centred in what is left.
- **The margin**, 296. It scrolls with the paper. When the paper is wider than the window, the margin stays at the right and the paper slides under it.

The paper casts a soft shadow onto the margin, so the margin reads as lying underneath.

## The margin

A note sits level with the thing it is about, like a note in the margin of a book. Scrolling keeps them level.

- Notes are at least 8 apart. When two want the same place, the later one moves down, and the one being worked on keeps its place.
- A small arrow crosses the edge of the paper towards a blank. Things held back have no arrow, because nothing is waiting.
- The head stays at the top: one line of serif that says how things stand. *Five left to fill*, *One thing left*, *Ready to send*. One soft line under it.
- Notes that are out of view are counted at the foot: *3 more below*.
- The small cross is the same everywhere: 14 in a target of 28, its middle 16 from the edge of the margin. A note that can have one keeps 30 free for it, so that it never lies on words and nothing moves when it comes.

## Controls

- Corners: 6 for small buttons, 8 for large ones, 10 for the tools, 18 for sheets. What lies around something else bends around it, so its corner is the one inside and the distance between them: a message 10 + 5 = 15, a card from the bar 8 + 8 = 16, and the signs on a page 6 + 2 = 8. Paper has square corners. Corners are continuous curves and not parts of a circle, and what follows them, borders, the light along the top, shadows and focus rings, follows the same curve.
- Nothing to press is smaller than 28 high, with at least 32 of space to hit.
- Hover lightens the ground a little. Press darkens it at once. Keyboard focus is a 2 pt sage ring, 3 away.
- Buttons say what happens: *Put back*, *Use*, *Save…*. No icon without a name in its tooltip and for VoiceOver.

## Motion

Motion shows where something went, and nothing else moves.

| What | How |
| --- | --- |
| Press | 90 ms |
| Hover | 140 ms, and 120 ms on a tool |
| Another tool | nothing moves or fades, because it happens a hundred times a day |
| A note arriving or leaving | spring, 320 ms, no bounce |
| A page going to *Stays here* or coming back | spring, 320 ms, tilting on the way |
| The pages or the saved things opening and closing | the paper slides, 240 ms opening and 180 ms closing |
| Going to a blank | 380 ms, only if it is out of view |
| Another size, from the bar, the menus, the keys or a wheel | 240 ms. Pinching and dragging the number follow the hand |
| Last look | 240 ms from the button that opened it |

Every movement can be interrupted and reversed from where it is. With Reduce Motion on, things fade in 120 ms instead of moving. Typing and drawing are never animated or delayed, and neither is scrolling with the fingers. A wheel and the keys go in steps, and the paper glides from one to the next in 240 ms.

## Words

Plain and short, in sentence case. Only the menu bar and the menus under the pointer are in title case, as everywhere on a Mac, so what stands in both is written in both ways. Say what happened and what to do next. No exclamation marks, no jargon, no *oops*.

- *This PDF is locked. Type its password to open it.*
- *This copy would replace the PDF you opened. Choose another name.*
- *Page 4 is too large for a copy with something blacked out. Hold it back, and the others can go.*
