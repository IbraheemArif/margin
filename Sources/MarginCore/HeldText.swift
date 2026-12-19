import Foundation

/// Words that were blacked out, made ready for looking for them.
///
/// The same number can be written with spaces, dashes or neither, and someone who reads a picture
/// gets capitals and accents wrong. So only letters and digits count, and small differences between
/// them don't.
struct HeldText {
  let original: String
  private let words: [String]
  private let joined: String

  init(_ text: String) {
    original = text
    words = Self.words(of: text)
    joined = words.joined()
  }

  /// Nothing in it can be looked for, such as a lone dash.
  var isEmpty: Bool { joined.isEmpty }
  /// Too short to mean anything elsewhere.
  var isShort: Bool { joined.count < 4 }

  /// Says enough to be looked for in the bytes of a file. A single word such as *Page* or *Version*
  /// is part of how every PDF is written.
  var isDistinct: Bool {
    joined.count >= 6 && (words.count > 1 || joined.contains(where: \.isNumber))
  }

  static func words(of text: String) -> [String] {
    text.folding(
      options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil
    ).split { !$0.isLetter && !$0.isNumber }.map(String.init)
  }

  /// Whether `text` says it: all of it, or a part of it that gives something away by itself, such
  /// as the number in *Account 4417 1234 5678*.
  func isFound(in text: String) -> Bool {
    isFound(amongWords: Self.words(of: text))
  }

  func isFound(amongWords others: [String]) -> Bool {
    guard !isEmpty else { return false }
    if Self.contains(joined, in: others) { return true }
    return tellingParts.contains { Self.contains($0, in: others) }
  }

  /// Pieces without a space in them that have digits and are long enough to be someone's.
  private var tellingParts: [String] {
    original.split(whereSeparator: \.isWhitespace).map { Self.words(of: String($0)).joined() }
      .filter { $0.count >= 6 && $0 != joined && $0.contains(where: \.isNumber) }
  }

  private static func contains(_ wanted: String, in words: [String]) -> Bool {
    // Long enough that finding it inside something else is no coincidence.
    if wanted.count >= 6 { return words.joined().contains(wanted) }
    // Otherwise it has to be whole words, or 1234 would be found in 512345.
    for start in words.indices {
      var candidate = ""
      for word in words[start...] {
        candidate += word
        if candidate == wanted { return true }
        if !wanted.hasPrefix(candidate) { break }
      }
    }
    return false
  }
}
