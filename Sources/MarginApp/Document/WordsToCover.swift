import CoreGraphics
import MarginCore

/// Whole words on a page, for covering them. `CoveringDrag` says which ones a drag takes.
enum WordRange {
  /// How near a word is meant, in points of the page.
  static let near: CGFloat = 4

  /// Of the words that a drag has reached, the one nearest to where it began.
  static func first(in area: CGRect, from start: CGPoint, of words: [PageWord]) -> Int? {
    let area = area.insetBy(dx: -0.5, dy: -0.5)
    return words.indices.filter { index in
      // A PDF says that words are higher than their letters.
      words[index].places.contains { $0.insetBy(dx: 0, dy: $0.height * 0.2).intersects(area) }
    }.min { words[$0].area.distance(to: start) < words[$1].area.distance(to: start) }
  }

  /// The word at a point, or the nearest one if it is that near.
  static func word(at point: CGPoint, in words: [PageWord], within distance: CGFloat) -> Int? {
    func far(_ index: Int) -> CGFloat { words[index].places.map { $0.distance(to: point) }.min() ?? .infinity }
    func height(_ index: Int) -> CGFloat { min(words[index].area.width, words[index].area.height) }
    let close = words.indices.filter { far($0) <= distance }
    // Print is meant before something large that lies behind it, such as *DRAFT* across the page.
    let lowest = close.map(height).min() ?? 0
    // Where a file says that lines stand on each other, it is the one whose letters are there.
    func ink(_ index: Int) -> CGFloat {
      words[index].parts.map { ($0.letters ?? $0.area).distance(to: point) }.min() ?? .infinity
    }
    return close.filter { height($0) <= highest(beside: lowest) }.min { (far($0), ink($0)) < (far($1), ink($1)) }
  }

  /// How high a word can be that belongs to a drag over others. *DRAFT* across the page is higher, and it would take half
  /// of the page with it.
  static func highest(beside height: CGFloat) -> CGFloat { max(height * 6, 100) }

  /// Large enough that no part of something typed looks out from under it.
  static func whole(_ area: CGRect, in words: [PageWord]) -> CGRect {
    words.reduce(area) { area, word in word.isTyped && area.hidesPart(of: word.area) ? area.union(word.area) : area }
  }

  /// The black over some words: as high as the line that they stand on, and over all that their letters reach beyond it.
  ///
  /// - Parameters:
  ///   - letters: How far those reach. Their edges are soft, and the black goes a hair further.
  ///   - runsUp: The line runs up or down the page.
  static func black(over area: CGRect, letters: some Sequence<CGRect>, runsUp: Bool = false) -> CGRect {
    letters.reduce(Cover.over(area, text: nil, runsUp: runsUp).area) { $0.union($1.insetBy(dx: -0.75, dy: -0.75)) }
  }

  /// The printed words that nobody can read as a whole any more under an area. What was typed there isn't among them,
  /// because it can change: `Page.words(under:)` knows it as it is at any moment.
  ///
  /// - Parameter black: All black of the page. Several thin bars over one line hide it together.
  static func text(under area: CGRect, with black: [CGRect] = [], in words: [PageWord]) -> String? {
    let covered = words.filter { !$0.isTyped && $0.found.isHidden(under: area, with: black) }
    return covered.isEmpty ? nil : covered.map(\.found).inCells
  }
}

extension Hidden {
  /// Where some words of a page say it, each place as large as the black over it can be: as high as the line, or only as high
  /// as the letters if more than that would hide a part of others, such as the small print under a heading.
  func places(on page: Page.ID, in words: [PageWord]) -> [MarginCore.LastLook.Place] {
    let places = places(on: page, among: words.map(\.whole))
    guard !places.isEmpty else { return [] }
    let byHeight = WordsByHeight(words)
    // The words again that the areas are of. There can be hundreds of places among thousands of words.
    var parts: [CGFloat: [(word: Int, area: CGRect, letters: CGRect)]] = [:]
    for (index, word) in words.enumerated() {
      for part in word.parts {
        guard let letters = part.letters, case let area = part.area.union(letters) else { continue }
        parts[area.minX, default: []].append((index, area, letters))
      }
    }
    return places.map { place in
      var place = place
      let found = place.areas.map { area in parts[area.minX]?.first { $0.area == area } }
      let own = Set(found.compactMap { $0?.word })
      place.areas = zip(place.areas, found).map { area, part in
        guard let letters = part?.letters else { return area }
        let black = Cover.over(area, text: nil).area.insetBy(dx: 0, dy: 0.5)
        let isOverOthers = byHeight.hasWord(at: black) { index, _ in
          !own.contains(index)
            && words[index].parts.contains { part in
              let other = part.letters ?? part.area.insetBy(dx: 0, dy: part.area.height * 0.2)
              return other.insetBy(dx: min(other.width / 4, 2), dy: 0).intersects(black)
            }
        }
        return isOverOthers ? letters : area
      }
      return place
    }
  }
}

extension CGRect {
  /// How far apart two things on one line are.
  func gap(to other: CGRect) -> CGFloat { Swift.max(minX - other.maxX, other.minX - maxX, 0) }

  /// How much of the height is the same.
  func shared(with other: CGRect) -> CGFloat { Swift.min(maxY, other.maxY) - Swift.max(minY, other.minY) }

  /// Whether it is covered by more than a fifth of its height.
  func isHeld(by other: CGRect) -> Bool {
    shared(with: other) > height * 0.2 && other.minX < maxX && other.maxX > minX
  }

  /// Whether two things stand on one line.
  func isLevel(with other: CGRect) -> Bool { shared(with: other) >= Swift.min(height, other.height) / 2 }

  /// The same for two that are about as high as each other, and hardly higher or lower. A large first letter is level with
  /// three lines, and the day beside a cell of two lines with both of them.
  func isOnLine(of other: CGRect) -> Bool { shared(with: other) > Swift.max(height, other.height) * 0.6 }

  /// Whether a straight line goes through it.
  func isCrossed(from start: CGPoint, to end: CGPoint) -> Bool {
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
