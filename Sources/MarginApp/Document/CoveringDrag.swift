import CoreGraphics
import MarginCore

/// A drag with *Black out* or *White out* over whole words: which ones it takes, and how large the black over them is.
///
/// It covers everything from the word that it began on to the one nearest to the hand, the way a text is selected. What it
/// has to know about the page is made ready once, because the hand moves a hundred times in a second.
///
/// What an area covers is always read from what lies under it. The words between two others in a file needn't be the ones
/// between them on the page: the answers of a form are often written after all of its labels.
struct CoveringDrag {
  private struct Line {
    var words: [Int] = []
    var area = CGRect.null
  }

  /// One black area: some words of a line, and how far their letters reach. The page lies here as `upright` has it.
  private struct Bar {
    var area: CGRect
    var letters: [CGRect] = []
    /// As high as the letters, and not as their font.
    var isTight = false

    var black: CGRect {
      isTight ? area.insetBy(dx: -0.75, dy: -0.75) : WordRange.black(over: area, letters: letters)
    }
  }

  /// How far the hand has come.
  private struct Way {
    let last: Int
    let end: CGPoint
    /// The first word and the last one. Of a word with a large first letter it is the part that the hand is nearest to.
    let one: CGRect
    let other: CGRect
    /// The box from where the hand began to where it is.
    let hand: CGRect
  }

  private let words: [PageWord]
  private let first: Int
  private let start: CGPoint
  /// Lays the page so that the line it began on runs from left to right.
  private let upright: CGAffineTransform
  private let lines: [Line]
  /// The line of each word, and behind these the other lines of long typed words.
  private let lineOfWord: [Int]
  private let rests: [(word: Int, area: CGRect)]
  private let byHeight: WordsByHeight

  init?(from first: Int, on start: CGPoint, among words: [PageWord]) {
    guard words.indices.contains(first) else { return nil }
    // A line can run up or down the page. A single word, such as a label, doesn't say how it runs, and then the page does.
    let line = words.filter { $0.line == words[first].line }
    upright = (line.count > 1 ? line : words).upright
    let lying = upright.isIdentity ? words : words.applying(upright)
    let highest = WordRange.highest(beside: lying[first].area.height)
    let print = lying.indices.filter { lying[$0].area.height <= highest }
    self.words = print.count == lying.count ? lying : print.map { lying[$0] }
    self.first = print.firstIndex(of: first) ?? 0
    self.start = start.applying(upright)

    var (lines, lineOfWord, number): ([Line], [Int], Int?) = ([], [], nil)
    for (index, word) in self.words.enumerated() {
      if word.line != number { lines.append(Line()) }
      number = word.line
      lines[lines.count - 1].words.append(index)
      lines[lines.count - 1].area = lines[lines.count - 1].area.union(word.area)
      lineOfWord.append(lines.count - 1)
    }
    (self.lines, self.lineOfWord) = (lines, lineOfWord)
    rests = self.words.enumerated().flatMap { index, word in word.more.map { (index, $0) } }
    byHeight = WordsByHeight(self.words)
  }

  /// The black if the hand lets go here, with the print under it.
  func covers(to end: CGPoint) -> [Cover] {
    let bars = bars(to: end)
    let black = bars.map(\.black)
    return zip(bars, black).map { bar, own in
      // A word that one area covers wholly and another one in part is told once.
      let under = byHeight.words(at: own) { index, word in
        words[index].found.isHidden(under: own, with: black)
          && (bar.area.contains(word) || !bars.contains { $0.area.contains(word) })
      }
      return Cover(
        area: own.applying(upright.inverted()),
        text: WordRange.text(under: own, with: black, in: under.map { words[$0] }))
    }
  }

  /// Only the places of the black, for showing it while the hand moves.
  func black(to end: CGPoint) -> [CGRect] { bars(to: end).map { $0.black.applying(upright.inverted()) } }

