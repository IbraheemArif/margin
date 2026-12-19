import Foundation
import Testing

@testable import PrivateStore

/// Two processes on one store, and processes that end at the worst moment. These use the real thing:
/// a second process that is killed with SIGKILL, which it can't prepare for.
struct ProcessTests {
  let folder: TemporaryFolder
  let file: URL
  let reports = Heard<Report>()

  init() throws {
    folder = try TemporaryFolder()
    file = try folder.pdf("one")
  }

  private struct Check: Codable, Equatable, Sendable {
    var number: Int
    var filler = Data()
  }

  private func reopened() async throws -> PrivateStore {
    try await PrivateStore.manual(folder, Tool.keys, reports: reports)
  }

  private func tool(_ command: String, _ rest: String...) throws -> Tool {
    let arguments = [command, folder.store.path(), Tool.keyText] + rest
    return try Tool(all: arguments)
  }

  private func number(in store: PrivateStore) async throws -> Int? {
    guard let document = try await store.find(opened(file)).same.first else { return nil }
    let work = try await store.resume(document.id, in: opened(file), as: Check.self)
    try await work.close()
    return work.restored?.number
  }

  // MARK: Killed at one exact moment

  static let moments = [Kind.document, .ledger].flatMap { kind in
    WriteStep.allCases.flatMap { step in (0...1).map { (kind, step, $0) } }
  }

  /// Saves the number 1 and then dies while saving 2, at every step of writing the record and the
  /// list. What is there afterwards has to be whole, and either the old state or the new one.
  @Test(arguments: moments) func isWholeAfterDyingInASave(_ kind: Kind, _ step: WriteStep, skip: Int) async throws {
    let first = try await reopened()
    let work = try await first.begin(opened(file), as: Check.self)
    work.update(Check(number: 1))
    try await work.close()

    // Saving an existing document writes the record once and the list once.
    let tool = try tool("die-at", file.path(), "save:\(kind)", step.rawValue, "\(skip)")
    let said = await tool.finish()
    #expect(tool.wasKilled == (skip == 0))
    #expect(said.isEmpty == (skip == 0))

    let store = try await reopened()
    let found = try await number(in: store)
    let isReplaced = skip == 1 || kind == .ledger || step == .renamed
    #expect(found == (isReplaced ? 2 : 1))
    try expectNothingLeftBehind(aside: 0)
  }

  static let firstMoments = [Kind.document, .ledger].flatMap { kind in
    WriteStep.allCases.flatMap { step in (0...(kind == .ledger ? 2 : 0)).map { (kind, step, $0) } }
  }

