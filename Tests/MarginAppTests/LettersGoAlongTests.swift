import AppKit
import CoreText
import Foundation
import MarginUI
import PDFKit
import Testing

@testable import MarginApp
@testable import MarginCore

/// Wherever a word is turned, laid upright or moved, how far its letters reach goes along. If it stayed behind, the black
/// would lie where the letters were.
@MainActor
@Suite("Letters go along", .serialized)
struct LettersGoAlongTests {
  /// The words of a page lying in each of the four ways, and how to get there from the first one.
  private func turned(
    _ page: Page, in packet: Packet, _ words: (Page) async throws -> [PageWord]
  ) async throws -> [(turn: Int, words: [PageWord], expected: [PageWord])] {
    let level = try await words(page)
    var all: [(turn: Int, words: [PageWord], expected: [PageWord])] = []
    for turn in 1..<4 {
      var packet = packet
      packet.turn([page.id], by: QuarterTurn(turn))
      let now = try #require(packet.page(page.id))
      let move = page.fromFile.inverted().concatenating(now.fromFile)
      all.append((turn, try await words(now), level.applying(move)))
    }
    return all
  }

  private func isAt(_ one: CGRect?, _ other: CGRect?, within room: CGFloat) -> Bool {
    guard let one, let other else { return one == nil && other == nil }
    return abs(one.minX - other.minX) < room && abs(one.maxX - other.maxX) < room && abs(one.minY - other.minY) < room
      && abs(one.maxY - other.maxY) < room
  }

  private func expectSame(_ found: [PageWord], _ expected: [PageWord], within room: CGFloat, _ what: String) {
    #expect(found.map(\.text) == expected.map(\.text), "\(what)")
    for (word, expected) in zip(found, expected) {
      let isSame =
        isAt(word.area, expected.area, within: room) && isAt(word.letters, expected.letters, within: room)
        && word.sizes.count == expected.sizes.count
        && zip(word.sizes, expected.sizes).allSatisfy {
          isAt($0.area, $1.area, within: room) && isAt($0.letters, $1.letters, within: room)
        }
      #expect(isSame, "\(what), \(word.text): \(word) and not \(expected)")
    }
  }

  @Test("On a page that is turned", arguments: ["letterhead", "large first letter"])
  func print(_ name: String) async throws {
    let prints = try #require(DragOverPapersTests.papers[name])
    let packet = Packet(
      try SourceFile(contents: DragOverPapersTests.paper(prints), from: URL(filePath: "/\(name).pdf")))
    let pages = try await turned(packet.pages[0], in: packet) { try await PDFKitReader().words(on: $0) }
    #expect(pages[0].words.contains { $0.letters != nil })
    #expect((name == "large first letter") == pages[0].words.contains { !$0.sizes.isEmpty })
    for page in pages { expectSame(page.words, page.expected, within: 0.05, "turned \(page.turn) times") }
  }

