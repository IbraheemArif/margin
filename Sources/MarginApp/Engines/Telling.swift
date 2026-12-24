import AppKit
import MarginCore
import NaturalLanguage

/// What to look for because of what was blacked out: every name, number and address in it, piece by piece.
///
/// Whatever somebody covered is looked for, and only words that everybody uses need company. *Ellis* is in no dictionary
/// and says who it is by itself. *Grace* and *Young* are words of the language, so they count together, in either order.
/// *Tenant* and *Date of birth* stand on every form and are never looked for: `LabelWords` knows them. It goes by the
/// words alone, and never by which pages somebody has looked at.
///
/// If it is wrong, it should be wrong on the side of asking.
@MainActor
enum Telling {
  /// Whether it is somebody's name and nothing else, also *Eric Holder* and *Terry Gross*, whose families are called like
  /// what forms ask for.
  static func isName(_ text: String) -> Bool {
    pieces(of: text, isTyped: false).allSatisfy { piece in
      piece.word.map { word in
        (word.isLarge || EverydayNames.particles.contains(word.plain))
          && !(word.isLabel && EverydayNames.beforePeople.contains(word.small))
      } == true
    } && words(in: text).contains { !$0.parts.isEmpty }
  }

  /// What has to be looked for because of each text. There can be thousands, so the main thread is let go in between.
  static func words(in texts: [Hidden.Text]) async -> [Hidden.Text: [Hidden.Word]] {
    var all: [Hidden.Text: [Hidden.Word]] = [:]
    var begun = ContinuousClock.now
    for text in texts {
      all[text] = words(in: text.text, isTyped: text.isTyped)
      guard begun.duration(to: .now) > .milliseconds(4) else { continue }
      await Task.yield()
      begun = .now
    }
    return all
  }

  /// The same at once, for a few.
  static func wordsNow(in texts: [Hidden.Text]) -> [Hidden.Text: [Hidden.Word]] {
    Dictionary(texts.map { ($0, words(in: $0.text, isTyped: $0.isTyped)) }, uniquingKeysWith: { first, _ in first })
  }

  /// - Parameter isTyped: Somebody wrote it here, where nobody minds capitals.
  static func words(in text: String, isTyped: Bool = false) -> [Hidden.Word] {
    // Each cell of a table is a text of its own.
    let cells = text.split(separator: "\t").map { pieces(of: String($0), isTyped: isTyped) }
    let isOnly = cells.reduce(0) { $0 + $1.count } == 1
    return cells.flatMap { cell -> [Hidden.Word] in
      let whole = SaidDate.places(in: cell.map { String($0.raw) }) + wideNames(in: cell)
      var rest = cell
      for (range, _) in whole.sorted(by: { $0.range.lowerBound > $1.range.lowerBound }) {
        rest.replaceSubrange(range, with: [Piece(raw: "")])
      }
      return whole.map(\.word) + addresses(in: rest) + numbers(in: rest, isOnly: isOnly)
        + names(in: rest, isOnly: isOnly)
    }
  }

  // MARK: Pieces

  private struct Piece {
    /// Without what stands around it.
    let raw: Substring
    /// Nil for what has a digit in it, for an address, and for a sign that parts two people.
    var word: Word?
  }

  private struct Word {
    let plain: String
    let small: String
    /// Written as names are.
    let isLarge: Bool
    /// The dictionary has it written small as well.
    let isEveryday: Bool

