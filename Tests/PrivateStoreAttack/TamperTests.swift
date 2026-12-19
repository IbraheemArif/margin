import Foundation
import Testing

@testable import PrivateStore

/// Files in the store's folder that were changed, put back or added from the outside.
struct TamperTests {
  let place: Place
  let files = FileManager.default

  init() throws { place = try Place() }

  /// An empty file with the right name is all it takes. The key goes too, so a backup of the folder
  /// can't be opened any more either.
  @Test func anEmptyFileCannotMakeTheStoreForgetEverything() async throws {
    let file = try place.pdf("one.pdf", "one")
    try await place.open().keep("mine", on: file)
    try Data().write(to: place.store.appending(path: "forgetting"))

    let store = try? await place.open()
    #expect(place.keys.load() != nil, "The key was deleted")
    #expect(try await store?.shown(for: file) == "mine", "The work was deleted")
    #expect(!place.reports.all.isEmpty, "Nothing was reported")
  }

  /// Two files of an older copy, and not the whole folder, bring back an older version of one document.
  /// The other one is newer than the list, which shows that the list is old.
  @Test func anOlderListWithOneOlderRecordIsNoticed() async throws {
    let one = try place.pdf("one.pdf", "one")
    let two = try place.pdf("two.pdf", "two")
    let store = try await place.open()
    let first = try await store.begin(opened(one), as: Work.self)
    let second = try await store.begin(opened(two), as: Work.self)
    for work in [first, second] {
      work.update(Work(text: "old"))
      try await work.flush()
    }
    let oldList = try Data(contentsOf: place.index)
    let oldRecord = try Data(contentsOf: place.record(first.document))
    for _ in 0..<5 {
      for work in [first, second] {
        work.update(Work(text: "new"))
        try await work.flush()
      }
    }
    try await first.close()
    try await second.close()
    try oldList.write(to: place.index)
    try oldRecord.write(to: place.record(first.document))

    let again = try await place.open()
    #expect(try await again.shown(for: two) == "new")
    _ = try await again.shown(for: one)
    #expect(!place.reports.all.isEmpty, "One document went back to an older version and nothing was said")
  }

  /// The same with something that was forgotten.
  @Test func aForgottenDocumentCannotComeBackWithAnOlderList() async throws {
    let one = try place.pdf("one.pdf", "one")
    let two = try place.pdf("two.pdf", "two")
    let store = try await place.open()
    let secret = try await store.keep("forget me", on: one)
    let other = try await store.begin(opened(two), as: Work.self)
    other.update(Work(text: "old"))
    try await other.flush()
    let oldList = try Data(contentsOf: place.index)
    let oldRecord = try Data(contentsOf: place.record(secret))
    try await store.forget(secret)
    other.update(Work(text: "new"))
    try await other.close()
    try oldList.write(to: place.index)
    try oldRecord.write(to: place.record(secret))

    let again = try await place.open()
    #expect(try await again.shown(for: two) == "new")
    let found = try await again.shown(for: one)
    #expect(found == nil || !place.reports.all.isEmpty, "It is back, and nothing was said")
  }

  /// Only the list is older. The newest work is then called something that was removed.
  @Test func anOlderListAloneDoesNotTakeNewWorkAway() async throws {
    let one = try place.pdf("one.pdf", "one")
    let two = try place.pdf("two.pdf", "two")
    let store = try await place.open()
    try await store.keep("one", on: one)
    let oldList = try Data(contentsOf: place.index)
    try await store.keep("two", on: two)
    try oldList.write(to: place.index)

    let again = try await place.open()
    #expect(try await again.shown(for: two) == "two", "\(place.reports.all.map(\.description))")
  }

