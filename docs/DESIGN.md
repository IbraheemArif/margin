# Design

The look is deep sage with paper on it. The page is the only white thing in the window, because it is the only thing being sent. Beside it lies the margin, a warm sheet like the other leaf of a folder, with everything that stays with the person. All else is green and quiet until it is needed.

There is one look, in light and dark mode alike.

## Colour

| Name | Hex | Where |
| --- | --- | --- |
| Desk | `#182F25`, lit to `#234636` from the top | Behind the pages |
| Bar | `#1A3328` | Title bar and toolbar |
| Tool in hand | `#41735C` to `#35604C` | What the tool in hand lies on, what is carried from *Yours*, and the chosen part of the settings and the help. Its name on it is white |
| Margin | `#E9E6D7`, at the fold `#C9C6B4`, at 12 pt `#DDDAC9`, flat from 44 pt on | The sheet beside the page |
| Raised | `#315B4A` | Cards and messages |
| Text | `#F3F5EA` | On green |
| Soft text | `#B9CBBD` | Second lines on green |
| Faint text | `#93AF9E` | Page numbers, status |
| Sage | `#A8CDB4` | Selection, focus ring on green |
| Cream | `#F4F1E4` | Main buttons on green. In a window with a document it is *Send a copy* alone. Text on it is `#16291F` |
| Paper | `#FFFEFA` | Our own sheets. A PDF page is drawn on plain white |
| Deep button | `#1F4436` | Main buttons on paper and on the margin. One that can't be pressed now has this at 14% as its ground, words in `#44594D` and no shadow. On green that is `#E2F0E4` at 14% and soft text. One with an outline has the same words then, also *Forget*, and its outline at half its strength |
| Outline | `#8B9788` on paper, `#748276` on the margin and at the foot of a sheet, which is `#EEF1E8` | Round every other button there. The line of a field on paper is `#84968A`, and the line on the pad that a name is written on `#7F9184` |
| Lit on paper | `#2E7358` at 10% | The row of a list on a sheet that the pointer or the arrows are at. At 14%, with a line of that green round it, what is in hand on the pad |
| For good | `#A23F2A` | The words of a button for what can't be undone: *Forget*, *Delete* under a signature. It has an outline, this at 8% under the pointer, and stands 20 from *Cancel*. What can be undone, such as *Revert*, has the deep button |
| Pencil | `#B44832` | Marks people draw. `#A23F2A` for the small arrows from the margin |
| Pen | `#23324A` | Signatures and answers |
| Find | `#2E7358` | The line under the blank being filled |

Rust means someone made a mark, or something is waiting for one. It never decorates.

On the margin, words are `#16291F`. Second lines, names of blanks and what is suggested for them are `#54675B`, words that do something `#28664E` and semibold, the hint in a field `#586A5E`, and what the person wrote `#23324A`. Thin lines are `#CFCDBA`. Views ask `theme.margin` for all of them.

Text on its ground is at least 4.5 to 1, also under the pointer and on what is chosen. On cards and messages soft text is `#C0D1C4`, and `#DCE8DE` under the pointer. Faint text is too pale for them. What is round a button and the line of a field are at least 3 to 1 on paper and on the margin. With Increase Contrast on, hairlines on green double in strength and soft text becomes text. On paper outlines and the lines of fields are `#748276` then and thin lines `#8FA294`, and on the margin outlines are `#54675B`.

## Type

- Controls and notes: the system font. 13.5 medium for names, 12 regular for second lines, 13 semibold for buttons.
- In the margin the name of a blank is small, 12, and what belongs in it stands under it in 13.5. What the person wrote there themselves is in a handwriting, 17.5. In a large window all of it is a ninth larger.
- Quiet moments: Margin Display, light. 28 in the margin and in the last look, 36 in a large window, 33 on sheets, 66 in the empty window, where it grows with the folder. Tracking about -2.5%.
- Numbers that change use tabular figures.

## The window

Smallest size 900 by 600. Opens at 1440 by 900, or as large as the screen allows.

