import AppKit
import MarginCore

/// What gives something away by itself, out of words that were blacked out.
@MainActor
enum Telling {
  /// Words of a language and nothing else, such as *Address* or *Date of birth*. They are printed on every other page,
  /// and nobody wants to cover them everywhere. A name or a number is never among them.
  static func isOrdinary(_ text: String) -> Bool {
    guard !text.contains(where: \.isNumber) else { return false }
    let words = text.split { !$0.isLetter }.map(String.init)
    return words.allSatisfy(isOrdinary(word:))
  }

  /// The parts of it to look for elsewhere: all of it, long numbers, and names in the middle of other words.
  ///
  /// - Parameter isName: Whether a word of the language is a name in this document.
  static func parts(of text: String, isName: (String) -> Bool = { _ in false }) -> [String] {
    guard !isOrdinary(text) || isName(text) else { return [] }
    var parts = LastLook.heldWords(in: [text])
    var name: [String] = []
    func end() {
      let whole = name.joined(separator: " ")
      name = []
      if whole.filter(\.isLetter).count >= 4, whole != text, !parts.contains(whole) { parts.append(whole) }
    }
    for word in text.split(whereSeparator: \.isWhitespace).map(String.init) {
      let plain = word.trimmingCharacters(in: .punctuationCharacters)
      let isName = plain.first?.isUppercase == true && plain.count > 1 && !plain.contains(where: \.isNumber)
      // *Olive Penn*: one of the two is no word of the language, and they stand together.
      if isName { name.append(plain) } else { end() }
      if word.last.map({ ",;:.".contains($0) }) == true { end() }
    }
    end()
    return parts.filter { !isOrdinary($0) || isName($0) }
  }

  private static var known: [String: Bool] = [:]

  private static func isOrdinary(word: String) -> Bool {
    let word = word.lowercased()
    if word.count < 3 { return true }
    if let known = known[word] { return known }
    let checker = NSSpellChecker.shared
    let languages = ["en"] + Locale.preferredLanguages.prefix(3).map { String($0.prefix(2)) }
    let isOrdinary = Set(languages).contains { language in
      checker.checkSpelling(
        of: word, startingAt: 0, language: language, wrap: false, inSpellDocumentWithTag: 0, wordCount: nil
      ).location == NSNotFound
    }
    if known.count > 5_000 { known = [:] }
    known[word] = isOrdinary
    return isOrdinary
  }
}
