import CoreText
import Foundation
import MarginCore
import PDFKit
import Testing

@testable import MarginApp

/// The W-9 of the Internal Revenue Service, revision of March 2024: an empty form, and the one that most people have seen.
/// Each line of these tables is a place that somebody fills in, in the order in which they get there.
@Suite("The W-9, the best known form there is")
struct KnownFormTests {
  static let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Fixtures/forms/w-9.pdf")

  /// - Parameter isPrinted: Without the fields that are built into the file, as after *Print to PDF*.
  static func page(isPrinted: Bool = false) throws -> Page {
    let data = try Data(contentsOf: file)
    let paper = isPrinted ? try printed(data) : data
    return Packet(try SourceFile(contents: paper, from: URL(filePath: "/nowhere/W-9.pdf"))).pages[0]
  }

  private static func printed(_ data: Data) throws -> Data {
    let provider = try #require(CGDataProvider(data: data as CFData))
    let page = try #require(CGPDFDocument(provider)?.page(at: 1))
    let copy = NSMutableData()
    var box = page.getBoxRect(.mediaBox)
    let consumer = try #require(CGDataConsumer(data: copy))
    let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
    context.beginPDFPage(nil)
    context.drawPDFPage(page)
    context.endPDFPage()
    context.closePDF()
    return copy as Data
  }

  private struct Place {
    var kind: FormBlank.Kind
    var name: String
    /// A point in it.
    var x: CGFloat
    var y: CGFloat
  }

  private static let places: [Place] = [
    Place(kind: .line, name: "Name of entity/individual", x: 300, y: 666),
    Place(
      kind: .line, name: "Business name/disregarded entity name, if different from above", x: 300, y: 642),
    Place(kind: .tick, name: "Individual/sole proprietor", x: 77, y: 608),
    Place(kind: .tick, name: "C corporation", x: 184, y: 608),
    Place(kind: .tick, name: "S corporation", x: 256, y: 608),
    Place(kind: .tick, name: "Partnership", x: 328, y: 608),
    Place(kind: .tick, name: "Trust/estate", x: 393, y: 608),
    Place(
      kind: .tick,
      name: "LLC. Enter the tax classification (C = C corporation, S = S corporation, P = Partnership)", x: 77, y: 594),
    Place(kind: .line, name: "LLC. Enter the tax classification", x: 432, y: 595),
    Place(kind: .tick, name: "Other (see instructions)", x: 77, y: 558),
    Place(kind: .line, name: "Other (see instructions)", x: 300, y: 558),
    Place(
      kind: .tick,
      name: "this box if you have any foreign partners, owners, or beneficiaries. See instructions", x: 445, y: 525),
    Place(kind: .line, name: "Exempt payee code (if any)", x: 560, y: 596),
    Place(
      kind: .line,
      name: "Exemption from Foreign Account Tax Compliance Act (FATCA) reporting code (if any)", x: 540, y: 558),
    Place(
      kind: .line, name: "Address (number, street, and apt. or suite no.). See instructions", x: 220, y: 499),
    Place(kind: .line, name: "City, state, and ZIP code", x: 220, y: 475),
    Place(kind: .line, name: "Requester’s name and address (optional)", x: 480, y: 485),
    Place(kind: .line, name: "List account number(s) here (optional)", x: 300, y: 450),
    Place(kind: .comb, name: "Social security number", x: 497, y: 408),
    Place(kind: .comb, name: "Employer identification number", x: 490, y: 360),
    Place(kind: .signature, name: "Signature of U.S. person", x: 250, y: 200),
    Place(kind: .line, name: "Date", x: 480, y: 200),
  ]

  @Test(
    "Each of its places is found once, with the words that are printed for it, and one column comes after the other",
    arguments: [false, true])
  func everyPlace(isPrinted: Bool) async throws {
    let found = try await FormFinder().read(Self.page(isPrinted: isPrinted), isAsked: false)
    #expect(found.isClearlyForm)
    #expect(found.blanks.map(\.name) == Self.places.map(\.name))
    #expect(found.blanks.map(\.kind) == Self.places.map(\.kind))
    for place in Self.places {
      let here = found.blanks.filter { $0.area.insetBy(dx: -1, dy: -1).contains(CGPoint(x: place.x, y: place.y)) }
      #expect(here.map(\.name) == [place.name], "at \(place.x), \(place.y)")
    }
    #expect(found.blanks.filter { $0.kind == .comb }.map(\.cells.count) == [9, 9])
    // An upright line at 57.4 parts the questions from the margin with *Print or type* in it.
    #expect(found.blanks.allSatisfy { $0.area.minX > 57 }, "\(found.blanks.map(\.area.minX))")
  }

  @Test("The line to sign and the date end where they do on the paper, and the date is one")
  func toSign() async throws {
    let blanks = try await FormFinder().read(Self.page(), isAsked: false).blanks
    let line = try #require(blanks.first { $0.kind == .signature })
    let date = try #require(blanks.first { $0.date != nil })
    #expect(line.signer != nil || !line.isOptional)
    // The rule under both runs to 576.2, and the word Date begins at 385.6.
    #expect(line.area.maxX < 385.6 && line.area.width > 240 && abs(line.area.minY - 192.3) < 1.5, "\(line.area)")
    #expect(date.area.minX > 401 && date.area.maxX <= 577 && date.area.maxX > 570, "\(date.area)")
    #expect(date.date?.isPlain == true && !date.isOptional)
  }

  @Test("Where a firm may be meant nobody's name is offered, and the address is still the person's own")
  func whoseName() async throws {
    let blanks = try await FormFinder().read(Self.page(), isAsked: false).blanks
    for blank in blanks where blank.name.localizedCaseInsensitiveContains("name") {
      #expect(blank.detail == nil, "\(blank.name)")
    }
    #expect(blanks.first { $0.name.hasPrefix("Address") }?.detail == .address)
    #expect(blanks.first { $0.name.hasPrefix("City") }?.detail == .cityAndPostcode)
  }

  @Test("Its seven boxes of which only one is meant are one question, and the box below them is none")
  func question() async throws {
    let ticks = try await FormFinder().read(Self.page(), isAsked: false).blanks.filter { $0.kind == .tick }
    let asked = ticks.filter { $0.choice != nil }
    #expect(ticks.count == 8 && asked.count == 7 && Set(asked.compactMap(\.choice?.id)).count == 1)
    #expect(asked.allSatisfy { !$0.isOptional } && ticks.last?.isOptional == true)
    #expect(asked.first?.choice?.name == "Individual/sole proprietor / C corporation / S corporation …")
  }

  @Test("A page of instructions has no blanks")
  func instructions() async throws {
    let pages = Packet(try SourceFile(opening: Self.file)).pages
    #expect(pages.count == 6)
    for page in pages.dropFirst() {
      #expect(try await FormFinder().read(page, isAsked: true).blanks.map(\.name) == [])
    }
  }
}