    var isLabel: Bool { LabelWords.certain.contains(small) }
    /// Used in labels, and also what somebody can be called: *Bill*, *Page*, *Grant*.
    var mayBeLabel: Bool { isLabel || LabelWords.either.contains(small) }
    /// Nobody else is called that, so it says who it is by itself.
    var isRare: Bool { !isEveryday && !mayBeLabel && plain.count > 2 && !isShortCapitals }
    var isGivenName: Bool { EverydayNames.given.contains(small) }
    var isTitle: Bool { EverydayNames.titles.contains(small) }
    /// By itself a word that everybody uses is only looked for if nothing else was covered, or if it is a first name.
    func mayBeAlone(after before: Word?, isOnly: Bool) -> Bool {
      guard plain.count > 1 else { return false }
      if !mayBeLabel { return isOnly || isGivenName }
      // *Paid by Grace*, but not *paid by April*.
      return isGivenName && !EverydayNames.months.contains(small)
        && (isOnly || before.map { EverydayNames.beforePeople.contains($0.small) } == true)
    }
    var mayBeInName: Bool { isLarge && !isLabel && !isTitle && !LabelWords.joining.contains(small) }
    /// *CEO*, *NHS*, *AB* before a number.
    var isShortCapitals: Bool { plain.count < 4 && plain.allSatisfy(\.isUppercase) }
  }

  private static func pieces(of text: String, isTyped: Bool) -> [Piece] {
    // *Eller-* at the end of a line goes on in the next one, and without it says nothing.
    let text = text.replacing(/(\p{L})[-\u{AD}\u{2010}\u{2011}]\s+(?=\p{Ll})/) { $0.1 }
      .replacing(/\S+\p{L}[-\u{AD}\u{2010}\u{2011}]$/, with: "")
    return text.split(whereSeparator: \.isWhitespace).flatMap { raw -> [Piece] in
      // *Grace / Mark* and *Grace & Mark* are two people.
      if raw.allSatisfy({ "/&+•·|".contains($0) }) { return [Piece(raw: raw)] }
      let isLarge = isTyped || raw.first(where: \.isLetter)?.isLowercase == false
      let raw = raw.trimmed
      if Hidden.isAddress(raw) || raw.contains(where: \.isNumber) { return [Piece(raw: raw)] }
      let sides = raw.split(separator: "/").map { side in
        // *Smith-Jones*
        side.split { !$0.isLetter && !"'’ʼʻ".contains($0) }.map { part in
          var part = part
          for ending in ["'s", "’s", "'S", "’S"] where part.hasSuffix(ending) { part.removeLast(ending.count) }
          let plain = String(part)
          let small = plain.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
          return Piece(
            raw: part, word: Word(plain: plain, small: small, isLarge: isLarge, isEveryday: isEveryday(plain)))
        }
      }
      return Array(sides.joined(separator: [Piece(raw: "/")]))
    }
  }

  // MARK: Addresses and numbers

  private static func addresses(in pieces: [Piece]) -> [Hidden.Word] {
    pieces.filter { Hidden.isAddress($0.raw) }.map { Hidden.Word(String($0.raw)) }
  }

  /// The longest rows of pieces with digits, from four digits on. *AB 123 456* is called with its letters.
  private static func numbers(in pieces: [Piece], isOnly: Bool) -> [Hidden.Word] {
    runs(in: pieces) { $0.raw.contains(where: \.isNumber) && !Hidden.isAddress($0.raw) }.compactMap { run in
      let number = pieces[run].map(\.raw).joined(separator: " ")
      guard number.count(where: \.isNumber) > 3, isOnly || !isYearOrTime(number) else { return nil }
      let before = run.lowerBound > 0 ? pieces[run.lowerBound - 1].word : nil
      let letters = before.flatMap { $0.isShortCapitals && !$0.isLabel ? $0.plain + " " : nil } ?? ""
      return Hidden.Word(letters + number, ways: [number])
    }
  }

  /// They stand on every other page.
  private static func isYearOrTime(_ number: String) -> Bool {
    number.wholeMatch(of: /(19|20)\d\d|\d{1,2}[:.]\d\d/) != nil
  }

  // MARK: Names

  /// *N O R A  E L L I S*, as at the top of a letter.
  private static func wideNames(in pieces: [Piece]) -> [(range: Range<Int>, word: Hidden.Word)] {
    runs(in: pieces) { $0.word?.plain.count == 1 && $0.word?.isLarge == true }.filter { $0.count > 3 }.map { run in
      (run, Hidden.Word(pieces[run].map(\.raw).joined(separator: " ")))
    }
  }

