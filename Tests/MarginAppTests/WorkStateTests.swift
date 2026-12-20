import CoreGraphics
import DeskKit
import Foundation
import MarginCore
import Testing

@testable import MarginApp
@testable import PrivateStore

/// What is kept of a document: still readable in years, and not believed when it can't be true.
@Suite("The state that is kept")
struct WorkStateTests {
  private static let page = "11111111-2222-3333-4444-555555555555"

  /// Work that someone saved with the first version. Every later one has to open it. If this test
  /// fails, the format has changed: raise the version and keep reading this one.
  private static let first = """
    {"version":1,
    "document":"ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
    "work":{"version":1,
    "sources":[{"digest":"ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
    "name":"Form.pdf"}],
    "pages":[{"id":"\(page)","isHeld":false,"sheet":{"page":{"_0":0,"file":0,"turn":0}},
    "marks":[{"id":"00000000-0000-0000-0000-000000000001","ink":"pencil",
    "kind":{"circle":{"_0":[[10,20],[30,40]]}},"width":2.6}]}]},
    "added":[{"id":"00000000-0000-0000-0000-00000000000A",
    "digest":"cb00753f45a35e8bb5a03d699ac65007272c32ab0eded1631a8b605a43ff5bed",
    "name":"Photo.jpg"}],
    "blanks":[{"page":"\(page)","ignored":["b","a"],"added":[{"id":"mine","kind":"line",
    "area":[[10,20],[100,14]],"cells":[],"name":"Your writing","isOptional":true}]}],
    "glance":{"hasWork":true,"waiting":2,"heldDetails":1,"heldPages":0,"sentAt":800000000,
    "cover":"AAEC","aspect":1.5,"continues":"00000000-0000-0000-0000-00000000000B"}}
    """

  private func read(_ text: String) throws -> WorkState {
    try JSONDecoder().decode(WorkState.self, from: Data(text.utf8))
  }

  @Test("Work from the first version can be read")
  func firstVersion() throws {
    let state = try read(Self.first)
    let id = try #require(UUID(uuidString: Self.page))
    #expect(state.version == 1 && state.added.map(\.name) == ["Photo.jpg"])
    #expect(state.work.sources.map(\.digest) == [state.document])
    #expect(state.blanks.ignored == [id: ["a", "b"]])
    #expect(state.blanks.added[id]?.first?.name == "Your writing")
    #expect(state.glance.waiting == 2 && state.glance.cover == Data([0, 1, 2]))
    #expect(state.glance.sentAt == Date(timeIntervalSinceReferenceDate: 800_000_000))
    // And what is written now is the same again, also for a list that only wants the glance.
    let data = try JSONEncoder().encode(state)
    #expect(try JSONDecoder().decode(WorkState.self, from: data) == state)
    let glance = try JSONDecoder().decode(WorkState.OnlyGlance.self, from: data).glance
    #expect(glance == state.glance)
  }

