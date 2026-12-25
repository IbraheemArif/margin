import CoreGraphics
import CoreText
import Foundation
import Testing

@testable import MarginApp
@testable import MarginCore

/// Drags over papers as PDFKit reads them, where something large stands beside small print: a letterhead, the head of a
/// bank statement, a large first letter. PDFKit says of every word that it is as high as its line, and a line as high as the
/// largest thing on it.
///
/// Judged by where the letters of the paper are, and not by what the app thinks of its words: nothing that somebody dragged
/// over can be read, and nothing else is black.
@MainActor
@Suite("Drags over papers", .serialized)
struct DragOverPapersTests {
  typealias Print = (text: String, x: CGFloat, y: CGFloat, size: CGFloat)

  nonisolated static let papers: [String: [Print]] = [
    "letterhead": [
      ("Whitlock Ellis", 72, 720, 28), ("14 Alder Lane, Flat 9, Ottawa K1A 0B1", 330, 738, 9),
      ("whitlock.ellis@harbour.example", 330, 727, 9), ("Tel. 555 0104", 330, 716, 9),
      ("Dear Ms Young, the rent is due on the first.", 72, 660, 12),
    ],
    "statement": [
      ("Harbour Bank", 72, 720, 28), ("Account 4417 1234 5678 9113", 340, 722, 11), ("Page 1 of 4", 430, 706, 9),
      ("Statement of June", 72, 680, 12), ("02.06. Bakery at the harbour -4.20", 72, 660, 11),
    ],
    "large first letter": [
      ("W", 72, 676, 48), ("hitlock Ellis lives at the harbour since she was born", 122, 702, 12),
      ("Her brother Mark lives in the flat above hers", 122, 688, 12), ("and her mother Nora next door", 122, 674, 12),
      ("Nobody else has a key.", 72, 654, 12),
    ],
    "plain": [
      ("The flat is let to Whitlock Ellis from the first", 72, 700, 12),
      ("of June on. She pays 950 a month to", 72, 685, 12),
      ("Nora Moreno, 14 Alder Lane, Ottawa.", 72, 670, 12),
    ],
  ]

  /// One page for each list of prints.
  static func paper(_ pages: [Print]..., font: String = "Helvetica") throws -> Data {
    try CoverDesk.drawn(
      pages.map { prints in
        { context in
          for print in prints {
            context.textPosition = CGPoint(x: print.x, y: print.y)
            CTLineDraw(line(print, font), context)
          }
        }
      })
  }

  private static func line(_ print: Print, _ font: String) -> CTLine {
    CTLineCreateWithAttributedString(
      NSAttributedString(
        string: print.text,
        attributes: [.init(kCTFontAttributeName as String): CTFontCreateWithName(font as CFString, print.size, nil)]))
  }

  /// Each word of a paper from its feet to the top of its capitals, in the order of the lines.
  private static func words(_ prints: [Print]) -> [(text: String, ink: CGRect)] {
    prints.flatMap { print -> [(String, CGRect)] in
      let (line, text) = (line(print, "Helvetica"), print.text as NSString)
      return PDFKitReader.words(in: text).map { range in
        let ink = Lettering.reach(of: range.location..<range.upperBound, in: line)
        return (
          text.substring(with: range),
          CGRect(x: print.x + ink.minX, y: print.y, width: ink.width, height: print.size * 0.72)
        )
      }
    }
  }

  /// What a drag from one word to another says about each of them.
  private struct Outcome {
    /// Between the two ends for whoever reads the paper, and not black.
    var open: [String] = []
    /// Neither between them nor under the hand's frame, and black.
    var beside: [String] = []
    /// Black only in part.
    var half: [String] = []
    var isRight: Bool { open.isEmpty && beside.isEmpty && half.isEmpty }
  }

  private func drag(from one: Int, to other: Int, over ink: [(text: String, ink: CGRect)], _ read: [PageWord]) throws
    -> Outcome
  {
    let (from, to) = (ink[one].ink, ink[other].ink)
    let (start, end) = (CGPoint(x: from.midX, y: from.midY), CGPoint(x: to.midX, y: to.midY))
    let first = try #require(WordRange.word(at: start, in: read, within: WordRange.near))
    let black = try #require(CoveringDrag(from: first, on: start, among: read)).covers(to: end).map(\.area)
    let hand = DragPrincipleTests.box(start, end)
    // A large first letter and the rest are one word for everybody.
    func number(_ index: Int) -> Int { ink[index].text == "hitlock" ? index - 1 : index }
    let between = (min(one, other)...max(one, other)).map(number)
    var outcome = Outcome()
    for (index, word) in ink.enumerated() {
      let share = black.map { self.share(of: word.ink, under: $0) }.max() ?? 0
      let isTouched = word.ink.intersects(hand.insetBy(dx: -1, dy: -1))
      if between.contains(number(index)) {
        if share < 0.98 { outcome.open.append(word.text) }
      } else if share > 0.05, !isTouched {
        outcome.beside.append(word.text)
      }
      if share > 0.05, share < 0.98 { outcome.half.append(word.text) }
    }
    return outcome
  }

