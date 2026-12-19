import AppKit
import DeskKit
import MarginCore
import MarginUI
import PDFKit
import Testing

@testable import MarginApp

extension WindowTests {
  @Test("Whole jobs, from opening to the saved bytes and back with undo")
  func jobs() async throws {
    try await Desk.onRunLoop {
      let job = Job()
      try job.fillForm()
      try job.signAgreement()
      #expect(job.problems == [])
    }
  }

  @Test("The slip says what is left undone, and it can still be sent")
  func attention() async throws {
    try await Desk.work(.form) { desk in
      desk.model.send()
      #expect(desk.model.sheet == .lastLook(.working) && desk.model.copyToSend == nil)
      #expect(desk.hand.wait(20) { desk.model.sheet != .lastLook(.working) })
      guard case .lastLook(.attention(let rows, let message, let canSend)) = desk.model.sheet else {
        return #expect(Bool(false), "it says nothing")
      }
      #expect(message == "Eight left to fill. You can still send it." && canSend)
      #expect(rows.first { $0.label == "Blanks left" }?.needsLook == true)
      #expect(desk.model.copyToSend != nil)
      desk.hand.settle(0.5)
      desk.hand.press(.escape)
      #expect(desk.model.sheet == nil && desk.model.copyToSend == nil)
    }
  }

  @Test("A copy that still says what was blacked out isn't let go")
  func stopped() async throws {
    try await Desk.work(.agreement) { desk in
      let page = desk.pages[0]
      // As if someone had covered the number, but in the wrong place.
      desk.model.add(
        .blackout(CGRect(x: 60, y: 560, width: 80, height: 20), text: "5550104728"), to: page.id)
      desk.model.send()
      #expect(desk.hand.wait(30) { desk.model.sheet != .lastLook(.working) })
      guard case .lastLook(.failed(let message)) = desk.model.sheet else {
        return #expect(Bool(false), "it was let through")
      }
      #expect(message.contains("5550104728") && message.contains("Nothing was sent"))
      #expect(desk.model.copyToSend == nil)
      let place = desk.files.folder.appending(path: "Never.pdf")
      desk.model.save(to: place)
      #expect(!FileManager.default.fileExists(atPath: place.path))
    }
  }

  @Test("The copy is never saved over the original")
  func overOriginal() async throws {
    try await Desk.work(.statement) { desk in
      let before = try Data(contentsOf: desk.files.statement)
      desk.hand.command("s")
      #expect(desk.model.aim == .save)
      #expect(desk.hand.wait(20) { desk.model.copyToSend != nil })
      desk.model.save(to: desk.files.statement)
      #expect(try Data(contentsOf: desk.files.statement) == before)
      #expect(desk.model.message?.title == Problem.wouldReplaceSource.localizedDescription)
      #expect(desk.model.sheet != nil, "another name can be chosen")
    }
  }

  @Test("Files for other apps can only be read by this person, and are deleted")
  func outbox() async throws {
    let files = try SampleFiles()
    defer { files.delete() }
    let packet = Packet(try SourceFile(opening: files.statement))
    let copy = try CheckedCopy.make(of: packet.pages)
    let root = files.folder.appending(path: "Copies")
    let outbox = Outbox(in: root)
    let file = try outbox.file(for: copy, named: "Statement")
    #expect(file.lastPathComponent == "Statement.pdf")
    #expect(try Data(contentsOf: file) == copy.data)
    func rights(_ url: URL) throws -> Int? {
      try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
    }
    #expect(try rights(file) == 0o600)
    #expect(try rights(file.deletingLastPathComponent()) == 0o700)
    outbox.empty()
    #expect(!FileManager.default.fileExists(atPath: file.path) && !outbox.hasFiles)
    _ = try outbox.file(for: copy, named: "Left behind")
    Outbox.clear(root)
    #expect(!FileManager.default.fileExists(atPath: root.path))
  }

  @Test(
    "Names of files",
    arguments: [
      ("Rental agreement", "Rental agreement.pdf"), ("a/b:c", "a b c.pdf"), ("...", "Copy.pdf"),
      ("", "Copy.pdf"), (".hidden", "hidden.pdf"), ("two\nlines", "two lines.pdf"),
    ])
  func names(name: String, file: String) {
    #expect(Outbox.fileName(for: name) == file)
  }

  @Test("Sizes and pages, the way the slip says them")
  func slipWords() {
    #expect(DocumentModel.size(246_900) == "247 KB, fits in an email")
    #expect(DocumentModel.size(40) == "1 KB, fits in an email")
    #expect(DocumentModel.size(1_240_000) == "1.2 MB, fits in an email")
    #expect(DocumentModel.size(34_000_000) == "34 MB, large for an email")
    #expect(DocumentModel.pages([]) == nil)
    #expect(DocumentModel.pages([2]) == "Page 2")
    #expect(DocumentModel.pages([1, 2, 5]) == "Pages 1, 2 and 5")
    #expect(DocumentModel.pages([1, 2, 3, 4, 5]) == "5 pages")
    #expect(DocumentModel.held(2, 1) == "2 details, 1 page")
    #expect(DocumentModel.held(0, 0) == "Nothing")
  }
}
