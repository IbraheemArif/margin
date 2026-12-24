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
    func height(_ index: Int) -> CGFloat { min(words[index].area.width, words[index].area.height) }
    let close = words.indices.filter { far($0) <= distance }
    // Print is meant before something large that lies behind it, such as *DRAFT* across the page.
    let lowest = close.map(height).min() ?? 0
    return close.filter { height($0) <= highest(beside: lowest) }.min { far($0) < far($1) }
  }

  /// How high a word can be that belongs to a drag over others. *DRAFT* across the page is higher, and it would take half
  /// of the page with it.
  private static func highest(beside height: CGFloat) -> CGFloat { max(height * 6, 100) }

  /// Everything from one word to the one nearest to `end`, the way a text is selected. `start` is where the drag began.
  ///
  /// What an area covers is always read from what lies under it. The words between two others in a file needn't be the ones
  /// between them on the page: the answers of a form are often written after all of its labels.
  static func covers(from first: Int, on start: CGPoint, to end: CGPoint, in words: [PageWord]) -> [Cover] {
    guard words.indices.contains(first) else { return [] }
    // A line can run up or down the page. It is looked at as if it ran from left to right. A single word, such as a label,
    // doesn't say how it runs, and then the page does.
    let line = words.filter { $0.line == words[first].line }
    let upright = (line.count > 1 ? line : words).upright
    guard upright.isIdentity else {
      return covers(
        from: first, on: start.applying(upright), to: end.applying(upright), in: words.applying(upright)
      ).map { Cover(area: $0.area.applying(upright.inverted()), text: $0.text) }
    }
    let highest = highest(beside: words[first].area.height)
    if words.contains(where: { $0.area.height > highest }) {
      let print = words.indices.filter { words[$0].area.height <= highest }
      return covers(from: print.firstIndex(of: first) ?? 0, on: start, to: end, in: print.map { words[$0] })
    }
    guard let last = last(at: end, in: words) else { return [] }
    let (one, other) = (words[first].area, words[last].area)
    let isOneLine = words[first].line == words[last].line
    // Along one line only that line is meant. Any other drag means all that the hand's frame holds as well, in whatever order
    // the file has it, and something typed also if the hand only went across it.
    let isAlong =
      (isOneLine || one.isOnLine(of: other)) && height(one, start.y) <= near && height(other, end.y) <= near
    // Beside a large first letter there is small print, and more than one line of it.
    let small = isAlong ? one.height * 0.6 : .infinity
    let hand = CGRect(
      x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y))
    let framed = framed(by: hand, from: first, on: start, to: last, at: end, in: words)
    let isRow = isAlong || framed.allSatisfy { words[$0].area.isOnLine(of: one) }
    var chosen = lines(from: first, to: last, isRow: isRow, in: words)
    let taken = Set(chosen.joined())
    let others = words.indices.filter { index in
      let word = words[index]
      guard !taken.contains(index) else { return false }
      if word.isTyped, ([word.area] + word.more).contains(where: { $0.isCrossed(from: start, to: end) }) { return true }
      return framed.contains(index)
        && (word.area.height < small || word.area.isOnLine(of: one) && word.area.isOnLine(of: other))
    }
    chosen += Dictionary(grouping: others, by: { words[$0].line }).sorted { $0.key < $1.key }.map(\.value)
    var areas = chosen.map { line in line.reduce(CGRect.null) { $0.union(words[$1].area) } }
    // The rest of a long typed word, on the next line.
    for rest in chosen.joined().flatMap({ words[$0].more }) {
      let index = areas.firstIndex { $0.isLevel(with: rest) && $0.gap(to: rest) < rest.height }
      if let index { areas[index] = areas[index].union(rest) } else { areas.append(rest) }
    }
    let byHeight = WordsByHeight(words)
    // If the hand went over one line and nothing else, only that is meant. The black of a line that was scanned crooked hides
    // parts of its neighbours.
    let isOneMeant = isOneLine && isAlong && !words.contains { $0.area.height < small && $0.area.isHeld(by: hand) }
    if !isOneMeant { areas += cut(by: areas, besides: Set(chosen.joined()), in: byHeight) }
    let wholes = areas.map { area in whole(area, in: byHeight.words(at: area) { $1.isTyped }) }
    return wholes.map { area in
      // A word that one area covers wholly and another one in part is told once.
      let under = byHeight.words(at: area) { _, word in
        area.hidesPart(of: word.area) && (area.contains(word.area) || !wholes.contains { $0.contains(word.area) })
      }
      return Cover.over(area, text: text(under: area, in: under))
    }
  }

  /// What the frame holds that the hand has drawn: every word with its middle between the sides, if more than a fifth of its
  /// height is in it. Whoever begins on a word selects a text: the lines of it to their ends, without what stands before
  /// that word or behind the last one.
  private static func framed(
    by hand: CGRect, from first: Int, on start: CGPoint, to last: Int, at end: CGPoint, in words: [PageWord]
  ) -> Set<Int> {
    let isText = words[first].area.distance(to: start) <= near
    let (upper, lower) =
      start.y >= end.y ? (words[first].area, words[last].area) : (words[last].area, words[first].area)
    func isMeant(_ area: CGRect) -> Bool {
      !isText
        || !(upper.isLevel(with: area) && area.midX < upper.midX || lower.isLevel(with: area) && area.midX > lower.midX)
    }
    let held = words.indices.filter { index in
      ([words[index].area] + words[index].more).contains { area in
        hand.minX <= area.midX && area.midX <= hand.maxX && area.isHeld(by: hand)
      } && isMeant(words[index].area)
    }
    guard isText else { return Set(held) }
    let lines = Set(held.map { words[$0].line })
    return Set(words.indices.filter { lines.contains(words[$0].line) && isMeant(words[$0].area) })
  }

  /// Words that the black would cover in part, by more than a fifth of their height or at one end. Such are the lines of a
  /// cell beside a row that stands in the middle of it. Half a name can be read, so these are covered too.
  private static func cut(by areas: [CGRect], besides chosen: Set<Int>, in words: WordsByHeight) -> [CGRect] {
    var (all, new) = (areas, areas)
    // What is added can cut something in its turn, but only print of another size counts then. A file can say that its lines
    // lie a little on each other, and it would go on over the whole page.
    while !new.isEmpty {
      let isFirst = all.count == areas.count
      let half = new.map { Cover.over($0, text: nil).area }.flatMap { black in
        words.words(at: black) { index, word in
          // Its neighbour on the line is only touched.
          let area = word.area.insetBy(dx: min(word.area.width / 4, 2), dy: 0)
          return !chosen.contains(index) && area.isHeld(by: black)
            && (isFirst || min(area.height, black.height) < max(area.height, black.height) * 0.6)
            && !all.contains { $0.insetBy(dx: -1, dy: -1).contains(word.area) }
        }
      }
      new = Dictionary(grouping: half, by: \.line).values.map { $0.reduce(CGRect.null) { $0.union($1.area) } }
      all += new
    }
    return Array(all.dropFirst(areas.count))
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

  /// The words between two others, line by line. In one row these are the ones that stand there, in whatever order the file
  /// has them, and otherwise the ones that a reader comes to between them.
  private static func lines(from first: Int, to last: Int, isRow: Bool, in words: [PageWord]) -> [[Int]] {
    let (one, other) = (words[first].area, words[last].area)
    let range = min(first, last)...max(first, last)
    func byLine(_ chosen: some Sequence<Int>) -> [[Int]] {
      Dictionary(grouping: chosen, by: { words[$0].line }).sorted { $0.key < $1.key }.map(\.value)
    }
    let isOneLine = words[first].line == words[last].line
    guard isOneLine || isRow && one.isOnLine(of: other) else { return byLine(range) }
    let (left, right) = one.midX <= other.midX ? (one, other) : (other, one)
    let between = words.indices.filter { index in
      let area = words[index].area
      guard index != first, index != last else { return true }
      guard area.midX > left.midX, area.midX < right.midX else { return false }
      // On a page that was scanned crooked a line climbs.
      let height = left.midY + (right.midY - left.midY) * (area.midX - left.midX) / (right.midX - left.midX)
      return words[index].line == words[first].line || abs(area.midY - height) < area.height * 0.4
    }
    // A row of a table: if all that the file has between the ends stands between them on the page as well, it is meant with
    // all lines of its cells.
    let isInOrder = range.allSatisfy { index in
      index == first || index == last
        || words[index].area.minX > left.maxX - 1 && words[index].area.maxX < right.minX + 1
    }
    let all = Set(range).union(between)
    return isOneLine || !isInOrder || all.count == between.count ? [between] : byLine(all.sorted())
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

/// The words of a page, ready for asking which of them stand at some height. A drag asks that for each line, at every move.
private struct WordsByHeight {
  private let all: [PageWord]
  /// From the lowest up.
  private let order: [Int]
  private let highest: CGFloat

  init(_ words: [PageWord]) {
    all = words
    order = words.indices.sorted { words[$0].area.minY < words[$1].area.minY }
    highest = words.map(\.area.height).max() ?? 0
  }

  /// In the order of the page.
  func words(at area: CGRect, where isWanted: (Int, PageWord) -> Bool) -> [PageWord] {
    let start = order.partitioningIndex { all[$0].area.minY >= area.minY - highest }
    let end = order.partitioningIndex { all[$0].area.minY > area.maxY }
    guard start < end else { return [] }
    return order[start..<end].filter { all[$0].area.maxY >= area.minY && isWanted($0, all[$0]) }.sorted().map {
      all[$0]
    }
  }
}

extension [Int] {
  /// The first place from which on something is so, if it is so for all that come later.
  fileprivate func partitioningIndex(where isSo: (Int) -> Bool) -> Int {
    var (low, high) = (startIndex, endIndex)
    while low < high {
      let middle = (low + high) / 2
      if isSo(self[middle]) { high = middle } else { low = middle + 1 }
    }
    return low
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

  /// How much of the height is the same.
  fileprivate func shared(with other: CGRect) -> CGFloat { Swift.min(maxY, other.maxY) - Swift.max(minY, other.minY) }

  /// Whether it is covered by more than a fifth of its height.
  fileprivate func isHeld(by other: CGRect) -> Bool {
    shared(with: other) > height * 0.2 && other.minX < maxX && other.maxX > minX
  }

  /// Whether two things stand on one line.
  fileprivate func isLevel(with other: CGRect) -> Bool {
    shared(with: other) >= Swift.min(height, other.height) / 2
  }

  /// The same for two that are about as high as each other, and hardly higher or lower. A large first letter is level with
  /// three lines, and the day beside a cell of two lines with both of them.
  fileprivate func isOnLine(of other: CGRect) -> Bool { shared(with: other) > Swift.max(height, other.height) * 0.6 }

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
