import CryptoKit
import Foundation
import Testing

@testable import PrivateStore

struct AutosaveTests {
  let folder: TemporaryFolder
  let keys = KeyInMemory()

  init() throws { folder = try TemporaryFolder() }

  /// Opens a store that counts its saves and can be told to fail or to take its time.
  private func store(
    delay: Duration, saves: Heard<Date>, failing: Guarded<StoreProblem?> = Guarded(nil), slow: UInt32 = 0
  ) async throws -> PrivateStore {
    try await PrivateStore.manual(folder, keys) {
      $0.saveDelay = delay
      $0.step = { kind, step in
        guard kind == .document, step == .created else { return }
        if let problem = failing.use({ $0 }) { throw problem }
        usleep(slow)
        saves.add(Date())
      }
    }
  }

  @Test func savesByItselfAndOnlyOnceForManyChanges() async throws {
    let saves = Heard<Date>()
    let store = try await store(delay: .milliseconds(300), saves: saves)
    let file = try folder.pdf("one")
    let work = try await store.begin(opened(file), as: Work.self)
    for number in 1...10_000 { work.update(Work(text: "x", number: Double(number))) }
    #expect(saves.all.isEmpty)
    for _ in 0..<100 where saves.all.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
    try await Task.sleep(for: .milliseconds(500))
    #expect(saves.all.count == 1)
    // Nothing was flushed or closed: this reads what the timer saved.
    let document = try #require(try await PrivateStore.manual(folder, keys).documents().first)
    #expect(document.id == work.document)
    try await work.close()
    #expect(saves.all.count == 1)
    let resumed = try await store.resume(work.document, in: opened(file), as: Work.self)
    #expect(resumed.restored?.number == 10_000)
    try await resumed.close()
  }

  /// Someone who never pauses must not be at risk for longer than the delay.
  ///
  /// The test says itself when a delay is over. With a clock it would be about the other tests: while they hold every
  /// thread, the changes come as late as the saves, and there is nothing to save.
  @Test(.timeLimit(.minutes(5))) func doesNotWaitForAPause() async throws {
    let (delays, asked) = AsyncStream.makeStream(of: CheckedContinuation<Void, Never>.self)
    let (saves, saved) = AsyncStream.makeStream(of: Void.self)
    let count = Guarded((delays: 0, saves: 0))
    let store = try await PrivateStore.manual(folder, keys) {
      $0.wait = { _ in
        count.use { $0.delays += 1 }
        await withCheckedContinuation { _ = asked.yield($0) }
      }
      $0.step = { kind, step in
        guard kind == .document, step == .created else { return }
        count.use { $0.saves += 1 }
        saved.yield()
      }
    }
    let work = try await store.begin(opened(folder.pdf("one")), as: Work.self)
    var (delay, save) = (delays.makeAsyncIterator(), saves.makeAsyncIterator())
    var number = 0.0
    func changeALot() {
      for _ in 0..<50 {
        number += 1
        work.update(Work(text: "x", number: number))
      }
    }
    for round in 1...5 {
      changeALot()
      let isOver = try #require(await delay.next())
      // These don't make it any longer, and nothing is saved before it is over.
      changeALot()
      #expect(count.use { $0 } == (round, round - 1))
      isOver.resume()
      await save.next()
    }
    #expect(count.use { $0 } == (5, 5))
    try await work.close()
  }

  @Test func alwaysEndsWithTheNewestState() async throws {
    let saves = Heard<Date>()
    let store = try await store(delay: .milliseconds(1), saves: saves, slow: 2_000)
    let file = try folder.pdf("one")
    let work = try await store.begin(opened(file), as: Work.self)
    // Saves, flushes and changes all at once, from several threads.
    try await withThrowingTaskGroup(of: Void.self) { group in
      for _ in 0..<4 { group.addTask { for _ in 0..<20 { try await work.flush() } } }
      for number in 1...2000 {
        work.update(Work(text: "x", number: Double(number)))
        if number.isMultiple(of: 100) { try await Task.sleep(for: .milliseconds(3)) }
      }
      try await group.waitForAll()
    }
    try await work.close()
    #expect(saves.all.count > 1)
    let resumed = try await store.resume(work.document, in: opened(file), as: Work.self)
    #expect(resumed.restored?.number == 2000)
    try await resumed.close()
  }

