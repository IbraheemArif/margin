import DeskKit
import Foundation
import MarginCore
import MarginUI
import PDFKit
import Testing

@testable import MarginApp

/// The blanks the way the app finds them, from what is printed.
@Suite struct FormFinderTests {
  private func page(_ paper: Data) throws -> Page {
    let file = try SourceFile(contents: paper, from: URL(filePath: "/nowhere/Paper.pdf"))
    return Packet(file).pages[0]
  }

  @Test("A form is known as one, and its blanks have the names that are printed beside them")
  func form() async throws {
    let page = try page(Papers.form())
    let found = try await FormFinder().read(page, isAsked: false)
    #expect(found.isClearlyForm)
    let counted = found.blanks.filter { !$0.isOptional }
    for name in ["Your name", "Phone", "Address", "City", "Postcode"] {
      #expect(counted.contains { $0.name == name }, "\(name) in \(found.blanks.map(\.name))")
    }
    // The same blanks have the same names the next time, or answers would lose their place.
    let again = try await FormFinder().read(page, isAsked: true)
    #expect(again.blanks.map(\.id) == found.blanks.map(\.id) && Set(found.blanks.map(\.id)).count == found.blanks.count)
  }

  @Test("A statement is no form, and someone can still write where they click")
  func statement() async throws {
    let page = try page(Papers.statement())
    #expect(try await FormFinder().read(page, isAsked: false).isClearlyForm == false)
    #expect(try await FormFinder().blank(at: CGPoint(x: 180, y: 352), on: page) != nil)
  }

  @Test("What is written stands over the line and inside the blank")
  func placing() async throws {
    let page = try page(Papers.form())
    for blank in try await FormFinder().read(page, isAsked: true).blanks where blank.kind == .line {
      let placed = AnswerSetting.placement(of: "Nora Ellis", in: blank, on: page)
      guard case .letters(let runs, let size, _) = placed.place else {
        #expect(Bool(false), "nothing was placed in \(blank.name)")
        continue
      }
      #expect(size >= 7 && runs.allSatisfy { blank.area.insetBy(dx: -1, dy: -3).contains($0.origin) })
    }
  }
}

extension FormFinderTests {
  /// On a page that leans by a degree and a half, the right end of a line is 10 points higher than its left one.
  @Test func rowsOfACrookedPageGoFromLeftToRight() {
    let lean = 1.5 * CGFloat.pi / 180
    func blank(_ name: String, _ x: CGFloat, _ y: CGFloat) -> FormBlank {
      let area = CGRect(x: x, y: y + (x + 80) * tan(lean) - 8, width: 160, height: 16)
      return FormBlank(id: name, kind: .line, area: area, name: name)
    }
    let blanks = [
      blank("Date of birth", 330, 600), blank("Full name", 50, 600), blank("Email", 330, 560), blank("Mobile", 50, 560),
    ]
    #expect(blanks.inRows(leaning: lean).map(\.name) == ["Full name", "Date of birth", "Mobile", "Email"])
    #expect(
      Array(blanks.reversed()).inRows(leaning: lean).map(\.name) == ["Full name", "Date of birth", "Mobile", "Email"])
  }
}

