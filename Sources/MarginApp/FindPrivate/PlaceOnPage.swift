import CoreGraphics
import Foundation
import MarginCore

/// Turns words of a page into the areas that have to be covered: over the ink of the words, and not over the line above or
/// below.
struct PlaceOnPage {
  private let text: PageText
  private let page: Page.ID
  /// From the page as it was laid upright to how it is.
  private let back: CGAffineTransform
  /// Where the letters of some words really are, because their box reaches over other words.
  private var ink: [Int: CGRect] = [:]

  /// - Parameters:
  ///   - up: Lays the page upright.
  ///   - covered: The words that will be asked for.
  init(text: PageText, page: Page, up: CGAffineTransform, covered: [Range<Int>], with reader: any PageReading) async {
    (self.text, self.page, back) = (text, page.id, up.inverted())
    let high = covered.joined().filter { text.tokens[$0].mark == nil && isOverOthers($0) }
    guard !high.isEmpty else { return }
    let words = high.map { PageWord(text.tokens[$0].text, in: text.tokens[$0].place.applying(back), line: 0) }
    for (index, area) in zip(high, await reader.ink(of: words, on: page)) {
      guard let area = area?.applying(up) else { continue }
      // With some room for what a font draws beyond its letters, and never more than before.
      let whole = text.tokens[index].place
      var (foot, top) = (max(area.minY - area.height * 0.3, whole.minY), min(area.maxY + area.height * 0.3, whole.maxY))
      // But so much of the whole word that the last look takes it for covered, see `CGRect.hidesPart(of:)`. Beside a very
      // large heading that is more than the letters.
      let missing = whole.height * 0.45 - (top - foot)
      if missing > 0 {
        foot = max(foot - missing / 2, whole.minY)
        top = min(foot + whole.height * 0.45, whole.maxY)
      }
      ink[index] = CGRect(x: whole.minX, y: foot, width: whole.width, height: top - foot)
    }
  }

  /// Whether the box of a word lies on a good part of another one, in a line above or below.
  private func isOverOthers(_ index: Int) -> Bool {
    let area = text.tokens[index].area
    return text.cells.contains { cell in
      let part = cell.area.intersection(area)
      return !part.isNull && part.height > cell.height * 0.3 && part.width > 1 && !cell.tokens.contains(index)
    }
  }

  /// One for what is printed. What was typed in several blanks, such as the parts of a number, is several.
  func places(_ range: Range<Int>) -> [FoundPlace] {
    var places: [FoundPlace] = []
    // Between the blanks of a number the form has dashes of its own.
    let isTyped = range.contains { text.tokens[$0].mark != nil }
    for index in range where !isTyped || text.tokens[index].mark != nil || !text.tokens[index].plain.isEmpty {
      // All of what was typed goes. Whoever wrote something beside it can cover that by hand.
      guard let mark = text.tokens[index].mark else { return [printed(range)] }
      guard places.last?.mark != mark else { continue }
      let said = text.tokens.filter { $0.mark == mark }.map(\.text).joined(separator: " ")
      var place = FoundPlace(page: page, areas: [text.tokens[index].place.applying(back)], text: said, mark: mark)
      place.order = order(of: index)
      places.append(place)
    }
    return places
  }

  /// As the lines of the page follow each other, and not cell by cell. What was typed comes last.
  private func order(of index: Int) -> Int {
    let line = text.tokens[index].line
    return (line < 0 ? 1_000_000 - line : line) * 1_000_000 + index
  }

  /// Between two words that stand beside each other on a line.
  private func gap(_ index: Int, _ next: Int) -> CGFloat? {
    guard text.tokens.indices.contains(index), text.tokens.indices.contains(next), text.tokens[next].gap == .space
    else { return nil }
    return text.tokens[next].area.minX - text.tokens[index].area.maxX
  }

  private func printed(_ range: Range<Int>) -> FoundPlace {
    // The comma behind a name is black as well, and nobody has to read it in the list.
    let said = text.tokens[range].map(\.text).joined(separator: " ").withoutLoosePunctuation
    var (areas, lines): ([CGRect], [String]) = ([], [])
    var gaps: [FoundPlace.Gap] = []
    for index in range {
      let (token, area) = (text.tokens[index], ink[index] ?? text.tokens[index].place)
      // Two pieces of it on one line are one area.
      if let last = areas.last, abs(last.midY - area.midY) < max(last.height, area.height) * 0.5, area.minX > last.minX
      {
        areas[areas.count - 1] = last.union(area)
        lines[lines.count - 1] += " " + token.text
        gaps[gaps.count - 1].after = gap(index, index + 1)
      } else {
        areas.append(area)
        lines.append(token.text)
        gaps.append(FoundPlace.Gap(before: gap(index - 1, index), after: gap(index, index + 1)))
      }
    }
    var place = FoundPlace(page: page, areas: areas.map { $0.applying(back) }, text: said)
    if back.isIdentity { place.gaps = gaps }
    if areas.count > 1 { place.lines = lines.map(\.withoutLoosePunctuation) }
    place.order = order(of: range.lowerBound)
    return place
  }
}