  @Test func whatWasFlushedIsOnDisk() async throws {
    let store = try await store(delay: .seconds(3600), saves: Heard())
    let file = try folder.pdf("one")
    let work = try await store.begin(opened(file), as: Work.self)
    for number in 1...20 {
      work.update(Work(text: "x", number: Double(number)))
      try await work.flush()
      // Read past the store, straight from the disk.
      let key = StoreKey(try #require(keys.load()))
      let path = Inside(folder).record(work.document.value.uuidString).path()
      let body = try RecordFile(path, key: key, format: .released).body()
      let saved = try JSONSerialization.jsonObject(with: body) as? [String: [String: Any]]
      #expect(saved?["state"]?["number"] as? Double == Double(number))
    }
  }

  @Test func flushesEveryDocumentAlsoWhenOneFails() async throws {
    let files = try (1...3).map { try folder.pdf("\($0)", as: "\($0).pdf") }
    let store = try await store(delay: .seconds(3600), saves: Heard())
    let good = try await store.begin(opened(files[0]), as: Work.self)
    let bad = try await store.begin(opened(files[1]), as: DocumentTests.Unencodable.self)
    let alsoGood = try await store.begin(opened(files[2]), as: Work.self)
    good.update(Work(text: "one"))
    bad.update(.init())
    alsoGood.update(Work(text: "three"))
    await #expect(throws: StoreProblem.cannotBeEncoded) { try await store.flush() }
    #expect(try await store.documents().count == 2)
    _ = bad
  }

  @Test func triesAgainAfterAFailureAndSaysWhenItIsFine() async throws {
    let failing = Guarded<StoreProblem?>(.diskFull)
    let heard = Heard<SaveStatus>()
    let store = try await store(delay: .milliseconds(20), saves: Heard(), failing: failing)
    let file = try folder.pdf("one")
    let work = try await store.begin(opened(file), as: Work.self) { heard.add($0) }
    work.update(Work(text: "kept"))
    for _ in 0..<100 where heard.all.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
    try await Task.sleep(for: .milliseconds(200))
    // It failed several times by now, and said so once.
    #expect(heard.all == [.failed(.diskFull)])
    await #expect(throws: StoreProblem.diskFull) { try await work.close() }
    failing.use { $0 = nil }
    for _ in 0..<200 where heard.all.count < 2 { try await Task.sleep(for: .milliseconds(20)) }
    #expect(heard.all == [.failed(.diskFull), .saved])
    try await work.close()
    #expect(try await store.text(on: file) == "kept")
  }

  /// Opening saves the same state again, so that its place is up to date. Nothing is lost if that can't be done, so nobody
  /// has to hear about it and the document doesn't stay locked.
  @Test(arguments: ["closed", "let go of"]) func looksAtADocumentOnAFullDisk(_ how: String) async throws {
    let failing = Guarded<StoreProblem?>(nil)
    let store = try await store(delay: .milliseconds(20), saves: Heard(), failing: failing)
    let file = try folder.pdf("one")
    let id = try await store.keep("mine", on: file)
    failing.use { $0 = .diskFull }
    var work: DocumentWork<Work>? = try await store.resume(id, in: opened(file), as: Work.self)
    try await Task.sleep(for: .milliseconds(100))
    if how == "closed" { try await work?.close() }
    work = nil
    try await Task.sleep(for: .milliseconds(200))
    let again = try await store.resume(id, in: opened(file), as: Work.self)
    #expect(again.restored?.text == "mine")
    try await store.flush()

    // A change is another matter.
    again.update(Work(text: "more"))
    await #expect(throws: StoreProblem.diskFull) { try await again.close() }
    await #expect(throws: StoreProblem.diskFull) { try await store.flush() }
    await #expect(throws: StoreProblem.openElsewhere) {
      _ = try await store.resume(id, in: opened(file), as: Work.self)
    }
    // Unless someone agrees to lose it.
    again.abandon()
    failing.use { $0 = nil }
    #expect(try await store.text(on: file) == "mine")
  }

  /// Stops a write right before the record takes its place, until it is told to go on.
  private final class Gate: Sendable {
    private let (arrived, open) = (DispatchSemaphore(value: 0), DispatchSemaphore(value: 0))
    private let isShut = Guarded<Kind?>(nil)

    /// The next record of this kind is stopped.
    func shut(for kind: Kind) { isShut.use { $0 = kind } }

