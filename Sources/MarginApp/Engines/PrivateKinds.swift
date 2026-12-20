import AppKit
import MarginCore
import MarginUI
import NaturalLanguage

/// Something that people often have to hold back, where it stands.
struct PrivatePlace: Equatable, Sendable {
  var kind: PrivateKind
  var place: FoundPlace
}

/// Finds what is private in a document: numbers, names, addresses and so on. All of it is done on this Mac.
///
/// It is a guess, and somebody looks at it before anything is covered. So in doubt it finds too much rather than too
/// little.
struct PrivateKinds {
  /// Something that is known to be of a kind, because it was saved or typed as that.
  struct Known: Sendable {
    var kind: PrivateKind
    var text: String
  }

  /// Something that was typed on a page.
  struct Typed: Sendable {
    var page: Page.ID
    var mark: Mark.ID
    var text: String
    var area: CGRect
    /// What the blank asked for, if it is one of these.
    var kind: PrivateKind?
  }

  private var known: [Known]
  private var usesMoney = false

  static func places(
    in pages: [Page], typed: [Typed] = [], known: [Known] = [], with reader: any PageReading,
    onPage: @Sendable (Int) -> Void = { _ in }
  ) async throws -> [PrivatePlace] {
    var read: [(page: Page.ID, pieces: [Piece])] = []
    for (number, page) in pages.enumerated() {
      try Task.checkCancellation()
      onPage(number)
      let words = (try? await reader.words(on: page)) ?? []
      read.append((page.id, Piece.pieces(of: words)))
    }
    try Task.checkCancellation()
    let typedKnown = typed.compactMap { item in item.kind.map { Known(kind: $0, text: item.text) } }
    var finder = PrivateKinds(known: known + typedKnown)
    let texts = read.flatMap { $0.pieces.map(\.text) } + typed.map(\.text)
    finder.usesMoney = texts.contains { $0.contains(where: "$€£¥".contains) || !matches(Self.currency, in: $0).isEmpty }
    // Who was named once is found everywhere, also where nothing says that it is a name.
    // Alone on its line a name looks like any two words, and within its page like a name.
    let whole = read.map { $0.pieces.map(\.text).joined(separator: "\n") }
    finder.known += await finder.names(
      among: texts + whole, labelled: read.flatMap { Piece.labelled($0.pieces, as: .name) })

    var found: [PrivatePlace] = []
    for (page, pieces) in read {
      try Task.checkCancellation()
      let numbers = Set(Piece.labelled(pieces, as: .number).map(\.id))
      for piece in pieces {
        let ranges = finder.ranges(in: piece.text, isNumber: numbers.contains(piece.id))
        found += ranges.compactMap { range, kind in
          piece.words.places(on: page) { _ in [range] }.first.map { PrivatePlace(kind: kind, place: $0) }
        }
      }
      found += finder.acrossLines(pieces, on: page)
    }
    for item in typed {
      let kinds = item.kind.map { [$0] } ?? finder.ranges(in: item.text).map(\.1)
      // All of it goes. Whoever wrote something beside it can cover that by hand.
      guard let kind = kinds.first else { continue }
      found.append(
        PrivatePlace(
          kind: kind, place: FoundPlace(page: item.page, areas: [item.area], text: item.text, mark: item.mark)))
    }
    return found
  }

  init(known: [Known] = []) { self.known = known.filter { $0.text.count > 2 } }

  // MARK: Words that belong together

  /// Words that stand next to each other on one line. In a table each column has pieces of its own.
  struct Piece: Identifiable {
    let id: Int
    let words: [PageWord]
    let text: String
    let area: CGRect

    static func pieces(of words: [PageWord]) -> [Piece] {
      var pieces: [[PageWord]] = []
      for word in words {
        if let last = pieces.last?.last, last.line == word.line, word.area.minX >= last.area.minX,
          word.area.minX - last.area.maxX < max(last.area.height, word.area.height) * 1.1
        {
          pieces[pieces.count - 1].append(word)
        } else {
          pieces.append([word])
        }
      }
      return pieces.enumerated().map { number, words in
        Piece(
          id: number, words: words, text: words.map(\.text).joined(separator: " "),
          area: words.reduce(CGRect.null) { $0.union($1.area) })
      }
    }

    enum Label { case name, number }

