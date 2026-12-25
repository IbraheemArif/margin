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
  /// Of each, the letters of which some are there wherever it stands.
  private let telling: [[String]]

  public init(_ words: [Hidden.Word]) {
    held = words.map(HeldText.init)
    telling = held.map { $0.isShort ? [] : $0.telling }
  }

  public var isEmpty: Bool { held.isEmpty }

  /// Each time some words of a page say one of them, in the order in which they were given, for each of its passages.
  ///
  /// - Parameter passages: What goes on over the ends of lines, such as a paragraph or a cell of a table, each with its
  ///   words as they are written, in reading order.
  public func places(among passages: [[String]]) -> [[Found]] {
    // Hundreds of details are looked for, and few of them are on any one page.
    var page = HeldText.Said()
    for word in passages.joined() { for part in HeldText.Said.parts(of: word) { page.add(part) } }
    let here = held.indices.filter { index in telling[index].contains { page.has($0) } }
    guard !here.isEmpty else { return passages.map { _ in [] } }
    return passages.map { places(of: here, among: $0) }
  }

  private func places(of wanted: [Int], among words: [String]) -> [Found] {
    // *front-door* is one word on the page and two to look for.
    var said = HeldText.Said()
    var pieces: [Int] = []
    for (index, word) in words.enumerated() {
      for part in HeldText.Said.parts(of: word) { said.add(part) }
      pieces += Array(repeating: index, count: said.words.count - pieces.count)
    }
    return wanted.flatMap { index in
      held[index].places(among: said).map { found in
        Found(
          word: index, words: pieces[found.words.lowerBound]..<pieces[found.words.upperBound - 1] + 1,
          isWhole: found.isWhole)
      }
    }
  }
}
