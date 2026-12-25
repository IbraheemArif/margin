import CoreGraphics

// Whether a word can still be read under black. Everybody asks here: what a drag says it covers, what is looked for on the
// other pages, and the last look.

extension CGRect {
  /// Whether nobody can read all of a word that lies under this, because the whole of it or at least a letter is gone. A
  /// line above or below that it only grazes isn't meant.
  public func hidesPart(of word: CGRect) -> Bool {
    let part = intersection(word)
    guard !part.isNull, word.width > 0, word.height > 0 else { return false }
    let isLevel = word.width >= word.height
    let (along, across) = isLevel ? (part.width, part.height) : (part.height, part.width)
    let (length, height) = isLevel ? (word.width, word.height) : (word.height, word.width)
    return across > height * 0.4 && along > min(length * 0.4, height * 0.5)
  }

  /// The same if other areas lie beside it, such as three thin bars over one line, none of which hides it alone. One that
  /// only grazes the word has a part in that if the word could be read without such ones.
  public func hidesPart(of word: CGRect, with others: [CGRect]) -> Bool {
    if hidesPart(of: word) { return true }
    guard !others.isEmpty, intersects(word), ([self] + others).hidePart(of: word) else { return false }
    return !isGrazing(word) || !others.filter { !$0.isGrazing(word) }.hidePart(of: word)
  }

  /// Whether it lies on no more than a tenth of it, as black over the next line does.
  private func isGrazing(_ word: CGRect) -> Bool {
    let part = intersection(word)
    return part.isNull || min(part.width / word.width, part.height / word.height) <= 0.1
  }
}

extension [CGRect] {
  /// Whether nobody can read all of a word that lies under all of these together.
  public func hidePart(of word: CGRect) -> Bool {
    let near = filter { $0.intersects(word) }
    if near.contains(where: { $0.hidesPart(of: word) }) { return true }
    guard near.count > 1, word.width > 0, word.height > 0 else { return false }
    let (length, height) = (Swift.max(word.width, word.height), Swift.min(word.width, word.height))
    return near.hidden(of: word, over: 0.4).longest > Swift.min(length * 0.4, height * 0.5)
  }

  /// Whether nothing of a word can be read under all of these together. A PDF says that words are a good deal higher than
  /// their letters.
  public func hide(_ word: CGRect) -> Bool {
    guard word.width > 0, word.height > 0 else { return false }
    return filter { $0.intersects(word) }.hidden(of: word, over: 0.499).all >= Swift.max(word.width, word.height) * 0.9
  }

  /// How much of the length of a word these hide over more than a part of its height: in one piece, and in all.
  private func hidden(of word: CGRect, over part: CGFloat) -> (longest: CGFloat, all: CGFloat) {
    // Along the word, and across it.
    let isLevel = word.width >= word.height
    func span(_ area: CGRect, along: Bool) -> (low: CGFloat, high: CGFloat) {
      along == isLevel ? (area.minX, area.maxX) : (area.minY, area.maxY)
    }
    let (ends, sides) = (span(word, along: true), span(word, along: false))
    let cuts = flatMap { [span($0, along: true).low, span($0, along: true).high] }
      .map { Swift.min(Swift.max($0, ends.low), ends.high) }.sorted()
    var (piece, longest, all): (CGFloat, CGFloat, CGFloat) = (0, 0, 0)
    for (from, to) in zip(cuts, cuts.dropFirst()) where to > from {
      let middle = (from + to) / 2
      let there = filter { span($0, along: true).low < middle && middle < span($0, along: true).high }
      let covered = there.map { span($0, along: false) }.sorted { $0.low < $1.low }.reduce(
        (sum: CGFloat(0), reach: sides.low)
      ) { so, bar in
        let reach = Swift.min(Swift.max(so.reach, bar.high), sides.high)
        return (so.sum + Swift.max(reach - Swift.max(so.reach, bar.low), 0), reach)
      }.sum
      let isHidden = covered > (sides.high - sides.low) * part
      piece = isHidden ? piece + to - from : 0
      if isHidden { all += to - from }
      longest = Swift.max(longest, piece)
    }
    return (longest, all)
  }
}

extension FoundWord {
  /// Whether nobody can read all of it under a black area, by itself or with others on its page. The letters count and not
  /// only how high the file says that they are.
  public func isHidden(under black: CGRect, with others: [CGRect] = []) -> Bool {
    let parts = sizes.isEmpty ? [WordPart(area: area, letters: letters)] : sizes
    return more.contains { black.hidesPart(of: $0, with: others) }
      || parts.contains { $0.isHidden(under: black, with: others) }
  }
}

extension WordPart {
  fileprivate func isHidden(under black: CGRect, with others: [CGRect]) -> Bool {
    if black.hidesPart(of: area, with: others) { return true }
    // A dash is so thin that anything beside it would hide it.
    guard let letters, min(letters.width, letters.height) > min(area.width, area.height) * 0.25 else { return false }
    return black.hidesPart(of: letters, with: others)
  }
}
