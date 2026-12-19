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
| [MEASUREMENTS.md](MEASUREMENTS.md) | How fast it is, and how to measure it again |

## Using it

```swift
let store = try await PrivateStore.open(
  at: .applicationSupportDirectory.appending(path: "Private"),
  keys: LoginKeychain(service: bundleIdentifier, label: appName),
  onReport: { report in /* something was damaged or missing: report.description */ })

// A PDF was opened. Away from the main thread, because this reads every byte.
let file = try OpenedFile(url: url, contents: data)

switch try await store.find(file) {
case .same(let document):
  let work = try await store.resume(document.id, in: file, as: MyState.self)
  show(work.restored)
case .several(let documents): break       // Ask which one. It was open in two windows.
case .sameContents(let documents): break  // Ask: go on with that work, start with a copy of it, or start empty.
case .changed(let document): break        // Ask. The old work may not fit any more.
case .none: break
}

let work = try await store.begin(file, as: MyState.self) { status in /* .saved or .failed(problem) */ }
work.update(state)                        // With every change, on the main thread. It never waits.
try await work.close()
```

`MyState` is any `Codable` and `Sendable` value. A file that was added to the document is kept with `work.attach` and read with `work.attachment`. `store.glance` reads a part of a state without opening the document, for a list that shows how each one stands.

### What each match allows

| Match | It means | Then |
| --- | --- | --- |
| `same` | The same file with the same contents, also if it was renamed or moved on the same disk | `resume` |
| `several` | The same, and there is more than one work on it, the last one saved first | Ask which one, then `resume` |
| `sameContents` | A file with the same contents that can't be proven to be the same one. It may be a copy, the same file on another disk or written again, or the same blank form for another person, and nothing can tell these apart | Ask, then `resume` to go on with that work, `begin(copying:)` to leave the old work as it is, or `begin` |
| `changed` | The same file, or another one in its place, with other contents | Ask, then `begin(copying:)` to take the work over, or `begin` |

`resume` refuses a file with other contents, so work can't end up on the wrong one by mistake.

The proof for `same` is the number that the file system gave the file. The place alone is not enough: a blank form that is downloaded again for the next person gets the same name in the same folder. Two consequences:

- A file that was replaced by an identical one, as some apps and sync services do, is asked about once.
- FAT and exFAT, which most memory sticks use, have no such numbers. Files on them are asked about every time.

A disk that was copied as a whole, block by block, has the same numbers as the first one, and can't be told apart from it.

## What the app has to do

- **Quitting.** Return `terminateLater` from `applicationShouldTerminate`, call `flush()`, then reply. If it throws, something isn't saved, so say so before quitting. While `SaveStatus` is `failed`, don't allow sudden termination.
- **A store that is deleted or replaced while the app runs.** The next call throws `storeReplaced`, once. What is open stays open and is saved to the store that is there from then on. Files that were added to it before are gone with the old store. Only forgetting ends an open document.
- **Reports.** Show what `onReport` gets. It is also told about work that can't be read right now, which `find` and `documents` then leave out.
- **A lost key.** `open` throws `keyMissing` or `keyDoesNotFit` and touches nothing. Show the message. Open again with `ifKeyIsLost: .startAgain` only if the person agrees. It sets the old records aside.
- **A refused key.** `keyRefused` means the person or macOS said no. Work without the store and offer to try again.
- **State from a newer version.** Put a version number in the state and throw when decoding one that is too new. The record is then left alone.
- **Unused added files.** Call `keepOnly` right after opening, when no undo can need them any more.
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
