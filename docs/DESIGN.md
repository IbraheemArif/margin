# Design

The look is deep sage with paper on it. The page is the only white thing in the window, because it is the only thing being sent. Beside it lies the margin, a warm sheet like the other leaf of a folder, with everything that stays with the person. All else is green and quiet until it is needed.

There is one look, in light and dark mode alike.

## Colour

| Name | Hex | Where |
| --- | --- | --- |
| Desk | `#182F25`, lit to `#234636` from the top | Behind the pages |
| Bar | `#1A3328` | Title bar |
| Margin | `#E9E6D7`, at the fold `#C9C6B4`, at 12 pt `#DDDAC9`, flat from 44 pt on | The sheet beside the page |
| Tray | `#315B4A` | Tools |
| Text | `#F3F5EA` | On green |
| Soft text | `#B9CBBD` | Second lines on green |
| Faint text | `#93AF9E` | Page numbers, status |
| Sage | `#A8CDB4` | Selection, focus ring on green |
| Cream | `#F4F1E4` | The chosen tool, main buttons on green. Text on it is `#16291F` |
| Paper | `#FFFEFA` | Our own sheets. A PDF page is drawn on plain white |
| Deep button | `#1F4436` | Main buttons on paper and on the margin |
| Pencil | `#B44832` | Marks people draw. `#A23F2A` for the small arrows from the margin |
| Pen | `#23324A` | Signatures and answers |
| Find | `#2E7358` | The line under the blank being filled |

Rust means someone made a mark, or something is waiting for one. It never decorates.

On the margin, words are `#16291F`. Second lines, names of blanks and what is suggested for them are `#54675B`, words that do something `#28664E` and semibold, the hint in a field `#586A5E`, and what the person wrote `#23324A`. Thin lines are `#CFCDBA`. Views ask `theme.margin` for all of them.

Text on its ground is at least 4.5 to 1, also under the pointer and on what is chosen. On the tray and on cards soft text is `#C0D1C4`, and `#DCE8DE` under the pointer. Faint text is too pale for them. With Increase Contrast on, hairlines double in strength and soft text becomes text.

## Type

- Controls and notes: the system font. 13.5 medium for names, 12 regular for second lines, 13 semibold for buttons.
- In the margin the name of a blank is small, 12, and what belongs in it stands under it in 13.5. What the person wrote there themselves is in a handwriting, 17.5. In a large window all of it is a ninth larger.
- Quiet moments: Margin Display, light. 28 in the margin, 36 in a large window, 33 to 35 on sheets, 78 in the empty window. Tracking about -2.5%.
- Numbers that change use tabular figures.

## The window

Smallest size 900 by 600. Opens at 1440 by 900, or as large as the screen allows.

- **Bar**, 52. Document name, *Kept on this Mac*, the words *Pages*, *View* and *Document*, find, magnifier, zoom, **Send a copy**. The words stand in the middle of the window and never move, whatever is said beside the name. Each opens a card like the tray, 8 under the bar, with two columns of 280. Its rows are 45 high and 1 apart, with a few words on one line under each name. With larger text they take two lines, and then every row is as high as the highest. A message lies 8 under the bar as well.
- **Pages**, 132 on the left. Each 78 wide, 18 apart. No panel behind them: they lie on the desk. A ring is round the one in view. Chosen ones lie on a plate of sage.
- **The paper**, 24 under what lies over the desk, with the margin attached to its right edge. Together they are centred in what is left. While the margin is closed the paper is centred alone.
- **The margin**, 296, and 400 in a large window, which is one of at least 1750 by 980. Its top is level with that of the first page at rest, and it ends 24 above the foot of the window. Its right corners are 16. It stays where it is while the paper scrolls, and the notes on it go along. When the paper is wider than the window, the margin stays at the right and the paper slides under it.
- **The tray**, 50 high, 22 from the bottom, centred under the paper. Tools never move. A tool's own options rise in a second strip above it.

The paper casts a narrow shadow onto the margin, so the margin reads as lying underneath, and the margin a soft one onto the desk at its right. None falls on the paper.

## The margin

A note sits level with the thing it is about, like a note in the margin of a book. Scrolling keeps them level.

- Notes are at least 8 apart. When two want the same place, the later one moves down, and the one being worked on keeps its place.
- A small arrow crosses the edge of the paper towards a blank, as long as its note lies level with it. Things held back have no arrow, because nothing is waiting.
- A thin line closes each note, as on ruled paper. The note being worked on has a light green ground and a green line.
- A page held back waits beside the gap it left, as a small tilted sheet.
- The head stays at the top: one line of serif that says how things stand. *Five left to fill*, *One thing left*, *Ready to send*. One soft line under it says why. Directly under that stands what to do next, as one wide deep button: *Fill in all 5*, *Sign*. If there is something else, it is a quiet word below. With nothing left to do there is no button. The notes begin under all of it.
- While private details are looked for, the list of them takes the place of the notes: each kind with a switch, under it its places with a box, and at the foot *Black out 13* and *Cancel*, because they come after the reading.
- Notes that are out of view are counted at the foot: *3 more below*.
- The small cross is the same everywhere: 14 in a target of 28, its middle 16 from the edge of the margin. A note that can have one keeps 30 free for it, so that it never lies on words and nothing moves when it comes.

## Controls

- Corners: 6 for small buttons, 8 for large ones, 10 for the tools, 16 for the margin, 18 for sheets. What lies around something else bends around it, so its corner is the one inside and the distance between them: the tray 10 + 5 = 15, the options over it 8 + 5 = 13, a card from the bar 8 + 8 = 16, and what takes the place of the tray for a while 8 + 9 = 17. Paper has square corners. Corners are continuous curves and not parts of a circle, and what follows them, borders, the light along the top, shadows and focus rings, follows the same curve.
- Nothing to press is smaller than 28 high, with at least 32 of space to hit.
- Hover lightens the ground a little. Press darkens it at once. Keyboard focus is a 2 pt sage ring, 3 away. On paper and on the margin the ring is `#2E7358`.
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
| The margin opens, and the paper goes aside for it | 240 ms, closing 180 ms |
| Last look | 240 ms from the button that opened it |

Every movement can be interrupted and reversed from where it is. With Reduce Motion on, things fade in 120 ms instead of moving. Typing and drawing are never animated or delayed, and neither is scrolling with the fingers. A wheel and the keys go in steps, and the paper glides from one to the next in 240 ms.

## Words

Plain and short, in sentence case. Only the menu bar and the menus under the pointer are in title case, as everywhere on a Mac, so what stands in both is written in both ways. Say what happened and what to do next. No exclamation marks, no jargon, no *oops*.

- *This PDF is locked. Type its password to open it.*
- *This copy would replace the PDF you opened. Choose another name.*
- *Page 4 is too large for a copy with something blacked out. Hold it back, and the others can go.*
