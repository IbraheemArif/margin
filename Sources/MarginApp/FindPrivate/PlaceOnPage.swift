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
  /// Where some words are covered that aren't covered as they stand: letters that were cut out of a printed word, and words
  /// whose box reaches over other lines.
  private var pieces: [Int: [WordPart]] = [:]

  /// - Parameters:
  ///   - up: Lays the page upright.
  ///   - covered: The words that will be asked for.
  init(text: PageText, page: Page, up: CGAffineTransform, covered: [Range<Int>], with reader: any PageReading) async {
    (self.text, self.page, back) = (text, page.id, up.inverted())
    let printed = covered.joined().filter { text.tokens[$0].mark == nil }
    let cut = printed.compactMap { index in
      text.tokens[index].printed.flatMap { word in
        text.tokens[index].cut.map { (index: index, part: PartOfWord(word: word.applying(back), letters: $0)) }
      }
    }
    if !cut.isEmpty {
      for (one, place) in zip(cut, await reader.places(of: cut.map(\.part), on: page)) {
        if let place { pieces[one.index] = [place.applying(up)] }
      }
    }
    for index in printed where isOverOthers(index) { pieces[index] = parts(of: index).map(Self.lowered) }
  }

  private func parts(of index: Int) -> [WordPart] { pieces[index] ?? text.tokens[index].parts }

  /// Some fonts say that they are so high that their lines lie over each other. Then only as much goes as the letters need,
  /// with some room, and at least half: less than that isn't taken for hidden, see `[CGRect].hide(_:)`.
  private static func lowered(_ part: WordPart) -> WordPart {
    guard let letters = part.letters else { return part }
    let whole = part.area
    var foot = max(letters.minY - letters.height * 0.3, whole.minY)
    var top = min(letters.maxY + letters.height * 0.3, whole.maxY)
    let missing = whole.height * 0.52 - (top - foot)
    if missing > 0 {
      foot = max(foot - missing / 2, whole.minY)
      top = min(foot + whole.height * 0.52, whole.maxY)
    }
    return WordPart(
      area: CGRect(x: whole.minX, y: foot, width: whole.width, height: max(top - foot, 0)), letters: letters)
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
    guard let end = parts(of: index).last?.area.maxX, let start = parts(of: next).first?.area.minX else { return nil }
    return start - end
  }

  private func printed(_ range: Range<Int>) -> FoundPlace {
    // The comma behind a name is black as well, and nobody has to read it in the list.
    let said = text.said(range)
    var (areas, lines, letters): ([CGRect], [String], [CGRect]) = ([], [], [])
    var gaps: [FoundPlace.Gap] = []
    for index in range {
      let all = parts(of: index)
      // Where nobody can say where *ELLIS/* ends, it and *NORA* are the same area.
      if index > range.lowerBound, text.isCut(index), all.map(\.area) == parts(of: index - 1).map(\.area) {
        lines[lines.count - 1] += text.tokens[index].text
        gaps[gaps.count - 1].after = gap(index, index + 1)
        continue
      }
      for (number, part) in all.enumerated() {
        let area = part.area
        // Two pieces of it on one line are one area. A large first letter and the small rest are two, or the black would lie
        // on what stands beside it.
        let isBeside = areas.last.map { last in
          abs(last.midY - area.midY) < max(last.height, area.height) * 0.5 && area.minX > last.minX
            && (all.count == 1 || max(last.height, area.height) < min(last.height, area.height) * 1.25)
        }
        if isBeside == true {
          areas[areas.count - 1] = areas[areas.count - 1].union(area)
          letters[letters.count - 1] = letters[letters.count - 1].union(part.letters ?? .null)
          if number == 0 { lines[lines.count - 1] += (text.isCut(index) ? "" : " ") + text.tokens[index].text }
          gaps[gaps.count - 1].after = gap(index, index + 1)
        } else {
          areas.append(area)
          letters.append(part.letters ?? .null)
          lines.append(text.tokens[index].text)
          gaps.append(FoundPlace.Gap(before: gap(index - 1, index), after: gap(index, index + 1)))
        }
      }
    }
    var place = FoundPlace(page: page, areas: areas.map { $0.applying(back) }, text: said)
    if back.isIdentity { place.gaps = gaps }
    place.runsUp = back.b != 0
    place.letters = letters.map { $0.isNull ? $0 : $0.applying(back) }
    if areas.count > 1 { place.lines = lines.map(\.withoutLoosePunctuation) }
    place.order = order(of: range.lowerBound)
    return place
  }
}
