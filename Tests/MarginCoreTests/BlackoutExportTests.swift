import CoreGraphics
import Foundation
import PDFKit
import Testing

@testable import MarginCore

/// Copies with something blacked out: every page a picture, and solid black where it was marked.
struct BlackoutExportTests {
  let folder: TemporaryFolder
  var packet: Packet
  /// Over the line of text on each page that `RawPDF.pages` makes.
  static let area = CGRect(x: 60, y: 690, width: 200, height: 30)

  init() throws {
    folder = try TemporaryFolder()
    packet = Packet(try folder.open(RawPDF.pages(["SECRET", "PLAIN", "THIRD"]).data))
    try packet.add(.blackout(Self.area), to: packet.pages[0].id)
  }

  private func isSolidBlack(_ picture: Pixels, _ rect: CGRect) -> Bool {
    let scale = Limits.picturePixelsPerPoint
    let columns = Int(rect.minX * scale)..<Int(ceil(rect.maxX * scale - 0.001))
    let rows = Int(rect.minY * scale)..<Int(ceil(rect.maxY * scale - 0.001))
    return rows.allSatisfy { row in columns.allSatisfy { picture.isBlack($0, row) } }
  }

  /// Every page is a picture without a word in it, and only page `number` has the black area.
  private func expectBlackedOut(_ copy: Data, on number: Int, of count: Int) throws {
    let document = try #require(PDFDocument(data: copy))
    #expect(document.pageCount == count)
    #expect(try text(of: copy).isEmpty)
    #expect(try survivors(["SECRET", "PLAIN", "THIRD", "OTHER"], in: copy) == [])
    for index in 1...count {
      let picture = try Pixels(storedOn: index, of: copy)
      #expect(isSolidBlack(picture, Self.area) == (index == number))
    }
  }

  // MARK: The mark stays with its page

  @Test func aMarkedPageIsExportedBlack() throws {
    #expect(Export.isPicturesOnly(packet.pages))
    try expectBlackedOut(Export.data(for: packet.pages), on: 1, of: 3)
  }

  @Test mutating func markThenReorder() throws {
    packet.move(packet.pages[0].id, to: 2)
    try expectBlackedOut(Export.data(for: packet.pages), on: 3, of: 3)
  }

  @Test mutating func markThenUndo() throws {
    packet.undo()
    #expect(!Export.isPicturesOnly(packet.pages))
    #expect(try text(of: Export.data(for: packet.pages)).contains("SECRET"))
  }

  @Test mutating func markThenOtherChangesThenUndoThem() throws {
    packet.move(packet.pages[0].id, to: 2)
    try packet.takeOut(packet.pages[2].id)
    #expect(!Export.isPicturesOnly(packet.pages))
    packet.undo()
    packet.undo()
    try expectBlackedOut(Export.data(for: packet.pages), on: 1, of: 3)
  }

  @Test mutating func markThenAppend() throws {
    try packet.append(folder.open(RawPDF.pages(["OTHER"]).data, as: "other.pdf"))
    try expectBlackedOut(Export.data(for: packet.pages), on: 1, of: 4)
  }

  @Test func markThenExtract() throws {
    try expectBlackedOut(Export.data(for: [packet.pages[0]]), on: 1, of: 1)
    let unmarked = try Export.data(for: [packet.pages[1]])
    #expect(try survivors(["SECRET", "PLAIN"], in: unmarked) == ["PLAIN"])
  }

  @Test mutating func markThenRemoveThatPage() throws {
    try packet.takeOut(packet.pages[0].id)
    let copy = try Export.data(for: packet.pages)
    #expect(try survivors(["SECRET", "PLAIN", "THIRD"], in: copy) == ["PLAIN", "THIRD"])
  }

