import AppKit
import MarginCore

/// What gives something away by itself, out of words that were blacked out.
///
/// *Address* and *Date of birth* are printed on every other page, and nobody wants to cover them everywhere. *Grace Young*
/// is two words of the language as well, and somebody's name. A dictionary can't tell them apart, so two things decide:
/// how words are written, and whether documents are known to use them for what stands beside a blank or over a part of
/// them (`LabelWords`). It goes by the words alone, and never by which pages somebody has looked at.
///
/// If it is wrong, it should be wrong on the side of asking.
@MainActor
enum Telling {
  /// Whether it is somebody's name and nothing else.
  static func isName(_ text: String) -> Bool { words(in: text).first?.kind == .name }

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

  /// The text itself, and each name in it that is written with something else: *Mark Wood* in *Tenant: Mark Wood’s*.
  ///
  /// - Parameter isTyped: Somebody wrote it here, where nobody minds capitals.
  static func words(in text: String, isTyped: Bool = false) -> [Hidden.Word] {
    let tokens = tokens(of: text, isTyped: isTyped)
    let names = names(among: tokens)
    let isName = names.contains(tokens.indices)
    let tells = !names.isEmpty || tokens.contains { $0.hasNumber || !$0.isEveryday && !$0.isLabel && !$0.joins }
    let whole = Hidden.Word(text, isName ? .name : tells ? .telling : .ordinary)
    // With the comma of *Young, Grace*, and without one that follows.
    let written = names.flatMap { name -> [String] in
      let (start, last) = (tokens[name].dropLast().map(\.written), tokens[name.upperBound - 1])
      return [last.plain, last.singular].compactMap(\.self).map { (start + [$0]).joined(separator: " ") }
    }
    let own = text.filter(\.isLetter)
    // The other order of a whole name can't be anything else: *Young, Grace* is Grace Young.
    let turned = names.flatMap { name in
      self.turned(tokens[name]).map { other in
        let called = (tokens[name].dropLast().map(\.written) + [tokens[name.upperBound - 1].plain]).joined(
          separator: " ")
        return Hidden.Word(other, .name, turnedFrom: called.filter(\.isLetter) == own ? text : called)
      }
    }
    return [whole] + written.filter { $0.filter(\.isLetter) != own || !isName }.map { Hidden.Word($0, .name) } + turned
  }

  /// A name of two or three words the other way round, with or without a comma between what somebody is called and the
  /// family. *De la* goes with the family.
  private static func turned(_ name: ArraySlice<Token>) -> [String] {
    let count = name.count { !$0.isParticle }
    guard (2...3).contains(count), !name.contains(where: { $0.isTitle || $0.isSuffix || $0.hasNumber }),
      // *Page, G.* would be *G Page*, and *Page G* is a place in a book.
      !name.contains(where: \.isInitial) || !name.contains(where: \.mayBeLabel)
    else { return [] }
    func said(_ tokens: some Sequence<Token>) -> String { tokens.map(\.plain).joined(separator: " ") }
    if let comma = name.firstIndex(where: { $0.after == .comma }), comma < name.endIndex - 1 {
      return [said(name[(comma + 1)...]) + " " + said(name[...comma])]
    }
    var family = name.endIndex - 1
    while family - 1 > name.startIndex, name[family - 1].isParticle { family -= 1 }
    let turned = said(name[family...]) + ", " + said(name[..<family])
    // Of three words without a comma nobody knows whether the family is the first or the last.
    return count == 3 ? [turned, said(name.dropFirst()) + " " + said(name.prefix(1))] : [turned]
  }

  // MARK: Words one by one

  private struct Token {
    /// Without what stands around it.
    let plain: String
    let small: String
    let hasNumber: Bool
    let isEveryday: Bool
    /// Written as names are.
    let isLarge: Bool
    /// What parts it from the word after it.
    var after: Sign
    /// A label and nothing else, where it stands.
    var isLabel: Bool
    /// Without the *s* of *Woods’*, which may be a part of the name or not.
    let singular: String?

    enum Sign {
      case nothing, comma
      /// A slash, a bracket, a full stop: something else begins there, as *and* begins another name.
      case hard
      /// The same, and what stands before it is a label more often than not.
      case colon
    }