extension FormFinderTests {
  /// Boxes in rows, with what is printed beside them, and as fields of a form if they have a name.
  fileprivate func questions(_ rows: [(asked: String, boxes: [String], field: String?)]) throws -> Data {
    let data = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: 612, height: 792)
    let consumer = try #require(CGDataConsumer(data: data))
    let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
    context.beginPDFPage(nil)
    func write(_ text: String, _ x: CGFloat, _ y: CGFloat) {
      context.textPosition = CGPoint(x: x, y: y)
      let font = CTFontCreateWithName("Helvetica" as CFString, 10, nil)
      let words = NSAttributedString(string: text, attributes: [.init(kCTFontAttributeName as String): font])
      CTLineDraw(CTLineCreateWithAttributedString(words), context)
    }
    func place(_ row: Int, _ index: Int) -> CGRect {
      CGRect(x: 400 + CGFloat(index) * 55, y: 650 - CGFloat(row) * 30, width: 9, height: 9)
    }
    for (row, question) in rows.enumerated() {
      write(question.asked, 45, 651 - CGFloat(row) * 30)
      for (index, name) in question.boxes.enumerated() {
        context.stroke(place(row, index))
        write(name, place(row, index).maxX + 4, 651 - CGFloat(row) * 30)
      }
    }
    context.endPDFPage()
    context.closePDF()
    let document = try #require(PDFDocument(data: data as Data))
    for (row, question) in rows.enumerated() {
      for index in question.boxes.indices {
        guard let field = question.field else { continue }
        let widget = PDFAnnotation(bounds: place(row, index), forType: .widget, withProperties: nil)
        widget.widgetFieldType = .button
        widget.widgetControlType = .radioButtonControl
        widget.fieldName = field
        widget.buttonWidgetStateString = "\(index)"
        document.page(at: 0)?.addAnnotation(widget)
      }
    }
    return try #require(document.dataRepresentation())
  }

  @Test("Yes and No answer one question, and so do the buttons of one field, but not boxes that only stand together")
  func oneOfSeveral() async throws {
    let paper = try questions([
      ("Are you taking any medicines?", ["Yes", "No"], nil), ("Do you have a heart condition?", ["Yes", "No"], nil),
      ("How do we reach you?", ["Letter", "Phone", "Email"], "reach"), ("Allergic to", ["Latex", "Nuts"], nil),
    ])
    let ticks = try await FormFinder().read(page(paper), isAsked: true).blanks.filter { $0.kind == .tick }
    let asked = ticks.map { [$0.name, $0.choice?.name ?? "-"] }
    #expect(
      asked == [
        ["Yes", "Are you taking any medicines?"], ["No", "Are you taking any medicines?"],
        ["Yes", "Do you have a heart condition?"], ["No", "Do you have a heart condition?"],
        ["Letter", "How do we reach you?"], ["Phone", "How do we reach you?"], ["Email", "How do we reach you?"],
        ["Latex", "-"], ["Nuts", "-"],
      ])
    #expect(Set(ticks.compactMap(\.choice?.id)).count == 3)
    // Whatever wants one of several ticked is left to do, and nobody has to have an allergy.
    #expect(ticks.filter(\.isOptional).map(\.name) == ["Latex", "Nuts"])
  }

  /// The page, with some of its boxes made the way many offices make them: `c1[0]`, `c1[1]`.
  private func numbered(_ states: [String]) throws -> Page {
    let paper = try questions([("Your filing status", states.map { "Status \($0)" }, nil)])
    let document = try #require(PDFDocument(data: paper))
    for (index, state) in states.enumerated() {
      let place = CGRect(x: 400 + CGFloat(index) * 55, y: 650, width: 9, height: 9)
      let widget = PDFAnnotation(bounds: place, forType: .widget, withProperties: nil)
      widget.widgetFieldType = .button
      widget.widgetControlType = .checkBoxControl
      widget.fieldName = "form.c1[\(index)]"
      widget.buttonWidgetStateString = state
      document.page(at: 0)?.addAnnotation(widget)
    }
    return try page(try #require(document.dataRepresentation()))
  }

  @Test("Numbered boxes that each stand for another answer are one question, and those that all say Yes are not")
  func numberedBoxes() async throws {
    let one = try await FormFinder().read(numbered(["1", "2", "3"]), isAsked: true).blanks.filter { $0.kind == .tick }
    #expect(one.count == 3 && Set(one.map(\.choice?.name)) == ["Your filing status"])
    let several = try await FormFinder().read(numbered(["Yes", "Yes", "Yes"]), isAsked: true).blanks
    #expect(several.filter { $0.kind == .tick }.allSatisfy { $0.choice == nil && $0.isOptional })
  }

  @Test("What only the app itself sees comes after what it stands beside or below, and no column is taken apart")
  func amongColumns() {
    func blank(_ name: String, _ x: CGFloat, _ y: CGFloat) -> FormBlank {
      FormBlank(id: name, kind: .line, area: CGRect(x: x, y: y, width: 160, height: 16), name: name)
    }
    let columns = [
      blank("Street", 50, 600), blank("City", 50, 560), blank("Requester", 330, 598), blank("Account", 50, 500),
    ]
    let more = [blank("Phone", 330, 540), blank("Date", 330, 501), blank("Name", 50, 700)]
    #expect(
      columns.joined(by: more, leaning: 0).map(\.name)
        == ["Name", "Street", "City", "Requester", "Phone", "Account", "Date"])
    // Plain rows stay plain rows.
    let rows = [blank("Name", 50, 600), blank("Phone", 330, 600), blank("Street", 50, 560)]
    #expect(
      rows.joined(by: [blank("City", 330, 560)], leaning: 0).map(\.name) == ["Name", "Phone", "Street", "City"])
  }

  @Test("On a German form today is written in German, whatever the language of the Mac")
  func dateOfAGermanForm() async throws {
    let text = [
      "Anmeldung zum Sommerkurs der Volkshochschule",
      "Bitte füllen Sie dieses Formular vollständig aus und geben Sie es",
      "vor dem Ende des Monats im Büro ab. Der Kurs beginnt am ersten Montag im",
      "Juli und dauert sechs Wochen. Wer nicht kommen kann, sagt spätestens eine",
      "Woche vorher ab, sonst wird die Gebühr nicht erstattet.",
    ]
    let data = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: 595, height: 842)
    let consumer = try #require(CGDataConsumer(data: data))
    let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
    context.beginPDFPage(nil)
    func write(_ text: String, _ x: CGFloat, _ y: CGFloat) {
      context.textPosition = CGPoint(x: x, y: y)
      let font = CTFontCreateWithName("Helvetica" as CFString, 10, nil)
      let words = NSAttributedString(string: text, attributes: [.init(kCTFontAttributeName as String): font])
      CTLineDraw(CTLineCreateWithAttributedString(words), context)
    }
    for (row, line) in text.enumerated() { write(line, 60, 760 - CGFloat(row) * 14) }
    context.setLineWidth(0.5)
    for (row, name) in ["Name", "Straße", "Telefon", "Datum"].enumerated() {
      let y = 620 - CGFloat(row) * 40
      write(name, 60, y + 6)
      context.stroke(CGRect(x: 140, y: y, width: 280, height: 20))
    }
    context.endPDFPage()
    context.closePDF()
    let blanks = try await FormFinder().read(page(data as Data), isAsked: true).blanks
    let date = try #require(blanks.first { $0.date != nil }, "\(blanks.map(\.name))")
    let christmas = Date(timeIntervalSince1970: 1_798_113_600)  // 24 December 2026, noon in London
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
    #expect(
      TodaysDate.ways(toFill: date, on: christmas, locale: Locale(identifier: "en_US"), calendar: calendar).first
        == "24. Dezember 2026")
  }

  /// Three boxes, and below them a row that is open at its right end and shared by two questions.
  private func sharedRow() throws -> Data {
    let data = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: 612, height: 792)
    let consumer = try #require(CGDataConsumer(data: data))
    let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
    context.beginPDFPage(nil)
    func write(_ text: String, _ x: CGFloat, _ y: CGFloat) {
      context.textPosition = CGPoint(x: x, y: y)
      let font = CTFontCreateWithName("Helvetica" as CFString, 10, nil)
      let words = NSAttributedString(string: text, attributes: [.init(kCTFontAttributeName as String): font])
      CTLineDraw(CTLineCreateWithAttributedString(words), context)
    }
    context.setLineWidth(0.5)
    for (row, name) in ["Name", "Street", "Telephone"].enumerated() {
      let y = 640 - CGFloat(row) * 40
      write(name, 60, y + 6)
      context.stroke(CGRect(x: 140, y: y, width: 280, height: 20))
    }
    for y in [480.0, 504] {
      context.strokeLineSegments(between: [CGPoint(x: 56, y: y), CGPoint(x: 420, y: y)])
    }
    context.strokeLineSegments(between: [CGPoint(x: 100, y: 480), CGPoint(x: 100, y: 504)])
    write("Here", 60, 488)
    write("Place", 104, 484)
    write("Date", 262, 484)
    context.endPDFPage()
    context.closePDF()
    return data as Data
  }

  @Test("What shares an open row with something else ends where the row does")
  func endsWithItsLine() async throws {
    let blanks = try await FormFinder().read(page(sharedRow()), isAsked: true).blanks
    #expect(blanks.map(\.name) == ["Name", "Street", "Telephone", "Place", "Date"])
    let (place, date) = (try #require(blanks.dropLast().last), try #require(blanks.last))
    #expect(place.area.maxX < 262 && place.area.width > 100, "\(place.area)")
    #expect(date.area.maxX > 405 && date.area.maxX <= 421, "\(date.area)")
  }
}

