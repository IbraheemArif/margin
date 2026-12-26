import CoreGraphics
import Foundation
import MarginCore
import Testing

@testable import MarginApp
@testable import PrivateStore

/// What margin. 0.9.1 kept of a document and of the person, with everything in it that can be there.
///
/// The files in `Fixtures/0.9.1` never change, like those of the core. If one of these tests fails, somebody's work or
/// details can't be read any more.
@Suite("What 0.9.1 kept")
struct KeptSamplesTests {
  private static let samples = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Fixtures/0.9.1")
  private static let page = UUID(uuidString: "11111111-2222-3333-4444-555555555555") ?? UUID()
  private static let other = UUID(uuidString: "00000000-0000-0000-0000-00000000000B") ?? UUID()

  private static func read(_ name: String) throws -> Data { try Data(contentsOf: samples.appending(path: name)) }

  @Test("The state of a document can be read, with all that was said about it")
  func state() throws {
    let state = try JSONDecoder().decode(WorkState.self, from: Self.read("state.json"))
    #expect(state.version == 1 && state.work.version == 5 && state.beginning?.version == 1)
    #expect(state.work.sources.map(\.digest) == [state.document] && state.work.sources.map(\.name) == ["paper.pdf"])
    #expect(state.added == [WorkState.Added(id: AttachmentID(Self.other), digest: state.document, name: "Photo.jpg")])
    #expect(state.originals.map(\.url.path) == ["/Users/nora/Paper.pdf"])
    #expect(state.unanswered == [DocumentID(Self.other)] && state.mayBeOlder)
    #expect(state.place == WorkState.Place(page: Self.page, depth: 120.5))
    #expect(!state.formLook.matches && state.formLook.size == 11 && state.formLook.look?.font == "Georgia")
    #expect(state.blanks.ignored == [Self.page: ["a", "b"]] && state.earlierMarks == nil)
    let blank = try #require(state.blanks.added[Self.page]?.first)
    #expect(blank == Self.blank)
    #expect(state.glance.hasWork && state.glance.waiting == 2 && state.glance.heldDetails == 1)
    #expect(state.glance.heldPages == 1 && state.glance.cover == Data([0, 1, 2]) && state.glance.aspect == 1.25)
    #expect(state.glance.sentAt == Date(timeIntervalSinceReferenceDate: 800_000_000))
    #expect(state.glance.changedAt == Date(timeIntervalSinceReferenceDate: 700_000_000))
    #expect(state.glance.continues == DocumentID(Self.other) && state.glance.file == AttachmentID(Self.other))
    #expect(state.glance.pages.count == 2 && state.glance.pages[1] == nil)
  }

  @Test("Saved details of every kind are there again, the first one of each first")
  @MainActor func details() async throws {
    let kept = try JSONDecoder().decode(Details.self, from: Self.read("details.json"))
    let folder = URL.temporaryDirectory.appending(path: "kept-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = try await PrivateStore.open(at: folder, keys: KeyInMemory())
    try await store.changeDetails { $0 = kept }
    let read = try await WorkInStore(store).details()
    #expect(read == Self.details)
    // One that this version doesn't know stays when another one is changed.
    #expect(kept.list.contains { $0.kind == .own && $0.label == "Library card" })
    try await WorkInStore(store).change([.phone: ["555-0199"]])
    #expect(try await store.details().list.contains { $0.kind == .own && $0.value == "77-31" })
  }

  private static let details: [DetailKind: [String]] = [
    .name: ["Nora Ellis", "Nora M. Ellis"], .givenName: ["Nora"], .familyName: ["Ellis"],
    .address: ["14 Alder Lane, Apartment 3"], .city: ["Port Ellery"], .postcode: ["PE4 7LN"],
    .phone: ["555-0104", "555-0111"], .email: ["nora@example.com"], .birthDate: ["9 June 1994"],
  ]

  private static var blank: FormBlank {
    var blank = FormBlank(
      id: "mine", kind: .comb, area: CGRect(x: 10, y: 20, width: 100, height: 14),
      cells: [CGRect(x: 10, y: 20, width: 50, height: 14), CGRect(x: 60, y: 20, width: 50, height: 14)],
      name: "Your writing", detail: .postcode, choice: .init(id: "c", name: "Cat or dog"), isOptional: true,
      writing: .init(size: 11, rows: 2, pitch: 13, foot: 3), longest: 220)
    (blank.look, blank.size) = (PrintLook(font: "Georgia", isBold: true), 10)
    blank.date = DateAsked(order: .monthFirst, isPlain: false)
    return blank
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["WRITE_KEPT_SAMPLES"] != nil))
  func writesTheSamples() async throws {
    try FileManager.default.createDirectory(at: Self.samples, withIntermediateDirectories: true)
    // The one of the core is on the same paper.
    let core = Self.samples.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .appending(path: "MarginCoreTests/Fixtures/0.9.1")
    let paper = try SourceFile(opening: core.appending(path: "paper.pdf"))
    var state = WorkState(
      document: paper.digest, work: try SavedWork(reading: Data(contentsOf: core.appending(path: "work-5.json"))),
      added: [WorkState.Added(id: AttachmentID(Self.other), digest: paper.digest, name: "Photo.jpg")],
      originals: [Original(URL(filePath: "/Users/nora/Paper.pdf"))], unanswered: [DocumentID(Self.other)],
      place: WorkState.Place(page: Self.page, depth: 120.5))
    state.beginning = Packet(paper).savedWork
    state.mayBeOlder = true
    state.formLook.matches = false
    (state.formLook.size, state.formLook.look) = (11, PrintLook(font: "Georgia", isBold: false))
    state.blanks.ignored = [Self.page: ["a", "b"]]
    state.blanks.added = [Self.page: [Self.blank]]
    state.glance.hasWork = true
    (state.glance.waiting, state.glance.heldDetails, state.glance.heldPages) = (2, 1, 1)
    (state.glance.cover, state.glance.aspect) = (Data([0, 1, 2]), 1.25)
    state.glance.sentAt = Date(timeIntervalSinceReferenceDate: 800_000_000)
    state.glance.changedAt = Date(timeIntervalSinceReferenceDate: 700_000_000)
    state.glance.continuedAt = Date(timeIntervalSinceReferenceDate: 600_000_000)
    (state.glance.continues, state.glance.file) = (DocumentID(Self.other), AttachmentID(Self.other))
    state.glance.pages = try [ReadFile(core.appending(path: "paper.pdf")).likenesses()[0], nil]
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    try encoder.encode(state).write(to: Self.samples.appending(path: "state.json"))

    // The way of the app: into the store, and what lies there.
    let folder = URL.temporaryDirectory.appending(path: "kept-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = try await PrivateStore.open(at: folder, keys: KeyInMemory())
    try await store.changeDetails { $0.list = [Detail(.own, "77-31", label: "Library card")] }
    try await WorkInStore(store).change(Self.details)
    try await encoder.encode(store.details()).write(to: Self.samples.appending(path: "details.json"))
  }
}
