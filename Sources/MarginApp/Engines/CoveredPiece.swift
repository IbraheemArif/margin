import Foundation
import MarginCore

/// One piece of a text that was covered, and what it is: a word, a number, an address, or a sign between two people. What
/// has to be looked for because of it is up to `Telling`.
@MainActor
struct CoveredPiece {
  enum Kind {
    case word(CoveredWord)
    /// It has a digit in it, and perhaps letters too.
    case number
    case address
    /// *Grace / Mark* and *Grace & Mark* are two people.
    case sign
  }

  /// Without what stands around it.
  let raw: Substring
  /// What stands between the one before and this.
  let gap: Substring
  let kind: Kind

  var word: CoveredWord? { if case .word(let word) = kind { word } else { nil } }
  var isNumber: Bool { if case .number = kind { true } else { false } }
  /// *14* of *14 Alder Lane* and *12B*, which say nothing by themselves.
  var isShortNumber: Bool { isNumber && raw.count(where: \.isNumber) < 4 && raw.count < 5 }
  /// *AB12*, *HX-204*, *nellis_84* and *tulip-Rain-77*, but not *2nd*, not *24-hour* and not *mid-2026*.
  var isMixed: Bool {
    guard raw.contains(where: \.isLetter) else { return false }
    return !raw.contains(where: \.isLowercase)
      || raw.first?.isLetter == true && raw.signs > 5 && raw.wholeMatch(of: /\p{L}+-(19|20)\d\d/) == nil
  }
  /// *2nd* of *2nd Street* and *2e* of *2e Avenue*, which name a street and don't count anything.
  var isOrdinal: Bool { raw.wholeMatch(of: /\d{1,3}(st|nd|rd|th|er|e|re|ère|eme|ème)/.ignoresCase()) != nil }
  /// After a point a capital says nothing.
  var isAfterPoint: Bool { gap.contains { ".:!?".contains($0) } }

  // MARK: Taking a text apart

  /// - Parameter isTyped: Somebody wrote it here, where nobody minds capitals.
  static func all(of text: String, isTyped: Bool) -> [CoveredPiece] {
    // *Eller-* at the end of a line goes on in the next one, and without it says nothing.
    let text = text.replacing(/(\p{L})[-\u{AD}\u{2010}\u{2011}]\s+(?=\p{Ll})/) { $0.1 }
      .replacing(/\S+\p{L}[-\u{AD}\u{2010}\u{2011}]$/, with: "")
      .withoutJoiners
    var pieces: [CoveredPiece] = []
    func add(_ raw: Substring, _ kind: Kind) {
      pieces.append(
        CoveredPiece(raw: raw, gap: text[(pieces.last?.raw.endIndex ?? text.startIndex)..<raw.startIndex], kind: kind))
    }
    for raw in text.split(whereSeparator: \.isWhitespace) {
      if raw.allSatisfy({ "/&+•·|".contains($0) }) {
        add(raw, .sign)
        continue
      }
      let isSmall = raw.first(where: \.isLetter)?.isLowercase == true
      let raw = raw.trimmed
      // *Sig.ra* and *D.ª*
      let title = raw.filter { $0 != "." }.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
      if raw.contains("."), Hidden.titles.contains(title) {
        add(raw, .word(CoveredWord(plain: String(raw), small: title, isSmall: isSmall, isLarge: isTyped || !isSmall)))
        continue
      }
      if Hidden.isAddress(raw) || raw.contains(where: \.isNumber) {
        add(raw, Hidden.isAddress(raw) ? .address : .number)
        continue
      }
      for (index, side) in raw.split(separator: "/").enumerated() {
        if index > 0 { add(side.prefix(0), .sign) }
        // *Smith-Jones*
        for part in side.split(whereSeparator: { !$0.isLetter && !"'’ʼʻ".contains($0) }) {
          let ending = ["'s", "’s", "'S", "’S"].contains(where: part.hasSuffix)
          let part = ending ? part.dropLast(2) : part
          let small = part.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
          add(
            part, .word(CoveredWord(plain: String(part), small: small, isSmall: isSmall, isLarge: isTyped || !isSmall)))
        }
      }
    }
    return pieces
  }
}

/// A word of it, and what it can be.
@MainActor
struct CoveredWord {
  let plain: String
  let small: String
  let isSmall: Bool
  /// Written as names are.
  let isLarge: Bool

  var isLabel: Bool { LabelWords.certain.contains(small) }
  /// Used in labels, and also what somebody can be called: *Bill*, *Page*, *Grant*.
  var mayBeLabel: Bool { isLabel || LabelWords.either.contains(small) }
  var isGivenName: Bool { EverydayNames.given.contains(small) }
  var isTitle: Bool { EverydayNames.titles.contains(small) }
  /// It joins the words of a sentence or of a name.
  var isJoining: Bool { LabelWords.joining.contains(small) || EverydayNames.particles.contains(plain) }
  /// Somebody after it is a family: *the Smiths*.
  var isArticle: Bool { ["a", "an", "each", "the", "this"].contains(small) }
  /// *CEO*, *NHS*, *AB* before a number.
  var isShortCapitals: Bool { plain.count < 4 && plain.allSatisfy(\.isUppercase) }

  /// *Don* is a title and a name.
  var mayBeInName: Bool {
    isLarge && !isLabel && (!isTitle || isGivenName) && !LabelWords.joining.contains(small)
  }
  /// *nora ellis*: small, and no word of any language, or one that is somebody.
  var isSmallName: Bool {
    !isLarge && !mayBeLabel && !isTitle && !isJoining && plain.count > 3
      && (isGivenName || EverydayWords.isUnheard(plain) || EverydayWords.isSomebody(plain))
  }
  /// *levothyroxine* is in the Mac's dictionary, and still nothing that everybody says. It counts if it was covered by
  /// itself.
  var isNew: Bool { isSmall && !mayBeLabel && !isJoining && EverydayWords.isNew(plain) }
  /// A first name, or what no dictionary has, and nothing else.
  var isSomebody: Bool { mayBeInName && !mayBeLabel && (isGivenName || isRare) }
  /// Nobody else is called that, so it says who it is by itself.
  var isRare: Bool {
    !mayBeLabel && plain.count > 2 && !isShortCapitals
      && (isSmall ? EverydayWords.isUnheard(plain) : !EverydayWords.has(plain))
  }
}

extension Substring {
  /// Without what stands around it.
  fileprivate var trimmed: Substring {
    func says(_ letter: Character) -> Bool { letter.isLetter || letter.isNumber }
    guard let first = firstIndex(where: says), let last = lastIndex(where: says) else { return "" }
    return self[first...last]
  }

  /// How many letters and digits it has.
  var signs: Int { count { $0.isLetter || $0.isNumber } }
}

extension String {
  /// Without what only says how letters are joined, such as a soft hyphen in the middle of a word.
  fileprivate var withoutJoiners: String {
    if utf8.allSatisfy({ $0 < 0x80 }) { return self }
    return String(String.UnicodeScalarView(unicodeScalars.filter { !$0.properties.isDefaultIgnorableCodePoint }))
  }
}
