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
    plain(text).split { !$0.isLetter && !$0.isNumber }.map(String.init)
  }

  static func plain(_ text: String) -> String {
    text.folding(
      options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
  }

  /// Whether `text` says it: all of it, or a part of it that gives something away by itself, such
  /// as the number in *Account 4417 1234 5678*.
  func isFound(in text: String) -> Bool {
    isFound(amongWords: Self.words(of: text))
  }

  func isFound(amongWords others: [String]) -> Bool {
    !places(amongWords: others).isEmpty
  }

  /// Which of the words of a page say it, each time they do.
  func places(amongWords others: [String]) -> [Range<Int>] {
    guard !isEmpty else { return [] }
    return ([joined] + tellingParts.map { Self.words(of: $0).joined() }).flatMap {
      Self.places(of: $0, in: others)
    }
  }

  /// Pieces without a space in them that have digits and are long enough to be someone's.
  var tellingParts: [String] {
    original.split(whereSeparator: \.isWhitespace).map(String.init).filter { part in
      let plain = Self.words(of: part).joined()
      return plain.count >= 6 && plain != joined && plain.contains(where: \.isNumber)
    }
  }

  private static func places(of wanted: String, in words: [String]) -> [Range<Int>] {
    // Long enough that finding it inside something else is no coincidence.
    if wanted.count >= 6 { return inside(words, wanted) }
    // Otherwise it has to be whole words, or 1234 would be found in 512345.
    return words.indices.compactMap { start in
      var candidate = ""
      for (index, word) in words[start...].enumerated() {
        candidate += word
        if candidate == wanted { return start..<start + index + 1 }
        if !wanted.hasPrefix(candidate) { break }
      }
      return nil
    }
  }

  /// As if the words had no spaces between them, because the same number can be written in groups.
  private static func inside(_ words: [String], _ wanted: String) -> [Range<Int>] {
    let all = words.joined()
    let found = all.ranges(of: wanted)
    guard !found.isEmpty else { return [] }
    // Where each word ends, for telling which ones it was.
    var end = 0
    let ends = words.map { word in
      end += word.utf16.count
      return end
    }
    return found.map { range in
      let (from, to) = (
        range.lowerBound.utf16Offset(in: all), range.upperBound.utf16Offset(in: all)
      )
      let first = ends.firstIndex { $0 > from } ?? 0
      return first..<(ends.firstIndex { $0 >= to } ?? words.count - 1) + 1
    }
  }
}
