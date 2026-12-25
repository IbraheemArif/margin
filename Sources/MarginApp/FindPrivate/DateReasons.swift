import Foundation
import MarginUI

/// Dates and amounts, and which of the dates is somebody's birthday.
enum DateReasons {
  private static let month =
    #"(?:Jan(?:uary)?|Feb(?:ruary)?|Mar(?:ch)?|Apr(?:il)?|May|June?|July?|Aug(?:ust)?|Sept?(?:ember)?|Oct(?:ober)?|Nov(?:ember)?|Dec(?:ember)?|JANUARY|FEBRUARY|MARCH|APRIL|MAY|JUNE|JULY|AUGUST|SEPTEMBER|OCTOBER|NOVEMBER|DECEMBER|JAN|FEB|MAR|APR|JUN|JUL|AUG|SEPT?|OCT|NOV|DEC|[Jj]anvier|[Ff]évrier|[Mm]ars|[Aa]vril|[Mm]ai|[Jj]uin|[Jj]uillet|[Aa]oût|[Ss]eptembre|[Oo]ctobre|[Nn]ovembre|[Dd]écembre|Januar|Jänner|Februar|März|Mai|Juni|Juli|Oktober|Dezember|[Ee]nero|[Ff]ebrero|[Mm]arzo|[Aa]bril|[Mm]ayo|[Jj]unio|[Jj]ulio|[Aa]gosto|[Ss]eptiembre|[Oo]ctubre|[Nn]oviembre|[Dd]iciembre|[Gg]ennaio|[Ff]ebbraio|[Aa]prile|[Mm]aggio|[Gg]iugno|[Ll]uglio|[Ss]ettembre|[Oo]ttobre|[Dd]icembre|[Jj]aneiro|[Ff]evereiro|[Mm]arço|[Jj]unho|[Jj]ulho|[Ss]etembro|[Oo]utubro|[Nn]ovembro|[Dd]ezembro|januari|februari|maart|mei|augustus)"#
  private static let weekday = #"(?:(?:Mon|Tues?|Wed(?:nes)?|Thu(?:rs)?|Fri|Sat(?:ur)?|Sun)(?:day)?\.?,?\s+)?"#
  private static let ordinal =
    #"(?i:first|second|third|fourth|fifth|sixth|seventh|eighth|ninth|tenth|eleventh|twelfth|thirteenth|fourteenth|fifteenth|sixteenth|seventeenth|eighteenth|nineteenth|twentieth|thirtieth|(?:twenty|thirty)[\- ](?:first|second|third|fourth|fifth|sixth|seventh|eighth|ninth))"#

  private static let dates: [Finder] = {
    let day = #"\d{1,2}(?:st|nd|rd|th|er|º)?"#
    return [
      #"\b"# + weekday + day + #"\.?(?:\s*(?:to|and|–|-)\s*"# + day + #")?\s+(?:of\s+|de\s+)?"# + month
        + #"\b\.?,?(?:\s+(?:de\s+)?\d{4}\b)?"#,
      #"\b"# + weekday + month + #"\.?\s+"# + day + #"\b(?:\s*(?:to|–|-)\s*"# + day + #")?(?:,?\s+\d{4}\b)?"#,
      #"\b(?:the\s+)?"# + ordinal + #"\s+(?:(?:day\s+)?of\s+)?"# + month + #"\b(?:,?\s+\d{4}\b)?"#,
      #"\b"# + month + #"\.?,?\s+\d{4}\b"#,
      #"\b\d{1,2}[\- ]"# + month + #"[\- ]\d{2,4}\b"#,
      // *14AUG*, *02AUG26*, and the time behind it.
      #"\b\d{1,2}(?i:JAN|FEB|MAR|APR|MAY|JUN|JUL|AUG|SEP|OCT|NOV|DEC)(?:\d{4}|\d{2})?\b(?:\s[0-2]\d[0-5]\d\b)?"#,
      #"(?<![\w.\-/])(?:19|20)\d{2}([\-/.])(?:0?[1-9]|1[0-2])\1(?:0?[1-9]|[12]\d|3[01])(?![\d\-/])"#,
      #"(?<![\w.\-/])(?:0?[1-9]|[12]\d|3[01])([\-/.])(?:0?[1-9]|1[0-2])\1(?:\d{4}|\d{2})(?![\d\-/])"#,
      #"(?<![\w.\-/])(?:0?[1-9]|1[0-2])([\-/.])(?:0?[1-9]|[12]\d|3[01])\1(?:\d{4}|\d{2})(?![\d\-/])"#,
    ].map(Finder.init)
  }()

  /// Where dates stand among the words of a passage, each with its day.
  static func dates(in line: SaidLine) -> [Range<Int>] {
    var found: [NSRange] = []
    for finder in dates {
      found += finder.ranges(in: line.text).filter { range in
        !found.contains { NSIntersectionRange($0, range).length > 0 }
      }
    }
    return found.compactMap { line.tokens(of: $0) }.sorted { $0.lowerBound < $1.lowerBound }
  }