extension WindowTests {
  /// Works at a page with these questions, once it was looked through.
  private func atQuestions(
    _ rows: [(asked: String, boxes: [String], field: String?)], _ work: @escaping @MainActor (Hand) throws -> Void
  ) async throws {
    let paper = try FormFinderTests().questions(rows)
    try await Desk.onRunLoop {
      let file = FileManager.default.temporaryDirectory.appending(path: "questions-\(UUID().uuidString).pdf")
      try paper.write(to: file)
      defer { try? FileManager.default.removeItem(at: file) }
      let hand = Hand(engines: .real(Keeper(WorkInMemory())))
      defer { hand.close() }
      try #require(hand.open(file))
      try #require(hand.wait(20) { hand.model.lookedThrough.isEmpty && !hand.model.blanks.pages { _ in true }.isEmpty })
      hand.settle(0.3)
      try work(hand)
    }
  }

  @Test("A question waits like a blank until one of its boxes is ticked, for Tab, the count and the last look")
  func questionsWait() async throws {
    try await atQuestions([
      ("Are you taking any medicines?", ["Yes", "No"], nil), ("Do you have a heart condition?", ["Yes", "No"], nil),
      ("Allergic to", ["Latex", "Nuts"], nil),
    ]) { hand in
      let model = hand.model
      #expect(model.tool == nil, "nothing is there to write in")
      model.choose(.fill)
      #expect(model.waitingCount == 2)
      #expect(model.noteFacts.map(\.title) == ["Are you taking any medicines?", "Do you have a heart condition?"])
      @MainActor func lastLook() throws -> (rows: [LookRow], message: String) {
        model.send()
        try #require(hand.wait(20) { model.sheet != .lastLook(.working) })
        defer { model.closeSheet() }
        return switch model.sheet {
        case .lastLook(.attention(let rows, let message, _)): (rows, message)
        case .lastLook(.ready(let rows)): (rows, "")
        default: ([], "no last look")
        }
      }
      let before = try lastLook()
      #expect(before.message == "2 questions have no answer. You can still send it.")
      #expect(
        before.rows.contains(LookRow("Blanks left", "None", second: "2 questions have no answer", needsLook: true)))

      #expect(model.goToNextWaiting() && model.activeBlank.flatMap { model.blank(at: $0) }?.name == "Yes")
      let first = try #require(model.activeBlank)
      model.toggleTick(first)
      #expect(model.goToNextWaiting())
      #expect(model.waitingCount == 1)
      let second = try #require(model.activeBlank.flatMap { model.blank(at: $0) })
      #expect(second.choice?.name == "Do you have a heart condition?")
      #expect(try lastLook().message == "One question has no answer. You can still send it.")
      model.toggleTick(
        try #require(model.allBlanks.first { $0.blank.name == "No" && $0.blank.choice == second.choice }?.place))
      #expect(!model.goToNextWaiting())
      // As long as it is in hand its note stays, also with the answer in it.
      model.endTyping()
      #expect(model.waitingCount == 0)
      let after = try lastLook()
      #expect(after.message == "" && after.rows.contains(LookRow("Blanks left", "None")))
      // Whoever takes the tick away is asked again.
      hand.command("z")
      #expect(model.waitingCount == 1)
    }
  }
}
