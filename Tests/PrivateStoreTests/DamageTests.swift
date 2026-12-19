import CryptoKit
import Foundation
import Testing

@testable import PrivateStore

/// What happens to a store that something else has changed, broken or partly deleted.
struct DamageTests {
  let folder: TemporaryFolder
  let keys = KeyInMemory()
  let files = FileManager.default
  let inside: Inside
  let reports = Heard<Report>()

  init() throws {
    folder = try TemporaryFolder()
    inside = Inside(folder)
  }

  private func reopened() async throws -> PrivateStore {
    try await PrivateStore.manual(folder, keys, reports: reports)
  }

  private func asideContents() throws -> [Data] {
    try inside.names("aside").map { try Data(contentsOf: folder.store.appending(path: "aside/\($0)")) }
  }

  @Test func setsADamagedRecordAsideAndSaysSo() async throws {
    let file = try folder.pdf("one")
    let other = try folder.pdf("two", as: "two.pdf")
    let id = try await reopened().keep("mine", on: file)
    try await reopened().keep("other", on: other)
    let record = inside.record(id.value.uuidString)
    // In the state, so the document itself is still recognised.
    try record.change { $0[$0.count - 1] ^= 1 }
    let damaged = try Data(contentsOf: record)

    let store = try await reopened()
    #expect(try await store.find(opened(file)).same == id)
    let expected = Report(what: .document, why: .damaged, isSetAside: true)
    await #expect(throws: StoreProblem.unreadable(expected)) {
      _ = try await store.resume(id, in: opened(file), as: Work.self)
    }
    #expect(reports.all == [expected])
    #expect(try asideContents() == [damaged])
    #expect(try await store.setAside() == [expected])

