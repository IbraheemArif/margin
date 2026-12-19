import Foundation
import Testing

@testable import PrivateStore

/// What happens to a window with unsaved work when something happens to the store under it. It may only
/// ever lose that work because someone asked for it to be forgotten.
struct OpenWorkTests {
  let folder: TemporaryFolder
  let keys = KeyInMemory()
  let files = FileManager.default
  let inside: Inside
  let reports = Heard<Report>()
  let heard = Heard<SaveStatus>()

  init() throws {
    folder = try TemporaryFolder()
    inside = Inside(folder)
  }

  private func reopened() async throws -> PrivateStore {
    try await PrivateStore.manual(folder, keys, reports: reports)
  }

  private func begin(_ text: String, on file: URL, in store: PrivateStore) async throws -> DocumentWork<Work> {
    let work = try await store.begin(opened(file), as: Work.self) { [heard] in heard.add($0) }
    work.update(Work(text: text))
    try await work.flush()
    return work
  }

  /// One window makes the list again, and the other one, in another copy of the app, goes on as before.
  @Test(arguments: ["damaged", "deleted"]) func survivesAListThatIsMadeAgain(_ what: String) async throws {
    let one = try folder.pdf("one", as: "one.pdf")
    let two = try folder.pdf("two", as: "two.pdf")
    let first = try await reopened()
    let second = try await reopened()
    let mine = try await begin("one", on: one, in: first)
    let theirs = try await begin("two", on: two, in: second)
    for round in 0..<3 {
      if what == "damaged" { try inside.index.flip(200) } else { try files.removeItem(at: inside.index) }
      _ = try await first.details()
      #expect(reports.all.count == round + 1)
      for work in [theirs, mine] {
        work.update(Work(text: "round \(round)"))
        try await work.flush()
      }
      // One that began after that, too.
      let added = try await theirs.attach(Data("added".utf8), named: "added.pdf")
      #expect(try await theirs.attachment(added).contents == Data("added".utf8))
    }
    try await mine.close()
    try await theirs.close()
    #expect(heard.all.isEmpty)
    let store = try await reopened()
    #expect(try await store.text(on: one) == "round 2")
    #expect(try await store.text(on: two) == "round 2")
    #expect(reports.all.count == 3)
  }

  /// Its own record is gone as well, so the list that is made again doesn't have it.
  @Test func survivesLosingItsRecordAndTheList() async throws {
    let file = try folder.pdf("one")
    let store = try await reopened()
    try await store.changeDetails { $0.list = [Detail(.fullName, "Ada")] }
    let work = try await begin("before", on: file, in: store)
    try files.removeItem(at: inside.record(work.document.value.uuidString))
    try inside.index.flip(200)
    _ = try await store.details()
    work.update(Work(text: "after"))
    try await work.close()
    #expect(try await reopened().text(on: file) == "after")
  }

  /// Only the list is an older one. What was saved since is still there and shows it.
  @Test func survivesAnOlderList() async throws {
    let file = try folder.pdf("one")
    let store = try await reopened()
    let work = try await begin("before", on: file, in: store)
    let old = try Data(contentsOf: inside.index)
    for number in 0..<3 {
      work.update(Work(text: "\(number)"))
      try await work.flush()
    }
    try old.write(to: inside.index)
    work.update(Work(text: "after"))
    try await work.close()
    #expect(heard.all.isEmpty)
    #expect(reports.all == [Report(what: .index, why: .older, isSetAside: true)])
    #expect(try await reopened().text(on: file) == "after")
  }

  /// The whole folder is deleted or an older one is put back, while the app is running. That is said, and
  /// quitting right after it still saves what is open.
  @Test(arguments: ["deleted", "every file deleted", "older"]) func savesWhatIsOpenToTheStoreThatIsThere(_ what: String)
    async throws
  {
    let file = try folder.pdf("one")
    let other = try folder.pdf("two", as: "two.pdf")
    let store = try await reopened()
    try await store.keep("other", on: other)
    let backup = folder.url.appending(path: "backup")
    try files.copyItem(at: folder.store, to: backup)
    let work = try await begin("before", on: file, in: store)
    if what == "every file deleted" {
      for name in try inside.snapshot().keys { try files.removeItem(at: folder.store.appending(path: name)) }
      try files.removeItem(at: folder.store.appending(path: "lock"))
    } else {
      try files.removeItem(at: folder.store)
    }
    if what == "older" { try files.copyItem(at: backup, to: folder.store) }

    work.update(Work(text: "after"))
    try await store.flush()
    #expect(heard.all == [.failed(.storeReplaced), .saved])
    try await work.close()
    let again = try await reopened()
    #expect(try await again.text(on: file) == "after")
    #expect(try await again.text(on: other) == (what == "older" ? "other" : nil))
  }

  /// Added while the list was made again, which takes a moment for a large file.
  @Test func keepsAFileThatWasAddedWhileTheListWasMadeAgain() async throws {
    let file = try folder.pdf("one")
    let index = inside.index
    let store = try await PrivateStore.manual(folder, keys) {
      $0.step = { if $0 == .attachment, $1 == .halfWritten { try index.flip(200) } }
    }
    let work = try await begin("before", on: file, in: store)
    let added = try await work.attach(Data("added".utf8), named: "added.pdf")
    work.update(Work(text: "after", attachments: [added]))
    try await work.close()
    let resumed = try await reopened().resume(work.document, in: opened(file), as: Work.self)
    #expect(resumed.restored?.text == "after")
    #expect(try await resumed.attachment(added).contents == Data("added".utf8))
  }

  /// The app was updated while the old one is still open. The old one can't save and says so, every time.
  @Test func neverSaysDoneNextToANewerApp() async throws {
    let file = try folder.pdf("one")
    let store = try await reopened()
    let work = try await begin("before", on: file, in: store)
    work.update(Work(text: "after"))
    let same = Format.Upgrade(front: { $1 }, body: { $1 })
    let newer = try await PrivateStore.manual(folder, keys) { $0.format = Format(current: 2, upgrades: [1: same]) }
    try await newer.changeDetails { $0.list = [Detail(.fullName, "Ada")] }
    for _ in 0..<3 {
      await #expect(throws: StoreProblem.madeByNewerVersion) { try await store.flush() }
    }
    #expect(heard.all == [.failed(.storeReplaced), .failed(.madeByNewerVersion)])
    withExtendedLifetime(work) {}
  }

  /// Another copy of the app forgets everything and then starts a new store, with a new key. The old
  /// window must not bring back what was forgotten.
  @Test func staysForgottenWhenAnotherCopyStartsAgain() async throws {
    let file = try folder.pdf("one")
    let store = try await reopened()
    let work = try await begin("secret", on: file, in: store)
    work.update(Work(text: "more"))
    let other = try await reopened()
    try await other.forgetEverything()
    try await other.changeDetails { $0.list = [Detail(.fullName, "Ada")] }
    try await store.flush()
    #expect(heard.all == [.failed(.forgotten)])
    #expect(try await reopened().documents().isEmpty)
    withExtendedLifetime(work) {}
  }
}

extension URL {
  fileprivate func flip(_ place: Int) throws { try change { $0[place] ^= 1 } }
}
