import Foundation

/// Several things to look for on many pages: names, numbers, addresses, each however it is written there.
///
/// This is the way into `HeldText` for whoever doesn't ask about a whole document with `Hidden`. It is made once and can
/// be asked by several threads at once.
public struct SoughtDetails: Sendable {
  /// Some words of a page that say it.
  public struct Found: Equatable, Sendable {
    /// Which of those that were looked for, by its number.
    public let word: Int
    public let words: Range<Int>
    /// All of it, and not only a part that says enough by itself.
    public let isWhole: Bool
  }

  private let held: [HeldText]
  /// Knows of each the letters of which some are there wherever it stands.
  private let table: SoughtTable

  public init(_ words: [Hidden.Word]) {
    held = words.map(HeldText.init)
    table = SoughtTable(held.map { $0.isShort ? [] : $0.telling })
  }

  public var isEmpty: Bool { held.isEmpty }

  /// Each time some words of a page say one of them, in the order in which they were given, for each of its passages.
  ///
  /// - Parameter passages: What goes on over the ends of lines, such as a paragraph or a cell of a table, each with its
  ///   words as they are written, in reading order.
  public func places(among passages: [[String]]) -> [[Found]] {
    held.isEmpty ? passages.map { _ in [] } : passages.map(places)
  }

  private func places(among words: [String]) -> [Found] {
    // *front-door* is one word on the page and two to look for.
    var said = HeldText.Said()
    var pieces: [Int] = []
    for (index, word) in words.enumerated() {
      for part in HeldText.Said.parts(of: word) { said.add(part) }
      pieces += Array(repeating: index, count: said.words.count - pieces.count)
    }
    // Thousands of details can be looked for, and few of them are in any one passage.
    return table.here(in: said.joined).flatMap { index in
      held[index].places(among: said).map { found in
        Found(
          word: index, words: pieces[found.words.lowerBound]..<pieces[found.words.upperBound - 1] + 1,
          isWhole: found.isWhole)
      }
    }
  }
}
