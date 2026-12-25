import CoreGraphics
import Foundation
import PDFKit
import Testing

@testable import MarginApp
@testable import MarginCore

/// What a drag with *Black out* covers, and that the app knows what lies under it. With a hand and a window it is in
/// `CoveringTypedTests`.
@MainActor
@Suite("Words to cover", .serialized)
struct WordsToCoverTests {
  // MARK: Forms

  /// *Tenant* and *Date* are printed, and what was filled in between them comes last in the file.
  private func form(_ how: String) throws -> Data {
    let sentence: [CoverDesk.Print] = [("Signed for Grace Young in spring", 72, 700)]
    let labels: [CoverDesk.Print] = [
      ("Tenant", 72, 700), ("Date", 320, 700), ("The home is kept in good repair", 72, 660),
    ]
    if how == "printed after the labels" {
      return try CoverDesk.pdf([labels + [("Grace Young", 130, 700)], sentence])
    }
    let paper = try #require(PDFDocument(data: CoverDesk.pdf([labels, sentence])))
    let field = PDFAnnotation(
      bounds: CGRect(x: 130, y: 694, width: 170, height: 20), forType: .widget, withProperties: nil)
    (field.widgetFieldType, field.fieldName, field.widgetStringValue) = (.text, "tenant", "Grace Young")
    field.font = NSFont(name: "Helvetica", size: 12)
    try #require(paper.page(at: 0)).addAnnotation(field)
    let isFlat = how == "a field that became print"
    return try #require(
      paper.dataRepresentation(options: isFlat ? [PDFDocumentWriteOption.burnInAnnotationsOption: true] : [:]))
  }

  @Test(
    "A drag from one label to the next covers the name between them, and page 2 is asked about it",
    arguments: ["a field", "a field that became print", "printed after the labels"],
    [(80, 335), (60, 560), (80, 190), (140, 335), (134, 190)] as [(CGFloat, CGFloat)])
  func fromLabelToLabel(_ how: String, _ way: (from: CGFloat, to: CGFloat)) async throws {
    let desk = try CoverDesk(form(how))
    try await desk.drag(from: CGPoint(x: way.from, y: 704), to: CGPoint(x: way.to, y: 705))
    #expect(desk.black.joined(separator: " ").contains("Grace Young"), "\(desk.black)")
    #expect(!desk.black.joined().contains("repair"), "nothing on another line: \(desk.black)")
    #expect(try await desk.question()?.contains("“Grace Young”") == true)
    await desk.close()
  }

  @Test("On two lines a drag covers what a reader comes to between its ends, as before")
  func overTwoLines() async throws {
    let desk = try CoverDesk(
      CoverDesk.pdf([[("The home is let to Mark", 72, 700), ("Wood for one year", 72, 684), ("from May on", 72, 668)]]))
    try await desk.drag(from: CGPoint(x: 185, y: 704), to: CGPoint(x: 80, y: 688))
    #expect(desk.black == ["Mark", "Wood"])
    await desk.close()
  }

  // MARK: Rows and frames

  @Test(
    "A drag along a row of a table covers both lines of the cell between its ends, and page 2 is asked about them",
    arguments: [false, true])
  func cellOfTwoLines(isFromTheTop: Bool) async throws {
    for (from, to) in [(56, 540), (540, 56), (36, 590)] as [(CGFloat, CGFloat)] {
      // As a browser sets it: the day and the sum stand in the middle beside the two lines, or beside the upper one if
      // somebody asked for that. Then they are read after everything else.
      let up: CGFloat = isFromTheTop ? 9 : 0
      let desk = try CoverDesk(
        CoverDesk.pdf([
          [
            ("02.06.", 48, 740 + up), ("Card payment", 130, 749), ("Bakery at the harbour", 130, 731),
            ("-4.20", 520, 740 + up), ("03.06.", 48, 690 + up), ("Transfer to Whitlock Ellis", 130, 699),
            ("DE89 3704 0044 0532 0130 00", 130, 681), ("-950.00", 520, 690 + up), ("05.06.", 48, 640 + up),
            ("Standing order", 130, 649), ("Electricity", 130, 631),
          ], [("The flat is let to Whitlock Ellis, DE89 3704 0044 0532 0130 00", 72, 700)],
        ]))
      try await desk.drag(from: CGPoint(x: from, y: 694 + up), to: CGPoint(x: to, y: 694 + up))
      let row = ["03.06.", "Transfer to Whitlock Ellis", "DE89 3704 0044 0532 0130 00", "-950.00"]
      #expect(try await covered(desk) == row.flatMap { $0.split(separator: " ").map(String.init) }.sorted())
      #expect(try await desk.question() != nil)
      await desk.close()
    }
  }

  @Test(
    "A frame around a text that was typed here covers all of its lines, however they stand",
    arguments: TextAlignment.allCases,
    [130, 190, 250] as [CGFloat])
  func frameAroundTyped(_ alignment: TextAlignment, _ width: CGFloat) async throws {
    for text in [
      "Whitlock Ellis\n14 Alder Lane, Flat 9 near the old harbour\nOttawa",
      "Please write to whitlock.ellis-moreno@harbour-housing.example or call 555 0104 after six",
    ] {
      let desk = try CoverDesk("Dear neighbours", "Mail:")
      var note = TextNote(text, topLeft: CGPoint(x: 130, y: 512), width: width, size: 12)
      note.look = PrintLook(font: "Helvetica")
      note.alignment = alignment
      desk.model.add(Mark(.text(note)), to: desk.page(0).id)
      let (box, words) = (note.frame, try #require(desk.page(0).typed.first).words)
      let corners = [CGPoint(x: box.minX - 5, y: box.maxY + 1), CGPoint(x: box.maxX + 2, y: box.minY - 1)]
      try await desk.drag(from: corners[0], to: corners[1])
      #expect(isBlack(words.flatMap(\.areas), on: desk.page(0)), "\(desk.black)")
      await desk.close()
    }
  }

  @Test("A frame around the rows of a form covers the answers, whoever filled them in", arguments: [true, false])
  func frameAroundRows(_ isTyped: Bool) async throws {
    let (labels, answers) = (["Name", "Address", "Phone"], ["Whitlock Ellis", "14 Alder Lane, Ottawa", "555 0104"])
    func rows(_ texts: [String], _ x: CGFloat) -> [CoverDesk.Print] {
      texts.enumerated().map { ($1, x, 700 - CGFloat($0) * 26) }
    }
    let rent: [CoverDesk.Print] = [("The rent is due on the first of the month.", 72, 590)]
    let desk = try CoverDesk(CoverDesk.pdf([rows(labels, 72) + rent + (isTyped ? [] : rows(answers, 260))]))
    for (text, x, y) in isTyped ? rows(answers, 260) : [] {
      desk.model.add(.text(text, at: CGPoint(x: x, y: y + 12), on: desk.page(0), size: 12), to: desk.page(0).id)
    }
    try await desk.drag(from: CGPoint(x: 62, y: 716), to: CGPoint(x: 420, y: 642))
    let words = try await desk.words().filter { $0.area.minY > 620 }
    #expect(words.count == 11 && isBlack(words.map(\.area), on: desk.page(0)), "\(desk.black)")
    #expect(!desk.black.joined().contains("rent"))
    await desk.close()
  }

  // MARK: One order

  /// Who filled in the form: its fields, whoever printed it, or somebody with this app.
  nonisolated static let hands = ["fields", "print after everything else", "typed here"]

  private nonisolated static let rows = [
    ("Name", "Whitlock Ellis"), ("Address", "14 Alder Lane"), ("Phone", "555 0104"), ("Signature", ""),
  ]

  /// Labels and answers with 26 points from one row to the next, and a sentence under them.
  private func filledForm(by hand: String) throws -> CoverDesk {
    func rows(_ texts: [String], _ x: CGFloat) -> [CoverDesk.Print] {
      texts.enumerated().filter { !$1.isEmpty }.map { ($1, x, 700 - CGFloat($0) * 26) }
    }
    let answers = rows(Self.rows.map(\.1), 160)
    let labels = rows(Self.rows.map(\.0), 72) + [("The rent is due on the first of the month.", 72, 590)]
    guard hand == "fields" else {
      let desk = try CoverDesk(CoverDesk.pdf([labels + (hand == "typed here" ? [] : answers)]))
      for (text, x, y) in hand == "typed here" ? answers : [] {
        desk.model.add(.text(text, at: CGPoint(x: x, y: y + 12), on: desk.page(0), size: 12), to: desk.page(0).id)
      }
      return desk
    }
    let paper = try #require(PDFDocument(data: CoverDesk.pdf([labels])))
    for (index, answer) in answers.enumerated() {
      let field = PDFAnnotation(
        bounds: CGRect(x: answer.x - 2, y: answer.y - 5, width: 200, height: 20), forType: .widget, withProperties: nil)
      (field.widgetFieldType, field.fieldName, field.widgetStringValue) = (.text, "answer \(index)", answer.text)
      field.font = NSFont(name: "Helvetica", size: 12)
      try #require(paper.page(at: 0)).addAnnotation(field)
    }
    return try CoverDesk(try #require(paper.dataRepresentation()))
  }

  /// The words that are all black, in no order.
  private func covered(_ desk: CoverDesk) async throws -> [String] {
    try await desk.words().filter { isBlack([$0.area], on: desk.page(0)) }.map(\.text).sorted()
  }

  @Test("In a filled form a drag over two rows covers these rows and no other, whoever filled it in", arguments: hands)
  func twoRows(_ hand: String) async throws {
    let (label, answer) = (CGPoint(x: 80, y: 704), CGPoint(x: 205, y: 678))
    let first = ["Name", "Whitlock", "Ellis", "Address", "14", "Alder"]
    let second = ["Address", "14", "Alder", "Lane", "Phone", "555"]
    for (from, to, words) in [
      (label, answer, first), (answer, label, first),
      // From a row to the next, where the answers have to be looked for in the other order.
      (CGPoint(x: 80, y: 678), CGPoint(x: 170, y: 652), second),
      (CGPoint(x: 170, y: 652), CGPoint(x: 80, y: 678), second),
    ] {
      let desk = try filledForm(by: hand)
      try await desk.drag(from: from, to: to)
      #expect(try await covered(desk) == words.sorted(), "\(from) \(to)")
      await desk.close()
    }
  }

  @Test(
    "The words of fields stand where a reader comes to them, as what was typed here does",
    arguments: ["fields", "typed here"])
  func order(_ hand: String) async throws {
    let desk = try filledForm(by: hand)
    let words = try await desk.words().map(\.text)
    #expect(
      words.prefix(11) == [
        "Name", "Whitlock", "Ellis", "Address", "14", "Alder", "Lane", "Phone", "555", "0104", "Signature",
      ])
    await desk.close()
  }

  // MARK: Long words

  nonisolated static let longWords = [
    "Müller-Lüdenscheidt", "grace.young-harbour@universitaetsklinik-freiburg.example", "GB29NWBK60161331926819",
  ]

  /// Typed in a narrow text, so that the word goes on in the next line.
  private func typed(_ word: String, on index: Int, of desk: CoverDesk) throws -> [CGRect] {
    var note = TextNote("Frau \(word) am Hafen", topLeft: CGPoint(x: 72, y: 700), width: 105, size: 14)
    note.look = PrintLook(font: "Helvetica")
    desk.model.add(Mark(.text(note)), to: desk.page(index).id)
    let areas = try #require(desk.page(index).typed.first?.words.first { $0.text == word }).areas
    #expect(areas.count > 1)
    return areas
  }

  private func isBlack(_ areas: [CGRect], on page: Page) -> Bool {
    let black = page.blackAreas
    return areas.allSatisfy { area in black.contains { $0.contains(area.insetBy(dx: 0.5, dy: 0.5)) } }
  }

  @Test("A long typed word is covered on all of its lines, wherever the drag or the click is", arguments: longWords)
  func longWord(_ word: String) async throws {
    for line in [0, 1] {
      let desk = try CoverDesk("Mail:", "Mail:")
      let areas = try typed(word, on: 0, of: desk)
      let middle = CGPoint(x: areas[line].midX, y: areas[line].midY)
      try await desk.drag(from: middle, to: middle)
      #expect(isBlack(areas, on: desk.page(0)), "\(desk.page(0).blackAreas) \(areas)")
      #expect(desk.black.contains(word))
      await desk.close()
    }
    // Over all that was typed there.
    let desk = try CoverDesk("Mail:", "Mail:")
    let areas = try typed(word, on: 0, of: desk)
    let frame = try #require(desk.page(0).marks.first).frame
    try await desk.drag(
      from: CGPoint(x: frame.minX - 2, y: frame.maxY - 2), to: CGPoint(x: frame.maxX, y: frame.minY + 4))
    let words = try #require(desk.page(0).typed.first).words
    #expect(isBlack(areas + words.flatMap(\.areas), on: desk.page(0)))
    await desk.close()
  }

  @Test("Black over the second line of a long typed word is black over the word", arguments: longWords)
  func secondLine(_ word: String) async throws {
    let desk = try CoverDesk("Mail:", "Mail: \(word.folding(options: .diacriticInsensitive, locale: nil))")
    let areas = try typed(word, on: 0, of: desk)
    desk.model.blackOut([Cover(area: areas[1].insetBy(dx: -2, dy: -1))], on: desk.page(0).id)
    try await desk.settle()
    #expect(desk.black == [word])
    #expect(try await desk.question() != nil)
    await desk.close()
  }

  @Test("*Black out there too* covers a long typed word on all of its lines")
  func coverItToo() async throws {
    let word = "Müller-Lüdenscheidt"
    let desk = try CoverDesk("Frau Muller-Ludenscheidt am Hafen", "Mail:")
    let areas = try typed(word, on: 1, of: desk)
    try await desk.click("Muller-Ludenscheidt")
    try await desk.until("the offer") { desk.model.message?.action == "Black out there too" }
    desk.model.messages.endShown(.action)
    #expect(isBlack(areas, on: desk.page(1)), "\(desk.page(1).blackAreas) \(areas)")
    await desk.close()
  }

  // MARK: Pages that lie on their side

  @Test("A drag goes along a line that runs up or down the page, and stays on it", arguments: 0..<4)
  func alongTheLine(_ turn: Int) async throws {
    let desk = try CoverDesk(
      CoverDesk.pdf([
        [
          ("The flat at the harbour is let to Grace Young from the first of June", 72, 700), ("Mark Wood", 72, 684),
          ("and the rent is to be paid on the first of the month at the bank", 72, 668),
        ]
      ]))
    let size = desk.page(0).size
    desk.model.change { $0.turn([$0.pages[0].id], by: QuarterTurn(turn)) }
    let way = QuarterTurn(turn).transform(on: size)
    let flat = try await desk.words().map { ($0.text, $0.area.applying(way.inverted())) }
    let (first, last) = (
      try #require(flat.first { $0.0 == "Grace" }).1, try #require(flat.first { $0.0 == "Young" }).1
    )
    try await desk.drag(
      from: CGPoint(x: first.midX, y: first.midY).applying(way), to: CGPoint(x: last.midX, y: last.midY).applying(way))
    // Past the end of a short line.
    try await desk.drag(from: CGPoint(x: 76, y: 688).applying(way), to: CGPoint(x: 210, y: 688).applying(way))
    #expect(desk.black == ["Grace Young", "Mark Wood"], "\(desk.black)")
    let areas = [first, last].map { $0.applying(way) }
    #expect(isBlack(areas, on: desk.page(0)))
    await desk.close()
  }

  @Test("On a page that was scanned crooked a drag stays on its line")
  func crookedLine() throws {
    // Three lines of six words that climb by a third of a line from one word to the next.
    func word(_ line: Int, _ place: Int) -> PageWord {
      let (x, y) = (72 + CGFloat(place) * 60, 700 - CGFloat(line) * 18 + CGFloat(place) * 6)
      return PageWord("\(line)-\(place)", in: CGRect(x: x, y: y, width: 50, height: 13), line: line)
    }
    let words = [0, 1, 2].flatMap { line in (0..<6).map { word(line, $0) } }
    for line in 0..<3 {
      let (first, last) = (words[line * 6].area, words[line * 6 + 5].area)
      let covers = try #require(
        CoveringDrag(from: line * 6, on: CGPoint(x: first.midX, y: first.midY), among: words)
      ).covers(to: CGPoint(x: last.midX, y: last.midY))
      #expect(covers.count == 1 && (0..<6).allSatisfy { covers[0].area.contains(words[line * 6 + $0].area) })
      // The black of a line that climbs is higher than the line, and what else lies under it is known.
      let under: [String] = words.filter { covers[0].area.hidesPart(of: $0.area) }.map(\.text)
      #expect(covers[0].text?.split(whereSeparator: \.isWhitespace).map(String.init) == under)
    }
  }
}