    /// With the comma of *Young, Grace*, which is how it is looked for.
    var written: String { after == .comma ? plain + "," : plain }
    /// Used in labels, and also what somebody can be called: *Bill*, *Page*, *Grant*.
    var mayBeLabel: Bool { isLabel || LabelWords.either.contains(small) }
    var isGivenName: Bool { EverydayNames.given.contains(small) }
    var isParticle: Bool { !isLarge && EverydayNames.particles.contains(small) }
    var isTitle: Bool { EverydayNames.titles.contains(small) }
    /// *MD* and *Jr.* follow a name, as a title goes before it.
    var isSuffix: Bool { isLarge && EverydayNames.suffixes.contains(small) }
    var joins: Bool { LabelWords.joining.contains(small) }
    /// Written large in the middle of a name, *An* and *To* are a part of it.
    var mayEndName: Bool { isLarge && EverydayNames.alsoJoining.contains(small) }
    var isInitial: Bool { plain.count == 1 && isLarge }
    /// Certainly what somebody is called, and not a word with a capital.
    var isSomebody: Bool { mayBeInName && !isInitial && (isGivenName || !isEveryday) }
    var mayBeInName: Bool { isLarge && !hasNumber && !joins && !isLabel }
  }

  private static let opening: Set<Character> = ["(", "[", "{", "“", "„", "«", "\"", "‘"]
  private static let closing: Set<Character> = [")", "]", "}", "”", "»", "\""]
  /// They part two things also without a space, as in *Address/Adresse* and *Grace Young/Mark Wood*.
  private static let parting: Set<Character> = ["/", "&", "+", "|", "•", "·", ";", ":", "=", "*"]

  private static func tokens(of text: String, isTyped: Bool) -> [Token] {
    var tokens: [Token] = []
    func part(by sign: Token.Sign) {
      guard let last = tokens.indices.last, [.nothing, .comma].contains(tokens[last].after) else { return }
      tokens[last].after = sign
    }
    for raw in text.split(whereSeparator: \.isWhitespace) {
      if let first = raw.first, opening.contains(first) { part(by: .hard) }
      for (index, piece) in raw.split(omittingEmptySubsequences: false, whereSeparator: parting.contains).enumerated() {
        if index > 0 { part(by: raw[raw.index(before: piece.startIndex)] == ":" ? .colon : .hard) }
        guard let token = token(String(piece), isTyped: isTyped) else {
          // A dash that stands by itself.
          if !piece.isEmpty { part(by: .hard) }
          continue
        }
        tokens.append(token)
      }
    }
    for index in tokens.indices where LabelWords.alsoFamilies.contains(tokens[index].small) {
      tokens[index].isLabel = !isBesideSomebody(index, of: tokens)
    }
    return tokens
  }

  /// *Holder, Eric*, *Eric Holder* and *Eric M. Holder*.
  private static func isBesideSomebody(_ index: Int, of tokens: [Token]) -> Bool {
    guard tokens[index].isLarge else { return false }
    let isBefore =
      tokens.indices.contains(index + 1) && [.nothing, .comma].contains(tokens[index].after)
      && tokens[index + 1].isSomebody
    var first = index - 1
    if tokens.indices.contains(first), tokens[first].isInitial { first -= 1 }
    let isAfter =
      tokens.indices.contains(first) && tokens[first..<index].allSatisfy { $0.after == .nothing }
      && tokens[first].isSomebody
    return isBefore || isAfter
  }

  private static func token(_ raw: String, isTyped: Bool) -> Token? {
    var plain = raw.trimmingCharacters(in: .punctuationCharacters.union(.symbols))
    // *The Woods’* can be the house of a Wood or of a Woods.
    let isOfMany = plain.last?.lowercased() == "s" && ["'", "’"].contains { raw.contains(plain + $0) }
    let singular = isOfMany && plain.count > 3 ? String(plain.dropLast()) : nil
    // *Grace's*
    for ending in ["'s", "’s", "'S", "’S"] where plain.hasSuffix(ending) { plain.removeLast(ending.count) }
    guard let first = plain.first(where: \.isLetter) ?? plain.first else { return nil }
    let small = plain.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    // Scripts without capitals can't say.
    let isLarge = first.isUppercase || isTyped || first.isLetter && !first.isLowercase
    let hasPoint = plain.count == 1 && isLarge || EverydayNames.titles.contains(small)
    let sign: Token.Sign =
      switch raw.last {
      case ",": .comma
      case ".": hasPoint ? .nothing : .hard
      case let last?: closing.contains(last) ? .hard : .nothing
      case nil: .nothing
      }
    return Token(
      plain: plain, small: small, hasNumber: plain.contains(where: \.isNumber),
      isEveryday: plain.split { !$0.isLetter }.allSatisfy { isEveryday(String($0), isWrittenLarge: isLarge) },
      isLarge: isLarge, after: sign, isLabel: LabelWords.certain.contains(small), singular: singular)
  }

