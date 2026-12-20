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
    return differences(try await before, try await after)
  }

  private static func words(on pages: [Page], with reader: any PageReading) async throws -> [Word] {
    var words: [Word] = []
    for page in pages {
      try Task.checkCancellation()
      let black = page.blackAreas
      words += ((try? await reader.words(on: page)) ?? []).filter { word in !black.contains { $0.intersects(word.area) }
      }
      .map { Word(text: $0.text, page: page.id, area: $0.area, line: $0.line) }
    }
    return words
  }

  /// What follows in another line is a change of its own.
  private static func isOneLine(_ words: [Word], _ first: Int, _ last: Int) -> Bool {
    guard words.indices.contains(first), words.indices.contains(last) else { return false }
    return words[first].page == words[last].page && words[first].line == words[last].line
  }

  private static func differences(_ old: [Word], _ new: [Word]) -> [Difference] {
    guard !new.isEmpty else { return [] }
    let change = new.map(\.key).difference(from: old.map(\.key))
    var (gone, added) = (Set<Int>(), Set<Int>())
    for step in change {
      switch step {
      case .remove(let place, _, _): gone.insert(place)
      case .insert(let place, _, _): added.insert(place)
      }
    }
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