- **Title bar**, 52. From the left: a sign for the pages, the name, *Saved*. When room is short the name gets shorter first, down to 120. Then *Saved* goes, and while somebody looks for something in a small window the name goes too. From the right: **Send a copy**, *Save…*, print, a sign for the margin, the find field, a sign for the ways to look at the pages, the zoom, the page in view, Undo and Redo. *28 of 60* is 12.5 medium and leads to any other page. It is as wide as the last number needs, has an arrow of 28 on each side where one page is shown at a time, and goes below 1100 while the small pages say the same, and below 960 always, because *Saved* needs the room. The field is 300 wide, as it is while somebody looks for something, 210 below 1440, 150 below 1240, and a sign below 1120. *View* has its word beside its sign from 1240 on. Below 1020 the words of the two buttons come nearer to their edges.
- **Saved** is a button in soft words with a small tick and a small arrow at its end. *Saving…* leaves the place of the tick free, so nothing moves. *Not saved* and *Only until you quit* are rust (`#E08A6B`) and keep their place in any window: there the name gets shorter. It opens a menu of the Mac.
- **Opening again.** The question about earlier work is a sheet of 610 on the empty window. At its left is the first page with that work, 108 wide. *Continue* and *Start fresh* are large, and the box under them is as quiet as a hint. Without a picture the words begin at the left.
- **Revert to Original** asks on a sheet of 440, like the question about the folder: the question in the display face, what goes under it in soft words, and *Cancel* and **Revert** at the foot on the right.
- **Who signs here?** is a sheet of 660, like the pad it can turn into: the question in 33, the reason in one soft line, and the kept signatures as rows of 72 with a thin line under each. The ink stands at the left in a room of 220 by 48, and where it stands in the document at the right in soft words. More than four scroll, with a fade of 18 and *More below* under them. A lit row is lit from edge to edge.
- **The pad**, 660: the title and what a press does, the kept signatures as cards of 62 with a bin of 14 in 28 in each, *Or write a new one*, and then the line, 60 from both sides. Beside the title nothing stands: other ways to make a signature will come there. Under the line are *Write with a finger* and, once something is written, one switch with *Pen* and *Eraser*, *Undo* and *Clear*. They have their place before. No button changes its name for what is in hand, it is lit. In the settings the word *Delete* stands under each card.
- **The foot** of both is a little darker, with *Cancel* at the left and the main button at the far right, so that nothing moves when the one turns into the other.
- The card with the ways to look at the pages hangs 8 under its sign, with two columns of 280. Its rows are 45 high and 1 apart, with a few words on one line under each name. With larger text they take two lines, and then every row is as high as the highest.
- **Toolbar**, on the same ground under it, over the whole window. Every tool has a sign of 21 with its name under it, 11.5 medium, on a place 54 high. In a large window that is 24, 12.5 and 66. If room is short, they give up the space beside the names first. Then those of the last group go into a list behind **»** *More* at the end, which has the name of the one that is in use and is always wide enough for it, *Watermark* first, then *Numbers*, then *Pick pages*. The others are seen with their names at every size, and only for larger text in a small window do the names get smaller. *Yours* is a switch among them and not a tool, and *Pick pages*, *Numbers* and *Watermark* are about the pages as a whole.
- **The options** of the tool in hand stand beside the tools if the widest there are fit there. Otherwise they have a row of their own, 40 high, on a slightly darker ground. It is there with every tool, so that the paper never jumps. A short hint stands right after the options, behind a thin line, or alone in the row. Where there is no room for all of it, its first sentence stands there, and if that doesn't fit either it goes.
- *Large* is a window of at least 1750 by 980.
- A message lies 8 under the toolbar, over the middle of the paper that is seen. While pages are picked it lies under the question, in the middle of the window. There is never more than one. It is never wider than the paper that is seen without 12 at each side while something stands beside that. If its words and its buttons don't fit beside each other, the buttons lie 10 under the words at the right. The main button is the last one, and only the cross stands after it. A problem has a sign of 18 before its words, in `#F0AB91`, and nothing else has it. Only the answer to a question is cream, and where a problem has two buttons the last one. What is still going on has *Cancel* and no cross, and a line of 2 under its words once it is known how far it is.
- **Pages**, 132 on the left with previews of 92, 14 apart. In a large window 212 with previews of 150. They have a ground of their own, a little darker than the desk, with a hairline at the right. A page is white paper of its own shape with its number under it from the first moment, and its picture comes onto it in 140 ms. Seen before, it is there softly at once and then sharp. A ring is round the one in view. Chosen ones lie on a plate of sage.
  - At the top, 44 high, *Pages* and the sign for all of them at a glance. While some are chosen it says *3 chosen*, with a cross that lets go of them.
  - While something is left out, a row of 32 stands under that and doesn't scroll: *2 left out*, with a small arrow, sunken like the place that it leads to.
  - Under the pointer, or where the keys have led, a preview has two signs on a raised plate over its foot: turn and leave out. Each is 28, or 34 in a large window, and they are 6 apart. *Delete* has its name at the foot of the pages. The preview doesn't move for them.
  - Under the last page a dashed place, *Add*. Under that *Left out of the copy*, sunken, its corners 12: there the pages lie that aren't in the copy, as large as the others and turned by 1.6 degrees. A line under its name says that they are still in the document. It is only there while a page is left out or some are carried.
  - At the foot *Turn*, *Delete*, *Leave out* and *More*, with their names. They stay while the pages scroll. What can't be done is dimmed. *Leave out* takes pages that are dropped on it, and lights up in sage while they are over it.