    func pass(_ kind: Kind, _ step: WriteStep) {
      guard step == .synced, isShut.use({ $0 == kind }) else { return }
      isShut.use { $0 = nil }
      arrived.signal()
      open.wait()
    }

    func isReached() async {
      // Not on the threads that all tests share.
      await withCheckedContinuation { done in
        DispatchQueue.global().async { [arrived] in
          arrived.wait()
          done.resume()
        }
      }
    }

    func letThrough() { open.signal() }
  }

  /// Somebody agreed to lose the changes while they were being written.
  @Test(arguments: [true, false]) func abandoningStopsASaveThatIsUnderWay(isNew: Bool) async throws {
    let gate = Gate()
    let heard = Heard<SaveStatus>()
    let store = try await PrivateStore.manual(folder, keys) { $0.step = { gate.pass($0, $1) } }
    let file = try folder.pdf("one")
    let work: DocumentWork<Work>
    if isNew {
      work = try await store.begin(opened(file), as: Work.self) { heard.add($0) }
    } else {
      let id = try await store.keep("mine", on: file)
      work = try await store.resume(id, in: opened(file), as: Work.self) { heard.add($0) }
    }
    work.update(Work(text: "more"))
    gate.shut(for: .document)
    let saving = Task { try await work.flush() }
    await gate.isReached()
    work.abandon()
    gate.letThrough()
    await #expect(throws: StoreProblem.closed) { try await saving.value }
    #expect(try await store.text(on: file) == (isNew ? nil : "mine"))
    #expect(Inside(folder).names("incoming").isEmpty)
    // Nothing went wrong, so nothing is said.
    #expect(heard.all.isEmpty)
    // Also for a store that is opened afresh, and it can be saved again.
    let other = try await PrivateStore.manual(folder, keys)
    #expect(try await other.text(on: file) == (isNew ? nil : "mine"))
    try await other.keep("another", on: file)
  }

  @Test func abandoningStopsAFileThatIsBeingAdded() async throws {
    let gate = Gate()
    let store = try await PrivateStore.manual(folder, keys) { $0.step = { gate.pass($0, $1) } }
    let file = try folder.pdf("one")
    let id = try await store.keep("mine", on: file)
    let work = try await store.resume(id, in: opened(file), as: Work.self)
    try await work.flush()
    gate.shut(for: .attachment)
    let adding = Task { try await work.attach(Data("photo".utf8), named: "photo.jpg") }
    await gate.isReached()
    work.abandon()
    gate.letThrough()
    await #expect(throws: StoreProblem.closed) { try await adding.value }
    let again = try await store.resume(id, in: opened(file), as: Work.self)
    #expect(try await again.attachments().isEmpty)
    #expect(Inside(folder).names("incoming").isEmpty)
    try await again.close()
  }

  /// A window that closes, or just goes away, doesn't take a save with it.
  @Test(arguments: ["closed", "let go of"]) func closingLosesNoSaveThatIsUnderWay(_ how: String) async throws {
    let gate = Gate()
    let store = try await PrivateStore.manual(folder, keys) { $0.step = { gate.pass($0, $1) } }
    let file = try folder.pdf("one")
    let id = try await store.keep("mine", on: file)
    var work: DocumentWork<Work>? = try await store.resume(id, in: opened(file), as: Work.self)
    work?.update(Work(text: "more"))
    gate.shut(for: .document)
    // The store holds nothing of the window, so that it can really go.
    let saving = Task { try await store.flush() }
    await gate.isReached()
    let closing = how == "closed" ? Task { [work] in try await work?.close() } : nil
    work = nil
    gate.letThrough()
    try await saving.value
    try await closing?.value
    // Read past the open document, which may need a moment to let go.
    #expect(try await store.glance(at: id, as: Work.self).text == "more")
  }

  /// Once the store is another one, what was only opened isn't anywhere but here.
  @Test func savesWhatWasOnlyOpenedToAStoreThatIsNew() async throws {
    let failing = Guarded<StoreProblem?>(nil)
    let store = try await store(delay: .seconds(3600), saves: Heard(), failing: failing)
    let file = try folder.pdf("one")
    let id = try await store.keep("mine", on: file)
    let work = try await store.resume(id, in: opened(file), as: Work.self)
    try FileManager.default.removeItem(at: folder.store)
    await #expect(throws: StoreProblem.storeReplaced) { try await work.flush() }
    failing.use { $0 = .diskFull }
    await #expect(throws: StoreProblem.diskFull) { try await work.close() }
    failing.use { $0 = nil }
    try await work.close()
    #expect(try await store.text(on: file) == "mine")
  }

