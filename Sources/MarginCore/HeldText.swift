import Foundation

/// Words that were blacked out, made ready for looking for them.
///
/// The same number can be written with spaces, dashes or neither, and someone who reads a picture
/// gets capitals and accents wrong. So only letters and digits count, and small differences between
/// them don't.
struct HeldText {
  let original: String
  /// What it is called, which is the name as it was covered if this is that name in the other order.
  let name: String
  private let words: [String]
  private let joined: String
  /// Those of its words that are written small, such as *de la*. The others have to have a capital, because *Smith will
  /// pay* isn't Will Smith. Nil if it makes no difference.
  private let smallWords: Set<String>?

  init(_ text: String) { self.init(text, turnedFrom: nil) }

  init(_ word: Hidden.Word) { self.init(word.text, turnedFrom: word.turnedFrom) }

  private init(_ text: String, turnedFrom name: String?) {
    original = text
    self.name = name ?? text
    words = Self.words(of: text)
    joined = words.joined()
    smallWords = name.map { _ in
      Set(
        text.split { !$0.isLetter && !$0.isNumber }.filter { $0.first?.isLowercase == true }
          .flatMap { Self.words(of: String($0)) })
    }
  }

  /// Nothing in it can be looked for, such as a lone dash.
  var isEmpty: Bool { joined.isEmpty }
  /// A word without a digit, which others can begin with.
  private var isOneWord: Bool { words.count == 1 && !joined.contains(where: \.isNumber) }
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

  /// The words of a page or of a name, made ready for looking among them.
  struct Said {
    /// As they are compared.
    private(set) var words: [String] = []
    /// After how many letters of each word something else begins, as in *Cooper2027* and *CooperJane*.
    private var breaks: [[Int]] = []
    private var areInAddress: [Bool] = []
    private var areSmall: [Bool] = []

    init(_ text: String) {
      for part in Self.parts(of: text) { add(part.word, isInAddress: part.isInAddress) }
    }

    init() {}

    /// - Parameter word: Only letters and digits, as they are written.
    mutating func add(_ word: Substring, isInAddress: Bool) {
      let (plain, breaks) = Self.simple(word) ?? Self.any(word)
      guard !plain.isEmpty else { return }
      words.append(plain)
      self.breaks.append(breaks)
      areInAddress.append(isInAddress)
      areSmall.append(word.first?.isLowercase == true)
    }

    private static func any(_ word: Substring) -> (plain: String, breaks: [Int]) {
      var plain = ""
      var breaks: [Int] = []
      var last: Character?
      for letter in word {
        if let last, last.isNumber != letter.isNumber || last.isLowercase && letter.isUppercase {
          breaks.append(plain.count)
        }
        plain += HeldText.words(of: String(letter)).joined()
        last = letter
      }
      return (plain, breaks)
    }

    /// The same for a word of plain letters and digits, as nearly all are, in one go. Nil for any other. Every word of a
    /// page comes by here a few times for each copy.
    private static func simple(_ word: Substring) -> (plain: String, breaks: [Int])? {
      enum Kind { case small, capital, digit }
      var plain: [UInt8] = []
      var breaks: [Int] = []
      var last: Kind?
      for byte in word.utf8 {
        let kind: Kind
        switch byte {
        case 0x61...0x7A: kind = .small
        case 0x41...0x5A: kind = .capital
        case 0x30...0x39: kind = .digit
        default: return nil
        }
        if let last, (last == .digit) != (kind == .digit) || last == .small && kind == .capital {
          breaks.append(plain.count)
        }
        plain.append(kind == .capital ? byte + 0x20 : byte)
        last = kind
      }
      return (String(decoding: plain, as: UTF8.self), breaks)
    }

    /// Letters and digits that stand together, and whether that is in an address of a mail or of the web.
    static func parts(of text: String) -> [(word: Substring, isInAddress: Bool)] {
      text.split(whereSeparator: \.isWhitespace).flatMap { word in
        let mayBeAddress = word.utf8.contains {
          $0 == UInt8(ascii: "@") || $0 == UInt8(ascii: ".") || $0 == UInt8(ascii: ":")
        }
        let isInAddress =
          mayBeAddress
          && (word.contains("@") || word.contains("://") || word.lowercased().hasPrefix("www.")
            || word.range(of: #"\p{L}\.\p{L}{2,}(/|$)"#, options: .regularExpression) != nil)
        return word.split { !$0.isLetter && !$0.isNumber }.map { ($0, isInAddress) }
      }
    }

    /// Whether what stands after some letters of a word doesn't belong to them. Small letters that go on do: *Cooper* isn't
    /// in *cooperate*. A digit or a capital doesn't, and in an address nothing says where a name ends.
    /// Whether some words are written as a name is, and are nothing more than that. In an address nobody writes capitals.
    fileprivate func isName(_ range: Range<Int>, _ name: String, small: Set<String>) -> Bool {
      if range.allSatisfy({ areInAddress[$0] }) { return true }
      let letters = words[range].joined()
      return (letters == name || letters == name + "s")
        && range.allSatisfy { !areSmall[$0] || small.contains(words[$0]) }
    }

    fileprivate func mayEnd(_ word: Int, after count: Int) -> Bool {
      count >= words[word].count || areInAddress[word] || breaks[word].contains(count)
        || words[word].dropFirst(count) == "s"
    }
  }

  /// Whether `text` says it: all of it, or a part of it that gives something away by itself, such
  /// as the number in *Account 4417 1234 5678*.
  func isFound(in text: String) -> Bool { isFound(among: Said(text)) }

  func isFound(among said: Said) -> Bool { !places(among: said).isEmpty }

  /// Which of the words of a page say it, each time they do.
  func places(among said: Said) -> [Range<Int>] {
    guard !isEmpty else { return [] }
    if let smallWords {
      return Self.places(of: joined, in: said.words).filter { said.isName($0, joined, small: smallWords) }
    }
    let all = ([joined] + tellingParts.map { Self.words(of: $0).joined() }).flatMap {
      Self.places(of: $0, in: said.words)
    }
    guard isOneWord else { return all }
    return all.filter { range in
      let words = said.words[range]
      let before = words.dropLast().reduce(0) { $0 + $1.count }
      let letters = words.joined()
      return letters.ranges(of: joined).contains { found in
        said.mayEnd(
          range.upperBound - 1, after: letters.distance(from: letters.startIndex, to: found.upperBound) - before)
      }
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
