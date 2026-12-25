import Foundation

/// What is known of single words on one page: whether everybody uses them, whether they are what somebody is called, and
/// in which language they stand.
final class WordSense {
  enum Language: CaseIterable { case english, german, french, spanish, italian, dutch, portuguese, other }

  let language: Language
  /// Whether the English dictionary has something to say here. A word of another language is unknown to it too.
  let isEnglish: Bool
  /// German gives a capital to every noun, so that one says nothing.
  var hasLargeNouns: Bool { language == .german }

  // Only one thread looks at a page.
  private var common: [String: Bool] = [:]

  init(_ tokens: [Token]) {
    var counts: [Language: Int] = [:]
    for token in tokens where !token.isLoud && token.plain.count < 6 {
      for (language, words) in Self.usual where words.contains(token.small) { counts[language, default: 0] += 1 }
    }
    // Two languages share some of their small words, so it is the one with the most of them. One by itself says nothing.
    let best = Language.allCases.max { (counts[$0] ?? 0) < (counts[$1] ?? 0) } ?? .other
    language = counts[best] ?? 0 > 1 ? best : .other
    // A form has no sentences. Then it is in English if English has most of its words.
    let long = tokens.filter { $0.hasLetter && !$0.hasDigit && $0.plain.count > 3 }.prefix(120)
    let known = long.count { OldWords.words.hasCommon($0.small) || LabelWords.english.contains($0.small) }
    isEnglish = language == .english || language == .other && known * 2 >= long.count
  }

  /// The words of which every sentence is made, in the languages that are told apart.
  private static let usual: [Language: Set<String>] = [
    .english: WordKinds.words(
      "the and of to in is for that with this are by you your we our be it from at or if on was has"),
    .german: WordKinds.words(
      "der die das und ist mit von den dem ein eine auf im zu sie wir ich fur des zum zur bei wie aus am nicht"),
    .french: WordKinds.words(
      "le les des et est une dans pour par sur que qui vous nous du au aux ce ne pas ou avec il votre"),
    .spanish: WordKinds.words("el los las y es una en por para que con del al se su no lo como un esta de la"),
    .italian: WordKinds.words("il lo gli e un una di del della per che con non si alla dal sul e sono la le"),
    .dutch: WordKinds.words("de het een en van is op te dat met voor niet uw wij u om aan bij naar heeft"),
    .portuguese: WordKinds.words("o os as e um uma do da dos das em por para que com nao ao na no se"),
  ]

  func firstName(_ token: Token) -> FirstNames.Kind? { FirstNames.kind(of: token) }

  /// English writes it with a capital and has it in its dictionary all the same: *Italian*, *California*, *Priscilla*.
  func isProper(_ token: Token) -> Bool {
    !OldWords.words.entry(token.small).isSmall && OldWords.words.entry(token.small).isLarge
  }

  /// Everybody uses it, in English or on forms.
  func isCommon(_ token: Token) -> Bool {
    if let known = common[token.small] { return known }
    let isCommon =
      LabelWords.certain.contains(token.small) || LabelWords.either.contains(token.small)
      || LabelWords.joining.contains(token.small) || WordKinds.companies.contains(token.small)
      || WordKinds.places.contains(token.small) || OldWords.words.hasCommon(token.small)
      || token.small.contains("-")
        && token.small.split(separator: "-").allSatisfy { OldWords.words.hasCommon(String($0)) }
    common[token.small] = isCommon
    return isCommon
  }

  /// Without a vowel it is short for something: *HTN*, *Ltd*. *Ng* is a name all the same.
  func canBeSaid(_ token: Token) -> Bool {
    token.plain.count < 3 || token.small.contains { "aeiouy".contains($0) || !$0.isASCII }
  }

  /// *EpiPen*, *PayPal*: a capital in the middle is written by those who sell something. *McKay* and *DeShawn* are people.
  private func isGoods(_ token: Token) -> Bool {
    let letters = token.plain
    guard letters.contains(where: \.isLowercase), !letters.contains(where: { "-'’".contains($0) }),
      let capital = letters.indices.dropFirst().first(where: { letters[$0].isUppercase })
    else { return false }
    return !Self.beginnings.contains(letters[..<capital].lowercased())
  }
  private static let beginnings = WordKinds.words("mc mac de la le da di du del van von fitz st jo el al ben bar ap")

  /// No dictionary has it, and it isn't what many are called.
  func isUnknown(_ token: Token) -> Bool {
    token.plain.count > 2 && !isGoods(token) && !WordKinds.suffixes.contains(token.small) && canBeSaid(token)
      && token.hasLetter && !token.hasDigit
      && firstName(token) == nil && !isCommon(token)
  }

  /// It can be a part of somebody's name.
  func isName(_ token: Token) -> Bool { firstName(token) != nil || isUnknown(token) }

  /// It stands on forms, says when, or joins a sentence, and hardly anybody is called that.
  func isLabel(_ token: Token) -> Bool {
    // *I. P. Miller*
    if token.isInitial, token.back == "." { return false }
    return LabelWords.certain.contains(token.small) || LabelWords.joining.contains(token.small)
      || WordKinds.days.contains(token.small) || Self.usual[language]?.contains(token.small) == true
      || Self.usual[.english]?.contains(token.small) == true
      || WordKinds.months.contains(token.small) && FirstNames.kind(of: token) == nil
      || WordKinds.greetings.contains(token.small) || WordKinds.beforeTo.contains(token.small)
      || WordKinds.owners.contains(token.small) && token.plain.allSatisfy(\.isASCII)
  }
}
