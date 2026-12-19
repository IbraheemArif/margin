import Foundation
import Testing

@testable import PrivateStore

/// The format has to be readable for as long as anyone has a store.
struct MigrationTests {
  let folder: TemporaryFolder
  let reports = Heard<Report>()

  init() throws { folder = try TemporaryFolder() }

  // MARK: A store that version 1 really wrote

  /// Version 1 got its last form before it was released: states were property lists first, and the list
  /// had no tickets. Both forms have to stay readable.
  static let samples = ["version-1", "version-1-with-tickets"]

  private static func sample(_ name: String) -> URL {
    URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Fixtures/\(name)")
  }

  private static let document = DocumentID(UUID(uuid: (1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16)))
  private static let added = AttachmentID(UUID(uuid: (16, 15, 14, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1)))
  private static let details = Details([
    Detail(id: document.value, .fullName, "Ada Example"), Detail(id: added.value, .own, "77-31", label: "Library card"),
  ])
  private static let signature = Signature(
    id: document.value, strokes: [[.init(x: 1.5, y: 2.25, pressure: 0.5), .init(x: 1 / 3, y: -4)]])
  private static let work = Work(text: "version 1", number: 0.1, attachments: [added])

  /// The file the work belongs to, in a place that says nothing about the Mac this was written on.
  private static func file() throws -> OpenedFile {
    var file = try OpenedFile(url: URL(filePath: "/form.pdf"), contents: Data("a form".utf8))
    file.place = Place(name: "form.pdf", path: "/form.pdf")
    return file
  }

  /// Wrote the newer sample once. A released format never changes, so the sample never has to either.
  @Test(.enabled(if: ProcessInfo.processInfo.environment["WRITE_VERSION_1_SAMPLE"] != nil))
  func writesTheSample() async throws {
    let store = try await PrivateStore.manual(folder, Tool.keys) {
      $0.now = { Date(timeIntervalSinceReferenceDate: 0) }
    }
    try await store.changeDetails { $0 = Self.details }
    try await store.changeSignatures { $0 = [Self.signature] }
    let session = Session(
      id: Self.document.value, file: try Self.file(), store: store, claim: nil, isKnown: false, delay: .seconds(3600)
    ) { _ in }
    try await store.attach(Data("added".utf8), named: "added.pdf", as: Self.added, to: session)
    let state = try JSONEncoder().encode(["state": Self.work])
    session.update { state }
    try await session.close()
    try FileManager.default.removeItem(at: folder.store.appending(path: "lock"))
    for empty in ["aside", "claims", "incoming"] {
      try FileManager.default.removeItem(at: folder.store.appending(path: empty))
    }
    try FileManager.default.copyItem(at: folder.store, to: Self.sample("version-1-with-tickets"))
  }

  private func placeSample(_ name: String = "version-1") throws {
    try FileManager.default.copyItem(at: Self.sample(name), to: folder.store)
  }

  private func expectTheSample(in store: PrivateStore, name: String = "added.pdf") async throws {
    #expect(try await store.signatures() == [Self.signature])
    // The sample doesn't say on which disk its file was, so all the store may do is ask.
    let found = try #require(try await store.find(Self.file()).sameContents.first?.id)
    #expect(found == Self.document)
    let work = try await store.resume(found, in: Self.file(), as: Work.self)
    #expect(work.restored == Self.work)
    #expect(try await work.attachment(Self.added) == Attachment(name: name, contents: Data("added".utf8)))
    try await work.close()
    #expect(reports.all.isEmpty)
  }

  @Test(arguments: samples) func readsWhatVersion1Wrote(_ sample: String) async throws {
    try placeSample(sample)
    let before = try Inside(folder).snapshot()
    let store = try await PrivateStore.manual(folder, Tool.keys, reports: reports)
    #expect(try await store.details() == Self.details)
    #expect(try Inside(folder).snapshot() == before)
    try await expectTheSample(in: store)
    // Also once everything in it has been saved again, and the list had to be made again.
    try await store.changeDetails { $0.list.append(Detail(.email, "a@example.com")) }
    try await store.changeSignatures { _ in }
    try FileManager.default.removeItem(at: Inside(folder).index)
    let again = try await PrivateStore.manual(folder, Tool.keys)
    #expect(try await again.details()[.email] == "a@example.com")
    try await expectTheSample(in: again)
  }

