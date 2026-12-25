# 0015: *Find private* goes by reasons that add up

Since 24 December 2026.

## What was decided

*Find private* collects reasons and judges them afterwards. A title, a label, the form of a number, a list built of entries that are alike: each is worth 1, 2, 4 or 8, some speak against it, and 4 is enough. What is the same number or the same person in the whole document is one detail, and a detail that is found once is looked for on every page.

What it knows of words doesn't come from the Mac's spelling checker but from a list of first names of its own and from two old lists that are a part of macOS: `/usr/share/dict/words`, English words, and `propernames` beside it, some first names.

## Why

Patterns that each decided alone missed almost half of what is private on twenty invented papers: 220 of 479 places. Whoever trusts the list sends the rest unread, so missing something is worse than showing a word for nothing. A reason that is too weak alone, such as a first name, is enough together with another.

The spelling checker belongs to the main thread, is slow, and says something else on each version of macOS and in each language. The list says the same everywhere, any thread can ask it, and an app in the sandbox may read it.

## What else there was

- **A model that was trained for it.** It would have to be shipped or loaded, nobody could say why it found something, and there are no papers to train it with that may be shown.
- **Only the Mac's own ear for names.** It is one of the reasons, worth 2. Alone it misses most names in forms and tables, and hears others in every version of macOS.
- **More patterns.** Each of them helped on one paper and did harm on another.

## What follows

- Every detail can say why it was found, and on which page.
- Another country is a line in a table. English labels count everywhere, and those of other languages only on pages that aren't English.
- Weights are only 1, 2, 4 and 8, so that nobody turns them until the test papers fit. A source is left out now and then to see what it brings, and goes if that is nothing.
- The list of words is from 1934. A short one of words that are newer, or that a paper of today uses often, stands beside it in `OldWords`. If macOS drops the old one some day, nothing more is missed, but about three times as much is found for nothing. `WordListsTests` fails then.
- The list of first names is there for people. Until 24 December 2026 it had none that stands in one of the twenty papers, to keep the measurement honest, and whoever is called Olive, Rose or Daniel paid for that. 93 common names came in then. Of the papers 5 of 288 private places were missed before and 3 after, and 3 and 2 of 35 first names, with 16 found for nothing both times. On the 85 short texts nothing changed: 22 of 725 missed, 44 for nothing. So the papers show whether something gets worse, and papers that nobody who builds it has seen show how good it is.
- Names made of everyday words that stand alone, first names in no list and houses with only a name are still missed now and then. The app says that not everything is recognised.
