import AppKit
import NaturalLanguage

/// What the Mac knows of a word: whether everybody uses it, whether any language has it, and whether it is somebody.
@MainActor
enum EverydayWords {
  /// Those of the Mac's languages that have a list of their words. The others let pass whatever it is.
  private static let elsewhere = ["da", "de", "es", "fr", "it", "nl", "pl", "pt_BR", "pt_PT", "sv", "tr"]
  private static let english = ["en", "en_GB"]
  private static let tagger = NLTagger(tagSchemes: [.nameType])

  private struct Known {
    var isEveryday: Bool?
    var isUnheard: Bool?
    var isSomebody: Bool?
    var isNew: Bool?
    var isEnglish: Bool?
  }
  private static var known: [String: Known] = [:]

  private static func answer(
    _ word: String, _ question: WritableKeyPath<Known, Bool?>, _ work: (String) -> Bool
  ) -> Bool {
    let word = word.lowercased().replacing("’", with: "'")
    if let answer = known[word]?[keyPath: question] { return answer }
    let answer = work(word)
    if known.count > 5_000 { known = [:] }
    known[word, default: Known()][keyPath: question] = answer
    return answer
  }

  /// Whether everybody uses it, although it has a capital: in English, or in a language that isn't. Which ones somebody has
  /// set for the Mac makes no difference.
  static func has(_ word: String) -> Bool {
    answer(word, \.isEveryday) { word in
      // The Mac says of a word in another script, and of any of two letters, that nothing is wrong with it.
      guard word.count > 2, isLatin(word), !isSomebody(word) else { return false }
      if isIn(english, word) { return true }
      // English knows *Fischer* and *Ferrari* only with a capital, so they are names.
      let large = word.capitalized
      if isIn(english, large) { return false }
      // German gives a capital to every noun. What others know with one as well is a name again.
      return isIn(others, word) || isIn(["de"], large) && !isIn(others, large)
    }
  }
  private static let others = ["es", "fr", "it", "nl", "pt_BR", "pt_PT"]

  /// Whether English has it, so that its capital says something: *paid by Wood*.
  static func isEnglish(_ word: String) -> Bool { answer(word, \.isEnglish) { isIn(english, $0) } }

  /// Whether no language has a small word: *whitlock*, *nellis*.
  static func isUnheard(_ word: String) -> Bool {
    answer(word, \.isUnheard) { $0.count > 3 && isLatin($0) && !isIn(english + elsewhere, $0) }
  }

  /// Whether a small word isn't in the old word list that is on every Mac. It has *depression* and *asthma*, and no medicine
  /// of the last ninety years.
  static func isNew(_ word: String) -> Bool {
    answer(word, \.isNew) { word in
      word.count > 3 && isLatin(word) && old.map { $0.range(of: Data("\n\(word)\n".utf8)) == nil } == true
    }
  }
  private static let old = try? Data(contentsOf: URL(filePath: "/usr/share/dict/words"), options: .alwaysMapped)

  /// The dictionary lets *ellis* and *smith* pass. In a sentence that is always the same nobody is met but somebody.
  static func isSomebody(_ word: String) -> Bool {
    answer(word, \.isSomebody) { word in
      let (before, name) = ("I met ", word.capitalized)
      let text = before + name + " today."
      tagger.string = text
      tagger.setLanguage(.english, range: text.startIndex..<text.endIndex)
      let place = text.index(text.startIndex, offsetBy: before.count)
      let tag = tagger.tag(at: place, unit: .word, scheme: .nameType).0
      return tag == .personalName || tag == .placeName
    }
  }

  private static func isLatin(_ word: String) -> Bool { word.unicodeScalars.allSatisfy { $0.value < 0x250 } }

  private static func isIn(_ languages: [String], _ word: String) -> Bool {
    languages.contains { language in
      NSSpellChecker.shared.checkSpelling(
        of: word, startingAt: 0, language: language, wrap: false, inSpellDocumentWithTag: 0, wordCount: nil
      ).location == NSNotFound
    }
  }
}
