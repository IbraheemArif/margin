import CoreGraphics
import Foundation
import MarginCore
import NaturalLanguage

/// The language that a page is printed in, for writing a date on it the way whoever gets it does.
///
/// It is worked out on this Mac. A date in the wrong language only looks odd, but one with the day in the place of the
/// month is wrong. So it has to be certain which language it is, and how dates are written where it is spoken. In every
/// other case the date is written the way of this Mac.
enum PaperLanguage {
  private static let leastWords = 40
  private static let leastCertain = 0.97

  /// Where dates are written the way of a language, such as `de_DE`. Nil if that isn't certain, or if it is the language
  /// of this Mac, which knows better how its person writes a date.
  static func of(_ words: [PageWord], on page: Page, mac: Locale = .current) -> String? {
    let printed = words.filter { !$0.isTyped && !$0.isInField && $0.text.contains(where: \.isLetter) }.map(\.text)
    guard printed.count >= leastWords else { return nil }
    let words = Array(printed.prefix(1_500))
    let likely = likely(words[...])
    guard let likely, likely.value >= leastCertain, likely.key.rawValue != mac.language.languageCode?.identifier else {
      return nil
    }
    // A form in two languages has each of them by itself somewhere.
    let parts = stride(from: 0, to: words.count, by: 25).map { words[$0..<min($0 + 25, words.count)] }
    let isMixed = parts.contains { part in
      part.count >= 12 && Self.likely(part).map { $0.key != likely.key && $0.value > 0.9 } == true
    }
    guard !isMixed else { return nil }
    let side = (min(page.size.width, page.size.height), max(page.size.width, page.size.height))
    let isAmericanPaper = abs(side.0 - 612) < 4 && side.1 > 780
    if likely.key == .english { return english(printed, isAmericanPaper: isAmericanPaper) }
    // French is written in Canada and Spanish all over America, on other paper and with dates in another order.
    if likely.key == .french || likely.key == .spanish, isAmericanPaper { return nil }
    return places[likely.key]
  }

  private static func likely(_ words: ArraySlice<String>) -> (key: NLLanguage, value: Double)? {
    let recognizer = NLLanguageRecognizer()
    recognizer.processString(words.joined(separator: " "))
    return recognizer.languageHypotheses(withMaximum: 1).first
  }

  /// The day comes first in all of these but the last one, wherever they are spoken.
  private static let places: [NLLanguage: String] = [
    .german: "de_DE", .french: "fr_FR", .spanish: "es_ES", .italian: "it_IT", .dutch: "nl_NL", .portuguese: "pt_PT",
    .polish: "pl_PL", .danish: "da_DK", .norwegian: "nb_NO", .finnish: "fi_FI", .czech: "cs_CZ", .swedish: "sv_SE",
  ]

  /// Americans begin with the month and everybody else with the day. Only a word that is used in one of the two places, on
  /// the paper that is used there, says which it is.
  private static func english(_ words: [String], isAmericanPaper: Bool) -> String? {
    let all = Set(words.map { $0.lowercased().filter(\.isLetter) })
    let isAmerican = !all.isDisjoint(with: ["zip", "ssn", "irs", "usps"])
    let isBritish = !all.isDisjoint(with: ["postcode", "govuk", "hmrc", "nhs", "ltd"])
    guard isAmerican != isBritish, isAmerican == isAmericanPaper else { return nil }
    return isAmerican ? "en_US" : "en_GB"
  }
}