- **The size a page has by itself** is 690 wide for a letter page. In a large window all of it is seen if it is larger like that: it leaves the margin its room, open or not, and is never over 150%. With less room it is as wide as that, with 12 on each side, and beside the margin and the pages no smaller than 50%.
- **The paper**, 24 under what lies over the desk, with the margin attached to its right edge. Together they are centred in what is left. While the margin is closed the paper is centred alone.
- **The margin**, 296, and 400 in a large window. Its top is level with that of the first page at rest, and it ends 24 above the foot of the window. Its right corners are 16. It stays where it is while the paper scrolls, and the notes on it go along. Where paper and margin don't fit beside each other, the margin stands at the right edge of the window, from the toolbar to the foot, with square corners and no shadow. What lies on it stays where it was. The paper ends at its left edge, and so do the scroll bars. When the paper comes close while somebody goes through the blanks, the margin takes that form at the beginning of the first way and never in the middle of one, and lies again from the beginning of the way back.

- **The last look** lies where the margin does, looks like it and is as wide, but at least 340: its left edge at the right edge of the paper, its top level with the first page. The paper makes room for it and keeps its size. Where they don't fit beside each other, it stands at the right edge of the window as the margin does then, from the toolbar to the foot, with square corners and no shadow, and the paper is scrolled in what is left. Nothing is dimmed, so that the pages that go out and the list about them are seen beside each other. Its buttons are at the foot. While each copy asks where it goes, a quiet line in soft words under them offers one folder again. While the copy is made, the line over its list says how far it is, in the same 4 and the same green, and *Cancel* stands where the last button will be. What takes a whole sentence, such as a page that couldn't be read, has a row of its own from edge to edge. The first row is the name, in a field like those of the panel for page numbers, with *.pdf* in soft words behind it. At rest it shows all of a long name on several lines, and it takes the keyboard only when it is pressed. If the name of the document says something that is blacked out, a sentence in soft words stands over it, which turns rust when a name is typed that says it again. While the copy is made the names of the rows stand there already. What needs a look is one sentence in ink at 13.5 medium under the title, and the deep button does it. A row in rust can be pressed and has a small arrow at its end. Where the rows don't fit they end with a fade of 18 over *More below ⌄*. The values are bold and set to the right. More about one stands under it, small and soft, over the whole width of the row: *Not signed: Landlord, Witness*.

The paper casts a narrow shadow onto the margin, so the margin reads as lying underneath, and the margin a soft one onto the desk at its right. None falls on the paper.

## Picking pages for a new PDF

All pages over the window, as at a glance: 168 to 220 wide, and 230 to 300 in a large window.

