import CoreGraphics
import Foundation
import MarginCore

/// One place where two versions of a document don't say the same.
struct Difference: Equatable, Sendable {
  let page: Page.ID
  /// What says it now. Where something was only taken out, it is the word it stood before or after.
  let areas: [CGRect]
  let before: String
  let after: String
}

enum Differences {
  private struct Word: Sendable {
    let text: String
    let page: Page.ID
    let area: CGRect
    let line: Int
    /// What counts. How a word is spaced or which quotes it has is nobody's change.
    var key: String { text.folding(options: .widthInsensitive, locale: nil).map(Self.plain).joined() }

    private static func plain(_ letter: Character) -> String {
      switch letter {
      case "“", "”", "„": "\""
      case "‘", "’": "'"
      case "–", "—": "-"
      default: String(letter)
      }
    }
  }

  /// Word by word, from the first page to the last, so that a page break that moved is no difference.
  static func between(_ old: [Page], and new: [Page], with reader: any PageReading) async throws -> [Difference] {
    async let before = words(on: old, with: reader)
    async let after = words(on: new, with: reader)
    return try differences(try await before, try await after)
  }

  private static func words(on pages: [Page], with reader: any PageReading) async throws -> [Word] {
    var words: [Word] = []
    for page in pages {
      try Task.checkCancellation()
      let black = page.blackAreas
      let read = (try? await reader.bareWords(on: page)) ?? []
      words += read.filter { word in !black.contains { $0.intersects(word.area) } }
        .map { Word(text: $0.text, page: page.id, area: $0.area, line: $0.line) }
    }
    return words
  }

  /// What follows in another line is a change of its own.
  private static func isOneLine(_ words: [Word], _ first: Int, _ last: Int) -> Bool {
    guard words.indices.contains(first), words.indices.contains(last) else { return false }
    return words[first].page == words[last].page && words[first].line == words[last].line
  }

  // MARK: Finding what changed

  /// The places of what is gone in the old text, and of what was added in the new one.
  struct Steps: Equatable {
    var gone: Set<Int> = []
    var added: Set<Int> = []
  }

  /// Looking takes the square of this in time. Hardly any two versions of one document differ in as many words.
  private static let mostSteps = 6_000
  /// Two texts that have nothing to do with each other are compared in pieces of so many words.
  private static let pieceSize = 1_000

  /// Word by word. If too much is different for that, whole lines that are the same are found first, and then the words
  /// between them. Where even that is too much, pieces are compared that stand equally far in both texts.
  ///
  /// What that loses: words are then the same only within lines or pieces that stand opposite each other. So a word may
  /// be called changed that has only moved. Nothing that is different is ever called the same.
  private static func steps(from old: [Word], to new: [Word]) throws -> (gone: Set<Int>, added: Set<Int>) {
    var numbers: [String: Int] = [:]
    func number(_ word: Word) -> Int {
      let key = word.key
      if let known = numbers[key] { return known }
      numbers[key] = numbers.count
      return numbers.count - 1
    }
    let (a, b) = (old.map(number), new.map(number))
    if let steps = try steps(from: a, to: b, atMost: mostSteps) { return (steps.gone, steps.added) }

    var lineNumbers: [[Int]: Int] = [:]
    func lines(_ words: [Word], _ keys: [Int]) -> [(range: Range<Int>, key: Int)] {
      var ranges: [Range<Int>] = []
      for index in words.indices {
        if let last = ranges.last, isOneLine(words, last.lowerBound, index) {
          ranges[ranges.count - 1] = last.lowerBound..<index + 1
        } else {
          ranges.append(index..<index + 1)
        }
      }
      return ranges.map { range in
        let line = Array(keys[range])
        let key = lineNumbers[line] ?? lineNumbers.count
        lineNumbers[line] = key
        return (range, key)
      }
    }
    let (above, below) = (lines(old, a), lines(new, b))
    var all = Steps()
    // Where nothing is the same, the whole text is one gap.
    let moved = try steps(from: above.map(\.key), to: below.map(\.key), atMost: mostSteps)
    let same = moved.map { moved in
      zip(above.indices.filter { !moved.gone.contains($0) }, below.indices.filter { !moved.added.contains($0) })
        .map { (above[$0].range, below[$1].range) }
    }
    var (i, j) = (0, 0)
    for (one, other) in (same ?? []) + [(a.count..<a.count, b.count..<b.count)] {
      let gap = try stepsInGap(a[i..<one.lowerBound], b[j..<other.lowerBound])
      all.gone.formUnion(gap.gone)
      all.added.formUnion(gap.added)
      (i, j) = (one.upperBound, other.upperBound)
    }
    return (all.gone, all.added)
  }

