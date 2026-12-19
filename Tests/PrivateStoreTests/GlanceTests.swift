import Foundation
import Testing

@testable import PrivateStore

/// Reading how a document stands without opening it.
struct GlanceTests {
  let folder: TemporaryFolder
  let file: URL
  let keys = KeyInMemory()
  let reports = Heard<Report>()

  private struct OnlyText: Decodable, Sendable { var text: String }
  private struct Other: Decodable, Sendable { var other: Int }

  init() throws {
    folder = try TemporaryFolder()
    file = try folder.pdf("one")
  }

  @Test func readsOnlyWhatIsAskedForAndChangesNothing() async throws {
    let store = try await PrivateStore.manual(folder, keys)
    let document = try await store.keep("mine", on: file)
    let before = try Inside(folder).snapshot()
    #expect(try await store.glance(at: document, as: OnlyText.self).text == "mine")
    #expect(try Inside(folder).snapshot() == before)
    await #expect(throws: StoreProblem.notUnderstood) { try await store.glance(at: document, as: Other.self) }
    await #expect(throws: StoreProblem.noSuchDocument) {
      try await store.glance(at: DocumentID(), as: OnlyText.self)
    }
  }

  @Test func showsTheLastSaveOfAnOpenDocument() async throws {
    let store = try await PrivateStore.manual(folder, keys)
    let work = try await store.begin(opened(file), as: Work.self)
    await #expect(throws: StoreProblem.noSuchDocument) {
      try await store.glance(at: work.document, as: OnlyText.self)
    }
    work.update(Work(text: "first"))
    try await work.flush()
    work.update(Work(text: "second"))
    #expect(try await store.glance(at: work.document, as: OnlyText.self).text == "first")
    try await work.close()
    #expect(try await store.glance(at: work.document, as: OnlyText.self).text == "second")
  }

  @Test func saysWhenWhatItReadsIsDamaged() async throws {
    let store = try await PrivateStore.manual(folder, keys, reports: reports)
    let document = try await store.keep("mine", on: file)
    try #require(try Inside(folder).records(.document).first).change { $0[$0.count - 20] ^= 1 }
    await #expect(throws: StoreProblem.self) { try await store.glance(at: document, as: OnlyText.self) }
    #expect(reports.all == [Report(what: .document, why: .damaged, isSetAside: true)])
  }

  @Test func aNameCanBeWrittenAndReadAgain() {
    let id = DocumentID()
    #expect(DocumentID(id.description) == id)
    #expect(DocumentID("../../records") == nil)
  }
}
