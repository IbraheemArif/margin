import CoreGraphics
import MarginCore

/// Whole words between two places on a page.
enum WordRange {
  /// How near a word is meant, in points of the page.
  static let near: CGFloat = 4

  /// Of the words that a drag has reached, the one nearest to where it began.
  static func first(in area: CGRect, from start: CGPoint, of words: [PageWord]) -> Int? {
    let area = area.insetBy(dx: -0.5, dy: -0.5)
    return words.indices.filter { index in
      // A PDF says that words are higher than their letters.
      let word = words[index].area
      return word.insetBy(dx: 0, dy: word.height * 0.2).intersects(area)
    }.min { words[$0].area.distance(to: start) < words[$1].area.distance(to: start) }
  }

  /// The word at a point, or the nearest one if it is that near.
  static func word(at point: CGPoint, in words: [PageWord], within distance: CGFloat) -> Int? {
    func far(_ index: Int) -> CGFloat {
      words[index].more.reduce(words[index].area.distance(to: point)) { min($0, $1.distance(to: point)) }
    }
    let nearest = words.indices.min { far($0) < far($1) }
    return nearest.flatMap { far($0) <= distance ? $0 : nil }
  }

  /// Everything from one word to the one nearest to `end`, the way a text is selected. `start` is where the drag began.
  ///
  /// What an area covers is always read from what lies under it. The words between two others in a file needn't be the ones
  /// between them on the page: the answers of a form are often written after all of its labels.
  static func covers(from first: Int, on start: CGPoint, to end: CGPoint, in words: [PageWord]) -> [Cover] {
    guard words.indices.contains(first) else { return [] }
    // A line can run up or down the page. It is looked at as if it ran from left to right.
    let upright = words.filter { $0.line == words[first].line }.upright
    guard upright.isIdentity else {
      return covers(
        from: first, on: start.applying(upright), to: end.applying(upright), in: words.applying(upright)
      ).map { Cover(area: $0.area.applying(upright.inverted()), text: $0.text) }
    }
    guard let last = last(at: end, in: words) else { return [] }
    var chosen = lines(from: first, to: last, in: words)
    // Something typed can stand between two lines. Whatever the drag went across is meant.
    let taken = Set(chosen.joined())
    let crossed = words.indices.filter { index in
      words[index].isTyped && !taken.contains(index)
        && ([words[index].area] + words[index].more).contains { $0.isCrossed(from: start, to: end) }
    }
    chosen += Dictionary(grouping: crossed, by: { words[$0].line }).sorted { $0.key < $1.key }.map(\.value)
    var areas = chosen.map { line in line.reduce(CGRect.null) { $0.union(words[$1].area) } }
    // The rest of a long typed word, on the next line.
    for rest in chosen.joined().flatMap({ words[$0].more }) {
      let index = areas.firstIndex { $0.isLevel(with: rest) && $0.gap(to: rest) < rest.height }
      if let index { areas[index] = areas[index].union(rest) } else { areas.append(rest) }
    }
    return areas.map { area in
      let whole = whole(area, in: words)
      return Cover.over(whole, text: text(under: whole, in: words))
    }
  }

  /// The word that a drag ends on.
  private static func last(at end: CGPoint, in words: [PageWord]) -> Int? {
    var pieces: [(word: Int, area: CGRect, line: Int)] = []
    for (index, word) in words.enumerated() {
      pieces.append((index, word.area, word.line))
      for rest in word.more { pieces.append((index, rest, -pieces.count - 1)) }
    }
    // The line is chosen first. Otherwise a longer line above or below would draw the end to it. Of those at the same
    // height, in columns or in a form, it is the one with a word next to the pointer.
    func far(_ line: [(word: Int, area: CGRect, line: Int)]) -> (CGFloat, CGFloat, Int) {
      let area = line.reduce(CGRect.null) { $0.union($1.area) }
      return (height(area, end.y), line.map { $0.area.distance(to: end) }.min() ?? 0, line[0].word)
    }
    return Dictionary(grouping: pieces, by: \.line).values.min { far($0) < far($1) }?
      .min { across($0.area, end.x) < across($1.area, end.x) }?.word
  }

  /// The words between two others, line by line. On one line these are the ones that stand there, in whatever order the
  /// file has them, and on several the ones that a reader comes to between them.
  private static func lines(from first: Int, to last: Int, in words: [PageWord]) -> [[Int]] {
    let (one, other) = (words[first].area, words[last].area)
    guard words[first].line == words[last].line || one.isLevel(with: other) else {
      return Dictionary(grouping: min(first, last)...max(first, last), by: { words[$0].line })
        .sorted { $0.key < $1.key }.map(\.value)
    }
    let (left, right) = one.midX <= other.midX ? (one, other) : (other, one)
    return [
      words.indices.filter { index in
        let area = words[index].area
        guard index != first, index != last else { return true }
        guard area.midX > left.midX, area.midX < right.midX else { return false }
        // On a page that was scanned crooked a line climbs.
        let height = left.midY + (right.midY - left.midY) * (area.midX - left.midX) / (right.midX - left.midX)
        return words[index].line == words[first].line || abs(area.midY - height) < area.height * 0.4
      }
    ]
  }

  /// Large enough that no part of something typed looks out from under it.
  static func whole(_ area: CGRect, in words: [PageWord]) -> CGRect {
    words.reduce(area) { area, word in word.isTyped && area.hidesPart(of: word.area) ? area.union(word.area) : area }
  }

