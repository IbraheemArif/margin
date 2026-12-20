import AppKit
import DeskKit
import MarginCore
import MarginUI
import PDFKit
import Testing

@testable import MarginApp

/// A name that is blacked out in one place and left in another, and what the margin calls it.
extension WindowTests {
  /// The rows of the last look once it has something to say.
  private func lastLook(_ desk: Desk) throws -> (rows: [LookRow], message: String, canSend: Bool) {
    #expect(desk.hand.wait(40) { desk.model.sheet != .lastLook(.working) })
    guard case .lastLook(let state) = desk.model.sheet else {
      Issue.record("there is no last look")
      return ([], "", false)
    }
    switch state {
    case .ready(let rows): return (rows, "", true)
    case .attention(let rows, let message, let canSend): return (rows, message, canSend)
    case .failed(let message, _): return ([], message, false)
    case .working: return ([], "", false)
    }
  }

  @Test("A name that was left on page 2 is said, and the copy can be sent if that is meant")
  func leavingAName() async throws {
    try await Desk.work(.agreement, hasSignature: true) { desk in
      desk.take("b")
      desk.hand.drag(from: desk.hand.onPage(0, 183, 526), to: desk.hand.onPage(0, 212, 526))
      #expect(desk.hand.wait { desk.model.message?.title == "The same is written on page 2." })
      // She signs there, so the name stays.
      desk.model.messages.endShown(nil)
      desk.model.sign(.blank(BlankPlace(page: desk.pages[1].id, blank: "tenant")))
      desk.hand.command("s", .shift)
      let look = try lastLook(desk)
      #expect(
        look.canSend && look.rows.contains(LookRow("Also written", "Page 2", needsLook: true)))
      #expect(
        look.message == "“Nora Ellis” is blacked out, but page 2 still says it. "
          + "Go back to cover it there too, or leave it.")
      let copy = try #require(desk.model.copyToSend)
      #expect(copy.report.alsoWritten.map(\.page) == [2])
      let pages = try #require(PDFDocument(data: copy.data))
      #expect(pages.page(at: 0)?.string?.contains("Nora") == false)
      #expect(pages.page(at: 1)?.string?.contains("Nora Ellis") == true)