  @Test("In the fields of a PDF, on a page that is turned")
  func fields() async throws {
    let paper = try #require(PDFDocument(data: CoverDesk.pdf([[("Tenant", 72, 700)]])))
    let field = PDFAnnotation(
      bounds: CGRect(x: 130, y: 690, width: 220, height: 30), forType: .widget, withProperties: nil)
    (field.widgetFieldType, field.fieldName, field.widgetStringValue) = (.text, "tenant", "Ågypj Jeffrey")
    field.font = NSFont(name: "Helvetica-Oblique", size: 18)
    try #require(paper.page(at: 0)).addAnnotation(field)
    let packet = Packet(
      try SourceFile(contents: try #require(paper.dataRepresentation()), from: URL(filePath: "/fields.pdf")))
    let pages = try await turned(packet.pages[0], in: packet) { page in
      try await PDFKitReader().words(on: page).filter(\.isInField)
    }
    for page in pages {
      #expect(page.words.map(\.text) == ["Ågypj", "Jeffrey"] && page.words.allSatisfy { $0.letters != nil })
      expectSame(page.words, page.expected, within: 0.3, "turned \(page.turn) times")
    }
  }

  @Test("What was typed here and written into blanks, on a page that is turned", arguments: [true, false])
  func typed(_ isAnswer: Bool) async throws {
    let desk = try CoverDesk("Dear neighbours")
    var note = TextNote("Ågypj Jeffrey", topLeft: CGPoint(x: 200, y: 560), width: 300, size: 24)
    note.look = PrintLook(font: "Georgia-Italic")
    let answer = Answer(
      "Ågypj Jeffrey", place: .letters([.init("Ågypj Jeffrey", at: CGPoint(x: 200, y: 500))], size: 24, angle: 0),
      area: CGRect(x: 198, y: 490, width: 300, height: 34), look: note.look)
    desk.model.add(isAnswer ? Mark(.answer(answer)) : Mark(.text(note)), to: desk.page(0).id)
    // Its area is as large as its letters reach, so nothing else has to be known about it.
    let pages = try await turned(desk.page(0), in: desk.model.packet) { $0.words(among: []) }
    for page in pages {
      #expect(page.words.count == 2 && page.words.allSatisfy { $0.isTyped && $0.letters == nil })
      expectSame(page.words, page.expected, within: 0.1, "turned \(page.turn) times")
    }
    await desk.close()
  }

  @Test("Laid upright or straight and back, a word is what it was, with all that belongs to it")
  func moved() {
    var word = PageWord("Whitlock", in: CGRect(x: 72, y: 664, width: 84, height: 48), line: 3)
    word.letters = CGRect(x: 73, y: 676, width: 83, height: 35)
    word.more = [CGRect(x: 72, y: 640, width: 30, height: 12)]
    word.sizes = [
      WordPart(
        area: CGRect(x: 72, y: 664, width: 48, height: 48), letters: CGRect(x: 73, y: 676, width: 46, height: 35)),
      WordPart(area: CGRect(x: 120, y: 699, width: 36, height: 12), letters: nil),
    ]
    // As the words of a page that was scanned crooked are lowered to one height.
    let ways: [CGAffineTransform] = [
      CGAffineTransform(translationX: 0, y: -14), CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: 0),
      CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: 612, ty: 792),
    ]
    for way in ways {
      let moved = word.applying(way)
      #expect(moved.text == word.text && moved.line == word.line)
      #expect(moved.letters == word.letters?.applying(way) && moved.more == word.more.map { $0.applying(way) })
      #expect(moved.sizes.map(\.area) == word.sizes.map { $0.area.applying(way) })
      #expect(moved.sizes.map(\.letters) == word.sizes.map { $0.letters?.applying(way) })
      #expect(moved.applying(way.inverted()) == word)
    }
  }

  @Test(
    "On a page that was scanned crooked the black lies over the words, and they have no letters that could stay behind")
  func leaningScan() async throws {
    let line = CTLineCreateWithAttributedString(
      NSAttributedString(
        string: "Let to Whitlock Ellis",
        attributes: [.init(kCTFontAttributeName as String): CTFontCreateWithName("Helvetica" as CFString, 26, nil)]))
    let desk = try CoverDesk(
      CoverDesk.drawn(
        [
          { context in
            context.translateBy(x: 72, y: 500)
            context.rotate(by: 3 * .pi / 180)
            context.textPosition = .zero
            CTLineDraw(line, context)
          }
        ], isScan: true))
    let words = try await desk.words()
    #expect(words.map(\.text) == ["Let", "to", "Whitlock", "Ellis"])
    #expect(words.allSatisfy { $0.letters == nil && $0.sizes.isEmpty })
    let (first, last) = (try #require(words.first).area, try #require(words.last).area)
    try await desk.drag(from: CGPoint(x: first.midX, y: first.midY), to: CGPoint(x: last.midX, y: last.midY))
    #expect(desk.black.joined(separator: " ") == "Let to Whitlock Ellis")
    let black = desk.page(0).blackoutAreas
    #expect(words.allSatisfy { word in black.contains { $0.contains(word.area) } }, "\(black)")
    await desk.close()
  }
}
