import Foundation
import Testing

@testable import PrivateStore

struct DocumentTests {
  let folder: TemporaryFolder
  let keys = KeyInMemory()

  init() throws { folder = try TemporaryFolder() }

  @Test func storesNothingUntilSomethingIsDone() async throws {
    let store = try await PrivateStore.manual(folder, keys)
    _ = try await store.find(opened(folder.pdf("one")))
    let work = try await store.begin(opened(folder.pdf("one")), as: Work.self)
    #expect(work.restored == nil)
    try await work.close()
    #expect(try await store.documents().isEmpty)
    #expect(Inside(folder).names("records").isEmpty)
    // Someone who never saves anything never gets a key in their Keychain either.
    #expect(keys.load() == nil)
  }

  @Test func givesBackTheWork() async throws {
    let file = try folder.pdf("one")
    let store = try await PrivateStore.manual(folder, keys)
    let work = try await store.begin(opened(file), as: Work.self)
    work.update(Work(text: "first"))
    work.update(Work(text: "second", number: .infinity))
    try await work.flush()
    work.update(Work(text: "third", number: 0.1))
    try await work.close()

    let again = try await PrivateStore.manual(folder, keys)
    let resumed = try await again.resume(work.document, in: opened(file), as: Work.self)
    #expect(resumed.restored == Work(text: "third", number: 0.1))
    #expect(resumed.document == work.document)
  }

  @Test func listsTheLastUsedFirstWhateverTheClockSays() async throws {
    let days = Heard<Int>()
    let store = try await PrivateStore.manual(folder, keys) {
      // Every save happens a day before the one that came earlier.
      $0.now = {
        days.add(1)
        return Date(timeIntervalSinceReferenceDate: -86_400 * Double(days.all.count))
      }
    }
    let files = try (1...4).map { try folder.pdf("number \($0)", as: "\($0).pdf") }
    for file in files { try await store.keep("work", on: file) }
    #expect(try await store.documents().map(\.name) == ["4.pdf", "3.pdf", "2.pdf", "1.pdf"])
    _ = try await store.text(on: files[1])
    let again = try await PrivateStore.manual(folder, keys)
    #expect(try await again.documents().map(\.name) == ["2.pdf", "4.pdf", "3.pdf", "1.pdf"])
  }