  /// The first version of this app knew its marks by a name stored in the PDF. A file could carry
  /// the same name, or lose it. Now nothing inside a file can make or unmake a mark.
  @Test func aFileCannotPretendToBeMarked() throws {
    let pdf = RawPDF.page(
      "/MediaBox [0 0 300 400] /Annots [6 0 R]", content: "BT /F1 18 Tf 20 350 Td (WORDS) Tj ET",
      extra: [
        "<< /Type /Annot /Subtype /Square /Rect [0 340 200 370] /IC [0] /T (Field copy redaction) >>"
      ])
    let pages = try folder.open(pdf.data, as: "page.pdf").pages
    #expect(!Export.isPicturesOnly(pages))
    #expect(try contains("WORDS", in: Export.data(for: pages)))
  }

  // MARK: The black covers everything

  /// Magenta all over, so that any pixel the black misses shows.
  private func magenta(_ width: CGFloat, _ height: CGFloat, after setup: String = "") throws
    -> Packet
  {
    let pdf = RawPDF.page(
      "/MediaBox [0 0 \(width) \(height)]", content: "1 0 1 rg 0 0 9999 9999 re f \(setup)",
      resources: "/ExtGState << /Odd << /Type /ExtGState /BM /Difference /ca 0.1 /CA 0.1 >> >>")
    return Packet(try folder.open(pdf.data, as: "page.pdf"))
  }

  @Test(arguments: [
    CGSize(width: 612, height: 792), CGSize(width: 611.28, height: 791.52),
    CGSize(width: 37.3, height: 50.7), CGSize(width: 1, height: 1),
    CGSize(width: 841.89, height: 595.28),
  ])
  func coversEveryPixelTheMarkTouches(on size: CGSize) throws {
    var random = SeededRandom(seed: 42)
    for round in 0..<8 {
      var packet = try magenta(size.width, size.height)
      let width = CGFloat.random(in: 0.01...size.width, using: &random)
      let height = CGFloat.random(
        in: 0.01...(round < 4 ? min(3, size.height) : size.height), using: &random)
      // Some hang over the edge of the page.
      let rect = CGRect(
        x: .random(in: (-width / 2)...(size.width - width / 2), using: &random),
        y: .random(in: (-height / 2)...(size.height - height / 2), using: &random),
        width: width, height: height)
      try packet.add(.blackout(rect), to: packet.pages[0].id)
      let picture = try Pixels(storedOn: 1, of: Export.data(for: packet.pages))

      let across = CGFloat(picture.width) / size.width
      let up = CGFloat(picture.height) / size.height
      let area = CGRect(
        x: rect.minX * across, y: rect.minY * up, width: width * across, height: height * up)
      let near = area.insetBy(dx: -2.001, dy: -2.001)
      // Every pixel of small pages and near the mark, and some of the rest.
      func places(_ low: CGFloat, _ high: CGFloat, _ limit: Int) -> [Int] {
        (0..<limit).filter { limit < 400 || $0 % 23 == 0 || (low - 9...high + 9) ~= CGFloat($0) }
      }
      let columns = places(area.minX, area.maxX, picture.width)
      for row in places(area.minY, area.maxY, picture.height) {
        for column in columns {
          let pixel = CGRect(x: column, y: row, width: 1, height: 1)
          let isBlack = picture.isBlack(column, row)
          if !isBlack, !pixel.intersection(area).isEmpty {
            Issue.record("Not black at \(column), \(row) under \(rect) on \(size)")
            return
          }
          if isBlack, !pixel.intersects(near) {
            Issue.record("Black at \(column), \(row), well outside \(rect) on \(size)")
            return
          }
        }
      }
    }
  }

  @Test func anEndlessMarkCoversThePage() throws {
    var packet = try magenta(30, 40)
    try packet.add(.blackout(.infinite), to: packet.pages[0].id)
    let picture = try Pixels(storedOn: 1, of: Export.data(for: packet.pages))
    #expect(isSolidBlack(picture, CGRect(x: 0, y: 0, width: 30, height: 40)))
  }