      // Once it is covered there as well, nothing is said.
      desk.model.closeSheet()
      desk.hand.command("z")
      desk.hand.command("z")
      desk.desk.reveal(desk.pages[0].id, nil, isGentle: false)
      desk.take("b")
      desk.hand.drag(from: desk.hand.onPage(0, 183, 526), to: desk.hand.onPage(0, 212, 526))
      #expect(desk.hand.wait { desk.model.message != nil })
      desk.model.messages.endShown(.action)
      desk.hand.command("s", .shift)
      let second = try self.lastLook(desk)
      #expect(!second.rows.contains { $0.label == "Also written" } && second.canSend)
    }
  }

  @Test("What was typed on a page is known as well, and said")
  func leavingWhatWasTyped() async throws {
    try await Desk.work(.statement) { desk in
      desk.model.add(
        .text("Ours: 4471-0092-8835", at: CGPoint(x: 330, y: 680), on: desk.pages[0], size: 15),
        to: desk.pages[0].id)
      desk.take("b")
      desk.hand.drag(from: desk.hand.onPage(0, 75, 290), to: desk.hand.onPage(0, 190, 290))
      #expect(desk.marks().last?.blackout?.text == "4471 0092 8835")
      desk.hand.command("s")
      let look = try lastLook(desk)
      #expect(
        look.canSend && look.rows.contains(LookRow("Also written", "Page 1", needsLook: true)))
      #expect(look.message.hasPrefix("“4471 0092 8835” is blacked out, but page 1 still says it."))
    }
  }

  @Test("Some pages can be saved as a PDF of their own, and that isn't sending the document")
  func savingSomePages() async throws {
    try await Desk.work(.agreement) { desk in
      desk.model.select(pages: [desk.pages[1].id, desk.pages[2].id])
      #expect(desk.hand.choose("Save 2 Pages as PDF…"))
      #expect(
        desk.model.aim == .save && desk.model.outgoingName == "Rental agreement, pages 2 and 3")
      let look = try lastLook(desk)
      #expect(look.rows.first == LookRow("Pages", "2 of 3") && look.canSend)
      #expect(look.message == "One thing left. You can still save it.")
      let place = desk.files.folder.appending(path: "Part.pdf")
      desk.model.save(to: place)
      let copy = try #require(PDFDocument(url: place))
      #expect(copy.pageCount == 2 && copy.string?.contains("Rental agreement") == false)
      #expect(desk.model.sentAt == nil && desk.pages.count == 3)
      // Afterwards everything is sent again.
      desk.hand.command("s")
      #expect(try self.lastLook(desk).rows.first == LookRow("Pages", "3"))
      desk.model.save(to: desk.files.folder.appending(path: "All.pdf"))
      #expect(desk.model.sentAt == nil && desk.model.sheet == nil, "nor is saving all of it")
    }
  }

  // MARK: Names in the margin

  @Test("The margin shows a name without the comma after it, and the comma is covered all the same")
  func looseComma() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("b")
      desk.hand.drag(from: desk.hand.onPage(0, 183, 526), to: desk.hand.onPage(0, 212, 526))
      #expect(desk.marks().first?.blackout?.text == "Nora Ellis,")
      let note = try #require(desk.desk.margin.notes.first { $0.kind == .heldDetail })
      #expect(note.detail == "Nora Ellis" && note.title == "Words")
    }
  }

  @Test("A date beside the word born is a date of birth, also if only the date is covered")
  func birthday() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("b")
      desk.scroll(0, 675, to: 500)
      desk.hand.drag(from: desk.hand.onPage(0, 270, 675), to: desk.hand.onPage(0, 330, 675))
      #expect(desk.marks().first?.blackout?.text == "9 June 1994")
      @MainActor func title() -> String? {
        desk.desk.margin.notes.first { $0.kind == .heldDetail }?.title
      }
      #expect(title() == "Date of birth")
      desk.hand.command("z")
      desk.hand.drag(from: desk.hand.onPage(0, 238, 675), to: desk.hand.onPage(0, 330, 675))
      #expect(
        desk.marks().first?.blackout?.text == "Born 9 June 1994" && title() == "Date of birth")
      desk.hand.command("z")
      // The day it begins is only a date.
      desk.hand.drag(from: desk.hand.onPage(0, 240, 392), to: desk.hand.onPage(0, 315, 392))
      #expect(desk.marks().first?.blackout?.text?.contains("March 2027") == true)
      #expect(title() == "Date")
    }
  }

  @Test(
    "What is shown has no loose punctuation",
    arguments: [
      ("Nora Ellis,", "Nora Ellis"), ("“Nora”.", "Nora"), ("(555) 0104", "(555) 0104"),
      ("(Nora Ellis)", "Nora Ellis"), ("Ellis)", "Ellis"), ("(Nora", "Nora"), ("...", "..."),
      ("$1,940.00;", "$1,940.00"), ("555-0104", "555-0104"), ("[4] a", "[4] a"), ("", ""),
    ])
  func loosePunctuation(text: String, shown: String) {
    #expect(text.withoutLoosePunctuation == shown)
  }

  @Test("Only the words that belong to a date say what it is")
  func wordsBesideADate() {
    func word(_ text: String, _ x: CGFloat, _ y: CGFloat = 500, line: Int = 0) -> PageWord {
      PageWord(text, in: CGRect(x: x, y: y, width: 40, height: 12), line: line)
    }
    let area = CGRect(x: 200, y: 500, width: 80, height: 12)
    let beside = [
      word("Born", 10), word("1994,", 55), word("married", 100), word("on", 150),
      word("3", 200), word("later", 300), word("Birth", 210, 515, line: 1),
      word("far", 210, 560, line: 2), word("left", 10, 485, line: 3),
    ].beside(area).map(\.text)
    #expect(beside == ["on", "married", "Birth"])
  }
}
