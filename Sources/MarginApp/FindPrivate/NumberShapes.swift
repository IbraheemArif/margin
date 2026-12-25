import Foundation
import MarginUI

/// How numbers look that belong to somebody, country by country. A new one is a line.
enum NumberShapes {
  /// How much a shape says by itself.
  enum Strength { case certain, strong, fair }

  struct Shape: Sendable {
    let name: String
    let kind: PrivateKind
    /// Letters and digits without what parts them, or as it is written if `isAsWritten`.
    let pattern: @Sendable (String) -> Bool
    let isAsWritten: Bool
    /// Without the right check digit it isn't one.
    let check: (@Sendable (String) -> Bool)?
    let strength: Strength

    init(
      _ name: String, _ kind: PrivateKind, _ pattern: String, isAsWritten: Bool = false, _ strength: Strength,
      check: (@Sendable (String) -> Bool)? = nil
    ) {
      let finder = Finder("^(?:" + pattern + ")$")
      self.pattern = { finder.isIn($0) }
      (self.name, self.kind, self.isAsWritten, self.strength, self.check) = (name, kind, isAsWritten, strength, check)
    }
  }

  /// The surest first. The first one that fits is it.
  static let all: [Shape] = [
    Shape("IBAN", .number, #"[A-Z]{2}\d{2}[A-Z0-9]{11,30}"#, .certain, check: isIBAN),
    Shape("Card in groups", .number, #"[2-6]\d{3}([ \-]\d{4}){3}"#, isAsWritten: true, .certain, check: isLuhn),
    Shape("American Express", .number, #"3[47]\d{2}[ \-]\d{6}[ \-]\d{5}"#, isAsWritten: true, .certain, check: isLuhn),
    Shape("Card", .number, #"[3-6]\d{14,15}"#, .strong, check: isLuhn),
    Shape("Card with all but the last hidden", .number, #"([xX*•.]{4}[ \-]?){1,3}\d{4}"#, isAsWritten: true, .strong),

    Shape(
      "US social security", .tax, #"(?!000)\d{3}[\-‐-―−](?!00)\d{2}[\-‐-―−](?!0000)\d{4}"#, isAsWritten: true, .certain),
    Shape("US social security, hidden", .tax, #"[xX*•]{3}[\- ][xX*•]{2}[\- ]\d{4}"#, isAsWritten: true, .certain),
    Shape("US social security, spaced", .tax, #"(?!000)\d{3} (?!00)\d{2} (?!0000)\d{4}"#, isAsWritten: true, .strong),
    Shape("US employer", .tax, #"\d{2}-\d{7}"#, isAsWritten: true, .strong),
    Shape("US Medicare", .tax, #"[1-9][A-Z][A-Z0-9]\d[A-Z][A-Z0-9]\d[A-Z]{2}\d{2}"#, .certain),
    Shape("Driving licence of New Jersey", .tax, #"[A-Z]\d{4} \d{5} \d{5}"#, isAsWritten: true, .certain),
    Shape(
      "Driving licence of Florida or Maryland", .tax, #"[A-Z]-?\d{3}-\d{3}-\d{2,3}-\d{3}(-\d)?"#, isAsWritten: true,
      .certain),
    Shape(
      "Driving licence of Illinois or Wisconsin", .tax, #"[A-Z]\d{3}-\d{4}-\d{4}(-\d{2})?"#, isAsWritten: true, .certain
    ),
    Shape("Driving licence of Ontario", .tax, #"[A-Z]\d{4}[\- ]\d{5}[\- ]\d{5}"#, isAsWritten: true, .certain),
    Shape("Health card of Quebec", .tax, #"[A-Z]{4} ?\d{4} ?\d{4}"#, isAsWritten: true, .certain),
    Shape("Canadian social insurance", .tax, #"\d{3}[ \-]\d{3}[ \-]\d{3}"#, isAsWritten: true, .fair, check: isLuhn),
    Shape(
      "British national insurance", .tax,
      #"(?!BG|GB|NK|KN|TN|NT|ZZ)(?:QQ|[A-CEGHJ-PR-TW-Z][A-CEGHJ-NPR-TW-Z])\d{6}[A-D]"#, .certain),
    Shape("British driving licence", .tax, #"[A-Z9]{5}\d[0156]\d[0-3]\d{2}[A-Z9]{2}\w{3}"#, .certain),
    Shape(
      "French social security", .tax, #"[1-4]\d{2}(0[1-9]|1[0-2]|[2-9]\d)(\d{2}|2[AB])\d{6}(\d{2})?"#, .fair,
      check: isFrenchPerson),
    Shape("German tax number", .tax, #"\d{2,3}/\d{3}/\d{4,5}"#, isAsWritten: true, .certain),
    Shape("German tax id", .tax, #"[1-9]\d{10}"#, .fair, check: isGermanTaxID),
    Shape("German insurance number", .tax, #"\d{2}(0[1-9]|[12]\d|3[01])(0[1-9]|1[0-2])\d{2}[A-Z]\d{3}"#, .certain),
    Shape("Swiss insurance number", .tax, #"756\.?\d{4}\.?\d{4}\.?\d{2}"#, isAsWritten: true, .certain),
    Shape(
      "Austrian insurance number", .tax, #"\d{4} (0[1-9]|[12]\d|3[01])(0[1-9]|1[0-2])\d{2}"#, isAsWritten: true, .fair),
    Shape("Spanish identity", .tax, #"([XYZ]\d{7}|\d{8})[A-Z]"#, .strong, check: isSpanishIdentity),
    Shape("Italian tax code", .tax, #"[A-Z]{6}\d{2}[A-EHLMPRST]\d{2}[A-Z]\d{3}[A-Z]"#, .certain),
    Shape("Belgian register", .tax, #"\d{2}\.\d{2}\.\d{2}-\d{3}\.\d{2}"#, isAsWritten: true, .certain),
    Shape(
      "Swedish or Danish person", .tax, #"(19|20)?\d{2}(0[1-9]|1[0-2])\d{2}[\-+]\d{4}"#, isAsWritten: true, .strong),
    Shape("Polish person", .tax, #"\d{2}([0-3]\d)[0-3]\d{6}"#, .fair, check: isPolishPerson),
    Shape("Brazilian person", .tax, #"\d{3}\.\d{3}\.\d{3}-\d{2}"#, isAsWritten: true, .certain),
    Shape("Indian tax number", .tax, #"[A-Z]{5}\d{4}[A-Z]"#, .strong),
    Shape("Mexican tax number", .tax, #"[A-ZÑ&]{4}\d{6}[A-Z0-9]{3}([A-Z0-9]{5})?"#, .strong),
  ]

  /// How phone numbers are written, as they are written.
  static let phones: [(name: String, pattern: Finder, strength: Strength)] = [
    (
      "With its country",
      Finder(#"^(\(?\+\d{1,3}\)?|00\d{1,3}[ .\-/])[ .\-/]?(\(0\)[ ]?)?(\(\d{1,4}\)|\d)[\d .\-/]{5,16}\d$"#),
      .certain
    ),
    ("North America, with brackets", Finder(#"^(\+?1[ .\-]?)?\(\d{3}\) ?\d{3}[ .\-]\d{4}$"#), .certain),
    ("North America", Finder(#"^(\+?1[ .\-])?[2-9]\d{2}[ .\-]\d{3}[ .\-]\d{4}$"#), .strong),
    (
      "Britain", Finder(#"^\(?0(\d{2}\)? \d{4} \d{4}|\d{3}\)? \d{3} \d{4}|\d{4}\)? \d{3} ?\d{3}|\d{4}\)? \d{5,6})$"#),
      .strong
    ),
    ("France", Finder(#"^0[1-9]([ .\-]?\d{2}){4}$"#), .strong),
    ("Germany and Austria", Finder(#"^\(?0[1-9]\d{1,4}\)?[ /\-]{1,3}\d{3,}([ \-]?\d{1,5}){0,3}$"#), .strong),
    (
      "Germany, with a grouped area",
      Finder(#"^(\(0( ?\d{1,2}){2,3}\)|0( \d{2}){2} ?/) ?\d{2,3}( ?\d{2,3}){0,3}( ?[\-–] ?\d{1,4})?$"#), .strong
    ),
    ("Spain", Finder(#"^[89]\d[ .\-]\d{3}[ .\-]\d{2}[ .\-]\d{2}$"#), .fair),
    ("Switzerland", Finder(#"^0\d{2} \d{3} \d{2} \d{2}$"#), .strong),
    ("Australia", Finder(#"^(\(0\d\) ?\d{4} \d{4}|0\d \d{4} \d{4}|04\d{2} \d{3} \d{3})$"#), .strong),
    (
      "Brazil", Finder(#"^\(?\d{2}\)? 9?\d{4}-\d{4}$"#), .strong
    ),
    (
      "Spain, Italy and Portugal", Finder(#"^[36789]\d{2}[ .\-](\d{3}[ .\-]\d{3,4}|\d{2}[ .\-]\d{2}[ .\-]\d{2})$"#),
      .fair
    ),
    ("Without its area", Finder(#"^[2-9]\d{2}[\-.]\d{4}$"#), .fair),
    ("The Netherlands and Belgium", Finder(#"^0\d{1,3}[ \-/](\d{2,3}[ .]?\d{2}[ .]?\d{2,3}|\d{6,8})$"#), .strong),
  ]

  /// Free numbers and those with a price: a company has them and nobody at home. In Germany a *-0* at the end calls the
  /// exchange.
  static let officePhone = Finder(
    #"^(\+?1[ .\-]?)?\(?(800|888|877|866|855|844|833)\)?[ .\-]\d{3}[ .\-]\d{4}$|^(0800|0808|0844|0845|0870|0871|0300|0330|0333|0345|0180\d?|0900|1300|1800)[ .\-/]\d[\d .\-]{4,}$|^\(?(0|\+49)[\d ()/.]{5,}[\-–] ?0$"#
  )

  // MARK: Check digits

  private static func digits(_ text: String) -> [Int] { text.compactMap(\.wholeNumberValue) }

  static func isLuhn(_ text: String) -> Bool {
    let all = digits(text)
    let sum = all.reversed().enumerated().reduce(0) { sum, item in
      let double = item.element * (item.offset % 2 == 0 ? 1 : 2)
      return sum + (double > 9 ? double - 9 : double)
    }
    return all.count > 8 && sum % 10 == 0 && Set(all).count > 1
  }

  static func isIBAN(_ text: String) -> Bool {
    let letters = Array(text.uppercased())
    guard letters.count > 14 else { return false }
    var rest = 0
    for letter in letters[4...] + letters[..<4] {
      guard let value = letter.wholeNumberValue ?? letter.asciiValue.map({ Int($0) - 55 }), (0..<36).contains(value)
      else {
        return false
      }
      rest = (rest * (value > 9 ? 100 : 10) + value) % 97
    }
    return rest == 1
  }

  /// Fifteen digits with the last two to check the others, or thirteen without them.
  static func isFrenchPerson(_ text: String) -> Bool {
    let all = text.replacing("2A", with: "19").replacing("2B", with: "18")
    guard all.count == 15, let number = Int(all.prefix(13)), let key = Int(all.suffix(2)) else {
      return all.count == 13
    }
    return 97 - number % 97 == key
  }

  static func isGermanTaxID(_ text: String) -> Bool {
    let all = digits(text)
    guard all.count == 11 else { return false }
    var product = 10
    for digit in all.dropLast() {
      var sum = (digit + product) % 10
      if sum == 0 { sum = 10 }
      product = sum * 2 % 11
    }
    let check = 11 - product
    return (check == 10 ? 0 : check % 11) == all[10]
  }

  static func isSpanishIdentity(_ text: String) -> Bool {
    let letters = Array("TRWAGMYFPDXBNJZSQVHLCKE")
    let plain = text.replacing("X", with: "0", maxReplacements: 1).replacing("Y", with: "1", maxReplacements: 1)
      .replacing("Z", with: "2", maxReplacements: 1)
    guard let last = text.last, let number = Int(plain.dropLast()) ?? Int(text.dropFirst().dropLast()) else {
      return false
    }
    return letters[number % 23] == last
  }

  static func isPolishPerson(_ text: String) -> Bool {
    let all = digits(text)
    guard all.count == 11 else { return false }
    let sum = zip(all, [1, 3, 7, 9, 1, 3, 7, 9, 1, 3]).reduce(0) { $0 + $1.0 * $1.1 }
    return (10 - sum % 10) % 10 == all[10]
  }
}

/// A pattern that is read once and can be asked from any thread.
struct Finder: @unchecked Sendable {
  // `NSRegularExpression` never changes after it was made.
  private let expression: NSRegularExpression?

  init(_ pattern: String) { expression = try? NSRegularExpression(pattern: pattern) }

  func ranges(in text: String) -> [NSRange] {
    expression?.matches(in: text, range: NSRange(text.startIndex..., in: text)).map(\.range) ?? []
  }

  func isIn(_ text: String) -> Bool {
    expression?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
  }
}
