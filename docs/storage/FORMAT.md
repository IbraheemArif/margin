# What is on disk

| Name | What it is |
| --- | --- |
| `records/` | One file for the details, one for the signatures, one for each document and one for each added file |
| `index` | The list of what should be there, at which revision |
| `aside/` | What couldn't be used, unchanged. The name says what it was and what was wrong |
| `incoming/` | Files that are being written. Leftovers are deleted when the store is opened |
| `claims/` | An empty, locked file for every document that is open |
| `lock` | Held while the list is read or changed. It is one byte long once something was saved, so that a store that was emptied isn't taken for a new one |
| `forgetting` | There while everything is being deleted, so that a crash can't stop it half way. It is sealed like a record, so a file that just has this name does nothing |

## A record

| Bytes | What |
| --- | --- |
| 0 to 7 | `PRIVSTOR` |
| 8 to 9 | Version of the format, now 1 |
| 10 | Kind: 1 list, 2 details, 3 signatures, 4 document, 5 added file, 6 the note that everything is to be forgotten |
| 11 | 0 |
| 12 to 15 | Length of the front |
| 16 to 31 | Number of the record |
| 32 to 39 | Revision |
| 40 to 47 | Length of the body |
| 48 to 51 | Which store it belongs to |
| 52 to 59 | Its ticket, a random number that the list has known since the version before |
| 60 to 63 | Random, new for every attempt to write it |
| 64 to 79 | Which key it was sealed with |
| 80 to 95 | Proof that bytes 0 to 79 are unchanged (HMAC-SHA256, the first 16 bytes) |
| then | The front, sealed |
| then | The body, sealed in pieces of 1 MiB |

Numbers are big-endian. Each sealed part is a 12-byte nonce, the data and a 16-byte tag. All 96 bytes above and the part's place in the file are authenticated with each part.

The **front** is what has to be read without the rest: for a document where its PDF is, its SHA-256 and its size, and for an added file its name and its document. A thousand documents can so be searched without opening any of the work.

The **body** of a document is the app's state as JSON. Infinity and "not a number" are written as text. Each state is read back before it is saved, because some values can be written and not read, and those must not count as saved.

## Tickets

The list has two random numbers for every record: the ticket of the version that is there, and the one that the next version will carry. A save uses the second one, and the list then gets a new one.

| The record's ticket is | It is |
| --- | --- |
| The current one | The last version |
| The next one | The last version, from a process that ended before it could write the list. The list is brought up to date, also just by opening the store |
| Another one, with a lower revision | An older version |
| Another one | From another store, or from a time that a backup has undone |

A revision alone can't tell the last two from a newer version. The key can outlive a store, and after a backup is put back the same numbers are used again.

The Keychain key seals nothing itself. HKDF-SHA256 makes one key for sealing, one for the proof in the header, and the 16 bytes that say which key it was.

## A save

1. Take the lock. Read the list.
2. For a record that is new, write it into the list first, as expected. A file that isn't in the list was therefore never just saved.
3. Check that the record about to be replaced is a real one. If it isn't, it is set aside first.
4. Write the new record in `incoming/` and have the drive put it in order before everything that follows (`F_BARRIERFSYNC`).
5. Rename it over the old one.
6. Write the list in the same way, and wait until the drive has really stored it (`F_FULLFSYNC`).

| The process ends during | Afterwards there is |
| --- | --- |
| 1 to 4 | The old state |
| 5 and 6 | The new state. Its revision is higher than the one in the list, which is fine. Lower is not |

The tests show this by killing the process at each of these moments. They can't cut the power, so for that there is only what Apple documents about the two sync calls.

Large added files are sealed without the lock, between steps 2 and 5, so other documents can be saved meanwhile.

Revisions count every write in the whole store. When the list has to be made again, they go on from the next multiple of 2³², so that no revision is used twice and other processes can tell. Nothing is ever ordered or decided by the clock. The date in a document's record is only there to be shown.

## When something is wrong

| What | What happens |
| --- | --- |
| A record is damaged, swapped, older than the list says, from another store, or not in the list | It is moved to `aside/` and reported once. The others go on working |
| A record is missing | It is reported once |
| A record can't be read, because of its permissions or a broken disk, or is from a newer version | It stays where it is and is reported once each time the app runs. The others go on working |
| The list is damaged or missing | It is made again from the records and reported. An older or forgotten record can't be noticed that one time. What is open stays open |
| Records are newer than the list | An older list was put back. The same happens as for a damaged one |
| The list and every record are gone | It is reported once, as long as there is a sign that there was something: the lock, or the key without its folder |
| Something else has the name `forgetting` | It is moved to `aside/` and reported. Nothing is deleted |
| The whole store is deleted or replaced while it is in use | `storeReplaced` is thrown once. What is open is saved to the store that is there then |
| The key is deleted while the app runs | It is put back with the next save and reported |
| The key is missing or another one | `open` throws. Nothing is touched |
| The list is from a newer version, or it has to be made again and one of the records is | It throws. Nothing is touched, and what is open stays open without being saved |
| The disk is full or the folder can't be written to | The save fails, the last state stays, and the change stays in memory and is tried again |
| The disk fails while the list is read, or the one thing that was asked for | It throws the code macOS gave. Nothing is moved, because it may be fine |
| `claims/` can't be written to and the rest can | The permissions are repaired. If that doesn't work, no document can be opened, because a second window on it couldn't be noticed |

Damage in a document's state or in an added file is found when it is opened, not before.

## Versions

Version 1 is the only one there is. It got its last form before anything was released: at first, states were property lists and lists had no tickets. Both can still be read. The rules for the next:

- Bytes 0 to 95 keep their meaning for good, so that an older app can tell "newer" from "damaged".
- Records from before there were tickets have random bytes in 48 to 63. Nothing is compared with those, only the revision, until the record is saved again.
- Add an `Upgrade` from the last version to `Format`. Old records are upgraded in memory when they are read and written in the new version when they are next saved. Nothing is converted all at once.
- The first save by a newer app makes the store unreadable for older ones. They say so and change nothing.
- Never change `version-1` and `version-1-with-tickets` in `Tests/PrivateStoreTests/Fixtures`. They are stores that version 1 wrote in its first and its last form, with a made-up key and made-up contents, and every later version has to open them. Add a folder for each new version.