  /// *b. 1874*, *born in 1902*, *geb. 1911*: the year says it alone.
  private static let birthYear = Finder(
    #"(?<![\w.])(?:b\.|\(\*|[Bb]orn(?: in)?|geb\.|n[ée]e? en|nacid[oa] en|nat[oa] nel) ?(?:1[789]|20)\d{2}(?![\w\-/])"#)

  /// The years in which somebody was born.
  static func birthYears(in line: SaidLine) -> [Range<Int>] {
    birthYear.ranges(in: line.text).compactMap { line.tokens(of: $0) }.map { $0.upperBound - 1..<$0.upperBound }
  }

  /// *b.* and the sign of a genealogist, before a date.
  static func isBorn(_ index: Int, in text: PageText) -> Bool {
    guard index + 1 < text.tokens.count,
      text.tokens[index + 1].hasDigit || WordKinds.months.contains(text.tokens[index + 1].small)
    else { return false }
    let token = text.tokens[index]
    return ["b.", "*", "(b.", "(*"].contains(token.text) || ["born", "geb"].contains(token.small)
  }

  /// How far before a date the word can stand that says that somebody was born then: *née Meunier le …*
  private static let reach = 5

  private static let limits = WordKinds.words(
    "before after until since prior by than vor nach bis seit avant apres jusqu'au depuis antes despues hasta desde prima dopo entro voor na sinds"
  )

  static func birthReason(for date: Range<Int>, _ labels: LabelsOnPage, page: Int) -> Reason? {
    if date.lowerBound > 0, isBorn(date.lowerBound - 1, in: labels.text) {
      return Reason(.birthWord, .birth, .certain, page: page)
    }
    // *If you were born before January 2, 1961* is what a law says, and nobody's birthday.
    let near = labels.text.tokens[
      max(date.lowerBound - 2, labels.text.passage(of: date.lowerBound).lowerBound)..<date.lowerBound]
    if near.contains(where: { limits.contains($0.small) }) { return nil }
    let asked = labels.asking(at: date.lowerBound, reach: reach)
    return asked.contains { $0.answer == .kind(.birth) } ? Reason(.birthWord, .birth, .certain, page: page) : nil
  }

  // MARK: Amounts

  private static let sign =
    #"(?:(?:US|CA|C|A)?[$€£¥]|\b(?:USD|CAD|EUR|GBP|CHF|AUD|INR|JPY|CNY|SEK|NOK|DKK|PLN|TRY|BRL|MXN|ZAR|AED|Rs\.?|RS\.?|R\$|kr|₹|₺))"#
  private static let after =
    #"(?:USD|CAD|EUR|GBP|CHF|AUD|INR|JPY|CNY|SEK|NOK|DKK|PLN|TRY|TL|BRL|MXN|ZAR|AED|kr|zł|Kč|Ft|lei|dollars|euros|pounds|€|£|₺|₹)(?![A-Za-z])"#
  // A page can be full of small groups. Without an end to them it would be gone through once for each.
  private static let number = #"\d{1,3}(?:,\d{2})*(?:[,. ’']\d{3}){1,5}(?:[.,]\d{1,2})?|\d+(?:[.,]\d{1,2})?"#
  private static let amounts = [
    Finder(#"(?:[-−(]\s?)?"# + sign + #"\s?[-−]?(?:"# + number + #")(?![\d])\)?"#),
    Finder(#"(?<![\d.,])(?:"# + number + #")\s?"# + after),
  ]
  private static let bareAmount = Finder(
    #"(?<![\d.,\-/])[-−+(]?(?:\d{1,3}(?:[, ’']\d{3}){1,5}|\d+)[.,]\d{2}(?![\d%]|[.,\-/]\d|\s?%)\)?"#)
  private static let currency = Finder(#"[$€£¥]|\b(?:USD|CAD|EUR|GBP|CHF|AUD|dollars|euros|pounds)\b"#)

  /// Many statements never name a currency, and only have these over their columns.
  private static let columns = Finder(
    #"(?i)\b(?:amount|balance|debit|credit|betrag|saldo|montant|solde|importe|bedrag|importo)\b"#)

  static func isAboutMoney(_ text: String) -> Bool { currency.isIn(text) || columns.isIn(text) }

  /// Where amounts stand. A bare one is a number with two places after the point, such as in the columns of a statement.
  static func amounts(in line: SaidLine) -> [(tokens: Range<Int>, isBare: Bool)] {
    var found: [(range: NSRange, isBare: Bool)] = []
    for (finder, isBare) in amounts.map({ ($0, false) }) + [(bareAmount, true)] {
      found += finder.ranges(in: line.text).filter { range in
        !found.contains { NSIntersectionRange($0.range, range).length > 0 }
      }.map { ($0, isBare) }
    }
    return found.compactMap { found in line.tokens(of: found.range).map { ($0, found.isBare) } }
  }
}