  private func share(of ink: CGRect, under black: CGRect) -> CGFloat {
    let part = ink.intersection(black)
    return part.isNull ? 0 : part.width * part.height / (ink.width * ink.height)
  }

  @Test(
    "A drag from any word to any other covers what lies between them, and no word beside it",
    arguments: papers.keys.sorted())
  func everyDrag(_ name: String) async throws {
    let prints = try #require(Self.papers[name])
    let page = try SourceFile(contents: Self.paper(prints), from: URL(filePath: "/\(name).pdf")).pages[0]
    let (read, ink) = (try await PDFKitReader().words(on: page), Self.words(prints))
    var wrong: [String] = []
    for one in ink.indices {
      for other in ink.indices {
        let outcome = try drag(from: one, to: other, over: ink, read)
        if !outcome.isRight { wrong.append("\(ink[one].text) → \(ink[other].text): \(outcome)") }
      }
    }
    #expect(wrong.isEmpty, "\(wrong.count) of \(ink.count * ink.count): \(wrong.prefix(8))")
  }

  @Test("The account number beside a large name is covered, and the page number under it stays")
  func statement() async throws {
    let desk = try CoverDesk(Self.paper(try #require(Self.papers["statement"])))
    try await desk.drag(from: CGPoint(x: 395, y: 726), to: CGPoint(x: 480, y: 726))
    #expect(desk.black == ["4417 1234 5678 9113"])
    let bars = desk.page(0).blackoutAreas
    #expect(bars.count == 1 && bars[0].height < 16, "as high as the number and no higher: \(bars)")
    // The other way to the same: select it, and take the tool then.
    desk.model.undo()
    let text = await desk.model.texts.text(of: desk.page(0))
    let number = try #require(text.text.range(of: "4417 1234 5678 9113")).lowerBound.utf16Offset(in: text.text)
    desk.model.wordSelection = WordSelection(
      page: desk.page(0).id, anchor: number..<number, head: WordPlace(page: desk.page(0).id, index: number + 19))
    desk.model.blackOutSelectedWords()
    try await desk.until("the black") { !desk.page(0).blackoutAreas.isEmpty }
    #expect(desk.black == ["4417 1234 5678 9113"])
    await desk.close()
  }

  @Test("*Black out there too* on a line with a heading covers the word and not the line under it")
  func elsewhere() async throws {
    let desk = try CoverDesk(
      Self.paper(try #require(Self.papers["statement"]), [("Paid from 4417 1234 5678 9113 in May", 72, 700, 12)]))
    try await desk.drag(on: 1, from: CGPoint(x: 135, y: 704), to: CGPoint(x: 235, y: 704))
    try await desk.coverWhatIsOffered()
    #expect(desk.page(0).blackoutAreas.allSatisfy { $0.minY > 717 && $0.height < 16 }, "\(desk.page(0).blackoutAreas)")
    #expect(try await desk.question(only: 0) == nil, "nothing is left, and nothing was missed")
    await desk.close()
  }

  @Test("The black follows the hand at once, also over 5,000 words")
  func crowdedPage() throws {
    let words = (0..<125).flatMap { line in
      (0..<40).map { word in
        PageWord(
          "word", in: CGRect(x: 20 + CGFloat(word) * 14, y: 780 - CGFloat(line) * 6, width: 11, height: 6), line: line)
      }
    }
    let drag = try #require(CoveringDrag(from: 0, on: CGPoint(x: 25, y: 783), among: words))
    let clock = ContinuousClock()
    let moves = (1...8).map { step in
      clock.measure { #expect(drag.black(to: CGPoint(x: 560, y: 780 - CGFloat(step) * 90)).count > step * 14) }
    }
    // A few milliseconds in the app. The tests aren't made to be quick, and share the Mac with others.
    #expect((moves.min() ?? .zero) < .milliseconds(100), "\(moves)")
  }

  @Test("The black over a line is as high from its beginning to its end as its font, whatever its letters are")
  func calmBars() async throws {
    let prints = try #require(Self.papers["plain"])
    for font in ["Helvetica", "Times New Roman", "Verdana", "Avenir-Book"] {
      let desk = try CoverDesk(Self.paper(prints, font: font))
      try await desk.drag(from: CGPoint(x: 66, y: 708), to: CGPoint(x: 400, y: 672))
      let bars = desk.page(0).blackoutAreas
      let heights = bars.map(\.height)
      #expect(bars.count == 3 && (heights.max() ?? 0) - (heights.min() ?? 0) < 0.6, "\(font): \(bars)")
      await desk.close()
    }
  }
}