    // From here on there is simply no work for it, and new work can't touch what was set aside.
    #expect(try await store.find(opened(file)).isNone)
    try await store.keep("new", on: file)
    #expect(try await store.text(on: file) == "new")
    #expect(try await store.text(on: other) == "other")
    #expect(try asideContents() == [damaged])
    #expect(reports.all.count == 1)
  }

  @Test func oneDamagedRecordDoesNotHideTheOthers() async throws {
    let store = try await reopened()
    var ids: [DocumentID] = []
    for number in 0..<5 { ids.append(try await store.keep("work", on: folder.pdf("\(number)", as: "\(number).pdf"))) }
    // In the part that says which document it is.
    try inside.record(ids[2].value.uuidString).change { $0[Header.byteCount + 3] ^= 1 }
    let found = try await reopened().documents()
    #expect(Set(found.map(\.id)) == Set(ids).subtracting([ids[2]]))
    #expect(reports.all == [Report(what: .document, why: .damaged, isSetAside: true)])
  }

  @Test func damagedDetailsAreReportedOnceAndNotWrittenOver() async throws {
    try await reopened().changeDetails { $0.list = [Detail(.fullName, "Ada")] }
    let record = try #require(try inside.records(.details).first)
    try record.change { $0[$0.count - 3] ^= 1 }
    let damaged = try Data(contentsOf: record)

    let store = try await reopened()
    let expected = StoreProblem.unreadable(Report(what: .details, why: .damaged, isSetAside: true))
    // A change is refused as well, because it would have started from nothing.
    await #expect(throws: expected) { try await store.changeDetails { $0.list.append(Detail(.email, "a@b.c")) } }
    #expect(try await store.details() == Details())
    try await store.changeDetails { $0.list = [Detail(.fullName, "Eve")] }
    #expect(try asideContents() == [damaged])
    #expect(reports.all.count == 1)
  }

  /// The window still has the work, so saving goes on. The damaged record may hold something else that
  /// matters, so it isn't simply replaced.
  @Test func savingDoesNotWriteOverDamage() async throws {
    let file = try folder.pdf("one")
    let store = try await reopened()
    let work = try await store.begin(opened(file), as: Work.self)
    work.update(Work(text: "before"))
    try await work.flush()
    let record = inside.record(work.document.value.uuidString)
    try record.change { $0[Header.byteCount + 3] ^= 1 }
    let damaged = try Data(contentsOf: record)

    work.update(Work(text: "after"))
    try await work.close()
    #expect(try asideContents() == [damaged])
    #expect(reports.all == [Report(what: .document, why: .damaged, isSetAside: true)])
    #expect(try await reopened().text(on: file) == "after")
  }

  @Test func savingDoesNotWriteOverSomethingThatCameBack() async throws {
    let store = try await reopened()
    try await store.changeDetails { $0.list = [Detail(.fullName, "Ada")] }
    let record = try #require(try inside.records(.details).first)
    let real = try Data(contentsOf: record)
    try record.change { $0[$0.count - 1] ^= 1 }
    await #expect(throws: StoreProblem.self) { _ = try await store.details() }
    try real.write(to: record)
    try await store.changeDetails { $0.list = [Detail(.fullName, "Eve")] }
    #expect(try asideContents().contains(real))
    #expect(reports.all.map(\.why) == [.damaged, .unexpected])
    #expect(try await store.details()[.fullName] == "Eve")
  }

  /// Both are real, and each is in the other's place.
  @Test func noticesSwappedRecords() async throws {
    let one = try folder.pdf("one", as: "one.pdf")
    let two = try folder.pdf("two", as: "two.pdf")
    let first = inside.record(try await reopened().keep("one", on: one).value.uuidString)
    let second = inside.record(try await reopened().keep("two", on: two).value.uuidString)
    let spare = folder.url.appending(path: "spare")
    try files.moveItem(at: first, to: spare)
    try files.moveItem(at: second, to: first)
    try files.moveItem(at: spare, to: second)

    let store = try await reopened()
    #expect(try await store.documents().isEmpty)
    #expect(reports.all == Array(repeating: Report(what: .document, why: .damaged, isSetAside: true), count: 2))
    #expect(inside.names("aside").count == 2)
  }

  @Test func noticesADocumentPutInThePlaceOfTheDetails() async throws {
    try await reopened().changeDetails { $0.list = [Detail(.fullName, "Ada")] }
    let id = try await reopened().keep("one", on: folder.pdf("one"))
    let details = try #require(try inside.records(.details).first)
    try Data(contentsOf: inside.record(id.value.uuidString)).write(to: details)
    let store = try await reopened()
    await #expect(throws: StoreProblem.unreadable(Report(what: .details, why: .damaged, isSetAside: true))) {
      _ = try await store.details()
    }
  }

  @Test func noticesAnOlderVersion() async throws {
    let file = try folder.pdf("one")
    let id = try await reopened().keep("first", on: file)
    let record = inside.record(id.value.uuidString)
    let old = try Data(contentsOf: record)
    let store = try await reopened()
    let work = try await store.resume(id, in: opened(file), as: Work.self)
    work.update(Work(text: "second"))
    try await work.close()
    try old.write(to: record)

    #expect(try await reopened().find(opened(file)).isNone)
    #expect(reports.all == [Report(what: .document, why: .older, isSetAside: true)])
    #expect(try asideContents() == [old])
  }

  @Test func noticesSomethingForgottenThatCameBack() async throws {
    let file = try folder.pdf("one")
    let store = try await reopened()
    let id = try await store.keep("mine", on: file)
    let record = inside.record(id.value.uuidString)
    let old = try Data(contentsOf: record)
    try await store.forget(id)
    #expect(!files.fileExists(atPath: record.path()))
    try old.write(to: record)

    #expect(try await reopened().find(opened(file)).isNone)
    #expect(reports.all == [Report(what: .document, why: .unexpected, isSetAside: true)])
  }

  @Test func noticesADeletedRecord() async throws {
    let file = try folder.pdf("one")
    let id = try await reopened().keep("mine", on: file)
    try files.removeItem(at: inside.record(id.value.uuidString))
    let store = try await reopened()
    #expect(reports.all == [Report(what: .document, why: .missing, isSetAside: false)])
    #expect(try await store.find(opened(file)).isNone)
    _ = try await reopened()
    #expect(reports.all.count == 1)
  }

  @Test func noticesADamagedAttachment() async throws {
    let file = try folder.pdf("one")
    let store = try await reopened()
    let work = try await store.begin(opened(file), as: Work.self)
    let id = try await work.attach(Data(count: 2_500_000), named: "x")
    try #require(try inside.records(.attachment).first).change { $0[2_000_000] ^= 1 }
    let expected = StoreProblem.unreadable(Report(what: .attachment, why: .damaged, isSetAside: true))
    await #expect(throws: expected) { _ = try await work.attachment(id) }
    await #expect(throws: StoreProblem.noSuchAttachment) { _ = try await work.attachment(id) }
    // Forgetting the document also deletes what was set aside of it.
    work.update(Work(text: "x"))
    try await work.close()
    #expect(inside.names("aside").count == 1)
    try await store.forget(work.document)
    #expect(inside.names("aside").isEmpty)
  }

  @Test func makesADamagedListAgain() async throws {
    let one = try folder.pdf("one", as: "one.pdf")
    let two = try folder.pdf("two", as: "two.pdf")
    let first = try await reopened()
    try await first.changeDetails { $0.list = [Detail(.fullName, "Ada")] }
    let work = try await first.begin(opened(one), as: Work.self)
    let added = try await work.attach(Data("added".utf8), named: "added.pdf")
    work.update(Work(text: "one", attachments: [added]))
    try await work.close()
    let damaged = try await first.keep("two", on: two)

    for change in 0..<3 {
      switch change {
      case 0: try inside.index.change { $0[$0.count / 2] ^= 1 }
      case 1: try files.removeItem(at: inside.index)
      default:
        try Data("rubbish".utf8).write(to: inside.index)
        try inside.record(damaged.value.uuidString).change { $0[Header.byteCount + 1] ^= 1 }
      }
      let store = try await reopened()
      let why: Report.Why = change == 1 ? .missing : .damaged
      #expect(reports.all.contains(Report(what: .index, why: why, isSetAside: change != 1)))
      #expect(try await store.details()[.fullName] == "Ada")
      #expect(try await store.documents().count == (change == 2 ? 1 : 2))
      let resumed = try await store.resume(work.document, in: opened(one), as: Work.self)
      #expect(resumed.restored?.text == "one")
      #expect(try await resumed.attachment(added).contents == Data("added".utf8))
      try await resumed.close()
    }
    #expect(reports.all.contains(Report(what: .document, why: .damaged, isSetAside: true)))
  }

  @Test func deletesWhatWasSetAsideWhenAsked() async throws {
    let file = try folder.pdf("one")
    let store = try await reopened()
    let work = try await store.begin(opened(file), as: Work.self)
    _ = try await work.attach(Data("x".utf8), named: "x")
    work.update(Work(text: "mine"))
    try await work.close()
    try inside.record(work.document.value.uuidString).change { $0[Header.byteCount + 1] ^= 1 }

    let again = try await reopened()
    #expect(try await again.documents().isEmpty)
    #expect(inside.names("records").count == 1)
    try await again.deleteSetAside()
    #expect(inside.names("aside").isEmpty)
    #expect(inside.names("records").isEmpty)
    #expect(try await again.setAside().isEmpty)
    _ = try await reopened()
    #expect(reports.all.count == 1)
  }

  @Test func ignoresFilesThatAreNotItsOwn() async throws {
    try await reopened().keep("mine", on: folder.pdf("one"))
    let stranger = inside.record("notes.txt")
    try Data("hello".utf8).write(to: stranger)
    #expect(try await reopened().documents().count == 1)
    #expect(try Data(contentsOf: stranger) == Data("hello".utf8))
    #expect(reports.all.isEmpty)
  }

  @Test func noticesThatTheStoreWasRemovedWhileInUse() async throws {
    let file = try folder.pdf("one")
    let store = try await reopened()
    let work = try await store.begin(opened(file), as: Work.self)
    work.update(Work(text: "mine"))
    try await work.flush()
    try files.removeItem(at: folder.store)
    work.update(Work(text: "more"))
    await #expect(throws: StoreProblem.storeReplaced) { try await work.flush() }
    #expect(try await store.documents().isEmpty)
    try await store.keep("new", on: file)
    #expect(try await store.text(on: file) == "new")
  }

  @Test func noticesThatAnOlderStoreWasPutBackWhileInUse() async throws {
    let file = try folder.pdf("one")
    let store = try await reopened()
    try await store.keep("first", on: file)
    let backup = folder.url.appending(path: "backup")
    try files.copyItem(at: folder.store, to: backup)
    try await store.changeDetails { $0.list = [Detail(.fullName, "Ada")] }
    try files.removeItem(at: folder.store)
    try files.copyItem(at: backup, to: folder.store)
    await #expect(throws: StoreProblem.storeReplaced) { _ = try await store.details() }
    // The one that was put back is a good store, so it is used from now on.
    #expect(try await store.details() == Details())
    #expect(try await store.text(on: file) == "first")
    #expect(reports.all.isEmpty)
  }

  /// Any mix of changed, cut, swapped, doubled and deleted files. Whatever it is, the store opens or
  /// says why not, and every record that was there is still there or set aside, byte for byte.
  @Test func survivesAnyMixOfDamage() async throws {
    let healthy = try await reopened()
    try await healthy.changeDetails { $0.list = [Detail(.fullName, "Ada")] }
    try await healthy.changeSignatures { $0 = [Signature(strokes: [[.init(x: 1, y: 2)]])] }
    for name in ["a", "b", "c"] {
      let work = try await healthy.begin(opened(folder.pdf(name, as: "\(name).pdf")), as: Work.self)
      _ = try await work.attach(Data(name.utf8), named: name)
      work.update(Work(text: name))
      try await work.close()
    }
    let backup = folder.url.appending(path: "backup")
    try files.copyItem(at: folder.store, to: backup)

    var random = SystemRandomNumberGenerator()
    var opens = 0
    for round in 0..<200 {
      try files.removeItem(at: folder.store)
      try files.copyItem(at: backup, to: folder.store)
      let all = inside.names("records").map(inside.record) + [inside.index]
      for _ in 0..<Int.random(in: 1...4, using: &random) {
        guard let file = all.randomElement(using: &random), let other = all.randomElement(using: &random),
          files.fileExists(atPath: file.path()), files.fileExists(atPath: other.path())
        else { continue }
        switch Int.random(in: 0..<5, using: &random) {
        case 0:
          try file.change { data in
            if let place = data.indices.randomElement(using: &random) {
              data[place] = .random(in: 0...255, using: &random)
            }
          }
        case 1: try file.change { $0 = $0.prefix(Int.random(in: 0...$0.count, using: &random)) }
        case 2: try files.removeItem(at: file)
        case 3: try Data(contentsOf: other).write(to: file)
        default: try Data(contentsOf: other).write(to: inside.record(UUID().uuidString))
        }
      }
      let before = try inside.snapshot().filter { $0.key.hasPrefix("records/") }.values

      do {
        let store = try await reopened()
        opens += 1
        _ = try? await store.details()
        _ = try? await store.signatures()
        for document in try await store.documents() {
          // Only what is really theirs is ever given back.
          let file = try opened(folder.url.appending(path: document.name))
          guard let work = try? await store.resume(document.id, in: file, as: Work.self) else { continue }
          #expect(work.restored.map { "\($0.text).pdf" } == document.name)
          for id in try await work.attachments() {
            guard let attachment = try? await work.attachment(id) else { continue }
            #expect(attachment == Attachment(name: attachment.name, contents: Data(attachment.name.utf8)))
            #expect("\(attachment.name).pdf" == document.name)
          }
          try await work.close()
        }
      } catch let problem as StoreProblem {
        #expect(problem == .keyDoesNotFit || problem == .madeByNewerVersion, "round \(round): \(problem)")
      }
      // Opening a document saves it again, so those records are newer now and are looked at above.
      let after = Set(try inside.snapshot().values)
      let resaved = Set(try inside.records(.document).map { try Data(contentsOf: $0) })
      for contents in before where !after.contains(contents) {
        #expect(contents.count > 10 && contents[10] == Kind.document.rawValue && !resaved.isEmpty, "round \(round)")
      }
    }
    #expect(opens > 150)
  }

  // MARK: What can't be read right now

  /// A list that is damaged at the same time must not make that worse.
  @Test func aRecordThatCannotBeReadIsLeftAloneAndFoundAgain() async throws {
    let one = try folder.pdf("one", as: "one.pdf")
    let two = try folder.pdf("two", as: "two.pdf")
    let first = try await reopened()
    let work = try await first.begin(opened(one), as: Work.self)
    let added = try await work.attach(Data("added".utf8), named: "added.pdf")
    work.update(Work(text: "one"))
    try await work.close()
    try await first.keep("two", on: two)
    try await first.changeDetails { $0.list = [Detail(.fullName, "Ada")] }
    let closed =
      try (inside.records(.details) + inside.records(.attachment)).map { $0.path() }
      + [inside.record(work.document.value.uuidString).path()]
    for path in closed { chmod(path, 0) }
    try inside.index.change { $0[$0.count / 2] ^= 1 }

    let store = try await reopened()
    #expect(try await store.documents().map(\.name) == ["two.pdf"])
    await #expect(throws: StoreProblem.diskFailed(EACCES)) { _ = try await store.details() }
    // Not written over either.
    await #expect(throws: StoreProblem.diskFailed(EACCES)) { try await store.changeDetails { $0.list = [] } }
    let unreachable = Report(what: .document, why: .unreachable, isSetAside: false)
    #expect(reports.all.filter { $0 == unreachable }.count == 3)

    for path in closed { chmod(path, 0o600) }
    let again = try await reopened()
    #expect(try await again.details()[.fullName] == "Ada")
    let resumed = try await again.resume(work.document, in: opened(one), as: Work.self)
    #expect(resumed.restored?.text == "one")
    #expect(try await resumed.attachment(added).contents == Data("added".utf8))
    #expect(reports.all.count == 4)
  }

  /// Saved by a newer version that then ended before it wrote the list.
  @Test func aRecordOfANewerVersionDoesNotHideTheOthers() async throws {
    let one = try folder.pdf("one", as: "one.pdf")
    let two = try folder.pdf("two", as: "two.pdf")
    let id = try await reopened().keep("one", on: one)
    try await reopened().keep("two", on: two)
    let same = Format.Upgrade(front: { $1 }, body: { $1 })
    let newer = try await PrivateStore.manual(folder, keys) {
      $0.format = Format(current: 2, upgrades: [1: same])
      $0.step = { kind, _ in if kind == .ledger { throw CancellationError() } }
    }
    let work = try await newer.resume(id, in: opened(one), as: Work.self)
    await #expect(throws: (any Error).self) { try await work.flush() }
    let before = try Data(contentsOf: inside.record(id.value.uuidString))
    #expect(before[9] == 2)

    let store = try await reopened()
    #expect(try await store.text(on: two) == "two")
    #expect(try await store.find(opened(one)).isNone)
    #expect(reports.all == [Report(what: .document, why: .newerVersion, isSetAside: false)])
    #expect(try Data(contentsOf: inside.record(id.value.uuidString)) == before)
    withExtendedLifetime(work) {}
  }

  // MARK: Saves that stop half way

  /// The disk is full at random moments, and the app ends at random moments. Whatever was called saved is
  /// there, at most one save ahead of it, and nothing is ever called damaged, older or removed.
  @Test func neverMistakesItsOwnSavesForSomethingElse() async throws {
    let isFailing = Guarded(0)
    let files = try (0..<3).map { try folder.pdf("\($0)", as: "\($0).pdf") }
    var promised = [0, 0, 0]
    var tried = [0, 0, 0]
    var failures = 0
    for round in 0..<60 {
      let store = try await PrivateStore.manual(folder, keys, reports: reports) {
        $0.step = { _, step in
          let isNow = isFailing.use { chance in chance > 0 && Int.random(in: 0..<chance) == 0 }
          if isNow { throw step == .renamed ? DiskError(code: EIO) : DiskError(code: ENOSPC) }
        }
      }
      for _ in 0..<6 {
        let number = Int.random(in: 0..<3)
        let file = files[number]
        isFailing.use { $0 = round.isMultiple(of: 3) ? 0 : 9 }
        do {
          let work: DocumentWork<Work>
          if case .same(let document) = try await store.find(opened(file)) {
            work = try await store.resume(document.id, in: opened(file), as: Work.self)
            let found = Int(work.restored?.number ?? 0)
            #expect(found >= promised[number] && found <= tried[number], "round \(round)")
          } else {
            #expect(promised[number] == 0, "round \(round)")
            work = try await store.begin(opened(file), as: Work.self)
          }
          tried[number] += 1
          let next = Double(tried[number])
          work.update(Work(text: "x", number: next))
          if Bool.random() { _ = try await work.attach(Data("added".utf8), named: "added") }
          try await work.flush()
          promised[number] = tried[number]
          try await store.changeDetails { $0.list = [Detail(.own, "\(next)")] }
        } catch {
          failures += 1
        }
        // The window goes away as if the app had ended, without another try to save.
        isFailing.use { $0 = 1 }
        for id in inside.names("claims") {
          unlink(folder.store.appending(path: "claims/\(id)").path())
        }
      }
    }
    #expect(failures > 20)
    #expect(promised.allSatisfy { $0 > 10 }, "\(promised)")
    #expect(reports.all.isEmpty, "\(reports.all)")
  }

  /// The record can be written and the list can't, twice in a row. The second try must not leave a record
  /// that the list on disk wouldn't recognise.
  @Test func twoSavesWithoutAListStillBelongToTheStore() async throws {
    let isFailing = Guarded(false)
    let store = try await PrivateStore.manual(folder, keys, reports: reports) {
      $0.step = { kind, _ in if kind == .ledger, isFailing.use({ $0 }) { throw DiskError(code: ENOSPC) } }
    }
    try await store.changeDetails { $0.list = [Detail(.fullName, "one")] }
    isFailing.use { $0 = true }
    for name in ["two", "three", "four"] {
      await #expect(throws: StoreProblem.diskFull) {
        try await store.changeDetails { $0.list = [Detail(.fullName, name)] }
      }
    }
    #expect(try await reopened().details()[.fullName] == "two")
    #expect(reports.all.isEmpty)
  }

  /// The app ended between the record and the list. Opening the store is enough to bring the list up to
  /// date, also if nobody looks at that record.
  @Test func openingIsEnoughToNoticeAnOlderRecordLater() async throws {
    try await reopened().changeDetails { $0.list = [Detail(.fullName, "old")] }
    let record = try #require(try inside.records(.details).first)
    let old = try Data(contentsOf: record)
    let dying = try await PrivateStore.manual(folder, keys) {
      $0.step = { kind, _ in if kind == .ledger { throw CancellationError() } }
    }
    await #expect(throws: CancellationError.self) {
      try await dying.changeDetails { $0.list = [Detail(.fullName, "new")] }
    }
    _ = try await reopened()
    try old.write(to: record)
    let expected = Report(what: .details, why: .older, isSetAside: true)
    await #expect(throws: StoreProblem.unreadable(expected)) { _ = try await reopened().details() }
  }

  // MARK: Records of another time

  /// A backup was put back and used, and then one record of the time after the backup turns up. It is
  /// real and its revision is higher than the one in the list.
  @Test func noticesARecordOfATimeThatWasUndone() async throws {
    let file = try folder.pdf("one")
    let store = try await reopened()
    try await store.changeDetails { $0.list = [Detail(.fullName, "kept")] }
    let backup = folder.url.appending(path: "backup")
    try files.copyItem(at: folder.store, to: backup)
    for _ in 0..<3 { try await store.changeDetails { $0.list = [Detail(.fullName, "undone")] } }
    let record = try #require(try inside.records(.details).first)
    let undone = try Data(contentsOf: record)
    try files.removeItem(at: folder.store)
    try files.copyItem(at: backup, to: folder.store)
    for _ in 0..<5 { try await reopened().keep("other", on: file) }
    #expect(reports.all.isEmpty)
    try undone.write(to: record)

    let expected = Report(what: .details, why: .unexpected, isSetAside: true)
    await #expect(throws: StoreProblem.unreadable(expected)) { _ = try await reopened().details() }
    #expect(reports.all == [expected])
  }

  @Test func noticesARecordOfAnEarlierStore() async throws {
    let first = try await reopened()
    for _ in 0..<5 { try await first.changeDetails { $0.list = [Detail(.fullName, "earlier")] } }
    let record = try #require(try inside.records(.details).first)
    let earlier = try Data(contentsOf: record)
    try await first.forgetEverything()
    // The key is gone with the store, and then comes back from a backup of the Keychain.
    let again = KeyInMemory(Data(repeating: 9, count: 32))
    for isOld in [true, false] {
      let store = try await PrivateStore.manual(folder, again, reports: reports)
      // More often than the next store, so that its revision is higher.
      for _ in 0..<(isOld ? 9 : 1) { try await store.changeDetails { $0.list = [Detail(.fullName, "store")] } }
      if isOld { try files.moveItem(at: folder.store, to: folder.url.appending(path: "old")) }
    }
    for (contents, why) in [
      (earlier, Report.Why.anotherKey),
      (try Data(contentsOf: folder.url.appending(path: "old/records/\(record.lastPathComponent)")), .unexpected),
    ] {
      let store = try await PrivateStore.manual(folder, again, reports: reports)
      try await store.changeDetails { $0.list = [Detail(.fullName, "now")] }
      try await store.changeSignatures { $0 = [] }
      try contents.write(to: record)
      let expected = Report(what: .details, why: why, isSetAside: true)
      await #expect(throws: StoreProblem.unreadable(expected)) { _ = try await store.details() }
      #expect(reports.all.last == expected)
    }
  }

  // MARK: Asking for everything to be forgotten

  /// Whatever has the name of the note and wasn't written by this store: nothing at all, rubbish, a
  /// record, the list, and a real note that belongs to another key.
  @Test(arguments: ["empty", "rubbish", "record", "list", "other note", "closed"])
  func onlyTheAppCanAskToForgetEverything(_ what: String) async throws {
    let file = try folder.pdf("one")
    let store = try await reopened()
    let id = try await store.keep("mine", on: file)
    let note = folder.store.appending(path: "forgetting")
    switch what {
    case "empty", "closed": try Data().write(to: note)
    case "rubbish": try Data(repeating: 7, count: 500).write(to: note)
    case "record": try files.copyItem(at: inside.record(id.value.uuidString), to: note)
    case "list": try files.copyItem(at: inside.index, to: note)
    default:
      let other = try TemporaryFolder()
      let dying = try await PrivateStore.manual(other, KeyInMemory()) {
        $0.step = { if $0 == .forgetting, $1 == .renamed { throw CancellationError() } }
      }
      try await dying.keep("other", on: file)
      await #expect(throws: CancellationError.self) { try await dying.forgetEverything() }
      try files.copyItem(at: other.store.appending(path: "forgetting"), to: note)
    }
    if what == "closed" { chmod(note.path(), 0) }

    // Both for a store that is in use and for one that is opened.
    let expected = Report(what: .request, why: .unexpected, isSetAside: true)
    let work = try await store.resume(id, in: opened(file), as: Work.self)
    work.update(Work(text: "more"))
    try await work.close()
    #expect(reports.all == [expected])
    #expect(!files.fileExists(atPath: note.path()))
    try Data().write(to: note)
    #expect(try await reopened().text(on: file) == "more")
    #expect(reports.all == [expected, expected])
    #expect(keys.load() != nil)
  }

  /// The key is lost for another reason, and then the name alone must not delete what it would open.
  @Test func anEmptyNoteDoesNotDeleteRecordsWhoseKeyIsLost() async throws {
    let file = try folder.pdf("one")
    try await reopened().keep("mine", on: file)
    try Data().write(to: folder.store.appending(path: "forgetting"))
    await #expect(throws: StoreProblem.keyMissing) { _ = try await PrivateStore.manual(folder, KeyInMemory()) }
    #expect(try await reopened().text(on: file) == "mine")
  }

  /// Folders that nobody may look into, locked files and links, in every place that is emptied.
  @Test func forgettingIsNotStoppedByWhatIsInTheWay() async throws {
    let file = try folder.pdf("one")
    let target = try folder.pdf("not the store's", as: "target.pdf")
    let store = try await reopened()
    let locked = try await store.keep("mine", on: file)
    for place in ["records", "aside", "incoming", "claims"] {
      let odd = folder.store.appending(path: "\(place)/\(UUID().uuidString)")
      try files.createDirectory(at: odd.appending(path: "in/side"), withIntermediateDirectories: true)
      try Data("x".utf8).write(to: odd.appending(path: "in/.hidden"))
      try files.createSymbolicLink(at: odd.appending(path: "in/link"), withDestinationURL: folder.url)
      chmod(odd.appending(path: "in").path(), 0)
      try files.createSymbolicLink(
        at: folder.store.appending(path: "\(place)/link.pdf"), withDestinationURL: target)
    }
    #expect(chflags(inside.record(locked.value.uuidString).path(), UInt32(UF_IMMUTABLE)) == 0)
    try await store.forget(locked)
    #expect(!files.fileExists(atPath: inside.record(locked.value.uuidString).path()))
    try await store.forgetEverything()
    for place in ["records", "aside", "incoming", "claims"] { #expect(inside.names(place).isEmpty) }
    #expect(try Data(contentsOf: target) == Data("not the store's".utf8))
    #expect(try await reopened().documents().isEmpty)
  }

  // MARK: Emptied stores

  /// A key is only made when something is saved, so a key without any folder shows that there was one.
  @Test(arguments: ["the folder", "every file", "the records and the list"])
  func saysOnceThatEverythingIsGone(_ what: String) async throws {
    let file = try folder.pdf("one")
    try await reopened().keep("mine", on: file)
    if what == "the folder" {
      try files.removeItem(at: folder.store)
    } else {
      for name in try inside.snapshot().keys { try files.removeItem(at: folder.store.appending(path: name)) }
      if what == "every file" { try files.removeItem(at: folder.store.appending(path: "lock")) }
    }
    let expected = Report(what: .everything, why: .missing, isSetAside: false)
    let store = try await reopened()
    #expect(reports.all == [expected])
    _ = try await reopened()
    #expect(reports.all == [expected])
    // The key is kept, so a backup of the folder can still be opened.
    #expect(keys.load() != nil)
    try await store.keep("new", on: file)
    #expect(try await reopened().text(on: file) == "new")
  }

  @Test func aStoreThatForgotEverythingOrStartedAgainIsNotCalledEmptied() async throws {
    let file = try folder.pdf("one")
    let store = try await reopened()
    try await store.keep("mine", on: file)
    try await store.forgetEverything()
    _ = try await reopened()
    try await store.keep("mine", on: file)
    keys.delete()
    _ = try await PrivateStore.manual(folder, keys, ifKeyIsLost: .startAgain, reports: reports)
    _ = try await reopened()
    #expect(reports.all.isEmpty)
  }

  // MARK: The key

  /// Deleted in Keychain Access while the app has it in memory.
  @Test func putsBackAKeyThatWasDeletedWhileItWasInUse() async throws {
    let file = try folder.pdf("one")
    let store = try await reopened()
    try await store.keep("before", on: file)
    let key = keys.load()
    keys.delete()
    try await store.changeDetails { $0.list = [Detail(.fullName, "Ada")] }
    #expect(keys.load() == key)
    #expect(reports.all == [Report(what: .key, why: .missing, isSetAside: false)])
    #expect(try await reopened().details()[.fullName] == "Ada")
    #expect(try await reopened().text(on: file) == "before")
  }

  /// The same with a place for the key that can't put it back.
  @Test func savesNothingWithoutAKeyThatCanBeFoundAgain() async throws {
    final class Simple: KeyKeeper {
      let real = KeyInMemory()
      func load() -> SymmetricKey? { real.load() }
      func create() -> SymmetricKey { real.create() }
      func delete() { real.delete() }
    }
    let keys = Simple()
    let file = try folder.pdf("one")
    let store = try await PrivateStore.manual(folder, keys)
    let work = try await store.begin(opened(file), as: Work.self)
    work.update(Work(text: "before"))
    try await work.flush()
    keys.delete()
    work.update(Work(text: "after"))
    await #expect(throws: StoreProblem.keyMissing) { try await work.flush() }
    await #expect(throws: StoreProblem.keyMissing) { try await store.flush() }
  }

  private struct Refusing: KeyKeeper {
    func load() throws -> SymmetricKey? { throw StoreProblem.keyRefused }
    func create() throws -> SymmetricKey { throw StoreProblem.keyRefused }
    func delete() throws { throw StoreProblem.keyRefused }
  }

  @Test func explainsALostKeyAndTouchesNothing() async throws {
    try await reopened().changeDetails { $0.list = [Detail(.fullName, "Ada")] }
    let file = try folder.pdf("one")
    try await reopened().keep("mine", on: file)
    let before = try inside.snapshot()

    let empty = KeyInMemory()
    await #expect(throws: StoreProblem.keyMissing) { _ = try await PrivateStore.manual(folder, empty) }
    #expect(empty.load() == nil)
    await #expect(throws: StoreProblem.keyDoesNotFit) {
      _ = try await PrivateStore.manual(folder, KeyInMemory(Data(repeating: 1, count: 32)))
    }
    await #expect(throws: StoreProblem.keyRefused) { _ = try await PrivateStore.manual(folder, Refusing()) }
    #expect(try inside.snapshot() == before)
    // With the right key back, everything is back.
    #expect(try await reopened().details()[.fullName] == "Ada")
    #expect(try await reopened().text(on: file) == "mine")
  }

  @Test(arguments: [false, true]) func startsAgainWhenToldTo(withAnotherKey: Bool) async throws {
    try await reopened().changeDetails { $0.list = [Detail(.fullName, "Ada")] }
    let file = try folder.pdf("one")
    try await reopened().keep("mine", on: file)
    let old = Set(try inside.snapshot().values)

    let keys = KeyInMemory(withAnotherKey ? Data(repeating: 1, count: 32) : nil)
    let store = try await PrivateStore.manual(folder, keys, ifKeyIsLost: .startAgain)
    #expect(try await store.details() == Details())
    #expect(try await store.documents().isEmpty)
    try await store.keep("new", on: file)
    #expect(try await store.text(on: file) == "new")
    #expect(Set(try asideContents()) == old)
    #expect(Set(try await store.setAside().map(\.what)) == [.details, .document, .index])
    #expect(try await PrivateStore.manual(folder, keys).text(on: file) == "new")
  }

  /// What is in the Keychain under the app's name isn't a key at all.
  @Test func startsAgainWhenTheKeyIsNotAKey() async throws {
    final class Broken: KeyKeeper {
      let real = KeyInMemory()
      let isBroken = Guarded(true)
      func load() throws -> SymmetricKey? {
        if isBroken.use({ $0 }) { throw StoreProblem.keyDoesNotFit }
        return real.load()
      }
      func create() throws -> SymmetricKey { real.create() }
      func delete() { isBroken.use { $0 = false } }
    }
    let file = try folder.pdf("one")
    try await reopened().keep("mine", on: file)
    let broken = Broken()
    await #expect(throws: StoreProblem.keyDoesNotFit) { _ = try await PrivateStore.manual(folder, broken) }
    let store = try await PrivateStore.manual(folder, broken, ifKeyIsLost: .startAgain)
    try await store.keep("new", on: file)
    #expect(try await store.text(on: file) == "new")
  }

  /// With a key that fits, the same words do nothing.
  @Test func doesNotStartAgainWithoutAReason() async throws {
    let file = try folder.pdf("one")
    try await reopened().keep("mine", on: file)
    let store = try await PrivateStore.manual(folder, keys, ifKeyIsLost: .startAgain)
    #expect(try await store.text(on: file) == "mine")
  }

  @Test func aKeyThatCannotBeDeletedIsReportedAndTriedAgain() async throws {
    final class Stubborn: KeyKeeper {
      let real = KeyInMemory()
      let refuses = Guarded(true)
      func load() -> SymmetricKey? { real.load() }
      func create() -> SymmetricKey { real.create() }
      func delete() throws {
        if refuses.use({ $0 }) { throw StoreProblem.keychainFailed(-1) }
        real.delete()
      }
    }
    let keys = Stubborn()
    let store = try await PrivateStore.manual(folder, keys)
    try await store.keep("mine", on: folder.pdf("one"))
    await #expect(throws: StoreProblem.keychainFailed(-1)) { try await store.forgetEverything() }
    #expect(inside.names("records").isEmpty)
    #expect(keys.load() != nil)
    keys.refuses.use { $0 = false }
    _ = try await PrivateStore.manual(folder, keys)
    #expect(keys.load() == nil)
  }
}
