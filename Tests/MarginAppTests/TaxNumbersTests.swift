import AppKit
import DeskKit
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

/// All numbers here belong to nobody: 987-65-4320 to 987-65-4329 are set aside for examples, and so are the others.
@Suite("Social security, social insurance and tax numbers")
struct TaxNumbersTests {
  private static func found(_ text: String) -> [String] {
    PrivateKinds.ranges(of: .tax, in: text).map { (text as NSString).substring(with: $0) }
  }

  @Test(
    "They are found by their form, or by the words before them",
    arguments: [
      ("987-65-4321", "987-65-4321"), ("Her number is 987-65-4320.", "987-65-4320"),
      ("987–65–4321", "987–65–4321"), ("987 - 65 - 4321", "987 - 65 - 4321"), ("987 65 4321", "987 65 4321"),
      ("***-**-4321", "***-**-4321"), ("SSN: 987654321", "987654321"), ("ssn 987654322", "987654322"),
      ("S.S.N. 987 654 321", "987 654 321"), ("Social security number (SSN) is 987654323", "987654323"),
      ("Taxpayer identification number: 98-7654321", "98-7654321"), ("EIN 98-7654321, Port Ellery", "98-7654321"),
      ("Employer identification number 987654324", "987654324"), ("TIN 987654325", "987654325"),
      ("My SIN is 000 000 000", "000 000 000"), ("Social insurance number 000-000-000", "000-000-000"),
      ("National insurance no. QQ 12 34 56 C", "QQ 12 34 56 C"), ("NINO QQ 12 34 56 C", "QQ 12 34 56 C"),
      ("QQ123456C", "QQ123456C"), ("Tax file number 000 000 000", "000 000 000"),
      ("Invoice 20418 for SSN 987-65-4326", "987-65-4326"),
    ])
  func finds(_ text: String, _ number: String) {
    #expect(Self.found(text) == [number], "\(text)")
  }

  @Test(
    "Nothing else is taken for one",
    arguments: [
      "Call 555-010-4477", "Phone 555 010 4477", "Tel. 987654321", "Mobile: 987-65-4321", "+44 987 65 4321",
      "SSN office, phone 555-010-4477", "(416) 555-0199", "2027-03-14", "14.03.2027", "SIN issued 2027-03-14",
      "Invoice 987-65-4321", "Invoice no. 98765432", "Order 987654321", "Page 987 of 1204", "987654321",
      "Account 4471 0093 2258 1106", "GB29 NWBK 6016 1331 9268 19", "$987,654,321.00", "Room 987, 65 seats",
      "BG123456C", "000-65-4321", "987-00-4321", "987-65-0000", "1987-65-4321", "987-65-43210", "It was a sin in 2041",
      "Nino Rossi 98765432", "tax invoice 98765432", "ein 987654321",
    ])
  func leaves(_ text: String) {
    #expect(Self.found(text).isEmpty, "\(text): \(Self.found(text))")
  }

  @Test("What isn't one stays what it was")
  func othersStay() {
    #expect(PrivateKinds.ranges(of: .phone, in: "Call 555-010-4477 today").count == 1)
    #expect(PrivateKinds.ranges(of: .number, in: "Account 4471 0093 2258 1106").count == 1)
    #expect(PrivateKinds.ranges(of: .date, in: "SIN issued 2027-03-14").count == 1)
    #expect(PrivateKinds.ranges(of: .number, in: "Invoice 987-65-4321").count == 1)
  }

  // MARK: On a form

