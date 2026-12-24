# PrivateStore

Everything the app remembers, encrypted on this Mac:

- the person's details, in kinds the app knows and kinds they name themselves
- their signatures, as strokes
- for each PDF, the state of the work on it and the files that were added to it

The PDFs themselves are never written to. There is no network code, no logging and no dependency.

| Document | What it says |
| --- | --- |
| [PROTECTION.md](PROTECTION.md) | What is protected and what isn't, where the key lives, what deleting can promise |
| [FORMAT.md](FORMAT.md) | What is on disk, how a save works, what happens when something breaks |
| [KEEPING.md](KEEPING.md) | How the app uses it: who holds what isn't safe yet, how a PDF is recognised, and how work gets to another version |
| [MEASUREMENTS.md](MEASUREMENTS.md) | How fast it is, and how to measure it again |

## Using it

```swift
let store = try await PrivateStore.open(
  at: .applicationSupportDirectory.appending(path: "Private"),
  keys: LoginKeychain(service: bundleIdentifier, label: appName),
  onReport: { report in /* something was damaged or missing: report.description */ })

// A PDF was opened. Away from the main thread, because this reads every byte.
let file = try OpenedFile(url: url, contents: data)

let match = try await store.find(file)
if match.same.count == 1 {
  let work = try await store.resume(match.same[0].id, in: file, as: MyState.self)
  show(work.restored)
}
// More than one: ask which. And there may be work in `match.sameContents` and `match.changed` to ask about.

let work = try await store.begin(file, as: MyState.self) { status in /* .saved or .failed(problem) */ }
work.update(state)                        // With every change, on the main thread. It never waits.
try await work.close()
```

`MyState` is any `Codable` and `Sendable` value. A file that was added to the document is kept with `work.attach` and read with `work.attachment`. `store.glance` reads a part of a state without opening the document, for a list that shows how each one stands.

### What each match allows

`Match` has three lists, each with the last one saved first. It is all that is known about a file, and what is in one doesn't hide the others.

| Match | It means | Then |
| --- | --- | --- |
| `same` | The same file with the same contents, also if it was renamed or moved on the same disk | `resume`. If there is more than one, ask which |
| `sameContents` | Files with the same contents that can't be proven to be the same one. It may be a copy, the same file on another disk or written again, or the same blank form for another person, and nothing can tell these apart | Ask, then `begin(copying:)` to leave the old work as it is, or `begin` |
| `changed` | The same file, or another one in its place, with other contents | Ask, then `begin(copying:)` to take the work over, or `begin` |

`resume` refuses a file with other contents, so work can't end up on the wrong one by mistake. It takes one with the same contents, for when someone has shown where a document has gone.

`begin(copying:)` saves nothing before the first `update`. The state it hands over may have to be made to fit the new file first, and until then it must not count.

The proof for `same` is the number that the file system gave the file. The place alone is not enough: a blank form that is downloaded again for the next person gets the same name in the same folder. Two consequences:

- A file that was replaced by an identical one, as some apps and sync services do, is asked about once.
- FAT and exFAT, which most memory sticks use, have no such numbers. Files on them are asked about every time.

A disk that was copied as a whole, block by block, has the same numbers as the first one, and can't be told apart from it.

## What the app has to do

- **Quitting.** Return `terminateLater` from `applicationShouldTerminate`, call `flush()`, then reply. If it throws, something isn't saved, so say so before quitting. While `SaveStatus` is `failed`, don't allow sudden termination.
- **A store that is deleted or replaced while the app runs.** The next call throws `storeReplaced`, once. What is open stays open and is saved to the store that is there from then on. Files that were added to it before are gone with the old store. Only forgetting ends an open document.
- **Reports.** Show what `onReport` gets. It is also told about work that can't be read right now, which `find` and `documents` then leave out. If one is about a document or an added file, hand over the state of every open document once more: its window may have the only copy that is left.
- **Work that may be older.** `Document.mayBeOlder` is true if the list of what was saved last was lost. Read it before `resume`, and say it when the document is opened.
- **Forgetting.** If it throws `partlyForgotten`, something was deleted and can't be saved or opened any more, so close it, and say that not all of it is gone. Any other problem means that nothing was deleted. `PrivateStore.forgetEverything(at:keys:)` is for a store that doesn't open. Offer `deleteSetAside` while `hasSetAside` is true, because nothing of that can be chosen in a list.
- **A lost key.** `open` throws `keyMissing` or `keyDoesNotFit` and touches nothing. Show the message. Open again with `ifKeyIsLost: .startAgain` only if the person agrees. It sets the old records aside.
- **An exchanged key.** A save throws `keyDoesNotFit` while another key is in the Keychain in the place of the store's own. Say so, and offer `putKeyBack`, which writes over the other one in one step. It is tried again by itself, and does nothing before that.
- **A refused key.** `keyRefused` means the person or macOS said no. Work without the store and offer to try again. An empty store opens without its key, and then the first save throws it. The Keychain isn't asked again before `askForKeyAgain`, because each time could put the same question on the screen.
- **A disk that can't be written to.** `close` throws as long as a change isn't safe, and the document stays open. `abandon` lets go of it without that change, once the person has agreed, also while it is being written: a save asks once more right before its record takes the place of the old one, and is dropped if the document was let go of by then. What was only opened closes without either.
- **State from a newer version.** Put a version number in the state and throw when decoding one that is too new. The record is then left alone.
- **Unused added files.** Call `keepOnly` right after opening, when no undo can need them any more, and otherwise only for files that the last saved state doesn't name.
- **Recent documents.** `documents()` has them, newest first. macOS keeps its own lists outside this store: the recent documents of `NSDocumentController` and the saved state of windows. Both hold file names in the clear, so the app has to leave them off or empty them when it forgets.
- **Opening a recent document again.** `locate()` uses a security-scoped bookmark if macOS gave one, and otherwise an ordinary one that a sandboxed app can't open the file with after it was quit. On macOS 26.4 it gives one to an app that only has the entitlement for files the person chose, and the file can be read again after quitting, renaming and moving: `Scripts/check-files.sh` shows it. Older versions of macOS haven't been tried. If one needs it, `com.apple.security.files.bookmarks.app-scope` is the entitlement to add, and without it a recent document has to be shown to the app again.

## Working on it

```sh
swift test --filter PrivateStore
TEST_LOGIN_KEYCHAIN=1 swift test --filter KeychainTests   # uses your login Keychain, and tidies up
Scripts/check-keychain.sh                                 # two sandboxed builds and one key
Scripts/check-files.sh                                    # a file that is opened again after quitting
swift run -c release store-check measure [folder]
```

`store-check` is a tool for developers. The tests also use it as the second process that they kill in the middle of a save. It must never be put in the app.

The tests kill that process at every step of a save, of adding a file and of forgetting, and at random moments. They also fill up a real (small) disk, take away permissions, damage records at random, put back older ones, and change every single byte of one.
