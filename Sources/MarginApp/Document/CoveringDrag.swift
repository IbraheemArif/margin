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
    /// Where the letters of other lines begin, if it would reach into them.
    var free: ClosedRange<CGFloat>?

    var black: CGRect {
      let black = isTight ? area.insetBy(dx: -0.75, dy: -0.75) : WordRange.black(over: area, letters: letters)
      guard let free else { return black }
      let (low, high) = (max(black.minY, free.lowerBound), min(black.maxY, free.upperBound))
      return CGRect(x: black.minX, y: low, width: black.width, height: max(high - low, 0))
    }

    /// Goes over something typed as well. All of that has to be covered, whatever stands beside it.
    mutating func grow(to area: CGRect) {
      if area != self.area { (self.area, free) = (area, nil) }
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
      if let index { bars[index].grow(to: bars[index].area.union(rest)) } else { bars.append(Bar(area: rest)) }
    }
    // If the hand went over one line and nothing else, only that is meant. The black of a line that was scanned crooked hides
    // parts of its neighbours.
    let isOneMeant = isOneLine && isAlong && !byHeight.hasWord(at: hand) { $1.height < small && $1.isHeld(by: hand) }
    if !isOneMeant { bars += cut(by: bars, besides: all) }
    return bars.map { bar in
      let typed = byHeight.words(at: bar.area) { index, _ in words[index].isTyped }.map { words[$0] }
      var bar = bar
      bar.grow(to: WordRange.whole(bar.area, in: typed))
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
    if let whole = beside(bar(parts), chosen, parts.count) { return [whole] }
    var runs: [[WordPart]] = []
    for part in parts {
      let alike = runs.lastIndex { $0.last.map { part.area.isAlike($0.area) } ?? false }
      if let alike, let last = runs[alike].last,
        last.area.gap(to: part.area) < part.area.height
          || beside(bar(runs[alike] + [part]), chosen, runs[alike].count + 1) != nil
      {
        runs[alike].append(part)
      } else {
        runs.append([part])
      }
    }
    return runs.flatMap { run -> [Bar] in
      if let own = beside(bar(run), chosen, run.count) { return [own] }
      let letters = run.compactMap(\.letters)
      let tight = Bar(area: letters.reduce(.null) { $0.union($1) }, letters: letters, isTight: true)
      guard letters.count == run.count else { return [bar(run)] }
      if touching(tight, chosen).isEmpty { return [tight] }
      // Only the words with a long tail or an accent reach that far, and not all of the line.
      var low = tight
      low.free = free(tight, chosen)
      let isLow = low.free != nil && low.black.height > 0
      let rest = letters.filter { !isLow || !low.black.insetBy(dx: 0, dy: Self.hair).contains($0) }.map { word in
        // Its black ends where others begin, but not before its own letters end.
        var own = Bar(area: word, letters: [word], isTight: true)
        own.free = free(own, chosen).map {
          min($0.lowerBound, word.minY - Self.hair)...max($0.upperBound, word.maxY + Self.hair)
        }
        return own
      }
      return (isLow ? [low] : []) + rest
    }
  }

  /// The bar if it touches nothing that isn't meant, or if it can end where that begins and still covers all of its words.
  private func beside(_ bar: Bar, _ chosen: Set<Int>, _ count: Int) -> Bar? {
    guard !touching(bar, chosen).isEmpty else { return bar }
    var bar = bar
    bar.free = free(bar, chosen)
    let black = bar.black.insetBy(dx: 0, dy: Self.hair)
    guard bar.letters.count == count, bar.letters.allSatisfy(black.contains) else { return nil }
    return bar
  }

  /// How far the black goes over letters at least. Their edges are soft.
  private static let hair: CGFloat = 0.3

  /// From where to where nothing stands that isn't meant.
  private func free(_ bar: Bar, _ chosen: Set<Int>) -> ClosedRange<CGFloat>? {
    let middle = bar.letters.isEmpty ? bar.area.midY : bar.letters.reduce(CGRect.null) { $0.union($1) }.midY
    let others = touching(bar, chosen)
    let low = others.filter { $0.midY < middle }.map(\.maxY).max() ?? -.infinity
    let high = others.filter { $0.midY >= middle }.map(\.minY).min() ?? .infinity
    return low < high ? low...high : nil
  }

  /// The letters of words that aren't meant and that some black would lie on.
  private func touching(_ bar: Bar, _ chosen: Set<Int>) -> [CGRect] {
    let black = bar.black.insetBy(dx: 0, dy: 0.05)
    return byHeight.words(at: black) { index, _ in !chosen.contains(index) }.flatMap { index in
      words[index].parts.map { part in
        // A PDF says that words are higher than their letters.
        withoutEnds(part.letters ?? part.area.insetBy(dx: 0, dy: part.area.height * 0.2), beside: bar)
      }.filter(black.intersects)
    }
  }

  /// A word without its two ends, if the bar begins or ends beside it on its line. The black is a little wider than its
  /// words, and only touches the one after them. A longer line above or below makes it wider than that.
  private func withoutEnds(_ letters: CGRect, beside bar: Bar) -> CGRect {
    let (black, edge) = (bar.black, max(2, letters.height * 0.2))
    let isNext =
      bar.letters.isEmpty
      || bar.letters.contains {
        letters.isOnLine(of: $0)
          && (letters.midX > $0.midX ? black.maxX - $0.maxX < edge : $0.minX - black.minX < edge)
      }
    return isNext ? letters.insetBy(dx: min(letters.width / 4, 2), dy: 0) : letters
  }

  /// Whether black covers a part of a word, of its height or at one of its ends. Then that word has to be covered too,
  /// because half a name can be read. Its neighbour on the line is only touched.
  ///
  /// Only where the ink of two lines lies over each other, the words that are meant can't be covered without a part of those
  /// right under or over them. These stay as long as they can be read.
  private func isCut(_ word: Int, by bar: Bar) -> Bool {
    let black = bar.black
    return words[word].parts.map { ($0.letters, $0.area) }.contains { letters, area in
      // Nobody knows more about a scan, and its lines can lean into each other.
      guard let letters else { return area.insetBy(dx: min(area.width / 4, 2), dy: 0).isHeld(by: black) }
      let middle = withoutEnds(letters, beside: bar)
      guard middle.minX < black.maxX, middle.maxX > black.minX, middle.shared(with: black) > 0 else { return false }
      guard middle.shared(with: black) <= middle.height * 0.4 else { return true }
      // Between two words that are meant there is a space.
      let space = black.height * 0.35
      let common =
        bar.letters.filter { $0.minX - space < middle.maxX && $0.maxX + space > middle.minX }
        .map { $0.shared(with: middle) }.max() ?? 0
      return middle.shared(with: black) > max(common, 0) + 0.5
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
    // height, in columns or in a form, it is the one with a word next to the pointer. A file can say that lines stand on each
    // other, and then it is the one whose letters are there.
    let own = lines.map { line in
      (
        area: line.area,
        words: line.words.flatMap { word in words[word].parts.map { (word, $0.area, $0.letters ?? $0.area) } }
      )
    }
    let all = own + rests.map { ($0.area, [($0.word, $0.area, $0.area)]) }
    let far = all.map { $0.area.height(to: end.y) }
    guard let least = far.min() else { return nil }
    let nearest = all.indices.filter { far[$0] == least }.map { all[$0].words }
      .min { a, b in
        func distance(_ line: [(Int, CGRect, CGRect)]) -> (CGFloat, CGFloat) {
          line.map { ($0.1.distance(to: end), $0.2.distance(to: end)) }.min(by: <) ?? (0, 0)
        }
        let (one, other) = (distance(a), distance(b))
        return (one.0, one.1, a[0].0) < (other.0, other.1, b[0].0)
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
