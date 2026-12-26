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
      let question = "“Nora Ellis” can still be read on page 2."
      desk.take("b")
      desk.hand.drag(from: desk.hand.onPage(0, 183, 526), to: desk.hand.onPage(0, 212, 526))
      #expect(desk.hand.wait { model.message?.title == "“Nora Ellis” is on page 2 too." })
      model.split(.every(1), to: folder)
      #expect(desk.hand.wait(60) { model.message?.title == question }, "\(model.message as Any)")
      #expect(model.message?.action == "Black out all" && model.message?.otherAction == "Split anyway")
      #expect(!FileManager.default.fileExists(atPath: folder.path))

      // The answer would be about pages that aren't there any more like that.
      model.turnPages([desk.pages[2].id])
      #expect(model.message?.title != question && !FileManager.default.fileExists(atPath: folder.path))

      model.split(.every(1), to: folder)
      #expect(desk.hand.wait(60) { model.message?.title == question })
      desk.hand.settle(0.4)
      #expect(desk.hand.press("Split anyway"))
      #expect(desk.hand.wait(30) { self.inFolder(folder).count == 3 })
      #expect(desk.hand.wait { model.message?.title == "“Nora Ellis” is on page 2 too." }, "that is still open")
      let texts = inFolder(folder).map { PDFDocument(url: folder.appending(path: $0))?.string ?? "" }
      #expect(texts.map { $0.contains("Nora Ellis") } == [false, true, false])

      // Or it is covered there as well, and then it goes on by itself.
      let all = desk.files.folder.appending(path: "All parts")
      model.split(.every(1), to: all)
      #expect(desk.hand.wait(60) { model.message?.title == question })
      desk.hand.settle(0.4)
      #expect(desk.hand.press("Black out all"))
      #expect(desk.hand.wait(60) { inFolder(all).count == 3 }, "\(model.message as Any)")
      let covered = inFolder(all).map { PDFDocument(url: all.appending(path: $0))?.string ?? "" }
      #expect(!covered.contains { $0.contains("Nora") || $0.contains("Ellis") })
      #expect(desk.hand.wait { model.message?.action == "Show in Finder" })
      desk.hand.command("z")
      #expect(!desk.pages[1].hasBlackout && desk.pages[0].hasBlackout, "it is one step")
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
      model.add(.blackout(CGRect(x: 300, y: 20, width: 40, height: 14), text: "2,100"), to: third.id)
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

  /// A security check of 20 December 2026 said that *splitting, or dragging a page out, doesn't warn when something
  /// blacked out can still be read somewhere else*. Only the half about the dragged page itself was repaired then, and a
  /// test whose name promised more passed.
  @Test(
    "A page isn't written if it says what is black anywhere in the document",
    arguments: ["on itself", "on another page"])
  func draggedPageSaysWhatIsBlackAnywhere(_ black: String) async throws {
    let files = try SampleFiles()
    defer { files.delete() }
    var packet = Packet(try SourceFile(opening: files.agreement))
    try packet.append(try SourceFile(opening: files.statement))
    let (dragged, other) = (try #require(packet.pages.last), packet.pages[0])
    let number = "4471 0092 8835"
    let printed = try #require(try await PDFKitReader().places(sameAs: number, in: [dragged]).first)
      .areas.reduce(CGRect.null) { $0.union($1) }
    func write() async -> PagePromise.Outcome {
      let page = packet.pages[packet.pages.count - 1]
      let order = PagePromise.Order(
        page: page, number: 4, packet: packet, name: .plain("Page"), reader: PDFKitReader())
      return await PagePromise.write(order, to: place)
    }
    let place = files.folder.appending(path: "Page.pdf")
    if black == "on itself" {
      try packet.add(.blackout(Cover.over(printed, text: nil).area, text: number), to: dragged.id)
      guard case .written = await write() else { return #expect(Bool(false), "it says it nowhere else") }
      try FileManager.default.removeItem(at: place)
      try packet.add(
        .text("Ours: 4471-0092-8835", at: CGPoint(x: 330, y: 680), on: dragged, size: 15), to: dragged.id)
    } else {
      // The page itself has nothing black on it, and its copy would be one with real text.
      try packet.add(.blackout(CGRect(x: 60, y: 60, width: 80, height: 20), text: number), to: other.id)
    }
    guard case .stillSays = await write() else { return #expect(Bool(false), "it was let through") }
    #expect(!FileManager.default.fileExists(atPath: place.path))
  }

  @Test("A page that is saved by itself is looked through for what is black on the others")
  func savingOnePageLooksAtTheOthers() async throws {
    try await Desk.work(.agreement) { desk in
      let model = desk.model
      desk.take("b")
      desk.hand.drag(from: desk.hand.onPage(0, 183, 526), to: desk.hand.onPage(0, 212, 526))
      #expect(desk.hand.wait { model.message?.title == "“Nora Ellis” is on page 2 too." })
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
      let offer = "“Nora Ellis” is on page 2 too."
      desk.take("b")
      hand.drag(from: hand.onPage(0, 183, 526), to: hand.onPage(0, 212, 526))
      #expect(hand.wait { model.message?.title == offer })
      model.holdBack([desk.pages[0].id])
      #expect(model.message?.title == "“Nora Ellis” is on page 1 too.", "it has another number now")
      model.messages.endShown(nil)
      model.send(aim: .save)
      #expect(hand.wait(60) { model.sheet != .lastLook(.working) })
      guard case .lastLook(.attention(_, let message, _)) = model.sheet else {
        return #expect(Bool(false), "\(model.sheet as Any)")
      }
      #expect(message.contains("is blacked out, but can still be read on page 1"), "\(message)")
      // Going back offers to black it out there.
      model.leaveSheet()
      #expect(model.message?.title == "“Nora Ellis” is on page 1 too.")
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

  @Test(
    "Black out all while splitting leaves what is black already as it is, and Put back uncovers it",
    arguments: ["as it stands", "larger", "narrower"])
  func splittingCoversOnlyWhatIsOpen(_ black: String) async throws {
    try await Desk.work(.nothing) { desk in
      let hand = desk.hand
      let file = try CoverDesk.pdf([
        [("Let to Nora Ellis from May", 72, 740), ("Signed by Nora Ellis here", 72, 600)], [("Another page", 72, 700)],
      ])
      try #require(hand.open(desk.files.add(file, named: "Lease.pdf")))
      let model = desk.model
      #expect(hand.wait(20) { !hand.desk.wordsAreMissing })
      let words = model.texts.words(on: desk.pages[0]).filter { ["Nora", "Ellis"].contains($0.text) }
      let first = words.prefix(2).reduce(CGRect.null) { $0.union($1.area) }
      let area =
        switch black {
        case "larger": first.insetBy(dx: -3, dy: -4)
        case "narrower": first.insetBy(dx: 0.3, dy: 0.5)
        default: Cover.over(first, text: nil).area
        }
      model.blackOut([Cover(area: area, text: "Nora Ellis")], on: desk.pages[0].id)
      hand.settle(0.5)
      let folder = desk.files.folder.appending(path: "Parts")
      model.split(.every(1), to: folder)
      #expect(hand.wait(60) { model.message?.otherAction == "Split anyway" }, "\(model.message as Any)")
      hand.settle(0.4)
      #expect(hand.press("Black out all"))
      #expect(hand.wait(60) { inFolder(folder).count == 2 }, "\(model.message as Any)")
      let marks = desk.marks().filter(\.isBlackout)
      let isAsItWas = marks.first.map { $0.frame.holds(area) && area.holds($0.frame) }
      #expect(marks.count == 2 && isAsItWas == true, "\(marks.map(\.frame))")
      hand.settle(0.4)
      hand.click(hand.onPage(0, first.midX, 792 - first.midY))
      #expect(hand.press(Words.current.margin.putBack))
      let text = try #require(model.texts.text(on: desk.pages[0]))
      let said = text.text(of: 0..<text.count, except: desk.pages[0].blackAreas)
      #expect(said.contains("Let to Nora Ellis from May") && said.contains("Signed by here"), "\(said)")
    }
  }

  @Test("A name that was typed over white can be read, so Black out all covers it as well")
  func splittingCoversWhatWasTyped() async throws {
    try await Desk.work(.nothing) { desk in
      let hand = desk.hand
      let file = try CoverDesk.pdf([
        [("Let to Nora Ellis from May", 72, 740), ("Signed by Somebody here", 72, 600)], [("Another page", 72, 700)],
      ])
      try #require(hand.open(desk.files.add(file, named: "Lease.pdf")))
      let model = desk.model
      #expect(hand.wait(20) { !hand.desk.wordsAreMissing })
      let words = model.texts.words(on: desk.pages[0])
      let first = words.filter { ["Nora", "Ellis"].contains($0.text) }.reduce(CGRect.null) { $0.union($1.area) }
      let other = try #require(words.first { $0.text == "Somebody" }).area
      model.choose(.editText)
      hand.click(hand.onPage(0, other.midX, 792 - other.midY))
      hand.command("a")
      hand.type("Signed by Nora Ellis here")
      hand.press(.escape)
      model.choose(nil)
      model.blackOut([Cover(area: Cover.over(first, text: nil).area, text: "Nora Ellis")], on: desk.pages[0].id)
      hand.settle(0.5)
      let folder = desk.files.folder.appending(path: "Parts")
      model.split(.every(1), to: folder)
      #expect(hand.wait(60) { model.message?.otherAction == "Split anyway" }, "\(model.message as Any)")
      hand.settle(0.4)
      #expect(hand.press("Black out all"))
      #expect(hand.wait(60) { inFolder(folder).count == 2 }, "\(model.message as Any)")
      #expect(desk.marks().filter(\.isBlackout).count == 2)
    }
  }
}
