import CoreGraphics
import DeskKit
import Foundation
import MarginUI
import PDFKit
import Testing

@testable import MarginApp
@testable import MarginCore

/// Black out and White out, dragged over what was typed beside print. Found on 24 December 2026 while pictures were made
/// for the website: over a number in the boxes of a tax form, a drag covered the two printed dashes and what lies between
/// them, and *987* and *4321* could still be read.
extension WindowTests {
  /// A page with print and answers on it, and the places a drag goes between, all measured from the bottom left.
  struct TypedPaper: Sendable, CustomTestStringConvertible {
    let name: String
    let print: [(String, CGFloat, CGFloat)]
    let answers: [Answer]
    let from: CGPoint
    let to: CGPoint
    /// What has to be black afterwards.
    let covered: [CGRect]
    var isTurned = false
    var testDescription: String { name }
  }

  nonisolated private static func answer(_ text: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat) -> Answer {
    Answer(
      text, place: .letters([.init(text, at: CGPoint(x: x, y: y))], size: 12, angle: 0),
      area: CGRect(x: x - 2, y: y - 4, width: width, height: 18))
  }

  /// One digit in each box, 20 points apart, with a printed dash after the third and the fifth.
  nonisolated private static func boxes(_ digits: String, _ x: CGFloat, _ y: CGFloat) -> Answer {
    let runs = digits.enumerated().map { index, digit in
      let gap: CGFloat = index < 3 ? 0 : index < 5 ? 20 : 40
      return Answer.Run(String(digit), at: CGPoint(x: x + CGFloat(index) * 20 + gap, y: y))
    }
    return Answer(
      digits, place: .letters(runs, size: 12, angle: 0), area: CGRect(x: x - 4, y: y - 5, width: 224, height: 20))
  }

  nonisolated static let typedPapers: [TypedPaper] = [
    TypedPaper(
      name: "a number in the boxes of a tax form",
      print: [("–", 164, 500), ("–", 224, 500), ("Social security number", 100, 530)],
      answers: [boxes("987654321", 100, 500)], from: CGPoint(x: 97, y: 505), to: CGPoint(x: 312, y: 505),
      covered: [CGRect(x: 100, y: 500, width: 207, height: 9)]),
    TypedPaper(
      name: "three numbers with dashes between them", print: [("–", 164, 500), ("–", 224, 500)],
      answers: [answer("987", 110, 500, 50), answer("65", 184, 500, 34), answer("4321", 244, 500, 60)],
      from: CGPoint(x: 108, y: 505), to: CGPoint(x: 272, y: 505),
      covered: [
        CGRect(x: 110, y: 500, width: 20, height: 9), CGRect(x: 184, y: 500, width: 13, height: 9),
        CGRect(x: 244, y: 500, width: 26, height: 9),
      ]),
    TypedPaper(
      name: "a name on a dotted line", print: [("Name", 72, 500), ("..............................", 112, 500)],
      answers: [answer("Nora Ellis", 130, 502, 160)], from: CGPoint(x: 128, y: 507), to: CGPoint(x: 190, y: 507),
      covered: [CGRect(x: 130, y: 502, width: 54, height: 9)]),
    TypedPaper(
      name: "an answer between two printed words", print: [("born", 72, 500), ("in", 240, 500), ("Canada", 260, 500)],
      answers: [answer("9 June 1994", 110, 500, 120)], from: CGPoint(x: 74, y: 505), to: CGPoint(x: 250, y: 505),
      covered: [CGRect(x: 110, y: 500, width: 62, height: 9), CGRect(x: 72, y: 500, width: 24, height: 9)]),
    TypedPaper(
      name: "from print to something typed after it", print: [("Passport", 72, 500), ("Phone", 72, 460)],
      answers: [answer("5550104728", 140, 501, 120)], from: CGPoint(x: 80, y: 505), to: CGPoint(x: 206, y: 505),
      covered: [CGRect(x: 140, y: 501, width: 66, height: 9), CGRect(x: 72, y: 500, width: 44, height: 9)]),
    TypedPaper(
      name: "typed beside nothing, over the next line of print", print: [("Phone", 72, 460)],
      answers: [answer("Nora Ellis", 140, 480, 120)], from: CGPoint(x: 138, y: 484), to: CGPoint(x: 196, y: 484),
      covered: [CGRect(x: 140, y: 480, width: 54, height: 9)]),
    TypedPaper(
      name: "on a page that was turned", print: [("Passport", 72, 500), ("Phone", 72, 460)],
      answers: [answer("5550104728", 140, 501, 120)], from: CGPoint(x: 80, y: 505), to: CGPoint(x: 206, y: 505),
      covered: [CGRect(x: 140, y: 501, width: 66, height: 9), CGRect(x: 72, y: 500, width: 44, height: 9)],
      isTurned: true),
  ]