  /// The part of a form that asks for two such numbers, with a box for each digit, a phone number and an invoice number.
  static func form(social: String = "", employer: String = "") throws -> Data {
    let data = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: 612, height: 792)
    let consumer = try #require(CGDataConsumer(data: data))
    let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
    func write(_ text: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat = 8) {
      let font = CTFontCreateWithName("Helvetica" as CFString, size, nil)
      let line = CTLineCreateWithAttributedString(
        NSAttributedString(string: text, attributes: [.init(kCTFontAttributeName as String): font]))
      context.textPosition = CGPoint(x: x, y: y)
      CTLineDraw(line, context)
    }
    func boxes(_ groups: [Int], _ digits: String, _ y: CGFloat) {
      var (x, rest): (CGFloat, Substring) = (420, digits[...])
      for (number, count) in groups.enumerated() {
        if number > 0 {
          write("–", x + 4, y + 7, 12)
          x += 14.4
        }
        for _ in 0..<count {
          context.stroke(CGRect(x: x, y: y, width: 14.4, height: 24), width: 0.5)
          if let digit = rest.popFirst() { write(String(digit), x + 4, y + 7, 12) }
          x += 14.4
        }
      }
    }
    context.beginPDFPage(nil)
    write("Request for a number and certification", 58, 720, 14)
    write("Enter your TIN in the box that fits. The number must match the name on line 1.", 58, 420)
    write("Social security number", 420, 446)
    boxes([3, 2, 4], social, 418)
    write("or", 420, 408)
    write("Employer identification number", 420, 396)
    boxes([2, 7], employer, 368)
    write("Phone", 58, 340)
    write("987654321", 58, 326, 12)
    write("Invoice number", 240, 340)
    write("987654322", 240, 326, 12)
    context.endPDFPage()
    context.closePDF()
    return data as Data
  }

  private static func places(
    _ data: Data, typed: (Page) -> [PrivateKinds.Typed] = { _ in [] }
  ) async throws -> [PrivatePlace] {
    let page = try #require(Packet(try SourceFile(contents: data, from: URL(filePath: "/form.pdf"))).pages.first)
    return try await PrivateKinds.places(in: [page], typed: typed(page), with: PDFKitReader())
  }

  @Test("With one digit in each box it is one number, and not a phone number")
  func boxes() async throws {
    let found = try await Self.places(Self.form(social: "987654321", employer: "987654329"))
    let numbers = found.filter { $0.kind == .tax }
    #expect(numbers.count == 2, "\(found.map { "\($0.kind) \($0.place.text)" })")
    let digits = numbers.map { $0.place.text.filter(\.isNumber) }
    #expect(digits == ["987654321", "987654329"])
    // Each is one area that has all of its boxes.
    let area = try #require(numbers.first?.place.areas.first)
    #expect(numbers[0].place.areas.count == 1 && area.minX < 430 && area.maxX > 560)
    // The others on the form stay what their labels say, or what they look like.
    #expect(!numbers.contains { $0.place.areas.contains { $0.minX < 400 } })
    #expect(!found.contains { $0.kind != .tax && $0.place.areas.contains { $0.minX > 400 } })
  }

  @Test("What was typed into the boxes is one as well: whole, as digits alone, and in three parts")
  func typed() async throws {
    let row = CGRect(x: 420, y: 418, width: 158, height: 24)
    func typed(_ parts: [(String, CGRect, String?)]) async throws -> [PrivateKind] {
      try await Self.places(Self.form()) { page in
        parts.map { .init(page: page.id, mark: Mark.ID(), text: $0.0, area: $0.1, asked: $0.2) }
      }.filter { $0.place.mark != nil }.map(\.kind)
    }
    #expect(try await typed([("987-65-4321", row, nil)]) == [.tax])
    #expect(try await typed([("987654321", row, nil)]) == [.tax])
    let (first, second, third) = (
      CGRect(x: 420, y: 418, width: 43, height: 24), CGRect(x: 478, y: 418, width: 29, height: 24),
      CGRect(x: 521, y: 418, width: 58, height: 24)
    )
    #expect(try await typed([("987", first, nil), ("65", second, nil), ("4321", third, nil)]) == [.tax, .tax, .tax])
    // The blank knows what it asks for, wherever its label is printed.
    let elsewhere = CGRect(x: 58, y: 600, width: 158, height: 24)
    #expect(try await typed([("987654321", elsewhere, "Social security number")]) == [.tax])
    #expect(try await typed([("987654321", elsewhere, "Phone")]) != [.tax])
    #expect(try await typed([("987654321", elsewhere, nil)]) != [.tax])
  }

  @Test("It stands first in the list, has a name of its own, and goes without being asked for")
  func name() {
    #expect(PrivateKind.allCases.first == .tax && PrivateKind.tax.isUsuallyPrivate)
    let words = Words.current.hiding
    #expect(words.kinds(.tax) == "Social security and tax" && words.kind(.tax) == "Social security or tax number")
    #expect(words.kindsInShort(.tax) == "Social security" && words.kindsInShort(.name) == words.kinds(.name))
  }
}