- Over them the question in serif, beside it a field for the numbers, *All* and *None*, and *Cancel* at the right, which is *Done* once a PDF was made. What can't be understood is said under the field in `#E08A6B`, where there is room for it all the time, and the field has that line round it.
- A picked page has a ring of 3, as far away as the one round the page in view, and a tick in a circle of 26 at its corner. Once any is picked, the others are at 55%. Under the pointer a page is whole again and has a faint ring.
- A page that is left out of the copy has that beside its number, and is turned by 1.6 degrees.
- Under them, 60 high and 68 in a large window, how many are picked, the name of the new PDF, *Save as PDF…* and *Send…*. They are there all the time, and dimmed while nothing is picked. *Save as PDF…* is the cream one.
- All pages at a glance have the same head and foot while nothing is picked: *All pages*, *14 pages, 2 left out* and *Done*, and under them how many are chosen, *Turn*, *Leave out*, *Delete* and *Save as PDF…*.

## Before anything is open

A folder lies open on the desk: 1040 by 640 at most, 1560 by 920 in a large window, with at least 32 round it.

- The left leaf is deep green: the question, one line, and *Open a PDF* in cream.
- The right leaf has the ground of the margin. *Continue with*, and under it what was open last, as rows with a thin line under each: the first page in 44 by 57, the name, how it stands and when it was opened, and at the end the sign for more in 28. In a large window, or if all rows fit with that, the page is 60 by 78. If there are more rows than fit, they scroll inside the leaf. If a file is gone its row says so in rust. Under fewer than three rows the practice form is a quiet word.
- If the saved work doesn't open, the right leaf says so in its place: *Your work is still here.*, why it doesn't open, and *Try again* in deep green. There is no message over it then, and nobody is called new.
- While a file opens for longer than anybody would notice the folder stays. The question stays too, and under it are the name of the file, a line of 2 that moves, and *Cancel* in the place of *Open a PDF*. The right leaf steps back.
- Somebody new sees the practice form there instead, with a line that says what it is and a button that opens it.
- While a file is held over the window a line of sage goes round the whole folder, and everything on it but the question and *Let go to open it.* steps back.

## The margin

A note sits level with the thing it is about, like a note in the margin of a book. Scrolling keeps them level.