  /// The process ended after a record was replaced and before the list was. The next start has to bring
  /// the list up to date, or the version before can be put back unnoticed.
  @Test func anOlderRecordIsNoticedAfterACrash() async throws {
    let store = try await place.open()
    try await store.changeDetails { $0.list = [Detail(.fullName, "old")] }
    let record = place.record(UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2)))
    let old = try Data(contentsOf: record)
    let dying = try await place.open {
      $0.step = { kind, step in if kind == .ledger, step == .created { throw CancellationError() } }
    }
    try? await dying.changeDetails { $0.list = [Detail(.fullName, "new")] }

    #expect(try await place.open().details()[.fullName] == "new")
    try old.write(to: record)
    let found = try? await place.open().details()[.fullName]
    #expect(found != "old" || !place.reports.all.isEmpty, "Older details are back, and nothing was said")
  }

  /// The folder is thrown away and the key stays, as when someone empties it by hand. Details of the
  /// old store then count as newer ones of the new store.
  @Test func aRecordOfAnEarlierStoreIsNoticed() async throws {
    let record = place.record(UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2)))
    let first = try await place.open()
    for number in 0..<5 { try await first.changeDetails { $0.list = [Detail(.fullName, "earlier \(number)")] } }
    let earlier = try Data(contentsOf: record)
    try files.removeItem(at: place.store)
    try await place.open().changeDetails { $0.list = [Detail(.fullName, "now")] }
    try earlier.write(to: record)

    let found = try? await place.open().details()[.fullName]
    #expect(found == "now" || !place.reports.all.isEmpty, "Found \(found ?? "nothing"), and nothing was said")
  }

  /// Every record and the list are gone. The key is still there and shows that there was something.
  @Test func aStoreThatWasEmptiedIsNotTakenForANewOne() async throws {
    try await place.open().keep("mine", on: place.pdf("one.pdf", "one"))
    try files.removeItem(at: place.index)
    for name in place.names("records") { try files.removeItem(at: place.store.appending(path: "records/\(name)")) }
    let store = try? await place.open()
    #expect(store == nil || !place.reports.all.isEmpty, "It opens as a new store, and nothing was said")
  }

  /// A folder in the place of one record.
  @Test func aFolderInThePlaceOfARecordDoesNotStopForgetting() async throws {
    let store = try await place.open()
    let one = try await store.keep("one", on: place.pdf("one.pdf", "one"))
    try await store.keep("two", on: place.pdf("two.pdf", "two"))
    try files.removeItem(at: place.record(one))
    try files.createDirectory(at: place.record(one), withIntermediateDirectories: false)

    let again = try await place.open()
    _ = try await again.documents()
    await #expect(throws: Never.self) { try await again.deleteSetAside() }
    await #expect(throws: Never.self) { try await again.forgetEverything() }
    #expect(place.names("records").isEmpty)
    await #expect(throws: Never.self, "The store can't be opened any more") { _ = try await place.open() }
  }

  /// A folder next to the records, which isn't one of the store's own.
  @Test func anyFolderAmongTheRecordsDoesNotStopForgettingEverything() async throws {
    let store = try await place.open()
    try await store.keep("one", on: place.pdf("one.pdf", "one"))
    let stranger = place.store.appending(path: "records/untitled folder")
    try files.createDirectory(at: stranger, withIntermediateDirectories: false)
    await #expect(throws: Never.self) { try await store.forgetEverything() }
    await #expect(throws: Never.self, "The store can't be opened any more") {
      try await place.open().keep("new", on: place.pdf("two.pdf", "two"))
    }
  }

  /// One record that can't be read, by its permissions or because that part of the disk is broken.
  @Test func oneRecordThatCannotBeReadDoesNotHideTheOthers() async throws {
    let one = try place.pdf("one.pdf", "one")
    let two = try place.pdf("two.pdf", "two")
    let store = try await place.open()
    let first = try await store.keep("one", on: one)
    try await store.keep("two", on: two)
    #expect(chmod(place.record(first).path(), 0) == 0)

    let again = try await place.open()
    await #expect(throws: Never.self) { _ = try await again.documents() }
    await #expect(throws: Never.self) {
      let found = try await again.shown(for: two)
      #expect(found == "two")
    }
    await #expect(throws: Never.self) { _ = try await again.find(opened(place.pdf("new.pdf", "never seen before"))) }
  }

  /// Links, pipes and folders in every place where the store expects a file of its own.
  @Test(arguments: ["index", "lock", "forgetting"], ["link", "pipe", "folder"])
  func somethingElseInThePlaceOfAFile(_ name: String, _ what: String) async throws {
    let file = try place.pdf("one.pdf", "one")
    try await place.open().keep("mine", on: file)
    let target = try place.pdf("target", "not the store's")
    let path = place.store.appending(path: name)
    try? files.removeItem(at: path)
    switch what {
    case "link": try files.createSymbolicLink(at: path, withDestinationURL: target)
    case "pipe": #expect(mkfifo(path.path(), 0o600) == 0)
    default: try files.createDirectory(at: path, withIntermediateDirectories: false)
    }
    do {
      _ = try await place.open { $0.patience = .milliseconds(300) }.shown(for: file)
    } catch {
      // Saying why it can't be opened is fine, as long as nothing is lost by it.
      #expect(error is StoreProblem)
    }
    #expect(try Data(contentsOf: target) == Data("not the store's".utf8))
    try? files.removeItem(at: path)
    let store = try? await place.open()
    #expect(try await store?.shown(for: file) == "mine")
  }

  /// The list cut short at any length, and grown to far more than there is memory for.
  @Test func aListOfAnyLengthIsMadeAgain() async throws {
    let file = try place.pdf("one.pdf", "one")
    try await place.open().keep("mine", on: file)
    let size = try Data(contentsOf: place.index).count
    for length in Array(stride(from: 0, to: size, by: 7)) + [size + 1, 1 << 40] {
      #expect(truncate(place.index.path(), off_t(length)) == 0)
      let reported = place.reports.all.count
      #expect(try await place.open().documents().count == 1)
      #expect(place.reports.all.count == reported + 1)
    }
  }
}
