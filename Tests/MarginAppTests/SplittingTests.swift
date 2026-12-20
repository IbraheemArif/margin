import DeskKit
import Foundation
import MarginCore
import MarginUI
import PDFKit
import Testing

@testable import MarginApp

/// Parts that go out by themselves, and what they still say.
extension WindowTests {
  private func inFolder(_ folder: URL) -> [String] {
    ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
  }

  @Test("A word that is black in one part and can be read in another stops the files until somebody decides")
  func splittingLooksAtTheWholeDocument() async throws {
    try await Desk.work(.agreement) { desk in
      let model = desk.model
      let folder = desk.files.folder.appending(path: "Parts")
      let question = "A word you blacked out can still be read in part 2."
      desk.take("b")
      desk.hand.drag(from: desk.hand.onPage(0, 183, 526), to: desk.hand.onPage(0, 212, 526))
      #expect(desk.hand.wait { model.message?.title == "The same is written on page 2." })
      model.split(.every(1), to: folder)
      #expect(desk.hand.wait(60) { model.message?.title == question }, "\(model.message as Any)")
      #expect(model.message?.action == "Split anyway" && !FileManager.default.fileExists(atPath: folder.path))

      // The answer would be about pages that aren't there any more like that.
      model.turnPages([desk.pages[2].id])
      #expect(model.message?.title != question && !FileManager.default.fileExists(atPath: folder.path))

      model.split(.every(1), to: folder)
      #expect(desk.hand.wait(60) { model.message?.title == question })
      desk.hand.settle(0.4)
      #expect(desk.hand.press("Split anyway"))
      #expect(desk.hand.wait(30) { self.inFolder(folder).count == 3 })
      #expect(desk.hand.wait { model.message?.title == "The same is written on page 2." }, "that is still open")
      let texts = inFolder(folder).map { PDFDocument(url: folder.appending(path: $0))?.string ?? "" }
      #expect(texts.map { $0.contains("Nora Ellis") } == [false, true, false])

      // Covered there as well, there is nothing to ask.
      let all = desk.files.folder.appending(path: "All parts")
      let second = desk.pages[1]
      let words = model.texts.words(on: second).filter { ["Nora", "Ellis"].contains($0.text) }
      #expect(words.count == 2)
      model.blackOut([.over(words[0].area.union(words[1].area), text: "Nora Ellis")], on: second.id)
      model.split(.every(1), to: all)
      #expect(desk.hand.wait(60) { inFolder(all).count == 3 }, "\(model.message as Any)")
    }
  }

  @Test("A part that can't be made leaves no file of any other")
  func splittingWritesAllOrNothing() async throws {
    try await Desk.work(.agreement) { desk in
      let model = desk.model
      let folder = desk.files.folder.appending(path: "Parts")
      // On page 3, black that says what it covers and lies beside it.
      let words = model.texts
      let third = desk.pages[2]
      words.read(third)
      #expect(desk.hand.wait { words.text(on: third) != nil })
      model.add(.blackout(CGRect(x: 300, y: 20, width: 40, height: 14), text: "My notes"), to: third.id)
      model.split(.every(1), to: folder)
      #expect(desk.hand.wait(60) { model.message?.title == "It wasn’t split." }, "\(model.message as Any)")
      #expect(model.message?.detail?.contains("page 3") == true, "\(model.message?.detail as Any)")
      #expect(!FileManager.default.fileExists(atPath: folder.path))
    }
  }

