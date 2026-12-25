import CoreGraphics
import Foundation
import MarginUI
import TestSupport
import Testing

@testable import MarginApp
@testable import MarginCore

/// Pages that nobody would write, and that a file can have all the same. They are looked through in a moment, and never end
/// the app.
@Suite("Looking for private details on strange pages")
struct StrangePagesTests {
  /// Three people under each other, and a comment of another program in a frame.
  private static func note(in frame: String, isField: Bool = false) -> Data {
    var raw = RawFile()
    let font = raw.add("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>")
    let lines = ["Ottilie Qvarn", "Peder Zelbrod", "Rosa Winter"].enumerated().map { index, name in
      "/F1 12 Tf 1 0 0 1 72 \(700 - index * 30) Tm (\(name)) Tj"
    }
    let content = raw.add(RawFile.stream("BT \(lines.joined(separator: "\n")) ET"))
    let kind =
      isField ? "/Subtype /Widget /FT /Tx /T (who) /V (Olive Penn)" : "/Subtype /FreeText /Contents (Olive Penn)"
    let note = raw.add("<< /Type /Annot \(kind) /Rect [\(frame)] /DA (/Helv 12 Tf 0 g) /F 4 >>")
    let parent = raw.reserve()
    let page = raw.add(
      "<< /Type /Page /Parent \(parent) 0 R /MediaBox [0 0 612 792] /Contents \(content) 0 R /Resources << /Font << /F1 \(font) 0 R >> >> /Annots [\(note) 0 R] >>"
    )
    raw.set(parent, "<< /Type /Pages /Kids [\(page) 0 R] /Count 1 >>")
    raw.root = raw.add("<< /Type /Catalog /Pages \(parent) 0 R >>")
    return raw.data
  }

  private static let most = "340282346638528859811704183484516925440.0"

  @Test(
    "A frame that reaches to the end of all numbers doesn't end the app",
    arguments: [
      "300 300 400 320", "0 0 1000000000000000000000000 1000000000000000000000000", "-\(most) -\(most) \(most) \(most)",
      "\(most) \(most) -\(most) -\(most)",
    ])
  func giganticFrame(_ frame: String) async throws {
    for isField in [false, true] {
      let file = try SourceFile(
        contents: Self.note(in: frame, isField: isField), from: URL(filePath: "/nowhere/Comment.pdf"))
      let pages = Packet(file).pages
      let details = try await PrivateFinder.details(in: pages, with: PDFKitReader())
      #expect(details.contains { $0.text == "Ottilie Qvarn" }, "\(details.map(\.text))")
      // Nothing can be reckoned with an area that has no end.
      let areas = details.flatMap(\.places).flatMap(\.areas)
      #expect(areas.allSatisfy { $0.width < Limits.pageSide * 2 && $0.height < Limits.pageSide * 2 }, "\(areas)")
      // What looks for blanks reads the same frames.
      _ = try await FormFinder().blanks(on: pages[0])
    }
  }

  /// As many lines of twenty words as it takes.
  private static func page(_ words: [String]) -> [String] {
    stride(from: 0, to: words.count, by: 20).map { words[$0..<min($0 + 20, words.count)].joined(separator: " ") }
  }

  @Test("A page that says a thousand times that a code comes next is no way without an end", arguments: ["CEP", "PLZ"])
  func thousandCodes(_ word: String) async throws {
    let reader = try LinesOfText([Self.page(Array(repeating: word, count: 1_400))])
    #expect(try await reader.details().allSatisfy { $0.kind != .address })
    #expect(try await LinesOfText.found(.address, in: "Rua do Moinho 12, \(word) 80999-000 Curitiba").count == 1)
  }

  @Test("A page full of small groups of digits is looked through in a moment")
  func threeDigits() async throws {
    let groups = (0..<8_000).map { String(100 + $0 * 37 % 900) }
    let line = SaidLine(groups.map { Token($0, in: .zero, line: 0) }[...])
    // It took 22 seconds, four times as long for twice as many.
    let time = Pace.work { _ = DateReasons.amounts(in: line) }
    #expect(time < Pace.limit(.seconds(3)), "\(time)")
    #expect(
      try await LinesOfText.found(.amount, in: "It costs $1,234,567,890.50 or 1 234 567,00 EUR") == [
        "$1,234,567,890.50", "1 234 567,00 EUR",
      ])
  }

  @Test("A page full of digits isn't one number")
  func noEndlessNumber() async throws {
    let groups = (0..<500).map { String(10_000 + $0 * 7_919 % 90_000) }
    let details = try await LinesOfText([Self.page(groups)]).details().filter { $0.kind == .number }
    #expect(!details.isEmpty)
    #expect(details.allSatisfy { $0.text.split(separator: " ").count <= 8 }, "\(details.map(\.text.count))")
    // One with a digit in each box, and one that a label asks for, are whole.
    #expect(try await LinesOfText.found(.number, in: "Account number: 4 4 7 1 0 9 3 2 8 8 1 2").count == 1)
    #expect(try await LinesOfText.found(.number, in: "Account no. 44 71 09 32 88 12 04") == ["44 71 09 32 88 12 04"])
  }

  @Test("Two numbers with a dash between them can be as long as they like")
  func longRange() async throws {
    let line = "1000000000000000000–2000000000000000000 and 4611686018427387904-9223372036854775807"
    #expect(try await LinesOfText([[line]]).details().count > 0)
  }

  // MARK: What a page may cost

  /// Lines of small print, or one word on each line.
  private struct Words: PageReading {
    var all: [PageWord]

    init(_ words: [String], isInLines: Bool) {
      var (x, line): (CGFloat, Int) = (30, 0)
      all = words.enumerated().map { index, word in
        let width = CGFloat(word.count) * 2
        if isInLines ? index > 0 : x + width > 580 { (x, line) = (30, line + 1) }
        defer { x += width + 1.2 }
        return PageWord(
          word, in: CGRect(x: x, y: 780 - CGFloat(line) * 4.6, width: width, height: 4), line: line)
      }
    }
    func words(on page: Page) async throws -> [PageWord] { all }
    func search(for text: String, in pages: [Page]) async throws -> FoundWords { FoundWords() }
    func suggestions(in pages: [Page]) async throws -> [HidingSuggestion] { [] }
    func name(for text: String) -> String { text }
    var canStraighten: Bool { false }
    func straightened(_ page: Page) async throws -> StraightPage? { nil }
  }

  /// Each of them once took a good deal longer than twice as long for twice as many words. The dearest had 44 seconds.
  @Test(
    "A page of two thousand words is looked through in seconds, whatever it says",
    arguments: [
      "Flat 2", "Anna Miller", "born", "12", "Tenant", "Client:4471093", "Low Fold Farm,", "( - )", "%d@example.com",
      "10%d44",
    ], [false, true])
  func cost(_ said: String, isInLines: Bool) async throws {
    let some = said.split(separator: " ").map(String.init)
    let words = (0..<2_000).map { some[$0 % some.count].replacing("%d", with: String(100_000 + $0)) }
    let pages = try LinesOfText([[""]]).pages
    // One or two in a debug build, and less than one in the app. Other tests run at the same time, so whoever was kept
    // waiting by them has a second try.
    let limit = Pace.limit(.seconds(15))
    var best = Duration.seconds(1_000)
    for _ in 0..<2 where best > limit {
      let begun = ContinuousClock.now
      _ = try await PrivateFinder.details(in: pages, with: Words(words, isInLines: isInLines))
      best = min(best, begun.duration(to: .now))
    }
    #expect(best < limit, "\(best)")
  }
}
