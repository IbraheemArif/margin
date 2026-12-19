# Measurements

Run `swift run -c release store-check measure` to measure again, with a folder after it to try another disk. It takes about half a minute and cleans up after itself.

Measured on 18 December 2026 on a MacBook Pro with an M3 Pro and 18 GB of memory, with macOS 26.4.1. The first disk is the one inside the Mac and the second an SSD on PCI Express. Both were over 95% full. The numbers are medians unless the row says otherwise. The targets were set before the first run.

| What | Inside | Second disk | Target |
| --- | --- | --- | --- |
| Adding a file of 500 MB | 409 ms | 353 ms | 1,500 ms |
| Extra memory for that | 1 MB | 1 MB | 64 MB |
| Reading it back | 188 ms | 209 ms | 1,500 ms |
| Recognising a file of 10 MB | 4.1 ms | 4.3 ms | 20 ms |
| Recognising a file of 500 MB | 176 ms | 176 ms | 400 ms |
| `update`, on the caller's thread, slowest 1 in 100 | under 0.001 ms | under 0.001 ms | 0.1 ms |
| `update`, on the caller's thread, slowest of 20,000 | 0.004 ms | 0.004 ms | 1 ms |
| Saving a drawing of 4,000 points, until it is safe on disk | 11 ms | 9.5 ms | 30 ms |
| The same, the slowest of 50 | 15 ms | 41 ms | 90 ms |
| Saving a drawing of 100,000 points, until it is safe on disk | 175 ms | 180 ms | 250 ms |
| The same, the slowest of 10 | 193 ms | 219 ms | 750 ms |
| Opening the drawing of 100,000 points and closing it | 91 ms | 92 ms | 500 ms |
| Opening a store of 1,000 documents | 23 ms | 22 ms | 100 ms |
| Finding a file among 1,000, the first time | 32 ms | 34 ms | 100 ms |
| Finding a file among 1,000, after that | 3.1 ms | 3.1 ms | 10 ms |
| Saving a drawing of 4,000 points among 1,000 documents | 16 ms | 16 ms | 30 ms |
| Forgetting one of 1,000 documents | 13 ms | 11 ms | 50 ms |
| Forgetting everything | 53 ms | 60 ms | 500 ms |

## The one that missed before

In an earlier run on the second disk, adding a file of 500 MB took **3,074 ms**, twice the target. It has stayed under 500 ms in the runs since. Most likely the disk was slow to write 500 MB, being as full as it is. It was not looked into further. It happens away from the main thread, and other documents can be saved meanwhile.

## What safety costs

- Opening a store reads the first bytes of every record, to notice older ones. That is most of the 23 ms for 1,000 documents. Without it, it took 3.4 ms.
- Every state is read back before it is saved. For 100,000 points that is about half of the work.

## What the numbers mean

- "Safe on disk" is the time until `flush` returns: the state is encoded, encrypted, written and stored, and so is the list.
- A drawing of 4,000 points is about 20 strokes, and 100,000 points is there to show what a very heavy one does. Most of the time for the large one is turning it into bytes and back, not encryption or the disk.
- "Reading it back" comes from memory that macOS still had, not from the disk.
- "Extra memory" is on top of the 500 MB that the caller already holds.
- The key is kept in memory here. With the login Keychain, every save takes about 0.14 ms more, to look whether the key is still there.
- Other work was running on the Mac during these runs.
- Nothing was measured on a slower Mac, a hard disk or macOS 14.
