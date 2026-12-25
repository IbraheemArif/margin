import CoreGraphics
import Foundation
import Testing

@testable import MarginApp
@testable import MarginCore

/// What holds for every drag with *Black out*, on many pages and between any two places on them.
///
/// - A word is wholly black afterwards or wholly free, above all one that the hand's box covers by more than a fifth of its
///   height. Half a name can be read, and the app would take it for one that isn't covered. Only the black of a drag along
///   one line can lie on parts of others, if the file says that this line is as high as three.
/// - Nothing that 0.9.1 covered with the same drag stays open, unless the drag went along one line and meant only that, or
///   it stands above or below both ends of the drag. A file can have it between them all the same, and nobody went there.
/// - Whoever draws a frame finds all that is in it black.
@MainActor
@Suite("Drags of words", .serialized)
struct DragPrincipleTests {
  typealias Print = (text: String, x: CGFloat, y: CGFloat, size: CGFloat)

  /// Words with their lines as a file has them: each entry is a line of its own, in this order.
  static func words(_ prints: [Print]) -> [PageWord] {
    prints.enumerated().flatMap { line, print -> [PageWord] in
      var x = print.x
      return print.text.split(separator: " ").map { text in
        // About as wide as Helvetica, and as high as a PDF says it is.
        let width = CGFloat(text.count) * print.size * 0.52
        defer { x += width + print.size * 0.28 }
        return PageWord(
          String(text), in: CGRect(x: x, y: print.y - print.size * 0.22, width: width, height: print.size * 1.15),
          line: line)
      }
    }
  }

  /// A row of a table as a browser sets it: the cells with one line stand in the middle beside one with several.
  nonisolated static func bookings(_ height: CGFloat, _ lines: [String], isTop: Bool = false) -> [Print] {
    var prints: [Print] = []
    for row in 0..<3 {
      let top = 700 - CGFloat(row) * (CGFloat(lines.count) * height + 14)
      let middle = isTop ? top : top - CGFloat(lines.count - 1) * height / 2
      prints.append(("0\(row + 2).06.", 48, middle, 12))
      for (index, line) in lines.enumerated() { prints.append((line, 130, top - CGFloat(index) * height, 12)) }
      prints.append(("-9\(row)0.00", 520, middle, 12))
    }
    return prints
  }