  /// The same for a document that was never saved, in a folder that was never used.
  @Test(arguments: firstMoments) func isWholeAfterDyingInTheFirstSave(
    _ kind: Kind, _ step: WriteStep, skip: Int
  ) async throws {
    await (try tool("die-at", file.path(), "save:\(kind)", step.rawValue, "\(skip)")).finish()
    let store = try await reopened()
    let found = try await number(in: store)
    #expect(found == nil || found == 1)
    try expectNothingLeftBehind(aside: 0)
    if found == nil { #expect(try await store.documents().isEmpty) }
    // And it can be used as if nothing had happened.
    try await store.keep("after", on: folder.pdf("two", as: "two.pdf"))
  }

  static let attachmentMoments = [Kind.attachment, .ledger].flatMap { kind in
    WriteStep.allCases.flatMap { step in (0...(kind == .ledger ? 1 : 0)).map { (kind, step, $0) } }
  }

  @Test(arguments: attachmentMoments) func isWholeAfterDyingWhileAFileIsAdded(
    _ kind: Kind, _ step: WriteStep, skip: Int
  ) async throws {
    let first = try await reopened()
    let work = try await first.begin(opened(file), as: Check.self)
    work.update(Check(number: 1))
    try await work.close()
    let tool = try tool("die-at", file.path(), "attach:\(kind)", step.rawValue, "\(skip)")
    await tool.finish()
    #expect(tool.wasKilled)

    let store = try await reopened()
    let resumed = try await store.resume(work.document, in: opened(file), as: Check.self)
    #expect(resumed.restored?.number == 1)
    // It is all there or not there.
    for id in try await resumed.attachments() {
      #expect(try await resumed.attachment(id).contents == Data(repeating: 1, count: 3_000_000))
    }
    let found = try await resumed.attachments().count
    #expect(try Inside(folder).records(.attachment).count == found)
    try await resumed.close()
    try expectNothingLeftBehind(aside: 0)
  }

  static let forgetMoments = WriteStep.allCases.flatMap { step in (0...1).map { (step, $0) } }

  /// Forgetting writes the list twice. Dying after the first time has to end in the document being
  /// gone, and never in half of it being left.
  @Test(arguments: forgetMoments) func finishesForgettingAfterDying(_ step: WriteStep, skip: Int) async throws {
    let first = try await reopened()
    let work = try await first.begin(opened(file), as: Check.self)
    _ = try await work.attach(Data("x".utf8), named: "x")
    work.update(Check(number: 1))
    try await work.close()
    let tool = try tool("die-at", file.path(), "forget:ledger", step.rawValue, "\(skip)")
    await tool.finish()
    #expect(tool.wasKilled)

    let store = try await reopened()
    let isForgotten = skip == 1 || step == .renamed
    #expect(try await number(in: store) == (isForgotten ? nil : 1))
    #expect(Inside(folder).names("records").count == (isForgotten ? 0 : 2))
    try expectNothingLeftBehind(aside: 0)
  }

  /// Once the note is written, everything goes, however often the app is stopped on the way.
  @Test(arguments: WriteStep.allCases, [true, false])
  func finishesForgettingEverythingAfterDying(_ step: WriteStep, isKeyLeft: Bool) async throws {
    let first = try await reopened()
    try await first.keep("mine", on: file)
    let tool = try tool("die-at", file.path(), "forget-everything:forgetting", step.rawValue, "0")
    await tool.finish()
    #expect(tool.wasKilled)

    // The key is deleted first, so there are two ways to be found.
    let keys = isKeyLeft ? Tool.keys : KeyInMemory()
    if step == .renamed {
      let store = try await PrivateStore.manual(folder, keys, reports: reports)
      #expect(try await store.documents().isEmpty)
      #expect(keys.load() == nil)
      #expect(try Inside(folder).snapshot().isEmpty)
      // Without the key nothing proves that the note is from the app.
      #expect(reports.all == (isKeyLeft ? [] : [Report(what: .everything, why: .asked, isSetAside: false)]))
      reports.forget()
    } else if isKeyLeft {
      #expect(try await reopened().text(on: file) == "mine")
    }
    #expect(reports.all.isEmpty)
  }

  private func expectNothingLeftBehind(aside: Int, _ location: SourceLocation = #_sourceLocation) throws {
    #expect(Inside(folder).names("incoming").isEmpty, sourceLocation: location)
    #expect(Inside(folder).names("claims").isEmpty, sourceLocation: location)
    #expect(Inside(folder).names("aside").count == aside, sourceLocation: location)
    #expect(reports.all.isEmpty, sourceLocation: location)
  }

  // MARK: Killed at any moment

  /// What was reported as saved has to be there after the process is killed, whenever that is.
  @Test func losesNothingThatWasSaved() async throws {
    var last = 0
    for round in 0..<12 {
      let tool = try tool("save-loop", file.path(), "200000")
      // Not evenly, so that the moments differ.
      try await Task.sleep(for: .milliseconds(120 + round * 17))
      tool.kill()
      let said = await tool.finish().split(separator: "\n").compactMap { Int($0) }
      let promised = said.last ?? last
      let store = try await reopened()
      let found = try await number(in: store) ?? 0
      #expect(found >= promised, "round \(round)")
      // At most the one save it was busy with.
      #expect(found <= promised + 1, "round \(round)")
      #expect(reports.all.isEmpty)
      last = found
    }
    #expect(last > 12)
  }

  // MARK: At the same time

  @Test func twoProcessesNeverLoseEachOthersChanges() async throws {
    let tools = try ["a", "b", "c"].map { try tool("add-details", $0, "40") }
    for tool in tools {
      await tool.finish()
      #expect(tool.process.terminationStatus == 0)
    }
    let details = try await reopened().details().list
    for name in ["a", "b", "c"] {
      #expect(details.filter { $0.label == name }.map(\.value) == (0..<40).map(String.init))
    }
    #expect(details.count == 120)
    #expect(reports.all.isEmpty)
  }

  @Test func anotherProcessKeepsADocumentToItselfUntilItEnds() async throws {
    let tool = try tool("hold", file.path())
    defer { tool.kill() }
    #expect(tool.firstWords() == "open\n")
    // It has only been opened there, and nothing was saved, so give it something to find.
    let store = try await reopened()
    #expect(try await store.documents().isEmpty)
    tool.kill()
    await tool.finish()

    try await store.keep("mine", on: file)
    let document = try #require(try await store.documents().first)
    let second = try self.tool("hold-existing", file.path())
    defer { second.kill() }
    #expect(second.firstWords() == "open\n")
    await #expect(throws: StoreProblem.openElsewhere) {
      _ = try await store.resume(document.id, in: opened(file), as: Work.self)
    }
    await #expect(throws: StoreProblem.openElsewhere) { try await store.forget(document.id) }
    second.kill()
    await second.finish()
    #expect(try await store.text(on: file) == "mine")
  }

  @Test func noticesThatAnotherProcessForgotEverything() async throws {
    let store = try await reopened()
    let work = try await store.begin(opened(file), as: Work.self)
    work.update(Work(text: "mine"))
    try await work.flush()
    let tool = try tool("forget-everything")
    await tool.finish()
    #expect(tool.process.terminationStatus == 0)
    let before = try Inside(folder).snapshot()
    #expect(before.isEmpty)

    work.update(Work(text: "more"))
    await #expect(throws: StoreProblem.storeReplaced) { try await work.flush() }
    work.update(Work(text: "even more"))
    await #expect(throws: StoreProblem.forgotten) { try await work.flush() }
    #expect(try Inside(folder).snapshot() == before)
  }

  @Test func givesUpWaitingForAProcessThatHangs() async throws {
    let store = try await PrivateStore.manual(folder, Tool.keys) { $0.patience = .milliseconds(200) }
    try await store.changeDetails { $0.list = [Detail(.fullName, "Ada")] }
    let lock = try #require(try FileLock(folder.store.appending(path: "lock").path()))
    await #expect(throws: StoreProblem.busy) { _ = try await store.details() }
    withExtendedLifetime(lock) {}
    _ = consume lock
    #expect(try await store.details()[.fullName] == "Ada")
  }
}