    /// What stands beside, over or under a word that says what it is, such as *Tenant* or *Account no.*
    static func labelled(_ pieces: [Piece], as label: Label) -> [Piece] {
      let pattern = label == .name ? PrivateKinds.nameLabel : PrivateKinds.numberLabel
      var found: [Int: Piece] = [:]
      for (number, piece) in pieces.enumerated() where !PrivateKinds.matches(pattern, in: piece.text).isEmpty {
        guard piece.words.count <= 5 else { continue }
        let after = pieces.indices.contains(number + 1) ? pieces[number + 1] : nil
        if let after, after.words.first?.line == piece.words.first?.line, after.area.minX > piece.area.maxX {
          found[after.id] = after
        }
        for other in pieces where other.id != piece.id {
          let gap = max(other.area.minY - piece.area.maxY, piece.area.minY - other.area.maxY)
          guard gap > -2, gap < piece.area.height * 1.6, abs(other.area.minX - piece.area.minX) < 24 else { continue }
          found[other.id] = other
        }
      }
      return found.values.sorted { $0.id < $1.id }
    }
  }

  // MARK: One text

  /// What is private in a piece of text. No two of them overlap, and what is surer comes first.
  func ranges(in text: String, isNumber: Bool = false) -> [(NSRange, PrivateKind)] {
    var found: [(NSRange, PrivateKind)] = []
    func add(_ ranges: [NSRange], _ kind: PrivateKind) {
      for range in ranges
      where range.length > 0 && !found.contains(where: { NSIntersectionRange($0.0, range).length > 0 }) {
        found.append((range, kind))
      }
    }
    add(Self.matches(Self.email, in: text), .email)
    for item in known { add(Self.places(of: item.text, in: text), item.kind) }
    let dates = Self.dates(in: text)
    let long = Self.long(in: text)
    add(Self.named(in: text), .number)
    add(Self.amounts(in: text, isBare: usesMoney), .amount)
    add(Self.phones(in: text).filter { phone in !dates.contains { Self.meet($0, phone) } }, .phone)
    add(Self.addresses(in: text), .address)
    add(long.filter { number in !dates.contains { Self.meet($0, number) } }, .number)
    add(dates, .date)
    if isNumber || !Self.matches(Self.numberLabel, in: text).isEmpty {
      add(Self.matches(#"(?<![\w$€£¥])(?=[\w\-/]*\d[\w\-/]*\d)[A-Za-z0-9][\w\-/]{3,}"#, in: text), .number)
    }
    return found.sorted { $0.0.location < $1.0.location }
  }

  /// What begins at the end of one line and goes on in the next.
  private func acrossLines(_ pieces: [Piece], on page: Page.ID) -> [PrivatePlace] {
    zip(pieces, pieces.dropFirst()).flatMap { first, second -> [PrivatePlace] in
      let gap = first.area.minY - second.area.maxY
      guard first.words.last?.line != second.words.first?.line, gap > -4, gap < first.area.height * 1.4,
        second.area.minX < first.area.maxX
      else { return [] }
      let both = first.words + second.words
      let edge = first.text.utf16.count
      let there = ranges(in: both.map(\.text).joined(separator: " ")).filter { range, _ in
        range.location < edge && range.upperBound > edge + 1
      }
      return there.compactMap { range, kind in
        // What each line has by itself was found already.
        let parts = [first.text, second.text].map { self.ranges(in: $0).map(\.0) }
        let isWhole = parts[0].contains { $0.location <= range.location && $0.upperBound == edge }
        guard kind != .date || !isWhole else { return nil }
        return both.places(on: page) { _ in [range] }.first.map { PrivatePlace(kind: kind, place: $0) }
      }
    }
  }

  static func ranges(of kind: PrivateKind, in text: String) -> [NSRange] {
    if kind == .name { return names(in: text) }
    var finder = PrivateKinds()
    finder.usesMoney = true
    return finder.ranges(in: text).filter { $0.1 == kind }.map(\.0)
  }

  private static func meet(_ a: NSRange, _ b: NSRange) -> Bool { NSIntersectionRange(a, b).length > 0 }

  // MARK: Each kind

  private static let email = #"(?i)[A-Z0-9._%+\-]+@[A-Z0-9.\-]+\.[A-Z]{2,}"#
  private static let currency = #"\b(?:USD|CAD|EUR|GBP|CHF|AUD|dollars|euros|pounds)\b"#

  fileprivate static let numberLabel =
    #"(?i)\b(?:accounts?|acct|iban|bic|swift|card|policy|member(?:ship)?|licen[cs]e|passport|sin|ssn|nin|social (?:insurance|security)|health (?:card|number)|tax (?:id|number|file)|customer|client|patient|employee|student|reference|ref|file|case|claim|invoice|order|booking|serial|registration)\b\.?\s*(?:no|nr|num|number|id|#|:)"#
  fileprivate static let nameLabel =
    #"(?i)^(?:(?:your|full|first|last|legal|print(?:ed)?)\s+)*(?:name|tenants?|landlords?|patient|applicant|client|customer|employee|employer|spouse|partner|guarantor|witness|signed(?: by)?|signature|bill(?:ed)? to|ship to|account holder|card ?holder|insured|beneficiary|prepared (?:by|for)|attention|attn|contact|provider|contractor|consultant|buyer|seller|owner|parent|guardian)(?:['’]s name)?(?:\s+(?:of|name)\b.*)?\s*:?$"#

  private static let month =
    #"(?:Jan(?:uary)?|Feb(?:ruary)?|Mar(?:ch)?|Apr(?:il)?|May|June?|July?|Aug(?:ust)?|Sept?(?:ember)?|Oct(?:ober)?|Nov(?:ember)?|Dec(?:ember)?|JANUARY|FEBRUARY|MARCH|APRIL|MAY|JUNE|JULY|AUGUST|SEPTEMBER|OCTOBER|NOVEMBER|DECEMBER|JAN|FEB|MAR|APR|JUN|JUL|AUG|SEPT?|OCT|NOV|DEC|[Jj]anvier|[Ff]évrier|[Mm]ars|[Aa]vril|[Mm]ai|[Jj]uin|[Jj]uillet|[Aa]oût|[Ss]eptembre|[Oo]ctobre|[Nn]ovembre|[Dd]écembre|Januar|Februar|März|Mai|Juni|Juli|Oktober|Dezember|[Ee]nero|[Ff]ebrero|[Mm]arzo|[Aa]bril|[Mm]ayo|[Jj]unio|[Jj]ulio|[Aa]gosto|[Ss]eptiembre|[Oo]ctubre|[Nn]oviembre|[Dd]iciembre)"#
  private static let weekday = #"(?:(?:Mon|Tues?|Wed(?:nes)?|Thu(?:rs)?|Fri|Sat(?:ur)?|Sun)(?:day)?\.?,?\s+)?"#

  private static func dates(in text: String) -> [NSRange] {
    let day = #"\d{1,2}(?:st|nd|rd|th)?"#
    let patterns = [
      #"\b"# + weekday + day + #"\.?(?:\s*(?:to|and|–|-)\s*"# + day + #")?\s+(?:of\s+|de\s+)?"# + month
        + #"\b\.?,?(?:\s+(?:de\s+)?\d{4}\b)?"#,
      #"\b"# + weekday + month + #"\.?\s+"# + day + #"\b(?:\s*(?:to|–|-)\s*"# + day + #")?(?:,?\s+\d{4}\b)?"#,
      #"\b"# + month + #"\.?,?\s+\d{4}\b"#,
      #"(?<![\d.\-/])\d{4}([\-/.])\d{1,2}\1\d{1,2}(?![\d\-/])"#,
      #"(?<![\d.\-/])\d{1,2}([\-/.])\d{1,2}\1(?:\d{4}|\d{2})(?![\d\-/])"#,
    ]
    var found: [NSRange] = []
    for pattern in patterns {
      found += matches(pattern, in: text).filter { range in !found.contains { meet($0, range) } }
    }
    return found
  }

  /// - Parameter isBare: In a document about money, a number with two places after the point is an amount, such as in the
  ///   columns of a statement.
  private static func amounts(in text: String, isBare: Bool) -> [NSRange] {
    let number = #"\d{1,3}(?:[,. ’']\d{3})+(?:[.,]\d{1,2})?|\d+(?:[.,]\d{1,2})?"#
    let names = #"(?:USD|CAD|EUR|GBP|CHF|AUD|dollars|euros|pounds|€|£)"#
    var found = matches(
      #"(?:[-−(]\s?)?(?:(?:US|CA|C|A)?[$€£¥]|\b(?:USD|CAD|EUR|GBP|CHF|AUD))\s?[-−]?(?:"# + number + #")(?![\d])\)?"#,
      in: text)
    found += matches(#"(?<![\d.,])(?:"# + number + #")\s?"# + names + #"(?![A-Za-z])"#, in: text)
      .filter { range in !found.contains { meet($0, range) } }
    guard isBare else { return found }
    return found
      + matches(#"(?<![\d.,\-/])[-−+(]?(?:\d{1,3}(?:[, ’']\d{3})+|\d+)[.,]\d{2}(?![\d%]|[.,\-/]\d|\s?%)\)?"#, in: text)
      .filter { range in !found.contains { meet($0, range) } }
  }

  /// The Mac knows those of every country, and not those that are made up or written in a way of their own.
  private static func phones(in text: String) -> [NSRange] {
    let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.phoneNumber.rawValue)
    let known = (detector?.matches(in: text, range: NSRange(text.startIndex..., in: text)).map(\.range) ?? [])
      .filter { (7...15).contains(digits($0, in: text)) }
    let usual = matches(
      #"(?<![\d\-])(?:\+\d{1,3}[ .\-]?)?(?:\(\d{2,4}\) ?|\d{3}[ .\-])\d{3}[ .\-]\d{4}(?![\d\-])"#, in: text)
    let all = known + usual.filter { range in !known.contains { meet($0, range) } }
    // Cards, accounts and identity numbers have parts that the Mac takes for a phone number.
    let cards = matches(
      #"\d{4}[ \-]\d{4}[ \-]\d{4}|\b\d{3}-\d{2}-\d{4}\b|\b[A-Z]{2}\d{2} [A-Z0-9]{4} (?:\d{4} ?)+\d*"#, in: text)
    return all.filter { range in !cards.contains { meet($0, range) } }
  }

  /// Accounts, cards and identity numbers: long, however they are parted, or with letters like an IBAN.
  private static func long(in text: String) -> [NSRange] {
    var found = matches(#"\b[A-Z]{2}\d{2}(?: ?[A-Z0-9]{4}){3,7}(?: ?[A-Z0-9]{1,3})?\b"#, in: text)
    for pattern in [
      #"(?<![\d.,])\d(?:[ \-–]?\d){7,}(?![\d.,]*\d)"#, #"\b\d{3}[ \-]\d{2,3}[ \-]\d{3,4}\b"#,
      #"\b[xX*•]{2,}[ \-]?\d{3,6}\b"#,
    ] { found += matches(pattern, in: text).filter { range in !found.contains { meet($0, range) } } }
    return found
  }

  /// A number that says what it is: *Passport 5550104728*. Without that word it could be a phone number.
  private static func named(in text: String) -> [NSRange] {
    let pattern =
      #"(?i)\b(?:passport|licen[cs]e|iban|card|policy|account|acct|sin|ssn|nin|social (?:insurance|security)|health card|tax (?:id|file)|member(?:ship)?|case|claim)\b\.?\s*(?:(?:no|nr|num|number|id)\b\.?|#)?\s*:?\s*((?:[A-Z]{1,3}[ \-]?)?\d(?:[ \-]?\w*\d){3,})"#
    let finder = try? NSRegularExpression(pattern: pattern)
    return finder?.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { $0.range(at: 1) } ?? []
  }

  private static let street =
    #"\b\d{1,5}[A-Za-z]?,?\s+(?:[A-ZÀ-Ý][\w’'.\-]*\s+){1,4}(?:Street|St|Road|Rd|Lane|Ln|Avenue|Ave|Boulevard|Blvd|Drive|Dr|Court|Ct|Crescent|Cres|Place|Pl|Way|Terrace|Square|Sq|Highway|Hwy|Row|Close|Gardens|Quay|Circle|Trail|Parkway|End)\b\.?(?:\s+(?:North|South|East|West|[NSEW])\b\.?)?(?:,?\s+(?:Apt|Apartment|Unit|Suite|Ste|Flat|Floor|#)\.?\s*[\w\-]+)?"#
  private static let postcode =
    #"\b(?:[A-Z]\d[A-Z] ?\d[A-Z]\d|[A-Z]{1,2}\d[A-Z\d]? ?\d[A-Z]{2}|[A-Z]{2} \d{5}(?:-\d{4})?)\b"#

  private static func addresses(in text: String) -> [NSRange] {
    let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.address.rawValue)
    var found = detector?.matches(in: text, range: NSRange(text.startIndex..., in: text)).map(\.range) ?? []
    found = found.filter { digits($0, in: text) > 0 }
    found += matches(street, in: text).filter { range in !found.contains { meet($0, range) } }
    // The town stands before its postcode.
    found += matches(#"(?:[A-ZÀ-Ý][\w’'.\-]*,?\s+){0,4}"# + postcode, in: text)
      .filter { range in !found.contains { meet($0, range) } }
    return found
  }

  // MARK: Names

  /// Everyone who is named in a document, as it is written there.
  private func names(among texts: [String], labelled: [Piece]) async -> [Known] {
    var found: Set<String> = []
    for text in texts {
      for range in Self.names(in: text) {
        let name = (text as NSString).substring(with: range)
        if !name.contains(where: \.isNewline) { found.insert(name) }
      }
    }
    for piece in labelled {
      let words = piece.text.split(separator: " ")
      let isName =
        (2...4).contains(words.count)
        && words.allSatisfy { $0.first?.isUppercase == true && !$0.contains(where: \.isNumber) }
      if isName { found.insert(piece.text) }
    }
    let all = found.union(known.filter { $0.kind == .name }.map(\.text))
    var names: [Known] = []
    for name in all.sorted(by: { $0.count > $1.count }) {
      let parts = name.split(separator: " ").map { $0.trimmingCharacters(in: .punctuationCharacters) }.filter {
        !$0.isEmpty
      }
      var areOrdinary = true
      for part in parts { if await !EverydayWords.contain(part) { areOrdinary = false } }
      let isKnown = known.contains { $0.kind == .name && $0.text == name } || labelled.contains { $0.text == name }
      // *Animal Clinic* begins with capitals too.
      guard isKnown || !areOrdinary, parts.count < 5 else { continue }
      names.append(Known(kind: .name, text: parts.joined(separator: " ")))
      guard parts.count > 1 else { continue }
      // The family name by itself is the same person.
      if let last = parts.last, last.count > 3, await !EverydayWords.contain(last) {
        names.append(Known(kind: .name, text: last))
      }
    }
    return names
  }

  /// Whether a word is in the dictionary also when it is written small, so that it alone is nobody's name.
  @MainActor private enum EverydayWords {
    private static var known: [String: Bool] = [:]

    static func contain(_ word: String) -> Bool {
      let word = word.lowercased()
      if let isKnown = known[word] { return isKnown }
      let isOne = ["en", "en_GB"].contains { language in
        NSSpellChecker.shared.checkSpelling(
          of: word, startingAt: 0, language: language, wrap: false, inSpellDocumentWithTag: 0, wordCount: nil
        ).location == NSNotFound
      }
      known[word] = isOne
      return isOne
    }
  }

  private static func names(in text: String) -> [NSRange] {
    let tagger = NLTagger(tagSchemes: [.nameType])
    // In capitals nothing looks like a name.
    let isLoud = text.count > 3 && text == text.uppercased() && text != text.lowercased()
    let text = isLoud && text.utf16.count == text.capitalized.utf16.count ? text.capitalized : text
    tagger.string = text
    var found: [NSRange] = []
    tagger.enumerateTags(
      in: text.startIndex..<text.endIndex, unit: .word, scheme: .nameType,
      options: [.omitWhitespace, .omitPunctuation, .joinNames]
    ) { tag, range in
      if tag == .personalName, text[range].first?.isUppercase == true { found.append(NSRange(range, in: text)) }
      return true
    }
    found += matches(
      #"\b(?:Mr|Mrs|Ms|Miss|Mx|Dr|Prof|Sir|Dame)\b\.?\s+[A-ZÀ-Ý][\w’'\-]+(?:\s+[A-ZÀ-Ý][\w’'\-]+)?"#, in: text
    )
    .filter { range in !found.contains { meet($0, range) } }
    return found
  }

  // MARK: Looking

  /// Where exactly some words stand, however they are written.
  private static func places(of words: String, in text: String) -> [NSRange] {
    let parts = words.split(whereSeparator: \.isWhitespace).map { NSRegularExpression.escapedPattern(for: String($0)) }
    return matches(#"(?i)(?<![\p{L}\p{N}])"# + parts.joined(separator: #"\s+"#) + #"(?![\p{L}\p{N}])"#, in: text)
  }

  private static func digits(_ range: NSRange, in text: String) -> Int {
    (text as NSString).substring(with: range).count(where: \.isNumber)
  }

  fileprivate static func matches(_ pattern: String, in text: String) -> [NSRange] {
    let finder = try? NSRegularExpression(pattern: pattern)
    return finder?.matches(in: text, range: NSRange(text.startIndex..., in: text)).map(\.range) ?? []
  }
}