  nonisolated static let papers: [String: [Print]] = [
    "letterhead": [
      ("Whitlock Ellis", 72, 720, 28), ("14 Alder Lane, Flat 9, Ottawa K1A 0B1", 330, 738, 9),
      ("whitlock.ellis@harbour.example", 330, 727, 9), ("Tel. 555 0104", 330, 716, 9),
      ("Dear Ms Young, the rent is due on the first.", 72, 660, 12),
    ],
    "large first letter": [
      ("W", 72, 676, 48), ("hitlock Ellis lives at the harbour since she was born", 122, 708, 12),
      ("Her brother Mark lives in the flat above hers", 122, 692, 12), ("and her mother Nora next door", 122, 676, 12),
      ("Nobody else has a key.", 72, 660, 12),
    ],
    // A PDF can say that the first letter stands on one line with the words beside it, and all of them are that high.
    "a line as high as three": [
      ("Whitlock Ellis lives at the harbour since she was born", 72, 682, 40),
      ("Her brother Mark lives in the flat above hers", 122, 692, 12), ("and her mother Nora next door", 122, 676, 12),
      ("Nobody else has a key.", 72, 660, 12),
    ],
    "a letterhead on one line": [
      ("Whitlock Ellis 14 Alder Lane, Flat 9, Ottawa K1A 0B1", 72, 720, 28),
      ("whitlock.ellis@harbour.example", 330, 727, 9),
      ("Tel. 555 0104", 330, 716, 9), ("Dear Ms Young, the rent is due on the first.", 72, 660, 12),
    ],
    "two forms side by side": [
      ("Tenant", 72, 700, 12), ("Whitlock Ellis", 130, 700, 12), ("Landlord", 320, 703, 12),
      ("Nora Moreno", 390, 703, 12),
      ("Address", 72, 684, 12), ("14 Alder Lane", 130, 684, 12), ("Address", 320, 687, 12),
      ("3 Mill Road", 390, 687, 12),
      ("Phone", 72, 668, 12), ("555 0104", 130, 668, 12), ("Phone", 320, 671, 12), ("555 0199", 390, 671, 12),
    ],
    "columns": [
      ("The tenant Whitlock Ellis moves", 72, 700, 11), ("into the flat on the first of", 72, 686, 11),
      ("June and pays 950 a month to", 72, 672, 11), ("the account of Nora Moreno", 72, 658, 11),
      ("The keys are with Mark Wood", 330, 700, 11), ("who lives next door and can be", 330, 686, 11),
      ("reached at 555 0104 on any day", 330, 672, 11), ("but never on a Sunday", 330, 658, 11),
    ],
    "answers after their labels": [
      ("Name", 72, 700, 12), ("Address", 72, 680, 12), ("Phone", 72, 660, 12), ("Signature", 72, 640, 12),
      ("The rent is due on the first of the month.", 72, 600, 12), ("Whitlock Ellis", 150, 700, 12),
      ("14 Alder Lane, Ottawa", 150, 680, 12), ("555 0104", 150, 660, 12),
    ],
    // Nobody has answered the last label of the second column, and it stands close under the others.
    "a label without an answer": [
      ("Name:", 72, 700, 12), ("Address:", 72, 680, 12), ("Date:", 300, 700, 12), ("Phone:", 300, 680, 12),
      ("Place:", 300, 660, 12), ("Whitlock Ellis", 140, 700, 12), ("14 Alder Lane", 140, 680, 12),
      ("9 June 1994", 360, 700, 12), ("555 0104", 360, 680, 12),
    ],
    "centred": [
      ("Whitlock Ellis", 268, 700, 12), ("14 Alder Lane, Flat 9 near the old harbour", 192, 685, 12),
      ("Ottawa", 290, 670, 12),
      ("Dear neighbours, the harbour is closed", 72, 620, 12),
    ],
    "footnotes": [
      ("The flat is let to Whitlock Ellis", 72, 700, 12), ("1", 278, 705, 7),
      ("from the first of June on.", 286, 700, 12),
      ("She pays 950 a month.", 72, 684, 12), ("1", 72, 80, 6), ("Born Moreno, 9 June 1994", 80, 76, 8),
      ("2", 72, 70, 6), ("See the letter of Nora Moreno", 80, 66, 8),
    ],
    "a cell of two lines": bookings(18, ["Transfer to Whitlock Ellis", "DE89 3704 0044 0532 0130 00"]),
    "a cell of two lines, far apart": bookings(20.4, ["Transfer to Whitlock Ellis", "DE89 3704 0044 0532 0130 00"]),
    "a cell of two lines, close": bookings(13.8, ["Transfer to Whitlock Ellis", "DE89 3704 0044 0532 0130 00"]),
    // Read from a browser's PDF, the sums come after all that stands to the left of them.
    "sums at the end of the file": {
      let rows = bookings(20.4, ["Transfer to Whitlock Ellis", "DE89 3704 0044 0532 0130 00"])
      return rows.filter { !$0.text.hasPrefix("-") } + rows.filter { $0.text.hasPrefix("-") }
    }(),
    "a cell of three lines": bookings(18, ["Transfer to", "Whitlock Ellis", "DE89 3704 0044"]),
    "cells from the top": bookings(18, ["Transfer to Whitlock Ellis", "DE89 3704 0044"], isTop: true),
    "cells from the top, sums at the end": {
      let rows = bookings(18, ["Transfer to Whitlock Ellis", "DE89 3704 0044"], isTop: true)
      return rows.filter { !$0.text.hasPrefix("-") } + rows.filter { $0.text.hasPrefix("-") }
    }(),
  ]

  /// How much of a word is black, looked at in small steps. A PDF says that words are higher than their letters, so it is
  /// about the three middle fifths of them.
  static func share(_ area: CGRect, _ black: [CGRect]) -> CGFloat {
    let core = area.insetBy(dx: 0, dy: area.height * 0.2)
    let near = black.filter { $0.intersects(core) }
    if near.isEmpty { return 0 }
    if near.contains(where: { $0.contains(core) }) { return 1 }
    let steps = (12, 12)
    let hits = (0..<steps.0 * steps.1).count { step in
      let point = CGPoint(
        x: core.minX + core.width * (CGFloat(step % steps.0) + 0.5) / CGFloat(steps.0),
        y: core.minY + core.height * (CGFloat(step / steps.0) + 0.5) / CGFloat(steps.1))
      return near.contains { $0.contains(point) }
    }
    return CGFloat(hits) / CGFloat(steps.0 * steps.1)
  }

  /// What the tool does from one place to another.
  static func drag(_ words: [PageWord], _ from: CGPoint, _ to: CGPoint) -> (first: Int, covers: [Cover])? {
    let box = box(from, to)
    let first =
      WordRange.word(at: from, in: words, within: WordRange.near) ?? WordRange.first(in: box, from: from, of: words)
    return first.flatMap { first in
      CoveringDrag(from: first, on: from, among: words).map { (first, $0.covers(to: to)) }
    }
  }