  // MARK: Names in the middle of other words

  /// Where names stand: *Tenant Name Olive Penn, born* has one.
  private static func names(among tokens: [Token]) -> [Range<Int>] {
    var names: [Range<Int>] = []
    for run in runs(in: tokens) {
      let found = self.names(inRun: run, of: tokens)
      names += found
      // *Rose Main*: somebody can be called by the word of a label too.
      let (next, bare) = (run.upperBound, self.bare(run, of: tokens))
      if bare.count == 1, !found.isEmpty, tokens.indices.contains(next), tokens[next].isLabel, tokens[next].isLarge,
        tokens[next - 1].after == .nothing
      {
        names += [run.lowerBound..<next + 1, bare.lowerBound..<next + 1]
      }
      // A name can't end with *To* or *In*, unless it does. Then both are looked for.
      if run.count > 2, let last = tokens[run].last, last.mayEndName {
        names += self.names(inRun: run.lowerBound..<run.upperBound - 1, of: tokens)
      }
    }
    names += turnedRound(among: tokens)
    var seen: Set<Range<Int>> = []
    return names.filter { seen.insert($0).inserted }
  }

  /// Words with capitals that stand together, without labels and what joins the words of a sentence.
  private static func runs(in tokens: [Token]) -> [Range<Int>] {
    var runs: [Range<Int>] = []
    var start: Int?
    func end(_ index: Int) {
      if let begun = start { runs.append(begun..<index) }
      start = nil
    }
    for (index, token) in tokens.enumerated() {
      let isDate =
        EverydayNames.months.contains(token.small)
        && (index > 0 && tokens[index - 1].hasNumber && tokens[index - 1].after == .nothing
          || token.after == .nothing && index + 1 < tokens.count && tokens[index + 1].hasNumber)
      let isInName =
        start.map { start in
          token.mayEndName && index - start > 1 || token.isParticle && isFollowedByName(tokens[(index + 1)...])
        } ?? false
      guard isInName || token.mayBeInName, !isDate else {
        end(index)
        continue
      }
      if start == nil { start = index }
      if token.after != .nothing { end(index + 1) }
    }
    end(tokens.count)
    return runs
  }

  /// *Maria de la Cruz* has two of them.
  private static func isFollowedByName(_ rest: ArraySlice<Token>) -> Bool {
    rest.first { !$0.isParticle }.map(\.mayBeInName) ?? false
  }

  private static func names(inRun run: Range<Int>, of tokens: [Token]) -> [Range<Int>] {
    let bare = self.bare(run, of: tokens)
    let name = tokens[bare]
    guard name.contains(where: { !$0.isInitial }) else { return [] }
    let letters = name.reduce(0) { $0 + $1.plain.count(where: \.isLetter) }
    guard letters >= 3 || name.contains(where: { $0.isGivenName || !$0.plain.allSatisfy(\.isASCII) }) else { return [] }
    // *Olive Penn*: one of the two is no word of the language, and they stand together.
    if name.contains(where: { !$0.isEveryday }) { return [run, bare] }
    if bare != run {
      // *Mrs Green* is somebody, and *Green* by itself is a colour.
      let isColour = name.count == 1 && name.allSatisfy { $0.mayBeLabel && !$0.isGivenName }
      return isColour ? [run] : [run, bare]
    }
    // *Bill Date*, *Grace Period*, *Bank Case Number*
    let isBeforeLabel =
      tokens.indices.contains(run.upperBound) && tokens[run.upperBound - 1].after == .nothing
      && tokens[run.upperBound].isLabel
    if isBeforeLabel, name.allSatisfy(\.mayBeLabel), name.count == 1 || !name.contains(where: \.isGivenName) {
      return []
    }
    // A line of many words with capitals is a heading, unless somebody is named in it.
    if name.count > 1 { return name.count > 3 && !name.contains(where: \.isGivenName) ? [] : [run] }
    return isNameAlone(run.lowerBound, of: tokens) ? [run] : []
  }

  /// Without the title before a name and what follows it: *Dr Grace Young MD*.
  private static func bare(_ run: Range<Int>, of tokens: [Token]) -> Range<Int> {
    let start = run.lowerBound + tokens[run].prefix(while: \.isTitle).count
    var end = run.upperBound
    while end - 1 > start, tokens[end - 1].isSuffix { end -= 1 }
    return min(start, end)..<end
  }