  private static func stepsInGap(_ old: ArraySlice<Int>, _ new: ArraySlice<Int>) throws -> Steps {
    let longest = max(old.count, new.count)
    let pieces = old.isEmpty || new.isEmpty || old.count + new.count <= mostSteps ? 1 : longest / pieceSize + 1
    var all = Steps()
    for piece in 0..<pieces {
      func part(_ words: ArraySlice<Int>) -> ArraySlice<Int> {
        words[
          words.startIndex + words.count * piece / pieces..<words.startIndex + words.count * (piece + 1) / pieces]
      }
      let (a, b) = (part(old), part(new))
      var found = Steps(gone: Set(0..<a.count), added: Set(0..<b.count))
      if !a.isEmpty, !b.isEmpty, let fewer = try steps(from: Array(a), to: Array(b), atMost: a.count + b.count) {
        found = fewer
      }
      all.gone.formUnion(found.gone.map { $0 + a.startIndex })
      all.added.formUnion(found.added.map { $0 + b.startIndex })
    }
    return all
  }

  /// The steps from one text to the other, or nil if it takes more than `most`.
  static func steps(from old: [Int], to new: [Int], atMost most: Int) throws -> Steps? {
    // Swift looks for as long as it takes, and can't be stopped.
    guard try differ(old, new, byAtMost: most) else { return nil }
    var steps = Steps()
    for step in new.difference(from: old) {
      switch step {
      case .remove(let place, _, _): steps.gone.insert(place)
      case .insert(let place, _, _): steps.added.insert(place)
      }
    }
    return steps
  }

  /// Whether so many words taken out or put in are enough to get from one text to the other, after Myers.
  private static func differ(_ old: [Int], _ new: [Int], byAtMost most: Int) throws -> Bool {
    // How far one gets in the old text with so many steps, for each number of words that the new one is behind. Only
    // every second number can be reached, so they lie close together.
    var reached: [Int] = []
    for count in 0...min(most, old.count + new.count) {
      try Task.checkCancellation()
      var now = [Int](repeating: 0, count: count + 1)
      for index in 0...count {
        let added = index < count ? reached[index] : -1
        let gone = index > 0 ? reached[index - 1] + 1 : 0
        var x = max(added, gone)
        var y = x - (2 * index - count)
        while x < old.count, y < new.count, old[x] == new[y] { (x, y) = (x + 1, y + 1) }
        if x >= old.count, y >= new.count { return true }
        now[index] = x
      }
      reached = now
    }
    return false
  }

  private static func differences(_ old: [Word], _ new: [Word]) throws -> [Difference] {
    guard !new.isEmpty else { return [] }
    let (gone, added) = try steps(from: old, to: new)
    // Both are walked side by side. What changed with only a word or two between is one change.
    var found: [(old: Range<Int>, new: Range<Int>)] = []
    var (a, b) = (0, 0)
    while a < old.count || b < new.count {
      let start = (a, b)
      while gone.contains(a) { a += 1 }
      while added.contains(b) { b += 1 }
      if (a, b) != start {
        if let last = found.last, start.0 - last.old.upperBound <= 2, start.1 - last.new.upperBound <= 2,
          isOneLine(old, last.old.upperBound - 1, start.0), isOneLine(new, last.new.upperBound - 1, start.1)
        {
          found[found.count - 1] = (last.old.lowerBound..<a, last.new.lowerBound..<b)
        } else {
          found.append((start.0..<a, start.1..<b))
        }
      } else {
        a += 1
        b += 1
      }
    }
    return found.compactMap { old_, new_ in
      let place = new_.isEmpty ? min(new_.lowerBound, new.count - 1)..<min(new_.lowerBound, new.count - 1) + 1 : new_
      let page = new[place.lowerBound].page
      let words = new[place].filter { $0.page == page }.map { PageWord($0.text, in: $0.area, line: $0.line) }
      return Difference(
        page: page, areas: words.areasByLine, before: old[old_].map(\.text).joined(separator: " "),
        after: new[new_].map(\.text).joined(separator: " "))
    }
  }
}