  /// By quarters, and exactly.
  static func turn(_ quarters: Int) -> CGAffineTransform {
    let quarter = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 0, ty: 0)
    return (0..<quarters).reduce(.identity) { way, _ in way.concatenating(quarter) }
  }

  static func box(_ from: CGPoint, _ to: CGPoint) -> CGRect {
    CGRect(x: min(from.x, to.x), y: min(from.y, to.y), width: abs(to.x - from.x), height: abs(to.y - from.y))
  }

  /// From each third word to each other one, and around all that lies between them.
  static func ways(_ words: [PageWord]) -> [(from: CGPoint, to: CGPoint)] {
    let chosen = words.enumerated().filter { $0.offset % 3 == 0 || $0.offset == words.count - 1 }.map(\.element.area)
    return chosen.flatMap { one in
      chosen.flatMap { other -> [(CGPoint, CGPoint)] in
        let both = one.union(other)
        return [
          (CGPoint(x: one.midX, y: one.midY), CGPoint(x: other.midX, y: other.midY)),
          (CGPoint(x: both.minX - 8, y: both.maxY + 5), CGPoint(x: both.maxX + 8, y: both.minY - 5)),
          (CGPoint(x: both.maxX + 8, y: both.minY - 5), CGPoint(x: both.minX - 8, y: both.maxY + 5)),
        ]
      }
    }
  }

  @Test(
    "No drag leaves half a word, and none covers less than it did, whichever way the page lies",
    arguments: papers.keys.sorted(), 0..<4)
  func everyDrag(_ name: String, _ turn: Int) throws {
    let words = Self.words(try #require(Self.papers[name]))
    // The hand and the words are turned together. What comes of it is judged upright.
    let way = Self.turn(turn)
    let lying = words.applying(way)
    var (cut, less, open) = (Set<String>(), Set<String>(), Set<String>())
    for (from, to) in Self.ways(words) {
      guard let (first, covers) = Self.drag(lying, from.applying(way), to.applying(way)) else { continue }
      let (black, before) = (
        covers.map { $0.area.applying(way.inverted()) }, DragsOf091.covers(from: first, to: to, in: words).map(\.area)
      )
      let box = Self.box(from, to)
      let isAlong = Self.isAlong(words, box)
      for word in words {
        let now = Self.share(word.area, black)
        let shared = min(box.maxY, word.area.maxY) - max(box.minY, word.area.minY)
        let isInBox = shared > word.area.height * 0.2 && box.minX < word.area.midX && box.maxX > word.area.midX
        let way =
          "\(Int(from.x)),\(Int(from.y))→\(Int(to.x)),\(Int(to.y)): \(word.text) at \(Int(word.area.minX)),\(Int(word.area.minY))"
        // In columns of text it goes on to the end of the first one.
        let isBeyond = name != "columns" && Self.isBeyond(word, Self.reach(from, to, first, words))
        if now > 0.05, now < 0.95, isInBox || before.count > 1 { cut.insert(way + " \(Int(now * 100))%") }
        if !isAlong, !isBeyond, Self.share(word.area, before) > 0.95, now < 0.95 { less.insert(way) }
        // Whoever draws a frame means all that is in it.
        if box.contains(CGPoint(x: word.area.midX, y: word.area.midY)), !Self.isOnWord(words, from), now < 0.95 {
          open.insert(way)
        }
      }
    }
    #expect(cut.isEmpty, "cut \(cut.count): \(cut.sorted().prefix(6))")
    #expect(less.isEmpty, "less than before \(less.count): \(less.sorted().prefix(6))")
    #expect(open.isEmpty, "left in the frame \(open.count): \(open.sorted().prefix(6))")
  }

  /// The hand's box, with the word that it began on and the line it ended on, which is the one nearest to it.
  static func reach(_ from: CGPoint, _ to: CGPoint, _ first: Int, _ words: [PageWord]) -> CGRect {
    func far(_ word: PageWord) -> CGFloat { max(word.area.minY - to.y, to.y - word.area.maxY, 0) }
    let least = words.map(far).min() ?? 0
    return words.filter { far($0) == least }.reduce(box(from, to).union(words[first].area)) { $0.union($1.area) }
  }

  static func isBeyond(_ word: PageWord, _ reach: CGRect) -> Bool {
    min(reach.maxY, word.area.maxY) - max(reach.minY, word.area.minY) <= word.area.height * 0.2
  }

  @Test(
    "Nothing goes black that stands above both ends of a drag or below them",
    arguments: [
      "answers after their labels", "two forms side by side", "a label without an answer", "centred", "footnotes",
    ], 0..<4)
  func nothingBeyond(_ name: String, _ turn: Int) throws {
    let words = Self.words(try #require(Self.papers[name]))
    let way = Self.turn(turn)
    let lying = words.applying(way)
    for (from, to) in Self.ways(words) {
      guard let (first, covers) = Self.drag(lying, from.applying(way), to.applying(way)) else { continue }
      let (reach, black) = (Self.reach(from, to, first, words), covers.map { $0.area.applying(way.inverted()) })
      let beyond = words.filter { Self.isBeyond($0, reach) && Self.share($0.area, black) > 0.05 }.map(\.text)
      #expect(beyond.isEmpty, "\(from) → \(to)")
    }
  }

  static func isOnWord(_ words: [PageWord], _ point: CGPoint) -> Bool {
    WordRange.word(at: point, in: words, within: WordRange.near) != nil
  }

  /// The hand went over one line and nothing else, however far beside its words it began.
  static func isAlong(_ words: [PageWord], _ box: CGRect) -> Bool {
    let under = words.map(\.area).filter { area in
      min(box.maxY, area.maxY) - max(box.minY, area.minY) > min(area.height * 0.2, box.height * 0.9)
        && box.minX < area.maxX && box.maxX > area.minX
    }
    return under.allSatisfy { one in
      under.allSatisfy { min(one.maxY, $0.maxY) - max(one.minY, $0.minY) >= max(one.height, $0.height) / 2 }
    }
  }

  @Test(
    "Something large behind the print doesn't go black with it, wherever the file has it", arguments: [true, false])
  func draft(_ isFirst: Bool) throws {
    let rows: [Print] = (0..<20).map {
      ("The rent of flat \($0) is paid on the first of the month", 72, 700 - CGFloat($0) * 16, 12)
    }
    let draft = PageWord("DRAFT", in: CGRect(x: 150, y: 400, width: 300, height: 300), line: isFirst ? -1 : 99)
    let words = isFirst ? [draft] + Self.words(rows) : Self.words(rows) + [draft]
    for turn in 0..<2 {
      let way = Self.turn(turn)
      for (from, to, lines) in [
        // Along a line, between two words of it, over three lines, and a frame around six.
        (CGPoint(x: 90, y: 560), CGPoint(x: 330, y: 560), 1), (CGPoint(x: 260, y: 545), CGPoint(x: 262, y: 545), 1),
        (CGPoint(x: 90, y: 560), CGPoint(x: 330, y: 528), 3), (CGPoint(x: 60, y: 598), CGPoint(x: 560, y: 506), 6),
      ] {
        let covers = try #require(Self.drag(words.applying(way), from.applying(way), to.applying(way))).covers
        let areas = covers.map(\.area)
        let isThin = areas.allSatisfy { min($0.width, $0.height) < 20 }
        #expect(isThin && areas.count == lines, "\(areas)")
      }
    }
  }

  @Test(
    "A drag along a row of a table covers all lines of the cells between its ends",
    arguments: papers.keys.filter { $0.contains("cell") }.sorted())
  func alongARow(_ name: String) throws {
    let words = Self.words(try #require(Self.papers[name]))
    let day = try #require(words.firstIndex { $0.text == "03.06." })
    let sum = try #require(words.firstIndex { $0.text == "-910.00" })
    // Everything of the second booking, wherever the file has its sum.
    let next = try #require(words.firstIndex { $0.text == "04.06." })
    let row = words[day..<next].map(\.text) + (sum > next ? ["-910.00"] : [])
    let (one, other) = (words[day].area, words[sum].area)
    let (left, right) = (CGPoint(x: one.midX, y: one.midY), CGPoint(x: other.midX, y: other.midY))
    for (from, to) in [(left, right), (right, left), (CGPoint(x: 38, y: left.y), CGPoint(x: 590, y: right.y - 2))] {
      let covers = try #require(Self.drag(words, from, to)).covers
      let black = words.filter { Self.share($0.area, covers.map(\.area)) > 0.95 }.map(\.text)
      #expect(black == row, "\(covers.map(\.area))")
      // The app knows all of it.
      let known = covers.compactMap(\.text).joined(separator: " ").split(whereSeparator: \.isWhitespace).map(
        String.init)
      #expect(known.sorted() == black.sorted())
    }
  }
}

/// How 0.9.1 chose what a drag covers.
private enum DragsOf091 {
  static func covers(from first: Int, to end: CGPoint, in words: [PageWord]) -> [Cover] {
    let lines = Dictionary(grouping: words.indices, by: { words[$0].line }).sorted { $0.key < $1.key }.map(\.value)
    func area(_ line: [Int]) -> CGRect { line.reduce(CGRect.null) { $0.union(words[$1].area) } }
    func up(_ area: CGRect) -> CGFloat { max(area.minY - end.y, end.y - area.maxY, 0) }
    func across(_ area: CGRect) -> CGFloat { max(area.minX - end.x, end.x - area.maxX, 0) }
    let line = lines.min { (up(area($0)), across(area($0))) < (up(area($1)), across(area($1))) } ?? []
    guard let last = line.min(by: { across(words[$0].area) < across(words[$1].area) }) else { return [] }
    return Dictionary(grouping: words[min(first, last)...max(first, last)], by: \.line).values.map { words in
      Cover.over(words.reduce(CGRect.null) { $0.union($1.area) }, text: nil)
    }
  }
}
