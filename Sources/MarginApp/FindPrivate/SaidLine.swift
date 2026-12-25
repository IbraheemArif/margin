import Foundation

/// A passage as one text, for patterns that go over several words, and back from there to its words.
struct SaidLine {
  let text: String
  private let first: Int
  /// Where each word begins, in UTF-16 units.
  private let starts: [Int]
  private let lengths: [Int]

  init(_ tokens: ArraySlice<Token>) {
    first = tokens.startIndex
    var (starts, lengths): ([Int], [Int]) = ([], [])
    var count = 0
    for token in tokens {
      starts.append(count)
      lengths.append(token.text.utf16.count)
      count += lengths[lengths.count - 1] + 1
    }
    (self.starts, self.lengths) = (starts, lengths)
    text = tokens.map(\.text).joined(separator: " ")
  }

  /// The words that a part of the text lies on. Nil if it is only a small part of one.
  func tokens(of range: NSRange) -> Range<Int>? {
    guard range.length > 0, let start = starts.lastIndex(where: { $0 <= range.location }),
      let end = starts.lastIndex(where: { $0 < range.upperBound })
    else { return nil }
    if start == end, range.length * 2 < lengths[start] { return nil }
    return first + start..<first + end + 1
  }
}
