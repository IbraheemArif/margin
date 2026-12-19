import Foundation

/// Looks for words wherever their lines are broken, and without regard to capitals and accents.
struct WordSearch {
  private let wanted: String

  /// Nil if there is nothing to look for.
  init?(_ text: String) {
    wanted = Self.evened(text).text.trimmingCharacters(in: .whitespaces)
    if wanted.isEmpty { return nil }
  }

  /// Where the words stand in a text, in UTF-16 units.
  func places(in text: String, atMost most: Int = .max) -> [NSRange] {
    let (even, starts) = Self.evened(text)
    let all = even as NSString
    var found: [NSRange] = []
    var from = 0
    while from < all.length, found.count < most {
      let range = all.range(
        of: wanted, options: [.caseInsensitive, .diacriticInsensitive],
        range: NSRange(location: from, length: all.length - from))
      guard range.location != NSNotFound else { break }
      from = range.location + max(range.length, 1)
      guard range.length > 0 else { continue }
      let start = starts[range.location]
      found.append(NSRange(location: start, length: starts[range.upperBound - 1] + 1 - start))
    }
    return found
  }

  /// The text with one space for each end of a line and every row of spaces, and where each of its
  /// units was before.
  private static func evened(_ text: String) -> (text: String, starts: [Int]) {
    var units: [UInt16] = []
    var starts: [Int] = []
    units.reserveCapacity(text.utf16.count)
    starts.reserveCapacity(text.utf16.count)
    for (index, unit) in text.utf16.enumerated() {
      let isSpace = unit == 32 || (9...13).contains(unit) || unit == 0xA0 || unit == 0x2028
      if isSpace, units.last == 32 { continue }
      units.append(isSpace ? 32 : unit)
      starts.append(index)
    }
    return (String(decoding: units, as: UTF16.self), starts)
  }
}