  /// Whether a single everyday word with a capital is somebody.
  private static func isNameAlone(_ index: Int, of tokens: [Token]) -> Bool {
    let word = tokens[index]
    let before = index > 0 ? tokens[index - 1] : nil
    let after = tokens.indices.contains(index + 1) ? tokens[index + 1] : nil
    /// Nothing belongs to it, or only what goes with a name: a date, an address, *tenant*.
    func isApart(_ sign: Token.Sign?, _ other: Token?) -> Bool {
      guard let sign, let other else { return true }
      return switch sign {
      case .hard, .colon: true
      case .comma: other.hasNumber || other.isLabel || EverydayNames.besidePeople.contains(other.small)
      case .nothing: false
      }
    }
    if word.after == .colon { return word.isGivenName && !word.mayBeLabel }
    // Whoever covers one word by itself does it because of what that says.
    if isApart(before?.after, before), isApart(word.after, after) { return !word.mayBeLabel || word.isGivenName }
    // *Mark and Grace Young* are two.
    if word.isGivenName, word.after == .nothing, let after, EverydayNames.and.contains(after.small),
      tokens.indices.contains(index + 2), tokens[index + 2].isGivenName, tokens[index + 2].isLarge
    {
      return true
    }
    let isJoined = before?.after == .nothing
    if word.mayBeLabel {
      return isJoined && word.isGivenName && !EverydayNames.months.contains(word.small)
        && before.map { EverydayNames.beforePeople.contains($0.small) || EverydayNames.roles.contains($0.small) }
          == true
    }
    if word.isGivenName { return true }
    // *Tenant Miller*. And in the middle of a sentence nothing else has a capital: *paid by Miller on Monday*. At its
    // beginning everything has.
    return isJoined && before.map { EverydayNames.roles.contains($0.small) || !$0.isLarge && !$0.hasNumber } == true
  }

  /// *Young, Grace*: the order of forms, letters and contracts. Two words with capitals and a comma between them, of which
  /// none is certainly a label.
  private static func turnedRound(among tokens: [Token]) -> [Range<Int>] {
    tokens.indices.flatMap { comma -> [Range<Int>] in
      guard tokens[comma].after == .comma, tokens[comma].mayBeInName else { return [] }
      var (start, end) = (comma, comma + 1)
      while start > 0, comma - start < 2, tokens[start - 1].mayBeInName, tokens[start - 1].after == .nothing {
        start -= 1
      }
      while end < tokens.count, end - comma <= 4, tokens[end].mayBeInName {
        end += 1
        if tokens[end - 1].after != .nothing { break }
      }
      let bare = self.bare(start..<end, of: tokens)
      // In doubt it asks. Only words that are all used in labels, such as *Kitchen, Garden*, are no name.
      guard bare.upperBound > comma + 1, bare.lowerBound <= comma,
        tokens[bare].contains(where: { $0.isGivenName || !$0.isEveryday || !$0.mayBeLabel })
      else { return [] }
      return [start..<end, bare]
    }
  }

  // MARK: The dictionary

  /// Those that somebody has set for the Mac. Tests put others in their place.
  static var languages = Locale.preferredLanguages { didSet { known = [:] } }
  private static let english = ["en", "en_GB"]
  private static var known: [String: Bool] = [:]

  /// Whether a word is in a dictionary also when it is written small, so that it alone is nobody's name.
  ///
  /// - Parameter isWrittenLarge: Then only English is asked. *Boulanger* is a word on a Mac that speaks French, and must
  ///   be a name there as well.
  static func isEveryday(_ word: String, isWrittenLarge: Bool) -> Bool {
    let word = word.lowercased()
    let key = isWrittenLarge ? "A" + word : word
    if let known = known[key] { return known }
    let isEveryday = isInDictionary(word, isWrittenLarge: isWrittenLarge)
    if known.count > 5_000 { known = [:] }
    known[key] = isEveryday
    return isEveryday
  }

  private static func isInDictionary(_ word: String, isWrittenLarge: Bool) -> Bool {
    // The Mac says of a word in another script that nothing is wrong with it.
    guard word.unicodeScalars.allSatisfy({ $0.value < 0x250 }) else { return false }
    // It lets pass whatever has two letters, and *Li* and *Bo* are names.
    if word.count < 3 { return word.count < 2 || !isWrittenLarge }
    let all = isWrittenLarge ? english : english + languages.prefix(3).map { String($0.prefix(2)) }
    return Set(all).contains { language in
      NSSpellChecker.shared.checkSpelling(
        of: word, startingAt: 0, language: language, wrap: false, inSpellDocumentWithTag: 0, wordCount: nil
      ).location == NSNotFound
    }
  }
}
