import DeskKit
import Foundation
import MarginCore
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
  private func questions(_ rows: [(asked: String, boxes: [String], field: String?)]) throws -> Data {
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