  @Test("What was typed stands among the printed words where somebody reading would come to it")
  func typedWordsInTheirPlaces() throws {
    var packet = Packet(try SourceFile(contents: HiddenDesk.pdf([[]]), from: URL(filePath: "/x.pdf")))
    let id = packet.pages[0].id
    func print(_ word: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ line: Int) -> PageWord {
      PageWord(word, in: CGRect(x: x, y: y - 3, width: width, height: 14), line: line)
    }
    // Two columns, and a line under them. The first has a gap, the second begins beside it.
    let printed = [
      print("born", 72, 500, 24, 0), print("in", 240, 500, 10, 0), print("Ottawa", 72, 480, 40, 1),
      print("Phone", 330, 500, 36, 2), print("Email", 330, 480, 36, 3), print("Signature", 72, 300, 60, 4),
    ]
    for answer in [
      Self.answer("9 June 1994", 110, 500, 120), Self.answer("555-0104", 380, 501, 60),
      Self.answer("Nora", 300, 320, 60),
    ] {
      try packet.add(Mark(.answer(answer)), to: id)
    }
    let words = packet.pages[0].words(among: printed)
    #expect(
      words.map(\.text) == [
        "born", "9", "June", "1994", "in", "Ottawa", "Phone", "555-0104", "Email", "Nora", "Signature",
      ])
    #expect(words.map(\.line) == [0, 0, 0, 0, 0, 1, 2, 2, 3, 4, 5] && words.filter(\.isTyped).count == 5)
    // What black covers is written down as print only, because what was typed can change. Far apart, as in cells.
    #expect(WordRange.text(under: CGRect(x: 60, y: 490, width: 200, height: 24), in: words) == "born\tin")
    #expect(packet.pages[0].words(among: []).map(\.text) == ["9", "June", "1994", "555-0104", "Nora"])
  }

  @Test("On a page that was scanned crooked, typed words are where they are drawn")
  func crookedAnswer() throws {
    // It rises by about 17 points until its end.
    let text = "Maria de la Cruz of Port Ellery"
    let answer = Answer(
      text, place: .letters([.init(text, at: CGPoint(x: 100, y: 400))], size: 12, angle: 0.1),
      area: CGRect(x: 98, y: 396, width: 240, height: 40))
    let mark = Mark(.answer(answer))
    let last = try #require(mark.typedWords.last)
    #expect(last.text == "Ellery" && last.area.minY > 405 && last.area.maxY > 420)
    var packet = Packet(try SourceFile(contents: HiddenDesk.pdf([[]]), from: URL(filePath: "/x.pdf")))
    try packet.add(mark, to: packet.pages[0].id)
    #expect(packet.pages[0].typed(under: Blackout(last.area)) == ["Ellery"])
  }

  @Test(
    "A drag over what was typed covers all of it, whatever is printed around it", arguments: typedPapers, [false, true])
  func coveringTyped(_ paper: TypedPaper, isWhite: Bool) async throws {
    try await Desk.onRunLoop {
      let folder = URL.temporaryDirectory.appending(path: "typed-\(UUID().uuidString)")
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      defer { try? FileManager.default.removeItem(at: folder) }
      let file = folder.appending(path: "Form.pdf")
      try HiddenDesk.pdf(printed: paper.print).write(to: file)
      let hand = Hand(engines: .samples())
      defer { hand.close() }
      #expect(hand.open(file))
      let model = hand.model
      for answer in paper.answers { model.add(Mark(.answer(answer)), to: model.packet.pages[0].id) }
      let size = model.packet.pages[0].size
      if paper.isTurned { model.change { $0.turn([$0.pages[0].id]) } }
      func turned(_ point: CGPoint) -> CGPoint { paper.isTurned ? CGPoint(x: point.y, y: size.width - point.x) : point }
      hand.type("b")
      hand.wait { !hand.desk.wordsAreMissing }
      if isWhite {
        var options = model.options
        options.cover = .paper
        options.blackOut = .words
        model.setOptions(options)
      }
      hand.settle(0.3)
      let height = model.packet.pages[0].size.height
      let (from, to) = (turned(paper.from), turned(paper.to))
      model.desk?.reveal(
        model.packet.pages[0].id, CGRect(origin: from, size: CGSize(width: 1, height: 1)), isGentle: false)
      hand.settle(0.2)
      hand.drag(from: hand.onPage(0, from.x, height - from.y), to: hand.onPage(0, to.x, height - to.y))
      let covers = model.packet.pages[0].marks.compactMap(\.cover?.area)
      #expect(!covers.isEmpty)
      for area in paper.covered {
        let corners = [CGPoint(x: area.minX, y: area.minY), CGPoint(x: area.maxX, y: area.maxY)].map(turned)
        let wanted = CGRect(
          x: min(corners[0].x, corners[1].x), y: min(corners[0].y, corners[1].y),
          width: abs(corners[0].x - corners[1].x),
          height: abs(corners[0].y - corners[1].y))
        // All of it, looked at in small steps: two areas may cover it together.
        let isBlack = stride(from: wanted.minX + 0.5, to: wanted.maxX, by: 1).allSatisfy { x in
          stride(from: wanted.minY + 0.5, to: wanted.maxY, by: 1).allSatisfy { y in
            covers.contains { $0.contains(CGPoint(x: x, y: y)) }
          }
        }
        #expect(isBlack, "\(wanted) isn't covered by \(covers)")
      }
      // Whatever colour lies over it, nothing in a copy says it any more.
      hand.wait(20) { model.unread.isEmpty }
      let copy = try CheckedCopy.make(of: model.packet.pages, hidden: .now(in: model.packet)).data
      let said = HeldText.words(of: PDFDocument(data: copy)?.string ?? "").joined()
      for answer in paper.answers {
        #expect(!said.contains(HeldText.words(of: answer.value).joined()), "the copy still says \(answer.value)")
      }
    }
  }
}
