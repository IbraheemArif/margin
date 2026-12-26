import CoreGraphics
import Foundation
import MarginApp
import MarginCore

/// A form as dense as those of an office: 25 blanks on each page, each with its label at its left. It can lie in the
/// middle of a long document, as an application does in a handbook.
public struct DenseForm: FormReading {
  public static let rows = 25
  /// What the lines of each page ask for, from the top. Ten of them are things that people save.
  public static let names: [(name: String, detail: DetailKind?)] = [
    ("Your name", .name), ("First name", .givenName), ("Last name", .familyName), ("Phone", .phone),
    ("Email", .email), ("Address", .address), ("City", .city), ("Postcode", .postcode),
    ("City and postcode", .cityAndPostcode), ("Date", nil), ("Employer", nil), ("Position", nil),
    ("Works there since", nil), ("Income a month", nil), ("Landlord before", nil), ("Lived there since", nil),
    ("Reason for leaving", nil), ("Pets", nil), ("Vehicles", nil), ("Number plate", nil), ("Bank", nil),
    ("Account holder", nil), ("Reference", nil), ("Their phone", nil), ("Remarks", nil),
  ]

  /// Where a line is, measured down from the top of the page: the line itself is the foot of it.
  public static func line(_ row: Int) -> CGRect {
    CGRect(x: 210, y: 96 + CGFloat(row) * 26, width: 330, height: 18)
  }

  /// Which pages of the document are the form, counted from 0.
  public let pages: Range<Int>

  /// - Parameters:
  ///   - count: How many pages the form has.
  ///   - first: The page of the document that it begins on, counted from 0.
  public init(_ count: Int, from first: Int = 0) { pages = first..<first + count }

  /// The details that the form asks for, as somebody has saved them.
  public static var details: [DetailKind: String] {
    Engines.nora.merging([.email: "nora@example.com"]) { first, _ in first }
  }

  public func read(_ page: Page, isAsked: Bool) async throws -> FormPage {
    guard let (_, index) = page.source, pages.contains(index) else { return FormPage([]) }
    let blanks = Self.names.enumerated().map { row, asked in
      let line = Self.line(row)
      var blank = FormBlank(
        id: "row \(row)", kind: .line,
        area: CGRect(x: line.minX, y: 792 - line.maxY, width: line.width, height: line.height).applying(page.fromFile),
        name: asked.name, detail: asked.detail)
      if asked.name == "Date" { blank.date = DateAsked() }
      return blank
    }
    return FormPage(blanks, isClearlyForm: true)
  }

  public func blank(at point: CGPoint, on page: Page) async throws -> FormBlank? { nil }
}

extension Papers {
  /// The paper of `DenseForm`: `count` pages of it, among `all` pages of a report if that is more.
  public static func denseForm(_ count: Int, from first: Int = 0, among all: Int? = nil) -> Data {
    let words =
      "the tenant agrees to pay the sum that was agreed on the first day of each month and to keep the rooms in good repair "
    return pdf(max(all ?? count, first + count)) { paper, number in
      guard (first..<first + count).contains(number - 1) else {
        paper.write("Part \(number)", .display(31), at: (71, 100))
        return paper.paragraph(
          String(repeating: words, count: 28), .serif(11), in: CGRect(x: 72, y: 130, width: 468, height: 590),
          leading: 14.5)
      }
      paper.write("Application, page \(number - first)", .display(22), at: (72, 70))
      for (row, asked) in DenseForm.names.enumerated() {
        let area = DenseForm.line(row)
        paper.line(area.minX, area.maxY, area.width)
        paper.write(asked.name, .plain(9.5), at: (72, area.maxY - 2))
      }
    }
  }
}

extension Engines {
  /// The stand-ins with a dense form, for a made-up person whose details fit ten of its lines on each page.
  @MainActor
  public static func dense(_ form: DenseForm) -> Engines {
    var engines = Engines.standIns(Keeper(WorkInMemory(details: DenseForm.details)))
    engines.forms = form
    return engines
  }
}

/// A form whose labels stand over their lines, ten on each page, each line as wide as the print.
public struct StackedForm: FormReading {
  /// Where a line is, measured down from the top of the page: the line itself is the foot of it.
  public static func line(_ row: Int) -> CGRect {
    CGRect(x: 72, y: 118 + CGFloat(row) * 62, width: 468, height: 22)
  }

  public let pages: Int

  public init(_ pages: Int) { self.pages = pages }

  public func read(_ page: Page, isAsked: Bool) async throws -> FormPage {
    guard let (_, index) = page.source, index < pages else { return FormPage([]) }
    let blanks = DenseForm.names.prefix(10).enumerated().map { row, asked in
      let line = Self.line(row)
      var blank = FormBlank(
        id: "row \(row)", kind: .line,
        area: CGRect(x: line.minX, y: 792 - line.maxY, width: line.width, height: line.height).applying(page.fromFile),
        name: asked.name, detail: asked.detail)
      if asked.name == "Date" { blank.date = DateAsked() }
      return blank
    }
    return FormPage(blanks, isClearlyForm: true)
  }

  public func blank(at point: CGPoint, on page: Page) async throws -> FormBlank? { nil }
}

extension Papers {
  /// The paper of `StackedForm`.
  public static func stackedForm(_ count: Int) -> Data {
    pdf(count) { paper, number in
      paper.write("Registration, part \(number)", .display(22), at: (72, 70))
      for (row, asked) in DenseForm.names.prefix(10).enumerated() {
        let area = StackedForm.line(row)
        paper.write(asked.name, .plain(9.5), at: (area.minX, area.minY - 5))
        paper.line(area.minX, area.maxY, area.width)
      }
    }
  }
}

extension Engines {
  /// The stand-ins with a form whose blanks are given, for the same made-up person.
  @MainActor
  public static func known(_ form: any FormReading) -> Engines {
    var engines = Engines.standIns(Keeper(WorkInMemory(details: DenseForm.details)))
    engines.forms = form
    return engines
  }

  /// The app's own engines, which find the blanks of any paper, for the same made-up person. Nothing is written anywhere.
  @MainActor
  public static func reading() -> Engines { .real(Keeper(WorkInMemory(details: DenseForm.details))) }
}