- Notes are at least 8 apart. When two want the same place, the later one moves down, and the one being worked on keeps its place.
- A small arrow crosses the edge of the paper towards a blank, as long as its note lies level with it: no further than half the height of the blank and 6 more. If another blank or box lies between it and the edge there is no arrow, which would point at that one, and a line of 2 in `#A23F2A` lies under the blank instead. What is blacked out has no arrow, because nothing is waiting.
- A thin line closes each note, as on ruled paper. The note being worked on has a light green ground and a green line.
- While going through, the note of the blank in hand is taller: its name, what stands there or would, and 10 under that a line with one deep regular button and one quiet word: *Use* and *Leave empty*, *Next* and *Use “Nora Ellis”*, or for a question *Next*, outlined until a box is ticked, and *Leave empty*. The line for the value is there before anything is typed, so nothing moves with the first letter. It has no cross, and the other notes have nothing to press meanwhile. In the blank, what is proposed stands at 40% of its ink, in its own font and place, so that it reads as a proposal and not as written. The wash of every other blank is at half its strength then, so that the one in hand stands out. It changes while the paper comes close, in the same 340 ms, and comes back on the way back.
- If more than one was kept, *2 kept* with a small arrow stands in the line of the name, soft, 12, in a target of 28. *Use* stays in its column. A long value, also of what is blacked out, takes a second line and is never made smaller.
- The head stays at the top: one line of serif that says how things stand. *Five left to fill*, *3 of 14*, *Only your signature is left*, *Ready to send*. One soft line under it says why, or what the keys do. Directly under that stands what to do next, as one wide deep button: *Go through 5 blanks*, *Sign*, *Send a copy*. If there is something else, it is a quiet word below. On the way there is no wide button before the line to sign, only the quiet words *Stop* and *Use all the rest*. *Stop* comes first because it is always there, so it never moves under the pointer. Signing is the button only once nothing else is left, because nobody signs a form that is still empty. There is never more than one filled button in the margin. A soft line under the button says what it leaves alone: *Landlord and Witness stay empty.* Where the button has no room for who signs, that line begins with it: *As Parent or guardian.* It and the line over the button take up to three lines for long names. A title that would have to be made much smaller, as with larger text, takes two lines. The notes begin under all of it.
- Beside *Ready to send* stands a tick, 18 wide, in `#28664E`, as somebody draws it who is done. It is drawn once, in 320 ms, when the last blank is done, and simply is there with Reduce Motion or when a finished form is opened.
- On a margin where nothing lies stands *Click beside a line to write a note. Only you see it.* in the soft words, until there is a first note.
- Several notes that are chosen have a circle of 14 in a target of 28 each, and the head says *Two blanks chosen*.
- With Fill in in hand a blank that nobody has to fill in, but has printed words, is lit at half the strength of the others. With Increase Contrast every lit blank has a line of 1 in `#2E7358` round it.
- While private details are looked for, the list of them takes the place of the notes. Its lines are 28 high: a kind with a box of 17 at the edge of the words above and its name in 12.5 semibold behind it, its details with their box under that name, in regular, and at the right in 12 how many places there are. 7 are over a kind. Those that begin off come after 12 more, in medium and with a small arrow behind the name, which turns when they are opened. A ticked box is deep green, corner 5, with a cream tick, or a dash if only a part is taken. The line in hand has the light green ground of a note that is worked on. At the foot stand what stays readable, with room for two lines all the time, and under it *Black out 6 details*, wide, with *Cancel* beside it as in the last look, because they come after the reading. Only if the words of the button are too long for that, *Cancel* stands under it. While the pages are read, a line of 4 under the title says how far it is, and after a third of a second every kind stands under it, soft, and dark with its number once there is one. If the margin is closed the kinds stand in the bar, with their numbers unless there are too many for the smallest window.
- On the page, what will be black is black at 36% with a line of 1.5 round it, and what stays as it is has a thin dashed line. The one that was gone to is green, in the same frame. What a drag with *Black out* goes over looks like that as well, exactly as large as the black will be, so that the words can be read until the hand lets go. A frame reaches up to 3 beyond the words, but never over the middle of the gap to the next word.
- *Numbers* and *Watermark* make the margin their panel in the same way. *Numbers* begins with three small pages of 88 high that have the number where it will stand, and a ring of 2 round the chosen one. Under them each line has its name in soft words at the left and what is chosen at the right, all as wide as the button at the foot: a list with the two small arrows, a field, or the three colours of the toolbar in their order. At rest there are only *Number*, *Where* and *Pages*, for a watermark its words, *Angle*, *Strength* and *Pages*, and the rest is under *More choices*. In one's own words a number is a pill of 18 with its name. The distance from the edge is a field in mm or in, as the Mac measures, with a minus and a plus of 28 beside it. At the foot *Add to 9 pages* and *Cancel*, and *Remove page numbers* under them once they are there. The pages show every change at once.
- *This page is crooked* is about a whole page. While that is scrolled its note stays 8 under the head, and goes with the foot of the page. The others go under it as they go under the head.
- Notes that are out of view are counted at the foot: *3 more below*.
- A quote in the margin lies on the highlighter in its own colour, at the same 40% as on the page, and ends after a whole word. What deletes a note is the bin, 14 in 28, and never a cross. While a note is written, *Done* and *Delete* stand under its field, and its words are where they will be when it is finished.
- What goes on under its end fades over 18, and a line of 28 says *More below* and goes there. The notes have their count instead.
- The small cross is the same everywhere: 14 in a target of 28, its middle 16 from the edge of the margin. A note that can have one keeps 30 free for it, so that it never lies on words and nothing moves when it comes.

## Controls

