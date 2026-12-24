import Foundation

/// Words that were blacked out, made ready for looking for them.
///
/// The same number can be written with spaces, dashes or neither, and someone who reads a picture
/// gets capitals and accents wrong. So only letters and digits count, and small differences between
/// them don't.
struct HeldText: Sendable {
  let original: String
  private let words: [String]
  private let joined: String
  /// Pieces without a space in them that have digits and are long enough to be someone's.
  let tellingParts: [String]
  /// Everything that is looked for: all of it, and those pieces, without what parts their letters.
  private let sought: [Sought]

  init(_ text: String) {
    original = text
    words = Self.words(of: text)
    let joined = words.joined()
    self.joined = joined
    var sought = joined.isEmpty ? [] : [Sought(joined)]
    tellingParts = text.split(whereSeparator: \.isWhitespace).map(String.init).filter { part in
      let plain = Self.words(of: part).joined()
      guard plain.count >= 6, plain != joined, plain.contains(where: \.isNumber) else { return false }
      sought.append(Sought(plain))
      return true
    }
    self.sought = sought
  }

  private struct Sought: Sendable {
    let text: String
    let isLong: Bool
    let bytes: Bytes

    init(_ text: String) {
      self.text = text
      // Long enough that finding it inside something else is no coincidence.
      isLong = text.count >= 6
      bytes = Bytes(text)
    }
  }

  /// Letters as bytes, among which something is found a hundred times sooner.
  fileprivate struct Bytes: Sendable {
    let all: [UInt8]
    /// Then a byte is a letter, and looking for bytes finds the same as looking for letters.
    let isPlain: Bool

    init(_ text: String) {
      all = Array(text.utf8)
      isPlain = all.allSatisfy { $0 < 0x80 }
    }
  }

  /// The words of a page, made ready once for everything that is looked for among them.
  struct Said: Sendable {
    let words: [String]
    fileprivate let joined: String
    fileprivate let bytes: Bytes
    /// Where each word ends in `joined`, in UTF-16 units.
    fileprivate let ends: [Int]

    /// - Parameter words: As `HeldText.words` gives them.
    init(_ words: [String]) {
      self.words = words
      joined = words.joined()
      bytes = Bytes(joined)
      var end = 0
      ends = words.map { word in
        end += word.utf16.count
        return end
      }
    }

    init(_ text: String) { self.init(HeldText.words(of: text)) }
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
    isFound(among: Said(text))
  }

  func isFound(among said: Said) -> Bool { !places(among: said).isEmpty }

  /// Which of the words of a page say it, each time they do.
  func places(among said: Said) -> [Range<Int>] {
    sought.flatMap { $0.isLong ? Self.inside(said, $0) : Self.whole(said.words, $0.text) }
  }

  /// It has to be whole words, or 1234 would be found in 512345.
  private static func whole(_ words: [String], _ wanted: String) -> [Range<Int>] {
    words.indices.compactMap { start in
      guard wanted.hasPrefix(words[start]) else { return nil }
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
  private static func inside(_ said: Said, _ wanted: Sought) -> [Range<Int>] {
    var found: [Range<Int>] = []
    if wanted.bytes.isPlain {
      found = places(of: wanted.bytes.all, in: said.bytes.all)
      // Letters can only be there if their bytes are.
      if found.isEmpty { return [] }
    }
    if !wanted.bytes.isPlain || !said.bytes.isPlain {
      let all = said.joined
      found = all.ranges(of: wanted.text).map {
        $0.lowerBound.utf16Offset(in: all)..<$0.upperBound.utf16Offset(in: all)
      }
    }
    let ends = said.ends
    return found.map { range in
      let first = ends.firstIndex { $0 > range.lowerBound } ?? 0
      return first..<(ends.firstIndex { $0 >= range.upperBound } ?? said.words.count - 1) + 1
    }
  }

  private static func places(of wanted: [UInt8], in all: [UInt8]) -> [Range<Int>] {
    all.withUnsafeBytes { all in
      var (found, from): ([Range<Int>], Int) = ([], 0)
      guard let start = all.baseAddress else { return found }
      while let place = memmem(start + from, all.count - from, wanted, wanted.count) {
        let first = UnsafeRawPointer(place) - start
        found.append(first..<first + wanted.count)
        from = first + wanted.count
      }
      return found
    }
  }
}
