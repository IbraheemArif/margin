import Foundation

/// Names as tickets, bookings and passenger lists write them: the family, a slash, what somebody is called first, and often
/// a title: *VAN DER MEER/ANNA MAE MRS*.
extension NamePlaces {
  private static let seasons = WordKinds.words("spring summer autumn fall winter")
  private static let ticketTitles = WordKinds.words("mstr chd inf")

  func isTicketTitle(_ token: Token) -> Bool {
    token.isLoud && (WordKinds.titles.contains(token.small) || Self.ticketTitles.contains(token.small))
      && !WordKinds.weakTitles.contains(token.small)
  }

  /// All of such a name around some of its words. If one side of the slash is somebody, the other one is the rest of the
  /// name, also if it is a month, a word or two names without a space.
  ///
  /// Nil for two words that only have a slash between them: *TENANT/OWNER*, *MR/MRS*, *SPRING/SUMMER*.
  func ticket(around tokens: Range<Int>, in passage: Range<Int>) -> Range<Int>? {
    // The slash is at most a few words away.
    let near =
      max(tokens.lowerBound - 6, passage.lowerBound)..<max(min(tokens.upperBound + 3, passage.upperBound - 1), 0)
    guard near.lowerBound < near.upperBound else { return nil }
    return near.lazy.compactMap { ticket(at: $0, in: passage) }.first { $0.overlaps(tokens) }
  }

  /// With the word before the slash at `family`.
  func ticket(at family: Int, in passage: Range<Int>) -> Range<Int>? {
    guard text.tokens[family].back == "/", family + 1 < passage.upperBound, text.isCut(family + 1) else { return nil }
    let sides = [text.tokens[family], text.tokens[family + 1]]
    var start = family
    while start > passage.lowerBound, text.isJoined(start), text.tokens[start - 1].isLoud,
      WordKinds.particles.contains(text.tokens[start - 1].small), !text.tokens[start - 1].isEnd
    { start -= 1 }
    // What else they are called, up to the title if there is one.
    let rest = (family + 2..<min(family + 6, passage.upperBound)).prefix { index in
      let (token, before) = (text.tokens[index], text.tokens[index - 1])
      return token.gap == .space && !before.isEnd && !token.hasDigit && token.front == nil
        && (token.isInitial || token.isLoud && !words.isLabel(token)) && (index == family + 2 || !isTicketTitle(before))
    }
    let hasTitle = rest.last.map { isTicketTitle(text.tokens[$0]) } == true
    // Without one *SEAT* and *YYZ* are something else.
    let given = rest.prefix { index in
      let token = text.tokens[index]
      return token.isInitial || words.firstName(token) != nil || token.plain.count > 3 && words.isUnknown(token)
    }
    let end = (hasTitle ? rest.last : given.last).map { $0 + 1 } ?? family + 2
    // *SMITH/JONES LLP*
    let isFirm = rest.contains { WordKinds.legalForms.contains(text.tokens[$0].small) }
    guard !isFirm, !isThing(sides[1]), !isThing(sides[0]) || hasTitle || words.firstName(sides[1]) != nil else {
      return nil
    }
    let areAlike = [WordKinds.months, Self.seasons].contains { all in sides.allSatisfy { all.contains($0.small) } }
    return areAlike && !hasTitle ? nil : start..<end
  }

  /// The same for a word that everybody uses and somebody in the document is called: *HART/BRANCH*, but not *WILL/TRUST*.
  func ticket(ofFamily index: Int) -> Range<Int>? {
    guard let all = ticket(at: index, in: text.passage(of: index)) else { return nil }
    return words.firstName(text.tokens[index]) == nil || all.upperBound > index + 2 ? all : nil
  }

  /// *OWNER*, *MRS*, *MOTHER*, *OR*
  private func isThing(_ side: Token) -> Bool {
    [WordKinds.roles, WordKinds.titles, WordKinds.kin, WordKinds.and, LabelWords.joining, WordKinds.legalForms]
      .contains { $0.contains(side.small) }
  }
}