  /// A page's own drawing can leave clips, blending and transforms behind. None may thin the black.
  @Test(arguments: [
    "/Odd gs", "0 0 1 1 re W n", "0.001 0 0 0.001 0 0 cm", "Q Q Q Q", "q q q q q /Odd gs",
    "/Odd gs 0 0 0 0 re W n Q Q 50 0 0 50 9 9 cm", "BT /F1 18 Tf 7 Tr (X) Tj",
  ])
  func aHostilePageCannotWeakenTheBlack(_ ending: String) throws {
    var packet = try magenta(300, 400, after: ending)
    let rect = CGRect(x: 50, y: 60, width: 100, height: 90)
    try packet.add(
      .highlighter([rect.origin, CGPoint(x: 150, y: 150)], width: 90), to: packet.pages[0].id)
    try packet.add(.blackout(rect), to: packet.pages[0].id)
    try packet.add(.pen([rect.origin, CGPoint(x: 150, y: 150)]), to: packet.pages[0].id)
    let picture = try Pixels(storedOn: 1, of: Export.data(for: packet.pages))
    #expect(isSolidBlack(picture, rect))
  }

  // MARK: Nothing comes along from the source

  @Test func carriesNothingButPictures() throws {
    var packet = Packet(try folder.open(LeakyPacket.data, as: "leaky.pdf"))
    try packet.add(.blackout(CGRect(x: 10, y: 340, width: 90, height: 30)), to: packet.pages[0].id)
    let copy = try Export.data(for: packet.pages)
    let all = LeakyPacket.keptMarkers + LeakyPacket.removedMarkers + LeakyPacket.hiddenMarkers
    #expect(try survivors(all, in: copy) == [])
    let facts = try #require(PDFDocument(data: copy)?.documentAttributes)
    #expect(Set(facts.keys.map { "\($0)" }) == ["CreationDate", "ModDate", "Producer"])
    let made = try #require(facts[PDFDocumentAttribute.creationDateAttribute] as? Date)
    #expect(abs(made.timeIntervalSinceNow) < 120)
  }

  // MARK: Refusing

  /// The page that can't be handled comes last, after others that can.
  private func refusal(adding pdf: RawPDF) throws -> Problem? {
    var packet = packet
    try packet.append(folder.open(pdf.data, as: "odd.pdf"))
    do {
      _ = try Export.data(for: packet.pages)
      return nil
    } catch let problem as Problem {
      return problem
    }
  }

  @Test(arguments: ["[0 0 6001 10]", "[0 0 10 6001]", "[0 0 2300 2300]"])
  func refusesATooLargePage(_ box: String) throws {
    #expect(try refusal(adding: RawPDF.page("/MediaBox \(box)")) == .tooLargeToBlackOut(4))
  }

  @Test func refusesTooManyPages() throws {
    let many = RawPDF.pages(Array(repeating: "X", count: Limits.blackoutPages))
    #expect(try refusal(adding: many) == .tooManyPagesToBlackOut)
  }

  /// The app asks this with the first black area, and nobody has to make a copy to learn it.
  @Test func saysAheadWhatItWouldRefuse() throws {
    #expect(Export.problem(with: packet.pages) == nil)
    var packet = packet
    try packet.append(folder.open(RawPDF.page("/MediaBox [0 0 2300 2300]").data, as: "plan.pdf"))
    #expect(Export.problem(with: packet.pages) == .tooLargeToBlackOut(4))
    #expect(Export.problem(with: packet.pages.filter { !$0.hasBlackout }) == nil, "nothing is black")
    let many = RawPDF.pages(Array(repeating: "X", count: Limits.blackoutPages))
    try packet.append(folder.open(many.data, as: "many.pdf"))
    #expect(Export.problem(with: packet.pages) == .tooManyPagesToBlackOut)
  }

  @Test func acceptsAnUprightPageThatDoesNotStartAtZero() throws {
    var packet = Packet(
      try folder.open(
        RawPDF.page("/MediaBox [-50 20 250 420]", content: "1 0 1 rg -50 20 300 400 re f").data,
        as: "page.pdf"))
    let rect = CGRect(x: 0, y: 0, width: 20, height: 20)
    try packet.add(.blackout(rect), to: packet.pages[0].id)
    let picture = try Pixels(storedOn: 1, of: Export.data(for: packet.pages))
    #expect(isSolidBlack(picture, rect) && picture[600, 800] == [255, 0, 255])
  }
}