  // MARK: Versions there aren't yet

  /// Made-up versions 2 and 3, each changing every kind of payload that holds something.
  private static let next = Format(current: 3, upgrades: [1: upgrade("2"), 2: upgrade("3")])

  private static func upgrade(_ version: String) -> Format.Upgrade {
    Format.Upgrade(
      front: { kind, data in
        guard kind == .attachment else { return data }
        var label = try JSONDecoder().decode(Label.self, from: data)
        label.name += " \(version)"
        return try JSONEncoder().encode(label)
      },
      body: { kind, data in
        guard kind == .details else { return data }
        var details = try JSONDecoder().decode(Details.self, from: data)
        details.list[0].value += " \(version)"
        return try JSONEncoder().encode(details)
      })
  }

  private func newer() async throws -> PrivateStore {
    try await PrivateStore.manual(folder, Tool.keys, reports: reports) { $0.format = Self.next }
  }

  @Test(arguments: samples) func bringsAnOldStoreUpToDateOneStepAtATime(_ sample: String) async throws {
    try placeSample(sample)
    let before = try Inside(folder).snapshot()
    let store = try await newer()
    // Both steps, in order, and only once each.
    #expect(try await store.details()[.fullName] == "Ada Example 2 3")
    #expect(try await store.details()[.fullName] == "Ada Example 2 3")
    // Reading writes nothing, so going back to the old version is still possible up to here.
    #expect(try Inside(folder).snapshot() == before)
    try await expectTheSample(in: store, name: "added.pdf 2 3")

    // Once it is saved it is version 3, and isn't upgraded again.
    try await store.changeDetails { $0.list.append(Detail(.email, "a@example.com")) }
    let again = try await newer()
    #expect(try await again.details()[.fullName] == "Ada Example 2 3")
    #expect(try await again.details()[.email] == "a@example.com")
    let versions = try Inside(folder).names("records").map { try Data(contentsOf: Inside(folder).record($0))[9] }
    #expect(versions.sorted() == [1, 1, 3, 3])
  }

  @Test func anOlderVersionLeavesANewerStoreAlone() async throws {
    try placeSample()
    try await newer().changeDetails { $0.list.append(Detail(.email, "a@example.com")) }
    let before = try Inside(folder).snapshot()
    for lost in [PrivateStore.LostKey.explain, .startAgain] {
      await #expect(throws: StoreProblem.madeByNewerVersion) {
        _ = try await PrivateStore.manual(folder, Tool.keys, ifKeyIsLost: lost, reports: reports)
      }
    }
    // Also when the list is gone and only the records say it.
    try FileManager.default.removeItem(at: Inside(folder).index)
    await #expect(throws: StoreProblem.madeByNewerVersion) {
      _ = try await PrivateStore.manual(folder, Tool.keys, reports: reports)
    }
    #expect(try Inside(folder).snapshot() == before.filter { $0.key != "index" })
    #expect(reports.all.isEmpty)
  }

  @Test func anOlderVersionStopsWhenANewerOneTakesOver() async throws {
    let store = try await PrivateStore.manual(folder, Tool.keys)
    try await store.changeDetails { $0 = Self.details }
    try await newer().changeDetails { $0.list.append(Detail(.email, "a@example.com")) }
    let before = try Inside(folder).snapshot()
    await #expect(throws: StoreProblem.storeReplaced) { try await store.changeDetails { $0.list = [] } }
    await #expect(throws: StoreProblem.madeByNewerVersion) { try await store.changeDetails { $0.list = [] } }
    #expect(try Inside(folder).snapshot() == before)
  }
}
