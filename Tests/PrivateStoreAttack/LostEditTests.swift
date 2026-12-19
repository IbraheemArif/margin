import Foundation
import Testing

@testable import PrivateStore

/// Changes that are gone although something said they were kept.
struct LostEditTests {
  let place: Place
  init() throws { place = try Place() }

  /// One bit of the list changes while a document is open. Anything that looks at the store first, such
  /// as a window that shows the details, ends every open document. The flush at quitting then says that
  /// everything is on disk.
  @Test func flushDoesNotSayDoneWhenChangesWereDropped() async throws {
    let file = try place.pdf("one.pdf", "one")
    let store = try await place.open()
    let heard = Heard<SaveStatus>()
    let work = try await store.begin(opened(file), as: Work.self) { heard.add($0) }
    work.update(Work(text: "before"))
    try await work.flush()
    work.update(Work(text: "after"))
    try place.index.flipBit(at: 200)
    _ = try? await store.details()

    let isDone: Bool
    do {
      try await store.flush()
      isDone = true
    } catch {
      isDone = false
    }
    // The window is still open, so nobody else can open the document, and closing it would save again.
    let found = try await place.open().saved(work.document, file)
    #expect(found == "after" || !isDone, "flush returned, and \(found ?? "nothing") is on disk")
    #expect(!heard.all.contains(.failed(.forgotten)), "Nobody asked to forget it")
  }

  /// The app was updated while the old one still runs, and the new one saves something. The old one can't
  /// save any more. It has to say so when it quits.
  @Test func flushDoesNotSayDoneNextToANewerApp() async throws {
    let file = try place.pdf("one.pdf", "one")
    let store = try await place.open()
    let work = try await store.begin(opened(file), as: Work.self)
    work.update(Work(text: "before"))
    try await work.flush()
    work.update(Work(text: "after"))
    let same = Format.Upgrade(front: { $1 }, body: { $1 })
    let newer = try await place.open { $0.format = Format(current: 2, upgrades: [1: same]) }
    try await newer.changeDetails { $0.list = [Detail(.fullName, "Ada")] }
    _ = try? await store.details()

    await #expect(throws: StoreProblem.self) { try await store.flush() }
    #expect(try await newer.documents().count == 1)
    withExtendedLifetime(work) {}
  }

  /// A damaged list is made again from the records, so there is no reason to give up what is open.
  @Test func aDamagedListDoesNotEndOpenDocuments() async throws {
    let file = try place.pdf("one.pdf", "one")
    let store = try await place.open()
    let work = try await store.begin(opened(file), as: Work.self)
    work.update(Work(text: "before"))
    try await work.flush()
    try place.index.flipBit(at: 200)
    work.update(Work(text: "after"))
    // As an app would: try, and try again.
    for _ in 0..<3 where (try? await work.flush()) == nil {}
    #expect(try await place.open().saved(work.document, file) == "after")
  }

  /// The folder with the marks of open documents can't be written to, and the rest can.
  @Test func twoWindowsCannotOpenOneDocumentWhateverThePermissions() async throws {
    let file = try place.pdf("one.pdf", "one")
    let id = try await place.open().keep("start", on: file)
    #expect(chmod(place.store.appending(path: "claims").path(), 0o500) == 0)
    let first = try await place.open().resume(id, in: opened(file), as: Work.self)
    let second = try? await place.open().resume(id, in: opened(file), as: Work.self)
    #expect(second == nil, "The same document is open twice")
    guard let second else { return }
    first.update(Work(text: "first window"))
    second.update(Work(text: "second window"))
    let isFirstSaved = (try? await first.close()) != nil
    let isSecondSaved = (try? await second.close()) != nil
    #expect(!(isFirstSaved && isSecondSaved), "Both say they are saved, and only one is")
  }

  /// Another window deletes what was set aside, which takes away a document that is open here.
  @Test func deletingWhatWasSetAsideLeavesOpenDocumentsAlone() async throws {
    let file = try place.pdf("one.pdf", "one")
    let store = try await place.open()
    let work = try await store.begin(opened(file), as: Work.self)
    let added = try await work.attach(Data("pages".utf8), named: "added.pdf")
    work.update(Work(text: "before"))
    try await work.flush()
    try place.record(work.document).flipBit(at: 120)
    let other = try await place.open()
    _ = try await other.documents()
    try? await other.deleteSetAside()

    work.update(Work(text: "after"))
    await #expect(throws: Never.self) { try await work.flush() }
    await #expect(throws: Never.self) { _ = try await work.attachment(added) }
  }

  /// A change that comes in just after closing, such as the end of an animation.
  @Test func aLateChangeDoesNotStopTheWorkFromBeingCopied() async throws {
    let one = try place.pdf("one.pdf", "one")
    let store = try await place.open()
    let work = try await store.begin(opened(one), as: Work.self)
    work.update(Work(text: "mine"))
    try await work.close()
    work.update(Work(text: "late"))
    await #expect(throws: Never.self) {
      let copy = try await store.begin(opened(place.pdf("two.pdf", "two")), copying: work.document, as: Work.self)
      #expect(copy.restored?.text == "mine")
    }
    withExtendedLifetime(work) {}
  }

  /// The key is deleted in Keychain Access while the app is open.
  @Test func savingWithoutAKeyInTheKeychainIsNotCalledSaved() async throws {
    let file = try place.pdf("one.pdf", "one")
    let store = try await place.open()
    let work = try await store.begin(opened(file), as: Work.self)
    work.update(Work(text: "before"))
    try await work.flush()
    place.keys.delete()
    work.update(Work(text: "after"))
    let isSaved = (try? await work.close()) != nil
    let again = try? await place.open()
    let found = try await again?.shown(for: file)
    #expect(!isSaved || found == "after", "It was called saved and can never be opened again")
  }
}