  /// All that is covered, line by line.
  private func bars(to end: CGPoint) -> [Bar] {
    let end = end.applying(upright)
    guard let last = last(at: end) else { return [] }
    let (one, other) = (area(of: first, at: start), area(of: last, at: end))
    let isOneLine = lineOfWord[first] == lineOfWord[last]
    // Along one line only that line is meant. Any other drag means all that the hand's frame holds as well, in whatever order
    // the file has it, and something typed also if the hand only went across it.
    let isAlong =
      (isOneLine || one.isOnLine(of: other)) && one.height(to: start.y) <= WordRange.near
      && other.height(to: end.y) <= WordRange.near
    // Beside a large first letter there is small print, and more than one line of it.
    let small = isAlong ? one.height * 0.6 : .infinity
    let hand = CGRect(
      x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y))
    let way = Way(last: last, end: end, one: one, other: other, hand: hand)
    let framed = framed(way)
    let isRow = isAlong || framed.allSatisfy { words[$0].area.isOnLine(of: one) }
    var chosen = between(way, isRow: isRow)
    let taken = Set(chosen.joined())
    let others = words.indices.filter { index in
      let word = words[index]
      guard !taken.contains(index) else { return false }
      if word.isTyped, ([word.area] + word.more).contains(where: { $0.isCrossed(from: start, to: end) }) { return true }
      return framed.contains(index)
        && (word.area.height < small || word.area.isOnLine(of: one) && word.area.isOnLine(of: other))
    }
    chosen += Dictionary(grouping: others, by: { lineOfWord[$0] }).sorted { $0.key < $1.key }.map(\.value)
    let all = Set(chosen.joined())
    var bars = chosen.flatMap { self.bars(over: $0, besides: all) }
    // The rest of a long typed word, on the next line.
    for rest in chosen.joined().flatMap({ words[$0].more }) {
      let index = bars.firstIndex { $0.area.isLevel(with: rest) && $0.area.gap(to: rest) < rest.height }
      if let index { bars[index].area = bars[index].area.union(rest) } else { bars.append(Bar(area: rest)) }
    }
    // If the hand went over one line and nothing else, only that is meant. The black of a line that was scanned crooked hides
    // parts of its neighbours.
    let isOneMeant = isOneLine && isAlong && !byHeight.hasWord(at: hand) { $1.height < small && $1.isHeld(by: hand) }
    if !isOneMeant { bars += cut(by: bars, besides: all) }
    return bars.map { bar in
      let typed = byHeight.words(at: bar.area) { index, _ in words[index].isTyped }.map { words[$0] }
      var bar = bar
      bar.area = WordRange.whole(bar.area, in: typed)
      return bar
    }
  }

  /// One even bar over the words of a line, however high each of them is. Only where that would touch something beside them,
  /// such as the small print beside a heading, the heading has a bar of its own height and the small words have another one.
  private func bars(over line: [Int], besides chosen: Set<Int>) -> [Bar] {
    func bar(_ parts: [WordPart]) -> Bar {
      Bar(area: parts.reduce(.null) { $0.union($1.area) }, letters: parts.compactMap(\.letters))
    }
    let parts = line.flatMap { words[$0].parts }.sorted { $0.area.minX < $1.area.minX }
    let whole = bar(parts)
    guard touches(whole, besides: chosen) else { return [whole] }
    var runs: [[WordPart]] = []
    for part in parts {
      let alike = runs.lastIndex { $0.last.map { part.area.isAlike($0.area) } ?? false }
      if let alike, let last = runs[alike].last,
        last.area.gap(to: part.area) < part.area.height || !touches(bar(runs[alike] + [part]), besides: chosen)
      {
        runs[alike].append(part)
      } else {
        runs.append([part])
      }
    }
    return runs.flatMap { run -> [Bar] in
      let own = bar(run)
      guard touches(own, besides: chosen) else { return [own] }
      // The long tail of a single letter doesn't make all of the line higher then.
      let plain = Bar(area: own.area)
      let tails = own.letters.filter { !plain.black.contains($0) }.map { Bar(area: $0, isTight: true) }
      guard touches(plain, besides: chosen), own.letters.count == run.count else { return [plain] + tails }
      return [Bar(area: own.letters.reduce(.null) { $0.union($1) }, letters: own.letters, isTight: true)]
    }
  }

  /// Whether some black lies on the letters of a word that isn't meant.
  private func touches(_ bar: Bar, besides chosen: Set<Int>) -> Bool {
    let black = bar.black
    return byHeight.hasWord(at: black) { index, _ in
      !chosen.contains(index)
        && words[index].parts.contains { part in
          // A PDF says that words are higher than their letters.
          let letters = part.letters ?? part.area.insetBy(dx: 0, dy: part.area.height * 0.2)
          return letters.insetBy(dx: min(letters.width / 4, 2), dy: 0).intersects(black.insetBy(dx: 0, dy: 0.5))
        }
    }
  }

  /// Whether black covers more than a fifth of the height of a word, or one of its ends. Its neighbour on the line is only
  /// touched, and lines that a file calls so high that they lie on each other are apart if their letters are.
  ///
  /// Where lines are so close that they really do, the words that are meant can't be covered without a part of those right
  /// under or over them. These stay as long as they can be read.
  private func isCut(_ word: Int, by bar: Bar) -> Bool {
    let black = bar.black
    return words[word].parts.map { $0.letters ?? $0.area }.contains { letters in
      let middle = letters.insetBy(dx: min(letters.width / 4, 2), dy: 0)
      guard middle.isHeld(by: black) else { return false }
      guard middle.shared(with: black) <= middle.height * 0.4 else { return true }
      // Between two words that are meant there is a space, and in a wider gap something else can stand.
      let space = black.height * 0.35
      var (free, reach) = (min(black.maxX, middle.maxX) - max(black.minX, middle.minX), middle.minX)
      for meant in bar.letters.sorted(by: { $0.minX < $1.minX }) {
        let (from, to) = (max(meant.minX - space, reach), min(meant.maxX + space, middle.maxX))
        guard from < to else { continue }
        free -= to - from
        reach = to
      }
      return free > 0.5
    }
  }

  private func area(of word: Int, at point: CGPoint) -> CGRect {
    words[word].parts.map(\.area).min { $0.distance(to: point) < $1.distance(to: point) } ?? words[word].area
  }

  private func area(_ words: [Int]) -> CGRect { words.reduce(.null) { $0.union(self.words[$1].area) } }

  /// What the frame holds that the hand has drawn: every word with its middle between the sides, if more than a fifth of its
  /// height is in it. Whoever begins on a word selects a text: the lines of it to their ends, without what stands before
  /// that word or behind the last one.
  private func framed(_ way: Way) -> Set<Int> {
    let hand = way.hand
    let isText = way.one.distance(to: start) <= WordRange.near
    let (upper, lower) = start.y >= way.end.y ? (way.one, way.other) : (way.other, way.one)
    let isOneLine = lineOfWord[first] == lineOfWord[way.last]
    func isMeant(_ area: CGRect) -> Bool {
      guard isText else { return true }
      // Along one line, from a heading to the small print beside it, it is what stands between the two.
      if isOneLine {
        return min(way.one.midX, way.other.midX) <= area.midX && area.midX <= max(way.one.midX, way.other.midX)
      }
      return
        !(upper.isLevel(with: area) && area.midX < upper.midX || lower.isLevel(with: area) && area.midX > lower.midX)
    }
    func isIn(_ area: CGRect) -> Bool { hand.minX <= area.midX && area.midX <= hand.maxX && area.isHeld(by: hand) }
    func isHeld(_ word: Int) -> Bool { words[word].places.contains(where: isIn) }
    let held =
      (byHeight.words(at: hand) { word, _ in isHeld(word) } + rests.filter { isIn($0.area) }.map(\.word))
      .filter { isMeant(words[$0].area) }
    guard isText else { return Set(held) }
    return Set(Set(held.map { lineOfWord[$0] }).flatMap { lines[$0].words }.filter { isMeant(words[$0].area) })
  }

  /// Words that the black would cover in part, by more than a fifth of their height or at one end. Such are the lines of a
  /// cell beside a row that stands in the middle of it. Half a name can be read, so these are covered too.
  private func cut(by bars: [Bar], besides chosen: Set<Int>) -> [Bar] {
    var (all, new, taken) = (bars, bars, chosen)
    // What is added can cut something in its turn, but only print of another size counts then. A file can say that its lines
    // lie a little on each other, and it would go on over the whole page. No word is added twice, so there is an end to it:
    // the black over one can be smaller than what the file calls its height, and would never cover that.
    while !new.isEmpty {
      let isFirst = all.count == bars.count
      let half = new.flatMap { bar in
        let black = bar.black
        return byHeight.words(at: black) { index, word in
          !taken.contains(index) && isCut(index, by: bar)
            && (isFirst || min(word.height, black.height) < max(word.height, black.height) * 0.6)
            && !all.contains { $0.area.insetBy(dx: -1, dy: -1).contains(word) }
        }
      }
      taken.formUnion(half)
      new = Dictionary(grouping: Set(half).sorted(), by: { lineOfWord[$0] }).sorted { $0.key < $1.key }
        .flatMap { self.bars(over: $0.value, besides: taken) }
      all += new
    }
    return Array(all.dropFirst(bars.count))
  }

  /// The word that a drag ends on.
  private func last(at end: CGPoint) -> Int? {
    // The line is chosen first. Otherwise a longer line above or below would draw the end to it. Of those at the same
    // height, in columns or in a form, it is the one with a word next to the pointer.
    let own = lines.map { line in
      (area: line.area, words: line.words.flatMap { word in words[word].parts.map { (word, $0.area) } })
    }
    let all = own + rests.map { ($0.area, [($0.word, $0.area)]) }
    let far = all.map { $0.area.height(to: end.y) }
    guard let least = far.min() else { return nil }
    let nearest = all.indices.filter { far[$0] == least }.map { all[$0].words }
      .min { a, b in
        func distance(_ line: [(Int, CGRect)]) -> CGFloat { line.map { $0.1.distance(to: end) }.min() ?? 0 }
        return (distance(a), a[0].0) < (distance(b), b[0].0)
      }
    return nearest?.min { $0.1.across(to: end.x) < $1.1.across(to: end.x) }?.0
  }

  // MARK: Between the two ends

  /// The words between the two ends, line by line. In one row these are the ones that stand there, in whatever order the file
  /// has them, and otherwise the ones that a reader comes to between them.
  private func between(_ way: Way, isRow: Bool) -> [[Int]] {
    let (last, one, other) = (way.last, way.one, way.other)
    let (left, right) = one.midX <= other.midX ? (one, other) : (other, one)
    let range = min(first, last)...max(first, last)
    func inOrder() -> [[Int]] {
      (lineOfWord[range.lowerBound]...lineOfWord[range.upperBound]).map { lines[$0].words.filter(range.contains) }
    }
    let isOneLine = lineOfWord[first] == lineOfWord[last]
    guard isOneLine || isRow && one.isOnLine(of: other) else {
      // Under the word furthest to the left stand the labels or the days of other rows, and on its line and that of the last
      // one what comes before or after them.
      return withWholeCells(withoutBeyond(inOrder(), one.union(other).union(way.hand))) { index in
        range.contains(index) && words[index].area.minX > left.maxX - 1
      }
    }
    let row = words.indices.filter { index in
      let area = words[index].area
      guard index != first, index != last else { return true }
      guard area.midX > left.midX, area.midX < right.midX else { return false }
      // On a page that was scanned crooked a line climbs.
      let height = left.midY + (right.midY - left.midY) * (area.midX - left.midX) / (right.midX - left.midX)
      return lineOfWord[index] == lineOfWord[first] || abs(area.midY - height) < area.height * 0.4
    }
    if isOneLine { return [row] }
    // A row of a table: if all that the file has between the ends stands between them on the page as well, it is meant with
    // all lines of its cells.
    let isInOrder = range.allSatisfy { index in
      index == first || index == last || words[index].area.isBetween(left, and: right)
    }
    let all = Set(range).union(row)
    guard isInOrder, all.count > row.count else {
      // A cell in the middle beside two lines stands a little on both.
      let height = Cover.over(one.union(other), text: nil).area
      let beside = byHeight.words(at: height) { index, area in
        !row.contains(index) && area.isBetween(left, and: right) && area.isHeld(by: height)
      }
      let cells = Dictionary(grouping: beside, by: { lineOfWord[$0] }).sorted { $0.key < $1.key }.map(\.value)
      return withWholeCells([row] + cells) { words[$0].area.isBetween(left, and: right) }
    }
    return Dictionary(grouping: all.sorted(), by: { lineOfWord[$0] }).sorted { $0.key < $1.key }.map(\.value)
  }

  /// Without the lines that stand above both ends or below both of them. A file has them between the ends if it has the
  /// answers of a form after everything else, and nobody went over them.
  ///
  /// - Parameter both: The two ends together, and where the hand went.
  private func withoutBeyond(_ inOrder: [[Int]], _ both: CGRect) -> [[Int]] {
    func isBeyond(_ line: [Int]) -> Bool {
      !line.contains { words[$0].area.shared(with: both) > words[$0].area.height * 0.2 }
    }
    // Each end stays with the rest of its line, which climbs on a page that was scanned crooked.
    let beyond = inOrder.dropFirst().dropLast().filter(isBeyond)
    guard !beyond.isEmpty, let one = inOrder.first, let other = inOrder.last, !isRunningText(beyond, one, other)
    else { return inOrder }
    return [one] + inOrder.dropFirst().dropLast().filter { !isBeyond($0) } + [other]
  }

  /// Whether a text goes on from one column to the next. Its lines have several words each, and none of the first column is
  /// over the second, as a sentence under a form is over both its labels and its answers.
  private func isRunningText(_ beyond: [[Int]], _ one: [Int], _ other: [Int]) -> Bool {
    let ends = [one, other].map { lines[lineOfWord[$0[0]]] }
    let counts = beyond.map(\.count).sorted()
    guard min(ends[0].words.count, ends[1].words.count, counts[counts.count / 2]) >= 3 else { return false }
    return ends[0].area.gap(to: ends[1].area) > 0
      && !beyond.contains { line in ends.allSatisfy { $0.area.gap(to: area(line)) == 0 } }
  }

  /// With all lines of the cells that are covered. The file has the lines of a cell one after the other, they stand close
  /// under each other, and nothing stands beside them: what does belongs to another row, and so does a label with a colon
  /// that nobody has answered yet.
  ///
  /// - Parameter isMeant: Which other words may come along: those between the two ends.
  private func withWholeCells(_ chosen: [[Int]], _ isMeant: (Int) -> Bool) -> [[Int]] {
    var (all, taken) = (chosen, Set(chosen.joined()))
    func rest(of line: Int, under before: CGRect) -> [Int]? {
      guard lines.indices.contains(line) else { return nil }
      let rest = lines[line].words.filter { !taken.contains($0) }
      let (area, height) = (area(rest), min(area(rest).height, before.height))
      guard let last = rest.last, rest.allSatisfy(isMeant), !words[last].text.hasSuffix(":"), area.gap(to: before) == 0,
        height > max(area.height, before.height) * 0.8,
        -area.shared(with: before) < height * 0.8
      else { return nil }
      let hasCompany = byHeight.hasWord(at: area) { index, other in
        !rest.contains(index) && !taken.contains(index) && area.shared(with: other) > height * 0.2
      }
      return hasCompany ? nil : rest
    }
    for line in Set(chosen.joined().map { lineOfWord[$0] }).sorted() {
      let known = area(lines[line].words.filter { taken.contains($0) && isMeant($0) })
      for step in [-1, 1] where !known.isNull {
        var (at, before) = (line + step, known)
        while let rest = rest(of: at, under: before) {
          all.append(rest)
          taken.formUnion(rest)
          (at, before) = (at + step, area(rest))
        }
      }
    }
    return all
  }
}

extension CGRect {
  /// Whether one bar over both would look right: they are about as high as each other, and stand on one line.
  fileprivate func isAlike(_ other: CGRect) -> Bool {
    Swift.min(height, other.height) > Swift.max(height, other.height) * 0.66 && isLevel(with: other)
  }

  /// How far above or below it something is.
  fileprivate func height(to y: CGFloat) -> CGFloat { Swift.max(minY - y, y - maxY, 0) }

  /// How far to the left or the right of it something is.
  fileprivate func across(to x: CGFloat) -> CGFloat { Swift.max(minX - x, x - maxX, 0) }

  /// Whether it stands to the right of one thing and to the left of another, wherever above or below them.
  fileprivate func isBetween(_ left: CGRect, and right: CGRect) -> Bool {
    minX > left.maxX - 1 && maxX < right.minX + 1
  }
}
