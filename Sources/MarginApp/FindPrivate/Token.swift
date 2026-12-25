import CoreGraphics
import Foundation
import MarginCore

/// One word of a page as it is looked at: what it says without the signs around it, and how it is written.
struct Token: Sendable {
  /// As it is printed.
  var text: String
  /// Without what stands around it, and without the *'s* of somebody it belongs to.
  let plain: String
  /// The same without capitals and accents.
  let small: String
  /// The sign right before it and the one right behind: *(*, *,*, *:*
  let front: Character?
  let back: Character?
  let isPossessive: Bool
  let hasDigit: Bool
  let hasLetter: Bool
  /// It begins with a capital.
  let isLarge: Bool
  /// All of it is written with capitals, and it has two at least.
  let isLoud: Bool
  /// Where it would be if the page lay straight, see `PageText.lean(of:)`.
  let area: CGRect
  /// How much higher it is.
  var lift: CGFloat = 0
  /// The line of the page it stands on.
  let line: Int
  /// Somebody typed it here.
  let mark: Mark.ID?
  /// What stands between it and the one before.
  var gap = Gap.space
  /// What it is in the two or three lines at the foot of a passport.
  var field: MachineLine.Field?

  enum Gap: Sendable {
    case space
    /// The line was full, and goes on.
    case broken
    /// The line ends here, as in an address.
    case line
    /// Another passage begins.
    case passage
  }

  init(_ text: String, in area: CGRect, line: Int, mark: Mark.ID? = nil) {
    (self.text, self.area, self.line, self.mark) = (text, area, line, mark)
    let says = { (letter: Character) in letter.isLetter || letter.isNumber }
    guard let first = text.firstIndex(where: says), let last = text.lastIndex(where: says) else {
      (plain, small, front, back) = ("", text, nil, text.last)
      (isPossessive, hasDigit, hasLetter, isLarge, isLoud) = (false, false, false, false, false)
      return
    }
    front = first > text.startIndex ? text[text.index(before: first)] : nil
    back = last < text.index(before: text.endIndex) ? text[text.index(after: last)] : nil
    let word = Self.withoutChoice(text[first...last])
    let ending = ["'s", "’s", "'S", "’S"].contains(where: word.hasSuffix)
    isPossessive = ending
    plain = Self.withPlainDashes(String(ending ? word.dropLast(2) : word))
    small = Self.small(plain)
    hasDigit = plain.contains(where: \.isNumber)
    let letters = plain.filter(\.isLetter)
    hasLetter = !letters.isEmpty
    // *dell'Acqua* and *d'Angelo* are written with a capital too.
    let parts = plain.split(whereSeparator: { "'’".contains($0) })
    isLarge =
      (letters.first.map { !$0.isLowercase } ?? false)
      || letters.count > 4 && parts.count == 2 && parts[1].first?.isUppercase == true
    isLoud = letters.count > 1 && letters.allSatisfy { !$0.isLowercase }
  }

  /// *Tenant(s)*, *Child(ren)*, *Mieter(in)*, *Mieter/in* and *Mieter\*innen* are the word before that, for one or for several.
  private static func withoutChoice(_ word: Substring) -> Substring {
    guard let sign = word.firstIndex(where: { "(/*".contains($0) }), word.first?.isLetter == true else { return word }
    let (before, after) = (word[..<sign], word[word.index(after: sign)...])
    guard before.count > 2, before.allSatisfy({ $0.isLetter || "'’-".contains($0) }) else { return word }
    let small = after.lowercased()
    let isChoice =
      word[sign] == "("
      ? ["s", "es", "ren", "en", "e", "n", "r", "er", "in", "innen", "x"].contains(small)
      : ["in", "innen", "e", "a", "as", "os"].contains(small)
    return isChoice ? before : word
  }

  /// A dash between digits is one, whatever a word processor has made of it: *987–65–4321*.
  private static func withPlainDashes(_ word: String) -> String {
    guard !word.utf8.allSatisfy({ $0 < 0x80 }), word.contains(where: \.isNumber) else { return word }
    return String(word.map { "\u{2010}\u{2011}\u{2012}\u{2013}\u{2212}".contains($0) ? "-" : $0 })
  }

  static func small(_ text: some StringProtocol) -> String {
    if text.utf8.allSatisfy({ $0 < 0x80 }) { return text.lowercased() }
    return text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
      .replacing("’", with: "'").replacing("ß", with: "ss").replacing("ı", with: "i")
  }

  /// Where it is.
  var place: CGRect { lift == 0 ? area : area.offsetBy(dx: 0, dy: lift) }

  /// *P.*, *P*, *J.-P.*
  var isInitial: Bool { isLarge && !hasDigit && plain.count(where: \.isLetter) == 1 }
  /// A page of the web, and no part of anybody's name or number: *IRS.gov/W4App*, *www.example.com*.
  var isWeb: Bool {
    guard text.contains("."), !text.contains("@") else { return false }
    return Self.web.isIn(text)
  }
  private static let web = Finder(
    #"(?i)^\W*(?:https?://|www\.)|(?:^|\W)[a-z0-9\-]+\.(?:com|org|net|gov|edu|mil|int|info|co|de|fr|es|it|nl|ca|au|uk|eu|ie|at|ch)(?:/|\W*$)|/.+\.(?:html?|pdf|aspx?|php)\W*$"#
  )

  /// A word with a number that only counts or points somewhere: *6-month*, *22-year-old*, *account¹*, *1988—Subsec*.
  var isCounted: Bool {
    guard hasDigit, hasLetter, plain.count(where: \.isNumber) < 5 else { return false }
    let words = plain.split(whereSeparator: { !$0.isLetter })
    return words.contains { $0.count > 2 && $0.dropFirst().allSatisfy(\.isLowercase) }
  }

  /// *II*, *XIV*, *(C)(iii)*: a part of a law or a list.
  var isRoman: Bool {
    if text.contains(")(") { return true }
    return plain.count > 1 && plain.count < 6 && isLoud && plain.allSatisfy { "IVXLC".contains($0) }
  }

  /// Nothing but digits and what groups them.
  var isDigits: Bool { hasDigit && !hasLetter }
  /// Nothing after it belongs to it: a comma, a point, a bracket.
  var isEnd: Bool { back.map { ",;:)]”»/".contains($0) || $0 == "." && !isInitial } ?? false }
}