  @Test("Places of files that can't be real are left out, and the work is read all the same")
  func originals() throws {
    let places = #"["/Users/nora/Form.pdf","../Form.pdf","/\#(String(repeating: "a", count: 2_000))"]"#
    let state = try read(
      Self.first.replacing(#""added":[{"id":"0"#, with: "\"originals\":\(places),\"added\":[{\"id\":\"0"))
    #expect(state.originals.map(\.url.path) == ["/Users/nora/Form.pdf"])
    #expect(try read(Self.first).originals.isEmpty)
  }

  @Test("What was added since the first version is read if it is there, and has its limits")
  func addedSince() throws {
    var state = try read(Self.first)
    let files = try SampleFiles()
    defer { files.delete() }
    let photo = try files.add(try #require(Papers.photo()), named: "Photo.jpg")
    let data = try Data(contentsOf: photo)
    state.originals = [Original(photo, holding: data, shownAs: try PagePicture(reading: data))]
    state.unanswered = [DocumentID()]
    state.glance.changedAt = Date(timeIntervalSinceReferenceDate: 700_000_000)
    state.glance.pages = try ReadFile(files.agreement).likenesses() + [nil]
    state.glance.file = AttachmentID()
    let written = try JSONEncoder().encode(state)
    #expect(try JSONDecoder().decode(WorkState.self, from: written) == state)
    #expect(try read(Self.first).glance.changedAt == nil && read(Self.first).unanswered.isEmpty)
    for wrong in [#""pages":["AAEC"]"#, #""changedAt":1e300"#, #""file":7"#] {
      #expect(throws: (any Error).self) {
        try read(Self.first.replacing(#""hasWork":true"#, with: #""hasWork":true,"# + wrong))
      }
    }
  }

  @Test("A newer version is refused whatever is in it")
  func newerVersion() throws {
    #expect(throws: Problem.savedByNewerVersion) { try read(#"{"version":2}"#) }
    #expect(throws: Problem.savedByNewerVersion) {
      try read(Self.first.replacing(#"{"version":1,"#, with: #"{"version":2,"#, maxReplacements: 1))
    }
    #expect(throws: Problem.savedByNewerVersion) {
      _ = try JSONDecoder().decode(
        WorkState.OnlyGlance.self, from: Data(#"{"version":7,"glance":"new"}"#.utf8))
    }
  }

  @Test(
    "What can't be true is refused",
    arguments: [
      ("{\"version\":1,\n", "{\"version\":0,\n"), (#""waiting":2"#, #""waiting":-1"#),
      (#""waiting":2"#, #""waiting":99999999999"#), (#""aspect":1.5"#, #""aspect":0"#),
      (#""aspect":1.5"#, #""aspect":1e300"#), (#""sentAt":800000000"#, #""sentAt":1e300"#),
      ("[[10,20],[100,14]]", "[[10,20],[0,14]]"), ("[[10,20],[100,14]]", "[[1e300,20],[100,14]]"),
      (#""cells":[]"#, #""cells":[[[0,0],[-1e9,5]]]"#),
      (#""continues":"0"#, #""continues":"x"#), (#""document":"b"#, #""document":"../"#),
    ])
  func impossible(_ real: String, _ wrong: String) throws {
    let text = Self.first.replacing(real, with: wrong, maxReplacements: 1)
    #expect(text != Self.first)
    #expect(throws: (any Error).self) { try read(text) }
  }

  @Test("What a joined document began as is kept beside the work, and without it the work is read all the same")
  func beginning() throws {
    var state = try read(Self.first)
    #expect(state.beginning == nil)
    state.beginning = state.work
    let data = try JSONEncoder().encode(state)
    #expect(try JSONDecoder().decode(WorkState.self, from: data) == state)
    let read = try self.read(Self.first.replacing(#""added":[{"id":"0"#, with: #""beginning":7,"added":[{"id":"0"#))
    #expect(read.beginning == nil && read.work == state.work)
  }

  @Test("Names and blanks have an end")
  func tooMuch() throws {
    let long = String(repeating: "x", count: 1_001)
    #expect(throws: Problem.savedWorkDamaged) {
      try read(Self.first.replacing("Your writing", with: long))
    }
    let many = Array(repeating: #""a""#, count: 5_001).joined(separator: ",")
    #expect(throws: Problem.savedWorkDamaged) {
      try read(Self.first.replacing(#""b","a""#, with: many))
    }
  }

  // MARK: The two places it can be kept

  /// Both have to find the same, or work would behave differently while the store is closed.
  @Test("Work in memory is found by the same rules as in the store")
  func sameRules() async throws {
    let files = try SampleFiles()
    defer { files.delete() }
    let store = try await PrivateStore.open(at: files.folder.appending(path: "Private"), keys: KeyInMemory())
    for place in [WorkInMemory(), WorkInStore(store)] as [any WorkKeeping] {
      let copy = files.folder.appending(path: "Copy \(place.lastsAfterQuitting).pdf")
      try FileManager.default.copyItem(at: files.statement, to: copy)
      func opened(_ url: URL) throws -> OpenedFile {
        try OpenedFile(url: url, contents: Data(contentsOf: url))
      }
      let state = try read(Self.first)
      #expect(try await place.find(opened(files.statement)).isEmpty)
      let work = try await place.begin(opened(files.statement))
      #expect(try await place.documents().isEmpty, "nothing was done")
      work.update(state)
      let added = try await work.attach(Data("added".utf8), named: "a")
      await #expect(throws: StoreProblem.openElsewhere) {
        _ = try await place.resume(work.document, in: opened(files.statement))
      }
      try await work.close()

      let document = try #require(try await place.find(opened(files.statement)).same.first)
      #expect(try await place.find(opened(copy)).sameContents == [document])
      #expect(try await place.glance(at: document.id) == state.glance)
      let second = try await place.begin(opened(copy), copying: document.id)
      #expect(second.restored == state)
      #expect(try await second.attachment(added) == Data("added".utf8))
      #expect(try await place.attachment(added, of: document.id) == Data("added".utf8))
      #expect(try await place.documents() == [document], "nothing of the copy is kept yet")
      second.update(state)
      try await second.keepOnly([])
      #expect(try await second.attachments().isEmpty)
      try await second.close()
      #expect(try await place.documents().map(\.id) == [second.document, document.id])

      var passing: (any OpenWork)? = try await place.resume(
        document.id, in: opened(files.statement))
      try await passing?.close()
      let again = try await place.resume(document.id, in: opened(files.statement))
      passing = nil
      #expect(passing == nil, "and letting go of the first one leaves the second one open")
      await #expect(throws: StoreProblem.openElsewhere) {
        _ = try await place.resume(document.id, in: opened(files.statement))
      }
      #expect(try await again.attachment(added) == Data("added".utf8), "that one is as it was")
      try await place.forget([document.id])
      again.update(state)
      await #expect(throws: StoreProblem.forgotten) { try await again.flush() }
      try Data("%PDF- something else".utf8).write(to: copy)
      #expect(try await place.find(opened(copy)).changed.map(\.id) == [second.document])

      try await place.change([.name: ["Nora Ellis"], .city: ["Port Ellery"], .phone: ["555-0104"]])
      try await place.change([.name: ["Nora Whitlock"], .city: []])
      #expect(try await place.details() == [.name: ["Nora Whitlock"], .phone: ["555-0104"]])
      let names = [StoredSignature(strokes: Writing.signature.strokes), Writing.signature]
      try await place.keep(names, insteadOf: [])
      #expect(try await place.signatures() == names)
      try await place.keep([names[1]], insteadOf: [names[1].id])
      #expect(try await place.signatures() == [names[1], names[0]], "nobody deleted the other one")
      try await place.keep([names[1]], insteadOf: Set(names.map(\.id)))
      #expect(try await place.signatures() == [names[1]])
      try await place.forgetEverything()
      #expect(try await place.documents().isEmpty)
      #expect(try await place.signatures().isEmpty)
      #expect(try await place.details().isEmpty)
    }
  }

  @Test("What couldn’t be read isn’t deleted when something else is changed")
  func unknownDetails() async throws {
    let files = try SampleFiles()
    defer { files.delete() }
    let store = try await PrivateStore.open(at: files.folder.appending(path: "Private"), keys: KeyInMemory())
    let iban = Detail(Detail.Kind(rawValue: "iban"), "XX00", label: "Savings")
    try await store.changeDetails { $0.list = [iban, Detail(.fullName, "Nora Ellis")] }
    let work = WorkInStore(store)
    try await work.keep([Writing.signature], insteadOf: [])
    // As after a disk that didn't answer: this one knows nothing of what is there.
    let person = await Person(Keeper(work))
    await person.set([.phone: "555-0104"])
    await person.add(Writing.signature.strokes)
    try await person.save()
    #expect(try await store.details().list.map(\.value) == ["XX00", "Nora Ellis", "555-0104"])
    #expect(try await store.signatures().count == 2)
  }
}