- **One of several, on green,** lies in a trough with the others: `#040C09` at 34%, corner 8, and 2 inside it the chosen one on the plate of the tool in hand, corner 6, with white words. So do the widths, the shapes, the stamps, words or areas, and the ways to look at the pages. **On or off** is a tick in sage before the name, and its place is there while it is off. What opens a list ends with the two small arrows.
- A colour has an edge of `#E2F0E4` at 50%, and the chosen one a ring and a tick. The kept signature lies in ink on a slip of paper of 104 by 30, and stamps are framed and rust, as they are on the page.
- Corners: 6 for small buttons, 8 for large ones, 10 for the tools, 16 for the margin, 18 for sheets. What lies around something else bends around it, so its corner is the one inside and the distance between them: a message 10 + 5 = 15, a card from the bar 8 + 8 = 16, and the signs on a page 6 + 2 = 8. Paper has square corners. Corners are continuous curves and not parts of a circle, and what follows them, borders, the light along the top, shadows and focus rings, follows the same curve.
- Nothing to press is smaller than 28 high, with at least 32 of space to hit.
- Hover lightens the ground a little. Press darkens it at once. Keyboard focus is a 2 pt sage ring, 3 away. On paper and on the margin the ring is `#2E7358`.
- Buttons say what happens: *Put back*, *Use*, *Save…*, *Save in “margin”*, *Leave page 4 out*. In the last look the two ways to save stand beside each other, the folder first and wider. Sending has a row of its own then. No icon without a name in its tooltip and for VoiceOver.

## Motion

Motion shows where something went, and nothing else moves.

| What | How |
| --- | --- |
| Press | 90 ms |
| Hover | 140 ms, and 120 ms on a tool |
| Another tool | nothing moves or fades, because it happens a hundred times a day |
| A note arriving or leaving | spring, 320 ms, no bounce |
| A page that is left out or put back | spring, 320 ms, tilting on the way |
| A page on the paper that is turned, or goes to another place | spring, 420 ms, the short way round |
| Pages from a file that was dropped between the previews | spring, 320 ms: they fade in and slide out of the gap to their places, and the strip closes round them |
| The pages or *Yours* opening and closing | the paper slides, 240 ms opening and 180 ms closing |
| Going to a blank | 380 ms, only if it is out of view |
| Coming close to a blank while going through, and back | a spring of 340 ms without a bounce, in a straight line. Further than a window and a half: the last 160, fading in over 140 ms |
| Another size, from the bar, the menus, the keys or a wheel | 240 ms, and the next step goes on from where the paper is. The notes go along all the way, level with their blanks |
| Two fingers that pinch, fingers with Command, and the number in the bar that is dragged | nothing moves by itself. In every picture of the screen the paper is where the hand was a moment before, 8 to 18 ms, and the place under the hand stays under it. The print is drawn again on the way, at the size that is seen, and is never faded while it moves. Notes go along at their full strength. Lines, the dots that a mark is held at and the shadow of the paper keep their size. When the hand lets go nothing is left to happen: print that is more than 4 % away from the size that is seen comes in 100 ms over what was there, and nothing else changes |
| The margin taking its other form, because the paper has grown up to it or gives it room again | 180 ms, under the hand that leads the size. It goes back 8 later than it came, so that it doesn't turn over again and again |
| The margin opens, and the paper goes aside for it | 240 ms, closing 180 ms |
| Last look | fades in and comes 8 from the paper, 240 ms |

Every movement can be interrupted and reversed from where it is. With Reduce Motion on, things fade in 120 ms instead of moving. Typing and drawing are never animated or delayed, and neither is scrolling with the fingers. A wheel and the keys go in steps, and the paper glides from one to the next in 240 ms.

## Words

Every thing has one name. `EveryWordTests` has the ones that were given up, and they don't come back. A document, a file and a folder stand in “ ”, without *.pdf*, and apostrophes are curly. In the head of the margin, on the sheets that ask and while two versions are compared one to ten are words, and everything from eleven on is digits. Messages that count pages or places, buttons, rows of values and counts have digits only. A number on a button says of what it is one. A heading that is a sentence or speaks to somebody ends with a full stop, *One last look.*, and the name of a thing has none, *Your details*.

Plain and short, in sentence case. Only the menu bar and the menus under the pointer are in title case, as everywhere on a Mac, so what stands in both is written in both ways. Say what happened and what to do next. No exclamation marks, no jargon, no *oops*.

- *This PDF is locked. Type its password to open it.*
- *This copy would replace the PDF you opened. Choose another name.*
- *Page 4 is too large for a copy with something blacked out. Leave it out, and the others can go.*