  /// Words with capitals that stand together, without labels and what joins the words of a sentence.
  private static func names(in pieces: [Piece], isOnly: Bool) -> [Hidden.Word] {
    var runs = runs(in: pieces) { $0.word?.mayBeInName == true }
    // *Maria de la Cruz* is one.
    for index in runs.indices.dropFirst().reversed() {
      let between = pieces[runs[index - 1].upperBound..<runs[index].lowerBound]
      guard between.allSatisfy({ $0.word.map { EverydayNames.particles.contains($0.plain) } == true }) else { continue }
      runs[index - 1] = runs[index - 1].lowerBound..<runs.remove(at: index).upperBound
    }
    return runs.compactMap { run in
      let words = pieces[run].compactMap(\.word)
      let before = run.lowerBound > 0 ? pieces[run.lowerBound - 1].word : nil
      let parts = words.enumerated().map { index, word in
        let isAfterTitle = index == 0 && before?.isTitle == true
        let isOne = words.count == 1 && word.mayBeAlone(after: before, isOnly: isOnly)
        if !word.isLarge { return Hidden.Word.Part(word.plain, .between) }
        return Hidden.Word.Part(word.plain, isAfterTitle || isOne || word.isRare ? .alone : .paired)
      }
      // *Card Holder* is a label of two words that can also be names, and *U.S.* is nobody.
      let isPair = words.count > 1 && words.contains { $0.plain.count > 1 && (!$0.mayBeLabel || $0.isGivenName) }
      guard isPair || parts.contains(where: { $0.kind == .alone }) else { return nil }
      // As it was written, with its comma and its points.
      let (first, last) = (pieces[run.lowerBound].raw, pieces[run.upperBound - 1].raw)
      return Hidden.Word(name: String(first.base[first.startIndex..<last.endIndex]), parts)
    }
  }

  private static func runs(in pieces: [Piece], where isIn: (Piece) -> Bool) -> [Range<Int>] {
    var runs: [Range<Int>] = []
    for index in pieces.indices where isIn(pieces[index]) {
      if let last = runs.last, last.upperBound == index {
        runs[runs.count - 1] = last.lowerBound..<index + 1
      } else {
        runs.append(index..<index + 1)
      }
    }
    return runs
  }

  // MARK: The dictionary

  private static var known: [String: Bool] = [:]
  private static let tagger = NLTagger(tagSchemes: [.nameType])

  /// Whether everybody uses a word. Only an English dictionary is asked: *Boulanger* is a word on a Mac that speaks French,
  /// and must be somebody there as well.
  static func isEveryday(_ word: String) -> Bool {
    let word = word.lowercased().replacing("’", with: "'")
    if let known = known[word] { return known }
    // The Mac says of a word in another script, and of any of two letters, that nothing is wrong with it.
    let isEveryday =
      word.count > 2 && word.unicodeScalars.allSatisfy { $0.value < 0x250 } && isInDictionary(word) && !isSomebody(word)
    if known.count > 5_000 { known = [:] }
    known[word] = isEveryday
    return isEveryday
  }

  private static func isInDictionary(_ word: String) -> Bool {
    ["en", "en_GB"].contains { language in
      NSSpellChecker.shared.checkSpelling(
        of: word, startingAt: 0, language: language, wrap: false, inSpellDocumentWithTag: 0, wordCount: nil
      ).location == NSNotFound
    }
  }

  /// It lets *ellis* and *smith* pass. In a sentence that is always the same nobody is met but somebody.
  private static func isSomebody(_ word: String) -> Bool {
    let (before, name) = ("I met ", word.capitalized)
    let text = before + name + " today."
    tagger.string = text
    tagger.setLanguage(.english, range: text.startIndex..<text.endIndex)
    let tag = tagger.tag(at: text.index(text.startIndex, offsetBy: before.count), unit: .word, scheme: .nameType).0
    return tag == .personalName || tag == .placeName
  }
}

extension Substring {
  /// Without what stands around it.
  fileprivate var trimmed: Substring {
    func says(_ letter: Character) -> Bool { letter.isLetter || letter.isNumber }
    guard let first = firstIndex(where: says), let last = lastIndex(where: says) else { return "" }
    return self[first...last]
  }
}
