import AppKit
import MarginCore
import MarginUI
import NaturalLanguage
import os

/// Something that people often have to hold back, where it stands.
struct PrivatePlace: Equatable, Sendable {
  var kind: PrivateKind
  var place: FoundPlace

  /// Whether another one of the same kind is a part of it. In the boxes of a tax number nothing else is.
  func has(_ other: PrivatePlace) -> Bool {
    (kind == other.kind || kind == .tax)
      && other.place.areas.allSatisfy { area in place.areas.contains { $0.insetBy(dx: -1, dy: -1).contains(area) } }
  }
}

/// Finds what is private in a document: numbers, names, addresses and so on. All of it is done on this Mac.
///
/// It is a guess, and somebody looks at it before anything is covered. So in doubt it finds too much rather than too
/// little.
struct PrivateKinds: Sendable {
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
    /// What the blank is called, if it was written in one.
    var asked: String?
  }

  private var known: [Known] { didSet { index = KnownWords(known) } }
  private var index: KnownWords
  private var usesMoney = false

  /// What was read on a page, before anything is known about the others.
  private struct Read: Sendable {
    var page: Page.ID
    /// As if the page stood upright.
    var pieces: [Piece] = []
    var up = CGAffineTransform.identity
    /// What is a name on this page by itself, and what a label or an address says is one.
    var names: Set<String> = []
    var labelled: [String] = []
    var overAddresses: [String] = []
    var usesMoney = false
    var isUnread = false
    /// How many of each kind there are, as far as that can be said before the other pages are read.
    var soFar: [PrivateKind: Int] = [:]
  }

  /// - Parameters:
  ///   - onPart: Called a few times a second with the part that is done, from 0 to 1, and how many of each kind there are
  ///     by then. Nothing is counted in the first half of a second, which is all that a short document takes.
  ///   - onUnread: Called for each page that couldn't be read.
  static func places(
    in pages: [Page], typed: [Typed] = [], known: [Known] = [], with reader: any PageReading,
    onPart: @Sendable (Double, [PrivateKind: Int]?) -> Void = { _, _ in },
    onUnread: @Sendable (Page.ID) -> Void = { _ in }
  ) async throws -> [PrivatePlace] {
    // The part of the time that reading takes. Then every page is looked through once more, with the names of all others.
    let reading = 0.8
    var read: [Read] = []
    let begun = ContinuousClock.now
    var saidAt = begun
    var soFar: [PrivateKind: Int] = [:]
    func say(_ part: Double) {
      guard saidAt.duration(to: .now) > .milliseconds(120) else { return }
      saidAt = .now
      onPart(part, begun.duration(to: .now) > .milliseconds(500) ? soFar : nil)
    }
    let typedKnown = typed.compactMap { item in item.kind.map { Known(kind: $0, text: item.text) } }
    var finder = PrivateKinds(known: known + typedKnown)
    try await reader.eachPage(of: pages) { [finder] page, words in
      var read = try Self.read(words, on: page)
      read.soFar = Dictionary(grouping: try finder.places(on: read), by: \.kind).mapValues(\.areaCount)
      read.soFar[.name, default: 0] += read.names.count
      return read
    } take: { index, page in
      read.append(page)
      if page.isUnread { onUnread(page.page) }
      soFar.merge(page.soFar) { $0 + $1 }
      say(Double(index + 1) / Double(pages.count) * reading)
    }
    try Task.checkCancellation()
    finder.usesMoney = read.contains(where: \.usesMoney) || typed.contains { isAboutMoney($0.text) }
    // Who was named once is found everywhere, also where nothing says that it is a name.
    let tagger = NLTagger(tagSchemes: [.nameType])
    let typedNames = typed.flatMap { names($0.text, with: tagger) }
    finder.known += try await finder.names(
      among: read.reduce(into: Set(typedNames)) { $0.formUnion($1.names) }, labelled: read.flatMap(\.labelled),
      overAddresses: read.flatMap(\.overAddresses))

    var found: [PrivatePlace] = []
    let (all, looking) = (read, finder)
    try await InTurn.each(of: all.count, atOnce: SeveralPages.threads) { index in
      try looking.places(on: all[index])
    } take: { index, places in
      found += places
      say(reading + Double(index + 1) / Double(all.count) * (1 - reading))
    }
    let numbers = taxNumbers(typed, on: read)
    for (index, item) in typed.enumerated() {
      try Task.checkCancellation()
      let kinds = item.kind.map { [$0] } ?? (numbers.contains(index) ? [.tax] : finder.ranges(in: item.text).map(\.1))
      // All of it goes. Whoever wrote something beside it can cover that by hand.
      guard let kind = kinds.first else { continue }
      found.append(
        PrivatePlace(
          kind: kind, place: FoundPlace(page: item.page, areas: [item.area], text: item.text, mark: item.mark)))
    }
    try Task.checkCancellation()
    return found
  }

  private static func read(_ words: [PageWord]?, on page: Page) throws -> Read {
    var read = Read(page: page.id)
    guard let words else {
      read.isUnread = true
      return read
    }
    // On a page that lies on its side lines run up or down. They are looked through as if it stood upright.
    read.up = words.upright
    read.pieces = Piece.pieces(of: read.up.isIdentity ? words : words.applying(read.up))
    let texts = read.pieces.map(\.text)
    read.usesMoney = texts.contains(where: isAboutMoney)
    // Alone on its line a name looks like any two words, and within its page like a name.
    let tagger = NLTagger(tagSchemes: [.nameType])
    for text in Set(texts + [texts.joined(separator: "\n")]) {
      try Task.checkCancellation()
      read.names.formUnion(names(text, with: tagger))
    }
    read.labelled = try Piece.labelled(read.pieces, as: .name).map(\.text)
    read.overAddresses = try Piece.overAddresses(read.pieces).map(\.text)
    return read
  }

  private static func isAboutMoney(_ text: String) -> Bool {
    text.contains(where: "$€£¥".contains) || !matches(currency, in: text).isEmpty
  }

  /// What is private on one page, now that the names of the whole document are known.
  private func places(on read: Read) throws -> [PrivatePlace] {
    let (page, pieces) = (read.page, read.pieces)
    let numbers = Set(try Piece.labelled(pieces, as: .number).map(\.id))
    // What was found over several boxes or lines isn't found once more in one of them.
    let whole = try acrossLines(pieces, on: page) + Self.taxNumbers(among: pieces, on: page)
    var found: [PrivatePlace] = []
    for piece in pieces {
      try Task.checkCancellation()
      let ranges = ranges(in: piece.text, isNumber: numbers.contains(piece.id))
      // The first line of an address is one by itself as well, and would be covered twice.
      found += piece.words.privatePlaces(ranges, on: page).filter { place in !whole.contains { $0.has(place) } }
    }
    found += whole
    guard !read.up.isIdentity else { return found }
    let back = read.up.inverted()
    for index in found.indices { found[index].place.areas = found[index].place.areas.map { $0.applying(back) } }
    return found
  }

  // MARK: Numbers in boxes

  private static func taxNumbers(among pieces: [Piece], on page: Page.ID) -> [PrivatePlace] {
    let around = pieces.filter { $0.words.count <= 8 }.map { ($0.text, $0.area) }
    guard around.contains(where: { TaxNumbers.isLabel($0.0) }) else { return [] }
    return TaxNumbers.rows(among: pieces.map { ($0.text, $0.area, nil) }, beside: around).compactMap { row in
      let words = row.flatMap { pieces[$0].words }
      // Digits that each have a box are one number.
      let isInBoxes = words.allSatisfy { $0.text.count == 1 }
      let text = words.map(\.text).joined(separator: isInBoxes ? "" : " ")
      return PrivatePlace(kind: .tax, place: FoundPlace(page: page, areas: words.areasByLine, text: text))
    }
  }

  /// The same for what was typed on the pages, by its place in the list.
  private static func taxNumbers(_ typed: [Typed], on read: [Read]) -> Set<Int> {
    let pages = Dictionary(read.map { ($0.page, $0) }, uniquingKeysWith: { first, _ in first })
    let open = Dictionary(grouping: typed.indices.filter { typed[$0].kind == nil }) { typed[$0].page }
    return open.reduce(into: []) { found, item in
      let (page, indices) = (pages[item.key], item.value)
      let up = page?.up ?? .identity
      let around = (page?.pieces ?? []).filter { $0.words.count <= 8 }.map { ($0.text, $0.area) }
      let parts = indices.map { (typed[$0].text, typed[$0].area.applying(up), typed[$0].asked) }
      for row in TaxNumbers.rows(among: parts, beside: around) { found.formUnion(row.map { indices[$0] }) }
    }
  }

  init(known: [Known] = []) {
    self.known = known.filter { $0.text.count > 2 }
    index = KnownWords(self.known)
  }

  // MARK: Words that belong together

  /// Words that stand next to each other on one line. In a table each column has pieces of its own.
  struct Piece: Identifiable, Sendable {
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

    /// What stands right over an address, as on an envelope. It is the name of whoever lives there, if it looks like one.
    static func overAddresses(_ pieces: [Piece]) throws -> [Piece] {
      try zip(pieces, pieces.dropFirst()).compactMap { piece, address in
        let gap = piece.area.minY - address.area.maxY
        guard gap > -2, gap < piece.area.height * 1.6, abs(piece.area.minX - address.area.minX) < 24,
          address.text.utf16.count <= PrivateKinds.longestWord
        else { return nil }
        try Task.checkCancellation()
        return PrivateKinds.addresses(in: address.text).contains { $0.location == 0 } ? piece : nil
      }
    }

    /// What stands beside, over or under a word that says what it is, such as *Tenant* or *Account no.*
    static func labelled(_ pieces: [Piece], as label: Label) throws -> [Piece] {
      let pattern = label == .name ? PrivateKinds.nameLabel : PrivateKinds.numberLabel
      var found: [Int: Piece] = [:]
      for (number, piece) in pieces.enumerated() where !PrivateKinds.matches(pattern, in: piece.text).isEmpty {
        guard piece.words.count <= 5 else { continue }
        try Task.checkCancellation()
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
    let parts = Self.parts(of: text)
    guard parts.count > 1 else { return ranges(inPart: text, isNumber: isNumber) }
    return parts.flatMap { part -> [(NSRange, PrivateKind)] in
      // Whoever asked throws the rest away.
      guard !Task.isCancelled else { return [] }
      return ranges(inPart: (text as NSString).substring(with: part), isNumber: isNumber).map { range, kind in
        (NSRange(location: part.location + range.location, length: range.length), kind)
      }
    }
  }

  /// An email address has at most 254 letters, and nothing else that is looked for is as long.
  private static let longestWord = 300
  /// More than fits on a line of any page.
  private static let longestText = 2_000

  /// Looking through one endless word takes four times as long when it is twice as long, so that a page made for it
  /// could keep the app busy for minutes. It is looked through in parts. Only what stands across a cut is missed.
  private static func parts(of text: String) -> [NSRange] {
    let letters = text.utf16
    guard letters.count > longestWord else { return [NSRange(location: 0, length: letters.count)] }
    var parts: [NSRange] = []
    // Where the part begins, where its last word does, and how far it was read.
    var (start, word, place) = (0, 0, 0)
    for letter in letters {
      let isSpace = letter == 0x20 || (0x09...0x0D).contains(letter) || letter == 0xA0
      if isSpace { word = place + 1 }
      if !isSpace, !UTF16.isTrailSurrogate(letter) {
        if place - word >= longestWord {
          parts.append(NSRange(location: start, length: place - start))
          (start, word) = (place, place)
        } else if place - start >= longestText, word > start {
          parts.append(NSRange(location: start, length: word - start))
          start = word
        }
      }
      place += 1
    }
    return parts + [NSRange(location: start, length: place - start)]
  }

  private func ranges(inPart text: String, isNumber: Bool) -> [(NSRange, PrivateKind)] {
    var found = ApartRanges()
    found.add(Self.matches(Self.email, in: text), .email)
    for (kind, ranges) in index.places(in: text) { found.add(ranges, kind) }
    // Everything else has a number in it, and most lines have none.
    guard Self.hasNumber(text) else { return found.all }
    let dates = Self.dates(in: text)
    let long = Self.long(in: text)
    found.add(TaxNumbers.ranges(in: text, except: dates), .tax)
    found.add(Self.named(in: text), .number)
    found.add(Self.amounts(in: text, isBare: usesMoney), .amount)
    found.add(Self.phones(in: text).filter { phone in !dates.contains { Self.meet($0, phone) } }, .phone)
    found.add(Self.addresses(in: text), .address)
    found.add(long.filter { number in !dates.contains { Self.meet($0, number) } }, .number)
    found.add(dates, .date)
    if isNumber || !Self.matches(Self.numberLabel, in: text).isEmpty {
      found.add(Self.matches(Self.labelledNumber, in: text), .number)
    }
    return found.all
  }

  /// What begins at the end of one line and goes on in the next.
  private func acrossLines(_ pieces: [Piece], on page: Page.ID) throws -> [PrivatePlace] {
    try zip(pieces, pieces.dropFirst()).flatMap { first, second -> [PrivatePlace] in
      let gap = first.area.minY - second.area.maxY
      guard first.words.last?.line != second.words.first?.line, gap > -4, gap < first.area.height * 1.4,
        second.area.minX < first.area.maxX
      else { return [] }
      try Task.checkCancellation()
      let edge = first.text.utf16.count
      // Only what is near the end of the line can go on in the next one.
      let start = max(edge - Self.longestWord, 0)
      let near = (first.text as NSString).substring(from: start) + " " + second.text.prefix(Self.longestWord)
      var there = ranges(in: near).map { (NSRange(location: $0.location + start, length: $0.length), $1) }
        .filter { range, _ in range.location < edge && range.upperBound > edge + 1 }
      // What the first line has by itself was found already.
      if there.contains(where: { $0.1 == .date }) {
        let alone = ranges(in: first.text).map(\.0).filter { $0.upperBound == edge }
        there.removeAll { range, kind in kind == .date && alone.contains { $0.location <= range.location } }
      }
      return (first.words + second.words).privatePlaces(there, on: page)
    }
  }

  static func ranges(of kind: PrivateKind, in text: String) -> [NSRange] {
    if kind == .name { return names(in: text, with: NLTagger(tagSchemes: [.nameType])) }
    var finder = PrivateKinds()
    finder.usesMoney = true
    return finder.ranges(in: text).filter { $0.1 == kind }.map(\.0)
  }

  private static func meet(_ a: NSRange, _ b: NSRange) -> Bool { NSIntersectionRange(a, b).length > 0 }

  // MARK: Each kind

  // Each pattern is read once and not for every line. That took far longer than looking.

  private static let email = finder(#"(?i)[A-Z0-9._%+\-]+@[A-Z0-9.\-]+\.[A-Z]{2,}"#)
  private static let currency = finder(#"\b(?:USD|CAD|EUR|GBP|CHF|AUD|dollars|euros|pounds)\b"#)
  private static let labelledNumber = finder(
    #"(?<![\w$€£¥])(?=[\w\-/]*\d[\w\-/]*\d)[A-Za-z0-9][\w\-/]{3,}"#)

  fileprivate static let numberLabel = finder(
    #"(?i)\b(?:accounts?|acct|iban|bic|swift|card|policy|member(?:ship)?|licen[cs]e|passport|sin|ssn|nin|social (?:insurance|security)|health (?:card|number)|tax (?:id|number|file)|customer|client|patient|employee|student|reference|ref|file|case|claim|invoice|order|booking|serial|registration)\b\.?\s*(?:no|nr|num|number|id|#|:)"#
  )
  fileprivate static let nameLabel = finder(
    #"(?i)^(?:(?:your|full|first|last|legal|print(?:ed)?)\s+)*(?:name|tenants?|landlords?|patient|applicant|client|customer|employee|employer|spouse|partner|guarantor|witness|signed(?: by)?|signature|bill(?:ed)? to|ship to|account holder|card ?holder|insured|beneficiary|prepared (?:by|for)|attention|attn|contact|provider|contractor|consultant|buyer|seller|owner|parent|guardian)(?:['’]s name)?(?:\s+(?:of|name)\b.*)?\s*:?$"#
  )

  private static let month =
    #"(?:Jan(?:uary)?|Feb(?:ruary)?|Mar(?:ch)?|Apr(?:il)?|May|June?|July?|Aug(?:ust)?|Sept?(?:ember)?|Oct(?:ober)?|Nov(?:ember)?|Dec(?:ember)?|JANUARY|FEBRUARY|MARCH|APRIL|MAY|JUNE|JULY|AUGUST|SEPTEMBER|OCTOBER|NOVEMBER|DECEMBER|JAN|FEB|MAR|APR|JUN|JUL|AUG|SEPT?|OCT|NOV|DEC|[Jj]anvier|[Ff]évrier|[Mm]ars|[Aa]vril|[Mm]ai|[Jj]uin|[Jj]uillet|[Aa]oût|[Ss]eptembre|[Oo]ctobre|[Nn]ovembre|[Dd]écembre|Januar|Februar|März|Mai|Juni|Juli|Oktober|Dezember|[Ee]nero|[Ff]ebrero|[Mm]arzo|[Aa]bril|[Mm]ayo|[Jj]unio|[Jj]ulio|[Aa]gosto|[Ss]eptiembre|[Oo]ctubre|[Nn]oviembre|[Dd]iciembre)"#
  private static let weekday = #"(?:(?:Mon|Tues?|Wed(?:nes)?|Thu(?:rs)?|Fri|Sat(?:ur)?|Sun)(?:day)?\.?,?\s+)?"#

  private static let dateFinders: [NSRegularExpression?] = {
    let day = #"\d{1,2}(?:st|nd|rd|th)?"#
    return [
      #"\b"# + weekday + day + #"\.?(?:\s*(?:to|and|–|-)\s*"# + day + #")?\s+(?:of\s+|de\s+)?"# + month
        + #"\b\.?,?(?:\s+(?:de\s+)?\d{4}\b)?"#,
      #"\b"# + weekday + month + #"\.?\s+"# + day + #"\b(?:\s*(?:to|–|-)\s*"# + day + #")?(?:,?\s+\d{4}\b)?"#,
      #"\b"# + month + #"\.?,?\s+\d{4}\b"#,
      #"(?<![\d.\-/])\d{4}([\-/.])\d{1,2}\1\d{1,2}(?![\d\-/])"#,
      #"(?<![\d.\-/])\d{1,2}([\-/.])\d{1,2}\1(?:\d{4}|\d{2})(?![\d\-/])"#,
    ].map(finder)
  }()

  private static func dates(in text: String) -> [NSRange] {
    var found: [NSRange] = []
    for finder in dateFinders {
      found += matches(finder, in: text).filter { range in !found.contains { meet($0, range) } }
    }
    return found
  }

  private static let number = #"\d{1,3}(?:[,. ’']\d{3})+(?:[.,]\d{1,2})?|\d+(?:[.,]\d{1,2})?"#
  private static let amountAfterSign = finder(
    #"(?:[-−(]\s?)?(?:(?:US|CA|C|A)?[$€£¥]|\b(?:USD|CAD|EUR|GBP|CHF|AUD))\s?[-−]?(?:"# + number + #")(?![\d])\)?"#)
  private static let amountBeforeSign = finder(
    #"(?<![\d.,])(?:"# + number + #")\s?(?:USD|CAD|EUR|GBP|CHF|AUD|dollars|euros|pounds|€|£)(?![A-Za-z])"#)
  private static let bareAmount = finder(
    #"(?<![\d.,\-/])[-−+(]?(?:\d{1,3}(?:[, ’']\d{3})+|\d+)[.,]\d{2}(?![\d%]|[.,\-/]\d|\s?%)\)?"#)

  /// - Parameter isBare: In a document about money, a number with two places after the point is an amount, such as in the
  ///   columns of a statement.
  private static func amounts(in text: String, isBare: Bool) -> [NSRange] {
    var found = matches(amountAfterSign, in: text)
    for finder in [amountBeforeSign] + (isBare ? [bareAmount] : []) {
      found += matches(finder, in: text).filter { range in !found.contains { meet($0, range) } }
    }
    return found
  }

  private static let phoneDetector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.phoneNumber.rawValue)
  private static let usualPhone = finder(
    #"(?<![\d\-])(?:\+\d{1,3}[ .\-]?)?(?:\(\d{2,4}\) ?|\d{3}[ .\-])\d{3}[ .\-]\d{4}(?![\d\-])"#)
  /// Cards, accounts and identity numbers have parts that the Mac takes for a phone number.
  private static let noPhone = finder(
    #"\d{4}[ \-]\d{4}[ \-]\d{4}|\b\d{3}-\d{2}-\d{4}\b|\b[A-Z]{2}\d{2} [A-Z0-9]{4} (?:\d{4} ?)+\d*"#)

  /// The Mac knows those of every country, and not those that are made up or written in a way of their own.
  private static func phones(in text: String) -> [NSRange] {
    let known = matches(phoneDetector, in: text).filter { (7...15).contains(digits($0, in: text)) }
    let all = known + matches(usualPhone, in: text).filter { range in !known.contains { meet($0, range) } }
    let cards = all.isEmpty ? [] : matches(noPhone, in: text)
    return all.filter { range in !cards.contains { meet($0, range) } }
  }

  private static let longFinders = [
    #"\b[A-Z]{2}\d{2}(?: ?[A-Z0-9]{4}){3,7}(?: ?[A-Z0-9]{1,3})?\b"#,
    #"(?<![\d.,])\d(?:[ \-–]?\d){7,}(?![\d.,]*\d)"#, #"\b\d{3}[ \-]\d{2,3}[ \-]\d{3,4}\b"#,
    #"\b[xX*•]{2,}[ \-]?\d{3,6}\b"#,
  ].map(finder)

  /// Accounts, cards and identity numbers: long, however they are parted, or with letters like an IBAN.
  private static func long(in text: String) -> [NSRange] {
    var found: [NSRange] = []
    for finder in longFinders {
      found += matches(finder, in: text).filter { range in !found.contains { meet($0, range) } }
    }
    return found
  }

  private static let namedNumber = finder(
    #"(?i:\b(?:passport|licen[cs]e|iban|card|policy|account|acct|sin|ssn|nin|social (?:insurance|security)|health card|tax (?:id|file)|member(?:ship)?|case|claim)\b\.?\s*(?:(?:no|nr|num|number|id)\b\.?|#)?\s*:?\s*(?:(?:is|was)\s+)?)((?:[A-Z]{1,3}[ \-]?|[a-z]{1,3}(?=\d))?\d(?:[ \-]?\w*\d){3,})"#
  )

  /// A number that says what it is: *Passport 5550104728*. Without that word it could be a phone number.
  private static func named(in text: String) -> [NSRange] {
    namedNumber?.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { $0.range(at: 1) } ?? []
  }

  private static let street = finder(
    #"\b\d{1,5}[A-Za-z]?,?\s+(?:[A-ZÀ-Ý][\w’'.\-]*\s+){1,4}(?:Street|St|Road|Rd|Lane|Ln|Avenue|Ave|Boulevard|Blvd|Drive|Dr|Court|Ct|Crescent|Cres|Place|Pl|Way|Terrace|Square|Sq|Highway|Hwy|Row|Close|Gardens|Quay|Circle|Trail|Parkway|End)\b\.?(?:\s+(?:North|South|East|West|[NSEW])\b\.?)?(?:,?\s+(?:Apt|Apartment|Unit|Suite|Ste|Flat|Floor|#)\.?\s*[\w\-]+)?"#
  )
  /// The town stands before its postcode.
  private static let postcode = finder(
    #"(?:[A-ZÀ-Ý][\w’'.\-]*,?\s+){0,4}"#
      + #"\b(?:[A-Z]\d[A-Z] ?\d[A-Z]\d|[A-Z]{1,2}\d[A-Z\d]? ?\d[A-Z]{2}|[A-Z]{2} \d{5}(?:-\d{4})?)\b"#)
  private static let addressDetector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.address.rawValue)

  private static func addresses(in text: String) -> [NSRange] {
    var found = matches(addressDetector, in: text).filter { digits($0, in: text) > 0 }
    for finder in [street, postcode] {
      found += matches(finder, in: text).filter { range in !found.contains { meet($0, range) } }
    }
    return found
  }

  // MARK: Names

  /// Everyone who is named in a document, as it is written there.
  private func names(among names: Set<String>, labelled: [String], overAddresses: [String]) async throws -> [Known] {
    var found = names
    for text in labelled + overAddresses {
      let words = text.split(separator: " ")
      let isName =
        (2...4).contains(words.count)
        && words.allSatisfy { $0.first?.isUppercase == true && !$0.contains(where: \.isNumber) }
      if isName { found.insert(text) }
    }
    let all = found.union(known.filter { $0.kind == .name }.map(\.text))
    var names: [Known] = []
    let certain = Set(labelled + known.filter { $0.kind == .name }.map(\.text))
    let ordinary = try await EverydayWords.among(Set(all.flatMap(Self.parts(ofName:))))
    for name in all.sorted(by: { ($0.count, $1) > ($1.count, $0) }) {
      let parts = Self.parts(ofName: name)
      // *Animal Clinic* begins with capitals too.
      guard certain.contains(name) || !parts.allSatisfy(ordinary.contains), parts.count < 5 else { continue }
      names.append(Known(kind: .name, text: parts.joined(separator: " ")))
      guard parts.count > 1 else { continue }
      // The family name by itself is the same person.
      if let last = parts.last, last.count > 3, !ordinary.contains(last) {
        names.append(Known(kind: .name, text: last))
      }
    }
    return names
  }

  private static func parts(ofName name: String) -> [String] {
    name.split(separator: " ").map { $0.trimmingCharacters(in: .punctuationCharacters) }.filter { !$0.isEmpty }
  }

  /// Which words are in the dictionary also when they are written small, so that they alone are nobody's name.
  @MainActor private enum EverydayWords {
    private static var known: [String: Bool] = [:]

    /// The Mac's dictionary is only there for the main thread, which gets some air in between.
    static func among(_ words: Set<String>) async throws -> Set<String> {
      var (found, start): (Set<String>, ContinuousClock.Instant) = ([], .now)
      for word in words {
        if contain(word) { found.insert(word) }
        guard start.duration(to: .now) > .milliseconds(4) else { continue }
        try await Task.sleep(for: .milliseconds(1))
        start = .now
      }
      return found
    }

    private static func contain(_ word: String) -> Bool {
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

  private static let titledName = finder(
    #"\b(?:Mr|Mrs|Ms|Miss|Mx|Dr|Prof|Sir|Dame)\b\.?\s+[A-ZÀ-Ý][\w’'\-]+(?:\s+[A-ZÀ-Ý][\w’'\-]+)?"#)

  /// Everyone who is named in a text, as it is written there.
  private static func names(_ text: String, with tagger: NLTagger) -> [String] {
    names(in: text, with: tagger).map { (text as NSString).substring(with: $0) }
      .filter { !$0.contains(where: \.isNewline) }
  }

  private static func names(in text: String, with tagger: NLTagger) -> [NSRange] {
    // Every name begins with a capital, and looking for one takes a while.
    guard text.contains(where: \.isUppercase) else { return [] }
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
    found += matches(titledName, in: text).filter { range in !found.contains { meet($0, range) } }
    return found
  }

  // MARK: Looking

  /// Also those that aren't 0 to 9, such as a Roman one or a half.
  private static func hasNumber(_ text: String) -> Bool {
    text.unicodeScalars.contains { $0.isASCII ? ("0"..."9").contains($0) : $0.properties.numericType != nil }
  }

  private static func digits(_ range: NSRange, in text: String) -> Int {
    (text as NSString).substring(with: range).count(where: \.isNumber)
  }

  static func finder(_ pattern: String) -> NSRegularExpression? {
    try? NSRegularExpression(pattern: pattern)
  }

  static func matches(_ finder: NSRegularExpression?, in text: String) -> [NSRange] {
    finder?.matches(in: text, range: NSRange(text.startIndex..., in: text)).map(\.range) ?? []
  }
}

/// Ranges that don't overlap, in the order of the text. What comes first stays.
private struct ApartRanges {
  private(set) var all: [(NSRange, PrivateKind)] = []

  mutating func add(_ ranges: [NSRange], _ kind: PrivateKind) {
    for range in ranges where range.length > 0 {
      // The first one that ends after this one begins.
      var (low, high) = (0, all.count)
      while low < high {
        let middle = (low + high) / 2
        if all[middle].0.upperBound <= range.location { low = middle + 1 } else { high = middle }
      }
      if low == all.count || all[low].0.location >= range.upperBound { all.insert((range, kind), at: low) }
    }
  }
}

extension [PageWord] {
  fileprivate func privatePlaces(_ ranges: [(NSRange, PrivateKind)], on page: Page.ID) -> [PrivatePlace] {
    guard !ranges.isEmpty else { return [] }
    // Each range in it has its place, because none is empty.
    return zip(ranges, places(on: page) { _ in ranges.map(\.0) }).map { PrivatePlace(kind: $0.1, place: $1) }
  }
}

/// Finds everything that is known in a text, however it is written there.
///
/// There can be hundreds of names, and looking for each of them in each line takes minutes. So only those are looked for
/// that have their rarest word in the line.
private final class KnownWords: @unchecked Sendable {
  private struct Item {
    let kind: PrivateKind
    let text: String
    let words: Set<String>
  }

  private var items: [Item] = []
  /// The numbers of the items, by their rarest word.
  private var byWord: [String: [Int]] = [:]
  /// Those without a word that could be looked up.
  private var others: [Int] = []
  /// Made when they are first needed. Everything else stays as it is, so several threads can look at once.
  private let finders = OSAllocatedUnfairLock(initialState: [Int: NSRegularExpression]())

  init(_ known: [PrivateKinds.Known]) {
    var seen: Set<String> = []
    // The longest first. Otherwise a family name by itself would take its part of a whole name, and the first name would
    // stay in sight.
    for one in known.sorted(by: { $0.text.count > $1.text.count }) where seen.insert(one.text).inserted {
      items.append(Item(kind: one.kind, text: one.text, words: Self.words(in: one.text) ?? []))
    }
    let counts = items.reduce(into: [String: Int]()) { counts, item in
      for word in item.words { counts[word, default: 0] += 1 }
    }
    for (number, item) in items.enumerated() {
      if let word = item.words.min(by: { (counts[$0] ?? 0, $0) < (counts[$1] ?? 0, $1) }) {
        byWord[word, default: []].append(number)
      } else {
        others.append(number)
      }
    }
  }

  /// The longest first, since the first one wins where two overlap.
  func places(in text: String) -> [(PrivateKind, [NSRange])] {
    guard !items.isEmpty else { return [] }
    var numbers = Array(items.indices)
    if let words = Self.words(in: text) {
      numbers = (others + words.flatMap { byWord[$0] ?? [] }.filter { items[$0].words.isSubset(of: words) }).sorted()
    }
    return numbers.map { (items[$0].kind, PrivateKinds.matches(finder(for: $0), in: text)) }
  }

  private func finder(for number: Int) -> NSRegularExpression? {
    if let finder = finders.withLock({ $0[number] }) { return finder }
    let parts = items[number].text.split(whereSeparator: \.isWhitespace)
      .map { NSRegularExpression.escapedPattern(for: String($0)) }
    let finder = PrivateKinds.finder(
      #"(?i)(?<![\p{L}\p{N}])"# + parts.joined(separator: #"\s+"#) + #"(?![\p{L}\p{N}])"#)
    finders.withLock { $0[number] = finder }
    return finder
  }

  private static let word = PrivateKinds.finder(#"[\p{L}\p{N}]+"#)
  /// A few Greek and other letters become a letter and an accent when case doesn't count, or the other way round.
  private static let oddLetter = PrivateKinds.finder(
    #"[\u0130\u01F0\u0345\u0390\u03B0\u1E96-\u1E99\u1F50-\u1FF7]"#)

  /// Its words so that capitals make no difference. Nil if that can't be said, and then everything has to be tried.
  private static func words(in text: String) -> Set<String>? {
    let isPlain = text.utf8.allSatisfy { $0 < 0x80 }
    guard isPlain || PrivateKinds.matches(oddLetter, in: text).isEmpty else { return nil }
    let letters = text as NSString
    // Both, because ß and SS are the same, and so are the two small sigmas.
    return Set(PrivateKinds.matches(word, in: text).map { letters.substring(with: $0).lowercased().uppercased() })
  }
}

extension [PageWord] {
  /// Turns them so that most lines run from left to right.
  fileprivate var upright: CGAffineTransform {
    var ways = [0, 0, 0, 0]
    for (a, b) in zip(self, dropFirst()) where a.line == b.line {
      let (across, up) = (b.area.midX - a.area.midX, b.area.midY - a.area.midY)
      ways[abs(across) >= abs(up) ? across >= 0 ? 0 : 2 : up >= 0 ? 1 : 3] += 1
    }
    return switch ways.indices.max(by: { (ways[$0], $1) < (ways[$1], $0) }) ?? 0 {
    case 1: CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: 0)
    case 2: CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: 0, ty: 0)
    case 3: CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 0, ty: 0)
    default: .identity
    }
  }

  fileprivate func applying(_ turn: CGAffineTransform) -> [PageWord] {
    map { word in
      var word = word
      word.area = word.area.applying(turn)
      return word
    }
  }
}
