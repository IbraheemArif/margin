import AppKit
import DeskKit
import MarginCore
import MarginUI
import PDFKit
import Testing

@testable import MarginApp

// What is private, wherever on a page it stands.

extension WindowTests {
  @Test("After private details were covered the margin goes on saying that the pages want to be read once more")
  func readItOnceMore() async throws {
    try await Desk.work(.agreement) { desk in
      let model = desk.model
      model.beginHiding()
      desk.hand.wait(20) { model.hiding?.progress == nil }
      let count = try #require(model.hiding?.covered.count)
      model.hideWhatWasFound()
      #expect(model.marginIsOpen && model.message == nil)
      #expect(model.head.detail == "\(count) details blacked out. Read it again.")
      model.undo()
      // Where the margin is closed a message says it.
      model.beginHiding()
      desk.hand.wait(20) { model.hiding?.progress == nil }
      model.switchMargin()
      model.hideWhatWasFound()
      #expect(!model.marginIsOpen && model.message?.detail == Words.current.hiding.readAgain)
      model.switchMargin()
      model.undo()
      #expect(model.message == nil)
      // What somebody covered by hand was looked at, and the head says what is left to do again.
      model.blackOut([Cover(area: CGRect(x: 60, y: 700, width: 80, height: 20))], on: desk.pages[0].id)
      #expect(model.heldDetailCount == 1 && model.head.detail == "Your signature is missing.")
    }
  }

  @Test("What was typed into a PDF elsewhere is found, offered and covered like print, and not read aloud under black")
  func wordsInFields() async throws {
    try await Desk.work(.nothing) { desk in
      let paper = try #require(PDFDocument(data: Papers.agreement()))
      for (index, turn) in [(0, 0), (1, 90)] {
        let page = try #require(paper.page(at: index))
        page.rotation = turn
        let field = PDFAnnotation(
          bounds: CGRect(x: 60, y: 400, width: 200, height: 22), forType: .widget, withProperties: nil)
        (field.widgetFieldType, field.fieldName, field.widgetStringValue) = (
          .text, "who \(index)", "Passport 5550104728"
        )
        page.addAnnotation(field)
        let note = PDFAnnotation(
          bounds: CGRect(x: 300, y: 400, width: 200, height: 22), forType: .freeText, withProperties: nil)
        (note.contents, note.font) = ("olive.penn@example.com", .systemFont(ofSize: 12))
        page.addAnnotation(note)
      }
      let file = try desk.files.add(try #require(paper.dataRepresentation()), named: "Fields.pdf")
      #expect(desk.hand.open(file))
      let model = desk.model
      model.beginHiding()
      desk.hand.wait(20) { model.hiding?.progress == nil }
      let found = try #require(model.hiding).covered
      for page in desk.pages.prefix(2) {
        for (text, x) in [("5550104728", 60.0), ("olive.penn@example.com", 300)] {
          let field = CGRect(x: x, y: 400, width: 200, height: 22).applying(page.fromFile).insetBy(dx: -4, dy: -4)
          let isFound = found.contains { item in
            item.place.page == page.id && item.place.text.contains(text) && item.place.areas.allSatisfy(field.contains)
          }
          #expect(isFound, "\(text)")
        }
        // Names are found as well where the lines run from top to bottom.
        #expect(found.contains { $0.place.page == page.id && $0.place.text == "Nora Ellis" })
        #expect(!found.contains { $0.place.text.contains("Whitlock Nora") })
      }
      // Nothing is covered before somebody has looked, and what was found belongs to the pages as they were.
      model.turnPages([desk.pages[2].id])
      #expect(model.hiding == nil && model.message?.title == Words.current.hiding.outdated)
      model.undo()
      model.beginHiding()
      desk.hand.wait(20) { model.hiding?.progress == nil }
      model.hideWhatWasFound()
      desk.hand.wait { !desk.desk.wordsAreMissing }
      let heard = desk.desk.accessibility.elements[0].accessibilityValue() as? String ?? ""
      #expect(heard.contains("Rental agreement") && !heard.contains("5550104728") && !heard.contains("penn@"))

      // Nor is any of it in a copy, also after the pages were turned, cropped and moved.
      model.turnPages([desk.pages[1].id])
      model.change { [page = desk.pages[0].id] in try $0.crop([page: CGRect(x: 40, y: 60, width: 540, height: 500)]) }
      model.movePages([desk.pages[2].id], to: 0)
      desk.hand.command("s")
      #expect(desk.hand.wait(60) { model.checked != nil })
      let copy = try #require(model.checked?.data)
      let text = try #require(PDFDocument(data: copy)?.string)
      #expect(text.contains("Rental agreement"))
      for secret in ["Nora", "5550104728", "penn@example"] {
        #expect(!text.contains(secret) && copy.range(of: Data(secret.utf8)) == nil, "\(secret)")
      }
      desk.hand.press(.escape)
      for _ in 0..<4 { model.undo() }

      // The number is printed on page 1, and stands in a field of both.
      model.blackOut(
        [Cover(area: CGRect(x: 60, y: 100, width: 160, height: 26), text: "5550104728")], on: desk.pages[0].id)
      #expect(desk.hand.wait { model.isSaid(SameElsewhere.id) })
      let places = model.offers.flatMap(\.places).map(\.place)
      #expect(
        places.count(where: { $0.page == desk.pages[0].id }) >= 2 && places.contains { $0.page == desk.pages[1].id })
    }
  }

  @Test("Black that is pasted on a page before its words were read learns what it covers")
  func pastedBeforeReading() async throws {
    try await Desk.report(60) { desk in
      let page = desk.pages[55]
      #expect(desk.model.texts.text(on: page) == nil)
      desk.model.currentPage = page.id
      desk.model.paste([.blackout(CGRect(x: 40, y: 400, width: 500, height: 300))])
      #expect(desk.hand.wait { desk.marks(55).first?.blackout?.text?.isEmpty == false })
    }
  }

  /// Reads all pages but one.
  private struct HalfBlind: PageReading {
    let reader: any PageReading
    let blindOn: CGFloat
    var canStraighten: Bool { false }
    func words(on page: Page) async throws -> [PageWord] {
      if page.size.width == blindOn { throw Problem.unreadablePicture }
      return try await reader.words(on: page)
    }
    func search(for text: String, in pages: [Page]) async throws -> FoundWords { FoundWords() }
    func places(sameAs text: String, in pages: [Page]) async throws -> [FoundPlace] { [] }
    func suggestions(in pages: [Page]) async throws -> [HidingSuggestion] { [] }
    func name(for text: String) -> String { reader.name(for: text) }
    func straightened(_ page: Page) async throws -> StraightPage? { nil }
  }

  @Test("A page that couldn't be looked through for private details is named")
  func pageThatWasNotRead() async throws {
    try await Desk.onRunLoop {
      let files = try SampleFiles()
      defer { files.delete() }
      var engines = Engines.samples()
      engines.pages = HalfBlind(reader: engines.pages, blindOn: 500)
      let paper = try #require(PDFDocument(data: Papers.agreement()))
      paper.page(at: 1)?.setBounds(CGRect(x: 0, y: 0, width: 500, height: 700), for: .mediaBox)
      let hand = Hand(engines: engines, size: Hand.usualSize)
      defer { hand.close() }
      #expect(hand.open(try files.add(try #require(paper.dataRepresentation()), named: "Half.pdf")))
      hand.model.beginHiding()
      hand.wait(20) { hand.model.hiding?.progress == nil }
      hand.model.hideWhatWasFound()
      #expect(hand.model.message?.detail?.hasPrefix("Page 2 couldn’t be looked through.") == true)
    }
  }
}