  @Test func aDocumentIsOnlyOpenOnce() async throws {
    let file = try folder.pdf("one")
    let store = try await PrivateStore.manual(folder, keys)
    let id = try await store.keep("mine", on: file)
    let first = try await store.resume(id, in: opened(file), as: Work.self)
    let other = try await PrivateStore.manual(folder, keys)
    for store in [store, other] {
      await #expect(throws: StoreProblem.openElsewhere) {
        _ = try await store.resume(id, in: opened(file), as: Work.self)
      }
    }
    await #expect(throws: StoreProblem.openElsewhere) { try await other.forget(id) }
    try await first.close()
    #expect(try await other.text(on: file) == "mine")
  }

  @Test func aWindowThatGoesAwayStillSaves() async throws {
    let file = try folder.pdf("one")
    let store = try await PrivateStore.manual(folder, keys) { $0.saveDelay = .milliseconds(50) }
    var work: DocumentWork<Work>? = try await store.begin(opened(file), as: Work.self)
    work?.update(Work(text: "left behind"))
    work = nil
    // It lets go of the document once everything is saved.
    for _ in 0..<400 where !Inside(folder).names("claims").isEmpty { try await Task.sleep(for: .milliseconds(50)) }
    #expect(try await store.text(on: file) == "left behind")
  }

  // MARK: Attachments

  @Test func keepsFilesThatWereAdded() async throws {
    let file = try folder.pdf("one")
    let store = try await PrivateStore.manual(folder, keys)
    let work = try await store.begin(opened(file), as: Work.self)
    let large = Data((0..<3_000_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
    let first = try await work.attach(large, named: "added.pdf")
    let second = try await work.attach(Data(), named: "")
    work.update(Work(text: "with files", attachments: [first, second]))
    try await work.close()

    let again = try await PrivateStore.manual(folder, keys)
    let resumed = try await again.resume(work.document, in: opened(file), as: Work.self)
    #expect(resumed.restored?.attachments == [first, second])
    #expect(try await resumed.attachment(first) == Attachment(name: "added.pdf", contents: large))
    #expect(try await resumed.attachment(second) == Attachment(name: "", contents: Data()))
    #expect(try await resumed.attachments() == [first, second])
    await #expect(throws: StoreProblem.noSuchAttachment) { _ = try await resumed.attachment(AttachmentID()) }

    try await resumed.keepOnly([first])
    #expect(try await resumed.attachments() == [first])
    #expect(try Inside(folder).records(.attachment).count == 1)
  }

  @Test func refusesAnAttachmentThatIsTooLarge() async throws {
    let store = try await PrivateStore.manual(folder, keys)
    let work = try await store.begin(opened(folder.pdf("one")), as: Work.self)
    let tooLarge = Data(count: StoreLimits.attachmentBytes + 1)
    await #expect(throws: StoreProblem.tooLarge) { _ = try await work.attach(tooLarge, named: "x") }
    #expect(Inside(folder).names("incoming").isEmpty)
  }

  @Test func aCancelledAttachmentLeavesNothing() async throws {
    let store = try await PrivateStore.manual(folder, keys)
    let work = try await store.begin(opened(folder.pdf("one")), as: Work.self)
    let large = Data(count: 40_000_000)
    let task = Task {
      while !Task.isCancelled { await Task.yield() }
      return try await work.attach(large, named: "x")
    }
    task.cancel()
    await #expect(throws: CancellationError.self) { _ = try await task.value }
    #expect(Inside(folder).names("incoming").isEmpty)
    #expect(Inside(folder).names("records").isEmpty)
    #expect(try await work.attachments().isEmpty)
  }

  @Test func aCopyStartsWithTheSameWorkAndGoesItsOwnWay() async throws {
    let store = try await PrivateStore.manual(folder, keys)
    let original = try folder.pdf("form", as: "original.pdf")
    let work = try await store.begin(opened(original), as: Work.self)
    let added = try await work.attach(Data("added".utf8), named: "added.pdf")
    // Not saved yet, and still part of what is copied.
    work.update(Work(text: "filled in", attachments: [added]))

    let copy = try folder.pdf("form", as: "copy.pdf")
    let copied = try await store.begin(opened(copy), copying: work.document, as: Work.self)
    #expect(copied.document != work.document)
    #expect(copied.restored == Work(text: "filled in", attachments: [added]))
    copied.update(Work(text: "changed", attachments: [added]))
    try await copied.flush()
    try await work.close()
    try await store.forget(work.document)
    #expect(try await copied.attachment(added).contents == Data("added".utf8))
    try await copied.close()
    #expect(try await store.text(on: copy) == "changed")
    #expect(try await store.find(opened(original)).sameContents.map(\.id) == [copied.document])
  }

  /// The state was made for another file. If it counted before the app has made it fit this one, and the app was stopped
  /// in between, it would be shown as if it did.
  @Test(arguments: ["closed", "gone with its process"]) func aCopyIsNotThereBeforeItsFirstUpdate(_ how: String)
    async throws
  {
    let store = try await PrivateStore.manual(folder, keys)
    let original = try folder.pdf("version 1")
    let work = try await store.begin(opened(original), as: Work.self)
    let added = try await work.attach(Data("added".utf8), named: "added.pdf")
    work.update(Work(text: "mine", attachments: [added]))
    try await work.close()
    let changed = try folder.pdf("version 2", as: "new.pdf")
    let copy = try await store.begin(opened(changed), copying: work.document, as: Work.self)
    #expect(copy.restored?.text == "mine")
    #expect(try await copy.attachment(added).contents == Data("added".utf8))
    if how == "closed" { try await copy.close() } else { copy.abandon() }

    let again = try await PrivateStore.manual(folder, keys)
    #expect(try await again.find(opened(changed)).isEmpty)
    #expect(try await again.documents().map(\.id) == [work.document])
    #expect(try Inside(folder).records(.attachment).count == 1, "nor are its files left")
  }

  @Test func aCopyLeavesOutFilesThatAreLost() async throws {
    let store = try await PrivateStore.manual(folder, keys)
    let file = try folder.pdf("form")
    let work = try await store.begin(opened(file), as: Work.self)
    let kept = try await work.attach(Data("kept".utf8), named: "kept.pdf")
    let place = try #require(try Inside(folder).records(.attachment).first)
    let (damaged, deleted) = (
      try await work.attach(Data("damaged".utf8), named: "damaged.pdf"),
      try await work.attach(Data("deleted".utf8), named: "deleted.pdf")
    )
    work.update(Work(text: "mine", attachments: [kept, damaged, deleted]))
    try await work.close()
    let others = try Inside(folder).records(.attachment).filter { $0 != place }
    try others[0].change { $0[$0.count - 3] ^= 1 }
    try FileManager.default.removeItem(at: others[1])

    let again = try await PrivateStore.manual(folder, keys)
    let copy = try await again.begin(opened(folder.pdf("form", as: "copy.pdf")), copying: work.document, as: Work.self)
    #expect(copy.restored?.attachments.count == 3, "the app has to know what is missing")
    #expect(try await copy.attachments() == [kept])
    #expect(try await copy.attachment(kept) == Attachment(name: "kept.pdf", contents: Data("kept".utf8)))
    try await copy.close()
    #expect(try await again.text(on: file) == "mine")
  }

  // MARK: State

  struct Newer: Codable, Sendable {
    let text: Int
  }

  @Test func leavesWorkAloneThatItDoesNotUnderstand() async throws {
    let file = try folder.pdf("one")
    let store = try await PrivateStore.manual(folder, keys)
    let id = try await store.keep("mine", on: file)
    let before = try Inside(folder).snapshot()
    await #expect(throws: StoreProblem.notUnderstood) {
      _ = try await store.resume(id, in: opened(file), as: Newer.self)
    }
    #expect(try Inside(folder).snapshot() == before)
    #expect(try await store.text(on: file) == "mine")
  }

  struct Unencodable: Codable, Sendable {
    init() {}
    init(from decoder: any Decoder) throws {}
    func encode(to encoder: any Encoder) throws {
      throw EncodingError.invalidValue("secret", .init(codingPath: [], debugDescription: "secret"))
    }
  }

  @Test func keepsTheLastStateWhenTheNextIsTooLarge() async throws {
    let file = try folder.pdf("one")
    let store = try await PrivateStore.manual(folder, keys)
    let work = try await store.begin(opened(file), as: Data.self)
    work.update(Data("fits".utf8))
    try await work.flush()
    work.update(Data(count: StoreLimits.stateBytes + 1))
    await #expect(throws: StoreProblem.tooLarge) { try await work.flush() }
    work.update(Data("fits again".utf8))
    try await work.close()
    #expect(try await store.resume(work.document, in: opened(file), as: Data.self).restored == Data("fits again".utf8))
  }

  @Test func saysWhenSomethingCannotBeSaved() async throws {
    let heard = Heard<SaveStatus>()
    let store = try await PrivateStore.manual(folder, keys)
    let work = try await store.begin(opened(folder.pdf("one")), as: Unencodable.self) { heard.add($0) }
    work.update(Unencodable())
    await #expect(throws: StoreProblem.cannotBeEncoded) { try await work.flush() }
    #expect(heard.all == [.failed(.cannotBeEncoded)])
  }

  /// Infinity and "not a number" can be saved. A decimal that isn't one can be written and not read, and
  /// neither can very deep nesting. That has to come out while the work is still in the window.
  @Test func neverSavesWhatItCannotOpenAgain() async throws {
    struct Numbers: Codable, Sendable {
      var double: Double
      var decimal: Decimal
    }
    let file = try folder.pdf("one")
    let store = try await PrivateStore.manual(folder, keys)
    let work = try await store.begin(opened(file), as: Numbers.self)
    work.update(Numbers(double: .nan, decimal: 1))
    try await work.flush()
    work.update(Numbers(double: -.infinity, decimal: .nan))
    await #expect(throws: StoreProblem.cannotBeEncoded) { try await work.flush() }
    work.update(Numbers(double: -.infinity, decimal: 2))
    try await work.close()
    let resumed = try await store.resume(work.document, in: opened(file), as: Numbers.self)
    #expect(resumed.restored?.double == -.infinity && resumed.restored?.decimal == 2)
  }

  struct Nested: Codable, Sendable {
    var inner: [Nested] = []

    init(depth: Int) { for _ in 0..<depth { inner = [self] } }

    var depth: Int { (inner.first?.depth ?? -1) + 1 }
  }

  @Test func savesNestedStateOrSaysThatItCannot() async throws {
    let file = try folder.pdf("one")
    let store = try await PrivateStore.manual(folder, keys)
    let work = try await store.begin(opened(file), as: Nested.self)
    work.update(Nested(depth: 240))
    try await work.flush()
    work.update(Nested(depth: 600))
    await #expect(throws: StoreProblem.cannotBeEncoded) { try await work.flush() }
    work.update(Nested(depth: 250))
    try await work.close()
    #expect(try await store.resume(work.document, in: opened(file), as: Nested.self).restored?.depth == 250)
  }

  // MARK: Forgetting

  @Test func forgetsOneDocument() async throws {
    let store = try await PrivateStore.manual(folder, keys)
    let file = try folder.pdf("one", as: "one.pdf")
    let other = try folder.pdf("two", as: "two.pdf")
    try await store.keep("other", on: other)
    let work = try await store.begin(opened(file), as: Work.self)
    _ = try await work.attach(Data("x".utf8), named: "x")
    work.update(Work(text: "mine"))
    try await work.flush()
    let records = Inside(folder).names("records")
    #expect(records.count == 3)

    // While it is open and has something that isn't saved yet.
    work.update(Work(text: "more"))
    try await store.forget(work.document)
    #expect(Inside(folder).names("records").count == 1)
    work.update(Work(text: "even more"))
    await #expect(throws: StoreProblem.forgotten) { try await work.flush() }
    await #expect(throws: StoreProblem.forgotten) { _ = try await work.attach(Data(), named: "") }
    await #expect(throws: StoreProblem.noSuchDocument) { try await store.forget(work.document) }

    let again = try await PrivateStore.manual(folder, keys)
    #expect(try await again.find(opened(file)).isEmpty)
    #expect(try await again.text(on: other) == "other")
  }

  @Test func forgetsSeveralInOneStepOrNone() async throws {
    let store = try await PrivateStore.manual(folder, keys)
    let files = try (1...4).map { try folder.pdf("\($0)", as: "\($0).pdf") }
    var ids: [DocumentID] = []
    for file in files.prefix(3) { ids.append(try await store.keep("mine", on: file)) }
    let open = try await store.resume(ids[1], in: opened(files[1]), as: Work.self)

    // One of them is open in another copy of the app.
    let other = try await PrivateStore.manual(folder, keys)
    await #expect(throws: StoreProblem.openElsewhere) { try await other.forget(ids) }
    #expect(try await other.documents().count == 3)
    open.update(Work(text: "more"))
    try await open.flush()

    let never = try await store.begin(opened(files[3]), as: Work.self)
    try await store.forget([ids[0], ids[1], never.document])
    #expect(try await store.documents().map(\.id) == [ids[2]])
    #expect(Inside(folder).names("records").count == 1)
    for work in [open, never] {
      work.update(Work(text: "even more"))
      await #expect(throws: StoreProblem.forgotten) { try await work.flush() }
    }
    await #expect(throws: StoreProblem.noSuchDocument) { try await store.forget([ids[0], ids[1]]) }
  }

  @Test func forgetsADocumentThatWasNeverSaved() async throws {
    let store = try await PrivateStore.manual(folder, keys)
    let work = try await store.begin(opened(folder.pdf("one")), as: Work.self)
    work.update(Work(text: "mine"))
    try await store.forget(work.document)
    await #expect(throws: Never.self) { try await store.flush() }
    #expect(Inside(folder).names("records").isEmpty)
  }

  @Test func forgetsEverythingAndTheKey() async throws {
    let store = try await PrivateStore.manual(folder, keys)
    let file = try folder.pdf("one")
    try await store.changeDetails { $0.list = [Detail(.fullName, "Ada")] }
    try await store.changeSignatures { $0 = [Signature(strokes: [])] }
    let work = try await store.begin(opened(file), as: Work.self)
    work.update(Work(text: "mine"))
    try await work.flush()
    let old = keys.load()

    try await store.forgetEverything()
    #expect(keys.load() == nil)
    let left = try FileManager.default.subpathsOfDirectory(atPath: folder.store.path()).sorted()
    #expect(left == ["aside", "claims", "incoming", "lock", "records"])
    work.update(Work(text: "more"))
    await #expect(throws: StoreProblem.forgotten) { try await work.flush() }
    #expect(try await store.details() == Details())
    #expect(keys.load() == nil)

    // It can be used again, with a new key.
    try await store.keep("new", on: file)
    #expect(try await store.text(on: file) == "new")
    #expect(keys.load() != nil && keys.load() != old)
  }
}