  private static func height(_ area: CGRect, _ y: CGFloat) -> CGFloat {
    max(area.minY - y, y - area.maxY, 0)
  }

  private static func across(_ area: CGRect, _ x: CGFloat) -> CGFloat {
    max(area.minX - x, x - area.maxX, 0)
  }

  /// The printed words that nobody can read as a whole any more under an area. What was typed there isn't among them,
  /// because it can change: `Page.words(under:)` knows it as it is at any moment.
  static func text(under area: CGRect, in words: [PageWord]) -> String? {
    let covered = words.filter { !$0.isTyped && area.hidesPart(of: $0.area) }
    return covered.isEmpty ? nil : covered.map { FoundWord($0.text, in: $0.area) }.inCells
  }
}

// MARK: - What was typed here

extension Page {
  /// The words of the print, with what was typed here between them, which whoever reads the page doesn't know. Each stands
  /// where a reader would come to it: on the line that it was written on, or on a line of its own.
  func words(among printed: [PageWord]) -> [PageWord] {
    let typed = typed
    guard !typed.isEmpty else { return printed }
    var lines: [WrittenLine] = []
    for word in printed {
      if lines.last?.number == word.line {
        lines[lines.count - 1].add(word)
      } else {
        lines.append(WrittenLine(word))
      }
    }
    for (mark, words) in typed {
      let turn = self[mark]?.turn ?? .none
      for word in words {
        var typed = PageWord(word.text, in: word.area, line: -1, isTyped: true)
        typed.more = word.more
        lines.place(typed, lying: turn)
      }
    }
    return lines.enumerated().flatMap { index, line in
      line.words.map { word in
        var word = word
        word.line = index
        return word
      }
    }
  }

  /// Whether something typed is that near. It is asked at every move of the pointer.
  func isTyped(at point: CGPoint, within distance: CGFloat) -> Bool {
    marks.contains { mark in
      mark.frame.distance(to: point) <= distance * 2
        && mark.typedWords.contains { $0.areas.contains { $0.distance(to: point) <= distance } }
    }
  }
}

private struct WrittenLine {
  private(set) var words: [PageWord]
  private(set) var area: CGRect
  /// As whoever read the page counted.
  let number: Int

  init(_ word: PageWord) { (words, area, number) = ([word], word.area, word.line) }

  mutating func add(_ word: PageWord) {
    words.append(word)
    area = area.union(word.area)
  }

  /// Where it comes among the words, which may be read from the right.
  mutating func put(_ word: PageWord, lying turn: QuarterTurn) {
    func place(_ word: PageWord) -> CGFloat { turn.upright(word.area).midX }
    let isFromRight = words.count > 1 && place(words[0]) > place(words[words.count - 1])
    let index = words.firstIndex { isFromRight ? place($0) < place(word) : place($0) > place(word) }
    words.insert(word, at: index ?? words.count)
    area = area.union(word.area)
  }
}

extension [WrittenLine] {
  /// Finds the line that something typed was written on. A form can have an answer far away on the same height, in another
  /// column, so it has to be near.
  fileprivate mutating func place(_ word: PageWord, lying turn: QuarterTurn) {
    let area = turn.upright(word.area)
    let lines = map { turn.upright($0.area) }
    let near = lines.indices.filter { index in
      let line = lines[index]
      // One that runs the other way.
      guard line.height <= Swift.max(line.width, area.height * 2) else { return false }
      let shared = Swift.min(area.maxY, line.maxY) - Swift.max(area.minY, line.minY)
      return shared >= Swift.min(area.height, line.height) / 2 && line.gap(to: area) <= area.height * 3
    }
    if let line = near.min(by: { lines[$0].gap(to: area) < lines[$1].gap(to: area) }) {
      return self[line].put(word, lying: turn)
    }
    // On a line of its own, before or after the nearest one.
    let own = WrittenLine(word)
    let middle = CGPoint(x: area.midX, y: area.midY)
    guard let nearest = lines.indices.min(by: { lines[$0].distance(to: middle) < lines[$1].distance(to: middle) })
    else { return append(own) }
    let line = lines[nearest]
    let isAfter = line.minY > area.midY || line.maxY >= area.midY && line.minX < area.minX
    insert(own, at: isAfter ? nearest + 1 : nearest)
  }
}

extension CGRect {
  /// How far apart two things on one line are.
  fileprivate func gap(to other: CGRect) -> CGFloat { Swift.max(minX - other.maxX, other.minX - maxX, 0) }

  /// Whether two things stand on one line.
  fileprivate func isLevel(with other: CGRect) -> Bool {
    Swift.min(maxY, other.maxY) - Swift.max(minY, other.minY) >= Swift.min(height, other.height) / 2
  }

  /// Whether a straight line goes through it.
  fileprivate func isCrossed(from start: CGPoint, to end: CGPoint) -> Bool {
    var (from, to): (CGFloat, CGFloat) = (0, 1)
    for (at, way, low, high) in [(start.x, end.x - start.x, minX, maxX), (start.y, end.y - start.y, minY, maxY)] {
      if way == 0 {
        guard at >= low, at <= high else { return false }
        continue
      }
      let (a, b) = ((low - at) / way, (high - at) / way)
      (from, to) = (Swift.max(from, Swift.min(a, b)), Swift.min(to, Swift.max(a, b)))
    }
    return from <= to
  }
}
