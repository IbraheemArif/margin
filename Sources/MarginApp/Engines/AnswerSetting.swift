import CoreGraphics
import CoreText
import Foundation
import MarginCore

/// Works out where the letters of an answer go.
struct AnswerSetting {
  /// Of the letters, which are measured the way they will be drawn.
  private let look: PrintLook?
  /// As large as they get.
  private let size: CGFloat

  static func placement(of text: String, in blank: FormBlank, on page: Page) -> PlacedAnswer {
    AnswerSetting(look: blank.look, size: blank.size ?? usualSize).place(text, in: blank, on: page)
  }

  private func place(_ text: String, in blank: FormBlank, on page: Page) -> PlacedAnswer {
    let box = Upright(blank.area, turns: page.turn.count)
    switch blank.kind {
    case .tick:
      return PlacedAnswer(place: text.isEmpty ? nil : .tick(blank.area), carets: [])
    case .comb:
      return comb(text, blank.cells.map { Upright($0, turns: page.turn.count) }, box)
    case .line where (2...4).contains(blank.cells.count):
      return parts(text, blank.cells.map { Upright($0, turns: page.turn.count) }, box, writing: blank.writing)
    case .line, .block, .signature:
      guard let longest = blank.longest else {
        return lines(text, in: box, isBlock: blank.kind == .block, writing: blank.writing)
      }
      let least = min(longest, Self.usualLength)
      let needed = min(max(width(text, size) + 6, least), longest)
      let long = box.reaching(needed)
      var placed = lines(text, in: long, isBlock: false)
      placed.area = long.area
      return placed
    }
  }

  static let usualSize: CGFloat = 13
  private static let leastSize: CGFloat = 7
  /// What a blank that someone made is long before its words need more.
  static let usualLength: CGFloat = 200

  private func lines(_ text: String, in box: Upright, isBlock: Bool, writing: FormBlank.Writing? = nil)
    -> PlacedAnswer
  {
    let room = box.size.width - 4
    let count = isBlock ? max(writing?.rows ?? Int(box.size.height / 24), 1) : 1
    var size = writing.map { min(max($0.size, Self.leastSize), self.size) } ?? self.size
    if !isBlock {
      // Small letters are a little wider than large ones made smaller, so this takes a few tries.
      var width = self.width(text, size)
      while width > room, size > Self.leastSize {
        size = max(size * min(room / width, 0.99), Self.leastSize)
        width = self.width(text, size)
      }
    }

    let lowest = writing.map { $0.foot(of: size) } ?? 3.6
    var runs: [Answer.Run] = []
    var carets: [CGRect] = []
    var rest = Substring(text)
    var number = 0
    // The caret goes to the next line with Return, and at the end of a full line only with the next
    // letter.
    var isNewLine = true
    while number < count, isNewLine || !rest.isEmpty {
      let end = isBlock ? rest.firstIndex(where: \.isNewline) : nil
      let line = rest[..<(end ?? rest.endIndex)]
      let part = fitting(line, size, room, breaksWords: number == count - 1)
      rest = rest.dropFirst(part.count)
      let height = box.size.height / CGFloat(count)
      // Just above the printed line, so that the tails of letters cross it as in handwriting.
      let foot = CGPoint(x: 2, y: (writing?.pitch ?? height) * CGFloat(count - 1 - number) + lowest)
      let set = self.set(String(part), size)
      let from = isNewLine ? 0 : 1
      for index in from...max(part.utf16.count, from) where index <= part.utf16.count {
        let across = CTLineGetOffsetForStringIndex(set, index, nil)
        carets.append(box.caret(at: CGPoint(x: foot.x + across, y: foot.y), size))
      }
      if part.contains(where: { !$0.isWhitespace }) {
        runs.append(Answer.Run(String(part), at: box.seen(foot)))
      }
      number += 1
      isNewLine = part.count == line.count && end != nil
      // Where there is no next line, the break is left over like a word that has no room.
      if isNewLine, number < count, let after = rest.popFirst(), let last = carets.last {
        // Some line breaks count as two letters.
        carets += [CGRect](repeating: last, count: after.utf16.count - 1)
      }
    }
    return PlacedAnswer(
      place: runs.isEmpty ? nil : .letters(runs, size: size, angle: box.angle), carets: carets,
      remainder: String(rest))
  }

  private func fitting(
    _ text: Substring, _ size: CGFloat, _ room: CGFloat, breaksWords: Bool
  ) -> Substring {
    guard width(String(text), size) > room + 0.01 else { return text }
    // Halved again and again, because a whole book may have been pasted.
    let ends = Array(text.indices)
    var (fits, tooLong) = (0, ends.count)
    while tooLong - fits > 1 {
      let middle = (fits + tooLong) / 2
      if width(String(text[..<ends[middle]]), size) > room { tooLong = middle } else { fits = middle }
    }
    let part = text[..<ends[fits]]
    if !breaksWords, let space = part.lastIndex(where: \.isWhitespace) { return part[...space] }
    return part
  }