  @Test("Where nothing can be written, splitting says so with the names that were chosen, and leaves nothing")
  func splittingWithoutRights() async throws {
    try await Desk.report(4) { desk in
      let folder = desk.files.folder.appending(path: "Closed")
      let files = FileManager.default
      try files.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o500])
      defer { try? files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path) }
      desk.model.split(.every(2), to: folder)
      #expect(!desk.hand.choose("Split…"), "one after another")
      #expect(desk.hand.wait(30) { desk.model.message?.title == "It wasn’t split." })
      let why = desk.model.message?.detail ?? ""
      #expect(why.contains("Closed") && !why.contains(".margin"), "\(why)")
      #expect(inFolder(folder).isEmpty && desk.model.splitting == nil)
    }
  }

  @Test("A page that says somewhere else what is black on it can't be dragged out")
  func draggingOutStopsForWordsElsewhere() async throws {
    let files = try SampleFiles()
    defer { files.delete() }
    var packet = Packet(try SourceFile(opening: files.statement))
    let page = packet.pages[0]
    let number = try #require(
      try await PDFKitReader().places(sameAs: "4471 0092 8835", in: [page]).first?.areas.first)
    try packet.add(.blackout(Cover.over(number, text: nil).area, text: "4471 0092 8835"), to: page.id)
    let place = files.folder.appending(path: "Page.pdf")
    try await PagePromise.write(packet.pages[0], number: 4, to: place) { _ in }
    try FileManager.default.removeItem(at: place)

    try packet.add(.text("Ours: 4471-0092-8835", at: CGPoint(x: 330, y: 680), on: page, size: 15), to: page.id)
    var said: (any Error)?
    await #expect(throws: CopyMismatch.self) {
      try await PagePromise.write(packet.pages[0], number: 4, to: place) { said = $0 }
    }
    #expect(
      said?.localizedDescription == "“4471 0092 8835” is blacked out, but it is still in the text of page 4. "
        + "Cover it there too, or hold that page back.")
    #expect(!FileManager.default.fileExists(atPath: place.path))
    // Nor does anybody get such a copy who didn't look for the words beforehand, and so can't be asking.
    #expect(throws: CopyMismatch.self) { try CheckedCopy.make(of: packet.pages) }
    #expect(try CheckedCopy.make(of: packet.pages, places: []).report.alsoWritten.map(\.page) == [1])
  }

  @Test("A page that is saved by itself is looked through for what is black on the others")
  func savingOnePageLooksAtTheOthers() async throws {
    try await Desk.work(.agreement) { desk in
      let model = desk.model
      desk.take("b")
      desk.hand.drag(from: desk.hand.onPage(0, 183, 526), to: desk.hand.onPage(0, 212, 526))
      #expect(desk.hand.wait { model.message?.title == "The same is written on page 2." })
      @MainActor func rows(of page: Int) -> [String] {
        model.send(aim: .save, only: [desk.pages[page].id])
        desk.hand.wait(60) { model.copyToSend != nil }
        defer { model.leaveSheet() }
        return model.copyToSend?.report.alsoWritten.map(\.text) ?? ["no copy"]
      }
      #expect(rows(of: 1).contains { $0.contains("Ellis") }, "the name is black on the first page")
      #expect(rows(of: 2).isEmpty)
    }
  }

  @Test("What is black on a page that is held back is looked for on the pages that go, and can be covered there")
  func blackOnAHeldPage() async throws {
    try await Desk.work(.agreement) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let offer = "The same is written on page 2."
      desk.take("b")
      hand.drag(from: hand.onPage(0, 183, 526), to: hand.onPage(0, 212, 526))
      #expect(hand.wait { model.message?.title == offer })
      model.holdBack([desk.pages[0].id])
      #expect(model.message?.title == "The same is written on page 1.", "it has another number now")
      model.messages.endShown(nil)
      model.send(aim: .save)
      #expect(hand.wait(60) { model.sheet != .lastLook(.working) })
      guard case .lastLook(.attention(_, let message, true)) = model.sheet else {
        return #expect(Bool(false), "\(model.sheet as Any)")
      }
      #expect(message.contains("is blacked out, but page 1 still says it"), "\(message)")
      // Going back offers to cover it there.
      model.leaveSheet()
      #expect(model.message?.title == "The same is written on page 1.")
      model.messages.endShown(.action)
      #expect(desk.pages[0].hasBlackout)
      model.send(aim: .save)
      #expect(hand.wait(60) { model.copyToSend != nil })
      #expect(model.copyToSend?.report.alsoWritten.isEmpty == true)
      model.leaveSheet()
      // A page that is deleted for good has no say any more.
      model.undo()
      model.delete(pages: [try #require(model.heldPages.first).id])
      model.send(aim: .save)
      #expect(hand.wait(60) { model.copyToSend != nil })
      #expect(model.copyToSend?.report.alsoWritten.isEmpty == true)
    }
  }
}