  /// macOS may put a question on the screen each time it is asked for the key.
  @Test func asksAKeychainThatSaidNoOnlyOnceMoreWhenSomeoneWantsIt() async throws {
    final class Refusing: KeyKeeper {
      let real = KeyInMemory()
      let state = Guarded((refuses: true, asked: 0))
      var asked: Int { state.use { $0.asked } }
      private func ask() throws {
        try state.use {
          $0.asked += 1
          if $0.refuses { throw StoreProblem.keyRefused }
        }
      }
      func load() throws -> SymmetricKey? {
        try ask()
        return real.load()
      }
      func create() throws -> SymmetricKey { real.create() }
      func delete() { real.delete() }
      func putBack(_ key: SymmetricKey) throws -> Bool { try real.putBack(key) }
    }
    let refusing = Refusing()
    let store = try await PrivateStore.manual(folder, refusing)
    let file = try folder.pdf("one")
    let work = try await store.begin(opened(file), as: Work.self)
    work.update(Work(text: "mine"))
    for _ in 0..<5 {
      await #expect(throws: StoreProblem.keyRefused) { try await work.flush() }
      await #expect(throws: StoreProblem.keyRefused) { try await store.changeDetails { $0.list = [] } }
    }
    #expect(refusing.asked == 1)
    await store.askForKeyAgain()
    await #expect(throws: StoreProblem.keyRefused) { try await work.flush() }
    #expect(refusing.asked == 2)
    refusing.state.use { $0.refuses = false }
    await store.askForKeyAgain()
    try await work.close()
    #expect(try await store.text(on: file) == "mine")
  }

  /// Knows how often it was written down.
  private struct Counted: Codable, Sendable {
    static let times = Guarded(0)
    var number = 0

    init(_ number: Int) { self.number = number }

    enum Key: CodingKey { case number }
    init(from decoder: any Decoder) throws {
      number = try decoder.container(keyedBy: Key.self).decode(Int.self, forKey: .number)
    }
    func encode(to encoder: any Encoder) throws {
      Self.times.use { $0 += 1 }
      var container = encoder.container(keyedBy: Key.self)
      try container.encode(number, forKey: .number)
    }
  }

  /// A save is held fast in the middle, and the changes go on. If they waited for it, they would never come back, and if
  /// they did any of its work, the state would have been written down more than once by then. No clock is needed for
  /// either, which would be about how busy the Mac is.
  @Test func neverMakesTheCallerWait() async throws {
    enum Save: Sendable { case held, free, freedBecauseNothingWentOn }
    let state = Guarded(Save.held)
    let mayGoOn = DispatchSemaphore(value: 0)
    let (saves, begins) = AsyncStream.makeStream(of: Void.self)
    let store = try await PrivateStore.manual(folder, keys) {
      $0.saveDelay = .milliseconds(1)
      $0.step = { kind, step in
        guard kind == .document, step == .created, state.use({ $0 }) == .held else { return }
        begins.yield()
        mayGoOn.wait()
      }
    }
    @Sendable func free(_ how: Save) {
      let wasHeld = state.use { state in
        defer { if state == .held { state = how } }
        return state == .held
      }
      if wasHeld { mayGoOn.signal() }
    }
    let file = try folder.pdf("one")
    let work = try await store.begin(opened(file), as: Counted.self)
    let before = Counted.times.use { $0 }
    work.update(Counted(0))
    var save = saves.makeAsyncIterator()
    await save.next()
    // So that a fault is a failure, and not a run that stands still.
    DispatchQueue.global().asyncAfter(deadline: .now() + 60) { free(.freedBecauseNothingWentOn) }
    for number in 1...300 { work.update(Counted(number)) }
    #expect(state.use { $0 } == .held, "the changes waited for the save")
    #expect(Counted.times.use { $0 } == before + 1, "a change was written down by whoever made it")
    free(.free)
    try await work.close()
    let again = try await store.resume(work.document, in: opened(file), as: Counted.self)
    #expect(again.restored?.number == 300, "and the last of them is kept")
    try await again.close()
  }
}