  /// For a line printed in parts, as `__/__/____` or `(___) ___-____`. What stands between two parts of an answer takes
  /// the writing on to the next one, and isn't written, because it is printed there already.
  private func parts(
    _ text: String, _ cells: [Upright], _ box: Upright, writing: FormBlank.Writing?
  ) -> PlacedAnswer {
    let size = min(max(writing?.size ?? self.size, Self.leastSize), self.size)
    let foot = writing?.foot ?? 3.6
    var pieces = [[Character]](repeating: [], count: cells.count)
    /// Before each letter and after the last one, how far into which part the writing is.
    var places: [(cell: Int, letters: Int)] = [(0, 0)]
    var now = 0
    var rest = ""
    for letter in text {
      if letter.isLetter || letter.isNumber {
        if rest.isEmpty { pieces[now].append(letter) } else { rest.append(letter) }
      } else if !pieces[now].isEmpty, now + 1 < cells.count {
        now += 1
      }
      places += [(cell: Int, letters: Int)](repeating: (now, pieces[now].count), count: letter.utf16.count)
      // Wider than its part it would stand on the next one.
      if width(String(pieces[now]), size) > cells[now].size.width + 4, let last = pieces[now].popLast() {
        rest.append(last)
      }
    }
    func start(_ cell: Int) -> CGFloat { (cells[cell].size.width - width(String(pieces[cell]), size)) / 2 }
    let runs = cells.indices.filter { !pieces[$0].isEmpty }.map { cell in
      Answer.Run(String(pieces[cell]), at: cells[cell].seen(CGPoint(x: start(cell), y: foot)))
    }
    let carets = places.map { place in
      let before = width(String(pieces[place.cell].prefix(place.letters)), size)
      return cells[place.cell].caret(at: CGPoint(x: start(place.cell) + before, y: foot), size)
    }
    return PlacedAnswer(
      place: runs.isEmpty ? nil : .letters(runs, size: size, angle: box.angle), carets: carets, remainder: rest)
  }

  private func comb(_ text: String, _ cells: [Upright], _ box: Upright) -> PlacedAnswer {
    // A letter fills a good half of its square, and a large one isn't wider than that.
    let square = cells.first?.size ?? CGSize(width: 20, height: 20)
    let size = min(size, square.height * 0.62, max(square.width * 0.95, 12))
    let font = Lettering.font(ofSize: size, look)
    var runs: [Answer.Run] = []
    var carets: [CGRect] = []
    var rest = ""
    var next = 0
    for letter in text {
      let cell = cells[min(next, max(cells.count - 1, 0))]
      let foot = CGPoint(x: 0, y: (cell.size.height - CTFontGetCapHeight(font)) / 2)
      let before = cell.caret(at: CGPoint(x: 3, y: foot.y), size)
      carets += [CGRect](repeating: before, count: letter.utf16.count)
      // Nobody writes the spaces and dashes of a number into squares.
      guard letter.isLetter || letter.isNumber else { continue }
      guard next < cells.count else {
        rest.append(letter)
        continue
      }
      let width = self.width(String(letter), size)
      runs.append(
        Answer.Run(
          String(letter), at: cell.seen(CGPoint(x: (cell.size.width - width) / 2, y: foot.y))))
      next += 1
    }
    if let last = cells.last {
      let isFull = next >= cells.count
      let cell = isFull ? last : cells[next]
      carets.append(
        cell.caret(
          at: CGPoint(
            x: isFull ? cell.size.width - 2 : 3,
            y: (cell.size.height - CTFontGetCapHeight(font)) / 2), size))
    }
    return PlacedAnswer(
      place: runs.isEmpty ? nil : .letters(runs, size: size, angle: box.angle),
      carets: carets, remainder: rest)
  }

  private func set(_ text: String, _ size: CGFloat) -> CTLine {
    CTLineCreateWithAttributedString(
      NSAttributedString(
        string: text,
        attributes: [.init(kCTFontAttributeName as String): Lettering.font(ofSize: size, look)]))
  }

  private func width(_ text: String, _ size: CGFloat) -> CGFloat {
    CTLineGetTypographicBounds(set(text, size), nil, nil, nil)
  }
}

/// A box measured from its own lower left corner, as if the page hadn't been turned.
private struct Upright {
  let area: CGRect
  private let turns: Int
  let size: CGSize

  init(_ area: CGRect, turns: Int) {
    self.area = area
    self.turns = turns
    size =
      turns % 2 == 0 ? area.size : CGSize(width: area.height, height: area.width)
  }

  /// The same box, with its end somewhere else.
  func reaching(_ length: CGFloat) -> Upright {
    let (start, end) = (seen(.zero), seen(CGPoint(x: length, y: size.height)))
    let area = CGRect(
      x: min(start.x, end.x), y: min(start.y, end.y), width: abs(start.x - end.x),
      height: abs(start.y - end.y))
    return Upright(area, turns: turns)
  }

  /// Which way writing runs on the page as it is seen.
  var angle: CGFloat { -CGFloat(turns) * .pi / 2 }

  func seen(_ point: CGPoint) -> CGPoint {
    switch turns {
    case 1: CGPoint(x: area.minX + point.y, y: area.maxY - point.x)
    case 2: CGPoint(x: area.maxX - point.x, y: area.maxY - point.y)
    case 3: CGPoint(x: area.maxX - point.y, y: area.minY + point.x)
    default: CGPoint(x: area.minX + point.x, y: area.minY + point.y)
    }
  }

  func caret(at foot: CGPoint, _ size: CGFloat) -> CGRect {
    let low = seen(CGPoint(x: foot.x, y: foot.y - size * 0.24))
    let high = seen(CGPoint(x: foot.x, y: foot.y + size * 0.94))
    return CGRect(
      x: min(low.x, high.x), y: min(low.y, high.y), width: abs(low.x - high.x),
      height: abs(low.y - high.y))
  }
}
